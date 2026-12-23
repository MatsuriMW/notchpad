import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 只读最近 N 天的 Obsidian 日记文件（日记/YYYY_MM_DD.md），按 mtime 缓存；
/// 读与写回全部串行在同一个 `Cache` actor 内，避免连点或并发刷新产生竞态。
@MainActor
final class ObsidianDiaryStore: ObsidianBackend {
    private actor Cache {
        private var entries: [String: (mtime: Date, tasks: [ObsidianTask])] = [:]
        private var keywordCache: (vault: String, mtime: Date?, config: ObsidianKeywordConfig)?

        func load(spec: ObsidianSpec, days: Int) -> Result<[ObsidianTask], BackendError> {
            let fm = FileManager.default
            let vault = spec.resolvedVaultPath
            guard fm.fileExists(atPath: vault) else {
                return .failure(BackendError(message: L.s("找不到 Obsidian 库：\(vault)", "Can't find Obsidian vault: \(vault)")))
            }

            let keywords = resolveKeywords(spec: spec, fm: fm)
            let targets = ObsidianTaskParser.diaryPaths(
                vaultPath: vault,
                diaryFolder: spec.resolvedDiaryFolder,
                dateFormat: spec.resolvedDateFormat,
                days: days
            )

            var all: [ObsidianTask] = []
            for target in targets {
                guard fm.fileExists(atPath: target.path) else { continue }
                let mtime = (try? fm.attributesOfItem(atPath: target.path))?[.modificationDate] as? Date ?? .distantPast
                if let cached = entries[target.path], cached.mtime == mtime {
                    all.append(contentsOf: cached.tasks)
                    continue
                }
                guard let text = try? String(contentsOfFile: target.path, encoding: .utf8) else { continue }
                let parsed = ObsidianTaskParser.parse(
                    text: text,
                    filePath: target.path,
                    day: target.date,
                    dayKey: target.dayKey,
                    keywords: keywords
                )
                entries[target.path] = (mtime: mtime, tasks: parsed)
                all.append(contentsOf: parsed)
            }
            return .success(all)
        }

        func toggleDone(task: ObsidianTask, restoreKeyword: String) -> Result<ObsidianTask, ObsidianWriteError> {
            let targetDone = !task.isDone
            let url = URL(fileURLWithPath: task.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            switch ObsidianTaskParser.toggleLine(
                in: text,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                toDone: targetDone,
                restoreKeyword: restoreKeyword
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                do {
                    try updated.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                entries.removeValue(forKey: task.filePath)
                var copy = task
                copy.isDone = targetDone
                copy.keyword = targetDone ? "DONE" : restoreKeyword.uppercased()
                copy.rawLine = updated.updatedLine
                return .success(copy)
            }
        }

        private func resolveKeywords(spec: ObsidianSpec, fm: FileManager) -> ObsidianKeywordConfig {
            let vault = spec.resolvedVaultPath
            var cfg = ObsidianKeywordConfig.default
            if spec.readLogseqTasksConfig != false {
                let pluginPath = URL(fileURLWithPath: vault, isDirectory: true)
                    .appendingPathComponent(".obsidian/plugins/logseq-style-tasks/data.json").path
                let mtime = (try? fm.attributesOfItem(atPath: pluginPath))?[.modificationDate] as? Date
                if let cached = keywordCache, cached.vault == vault, cached.mtime == mtime {
                    cfg = cached.config
                } else if let data = try? Data(contentsOf: URL(fileURLWithPath: pluginPath)) {
                    cfg = ObsidianKeywordConfig.mergingLogseqData(data, base: .default)
                    keywordCache = (vault: vault, mtime: mtime, config: cfg)
                } else {
                    keywordCache = (vault: vault, mtime: nil, config: cfg)
                }
            }
            if spec.openKeywords != nil || spec.doneKeywords != nil {
                cfg = ObsidianKeywordConfig(
                    openKeywords: cfg.openKeywords + (spec.openKeywords ?? []),
                    doneKeywords: cfg.doneKeywords + (spec.doneKeywords ?? [])
                )
            }
            return cfg
        }
    }

    private let cache = Cache()

    func loadTasks(spec: ObsidianSpec, days: Int) async -> Result<[ObsidianTask], BackendError> {
        await cache.load(spec: spec, days: days)
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        await cache.toggleDone(task: task, restoreKeyword: restoreKeyword)
    }

    func open(filePath: String) {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: filePath)]
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }
}
