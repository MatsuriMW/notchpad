import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 安全读写绑定到 Ideas（pipeline）模块的 Markdown 文件。
/// 所有读写串行在 `FileActor` 内，避免连点或并发刷新产生竞态。
@MainActor
final class MarkdownPipelineStore: MarkdownPipelineBackend {
    private actor FileActor {
        private struct CacheEntry {
            var mtime: Date
            var key: String
            var items: [MarkdownPipelineItem]
        }

        private var cache: [String: CacheEntry] = [:]

        func load(
            filePath: String,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            let fm = FileManager.default
            guard fm.fileExists(atPath: filePath) else {
                cache.removeValue(forKey: filePath)
                return .success([])
            }
            let mtime = (try? fm.attributesOfItem(atPath: filePath))?[.modificationDate] as? Date ?? .distantPast
            let stageKey = stages.map { "\($0.title)|\(($0.aliases.joined(separator: ",")))" }.joined(separator: ";") + "||" + doneTitle
            if let entry = cache[filePath], entry.mtime == mtime, entry.key == stageKey {
                return .success(entry.items)
            }
            let text: String
            do {
                text = try String(contentsOfFile: filePath, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            let parsed = MarkdownPipelineParser.parse(text: text, filePath: filePath, stages: stages, doneTitle: doneTitle)
            cache[filePath] = CacheEntry(mtime: mtime, key: stageKey, items: parsed)
            return .success(parsed)
        }

        func append(
            filePath: String,
            title: String,
            stageIndex: Int,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            let fm = FileManager.default
            let url = URL(fileURLWithPath: filePath)
            let existing: String
            if fm.fileExists(atPath: filePath) {
                do {
                    existing = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            } else {
                do {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                existing = ""
            }

            switch MarkdownPipelineParser.appendItem(to: existing, title: title, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                return writeAndReparse(updated, url: url, stages: stages, doneTitle: doneTitle)
            }
        }

        func appendOutline(
            filePath: String,
            rawText: String,
            stageIndex: Int,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<(items: [MarkdownPipelineItem], addedCount: Int), MarkdownPipelineError> {
            let fm = FileManager.default
            let url = URL(fileURLWithPath: filePath)
            let existing: String
            if fm.fileExists(atPath: filePath) {
                do {
                    existing = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            } else {
                do {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                existing = ""
            }

            switch MarkdownPipelineParser.appendOutline(to: existing, rawText: rawText, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle) {
            case .failure(let err):
                return .failure(err)
            case .success(let payload):
                return writeAndReparse(payload.updated, url: url, stages: stages, doneTitle: doneTitle).map { items in
                    (items, payload.addedCount)
                }
            }
        }

        func move(
            item: MarkdownPipelineItem,
            toStageIndex: Int?,
            toDone: Bool,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            switch MarkdownPipelineParser.moveItem(
                in: text,
                lineIndex: item.lineIndex,
                expectedRawLine: item.rawLine,
                toStageIndex: toStageIndex,
                toDone: toDone,
                stages: stages,
                doneTitle: doneTitle
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                return writeAndReparse(updated, url: url, stages: stages, doneTitle: doneTitle)
            }
        }

        func updateTitle(
            item: MarkdownPipelineItem,
            newTitle: String,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            switch MarkdownPipelineParser.updateTitle(
                in: text,
                lineIndex: item.lineIndex,
                expectedRawLine: item.rawLine,
                newTitle: newTitle
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                return writeAndReparse(updated, url: url, stages: stages, doneTitle: doneTitle)
            }
        }

        func delete(
            item: MarkdownPipelineItem,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            switch MarkdownPipelineParser.deleteItem(in: text, lineIndex: item.lineIndex, expectedRawLine: item.rawLine, stages: stages, doneTitle: doneTitle) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                return writeAndReparse(updated, url: url, stages: stages, doneTitle: doneTitle)
            }
        }

        private func writeAndReparse(
            _ text: String,
            url: URL,
            stages: [MarkdownPipelineStage],
            doneTitle: String
        ) -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return .failure(.writeFailed(error.localizedDescription))
            }
            cache.removeValue(forKey: url.path)
            let items = MarkdownPipelineParser.parse(text: text, filePath: url.path, stages: stages, doneTitle: doneTitle)
            return .success(items)
        }
    }

    private let fileActor = FileActor()

    func load(filePath: String, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        await fileActor.load(filePath: filePath, stages: stages, doneTitle: doneTitle)
    }

    func append(filePath: String, title: String, stageIndex: Int, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        await fileActor.append(filePath: filePath, title: title, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle)
    }

    func appendOutline(filePath: String, rawText: String, stageIndex: Int, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<(items: [MarkdownPipelineItem], addedCount: Int), MarkdownPipelineError> {
        await fileActor.appendOutline(filePath: filePath, rawText: rawText, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle)
    }

    func move(item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        await fileActor.move(item: item, toStageIndex: toStageIndex, toDone: toDone, stages: stages, doneTitle: doneTitle)
    }

    func updateTitle(item: MarkdownPipelineItem, newTitle: String, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        await fileActor.updateTitle(item: item, newTitle: newTitle, stages: stages, doneTitle: doneTitle)
    }

    func delete(item: MarkdownPipelineItem, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        await fileActor.delete(item: item, stages: stages, doneTitle: doneTitle)
    }
}
