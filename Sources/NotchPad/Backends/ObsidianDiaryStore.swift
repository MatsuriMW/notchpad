import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 只读最近 N 天的 Obsidian 日记文件（日记/YYYY_MM_DD.md），按 mtime 缓存；
/// 读与写回全部串行在同一个 `Cache` actor 内，避免连点或并发刷新产生竞态。
@MainActor
final class ObsidianDiaryStore: DiaryTaskBackend {
    private actor Cache {
        private var entries: [String: (mtime: Date, size: UInt64, tasks: [ObsidianTask])] = [:]
        private var keywordCache: (vault: String, mtime: Date?, config: ObsidianKeywordConfig)?

        func load(spec: ObsidianSpec, days: Int) async -> Result<DiaryLoadResult, BackendError> {
            let fm = FileManager.default
            let vault = spec.resolvedVaultPath
            guard fm.fileExists(atPath: vault) else {
                return .failure(BackendError(message: L.s("找不到 Obsidian 库：\(vault)", "Can't find Obsidian vault: \(vault)")))
            }

            let keywords = resolveKeywords(spec: spec, fm: fm)
            let resolved = ObsidianDiaryFileLocator.resolveTargets(spec: spec, days: days, fm: fm)
            let targets = resolved.targets

            let validPaths = Set(targets.map(\.path))
            if entries.count > validPaths.count {
                entries = entries.filter { validPaths.contains($0.key) }
            }

            var perTarget: [[ObsidianTask]?] = Array(repeating: nil, count: targets.count)
            var misses: [(index: Int, target: (date: Date, dayKey: String, path: String), mtime: Date, size: UInt64)] = []
            for (idx, target) in targets.enumerated() {
                guard let attrs = try? fm.attributesOfItem(atPath: target.path) else {
                    entries.removeValue(forKey: target.path)
                    continue
                }
                let mtime = attrs[.modificationDate] as? Date ?? .distantPast
                let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
                if let cached = entries[target.path], cached.mtime == mtime, cached.size == size {
                    perTarget[idx] = cached.tasks
                } else {
                    misses.append((idx, target, mtime, size))
                }
            }

            if misses.count == 1 {
                let m = misses[0]
                if let text = try? String(contentsOfFile: m.target.path, encoding: .utf8) {
                    let parsed = ObsidianTaskParser.parse(text: text, filePath: m.target.path, day: m.target.date, dayKey: m.target.dayKey, keywords: keywords)
                    entries[m.target.path] = (mtime: m.mtime, size: m.size, tasks: parsed)
                    perTarget[m.index] = parsed
                }
            } else if misses.count > 1 {
                let parsedResults = await withTaskGroup(of: (Int, String, Date, UInt64, [ObsidianTask])?.self) { group in
                    for m in misses {
                        let (path, day, dayKey, mtime, size, idx, kw) = (m.target.path, m.target.date, m.target.dayKey, m.mtime, m.size, m.index, keywords)
                        group.addTask {
                            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
                            return (idx, path, mtime, size, ObsidianTaskParser.parse(text: text, filePath: path, day: day, dayKey: dayKey, keywords: kw))
                        }
                    }
                    var collected: [(Int, String, Date, UInt64, [ObsidianTask])] = []
                    collected.reserveCapacity(misses.count)
                    for await item in group { if let item { collected.append(item) } }
                    return collected
                }
                for (idx, path, mtime, size, tasks) in parsedResults {
                    entries[path] = (mtime: mtime, size: size, tasks: tasks)
                    perTarget[idx] = tasks
                }
            }

            var all: [ObsidianTask] = []
            for tasks in perTarget {
                if let tasks { all.append(contentsOf: tasks) }
            }
            return .success(DiaryLoadResult(tasks: all, window: resolved.window))
        }

        func activeKeywordConfig(spec: ObsidianSpec) -> ObsidianKeywordConfig {
            resolveKeywords(spec: spec, fm: .default)
        }

        private func updateCachedTask(filePath: String, replacing taskID: String, with updated: ObsidianTask) {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: filePath),
                  let mtime = attrs[.modificationDate] as? Date,
                  var cached = entries[filePath],
                  let idx = cached.tasks.firstIndex(where: { $0.id == taskID })
            else { entries.removeValue(forKey: filePath); return }
            cached.tasks[idx] = updated
            entries[filePath] = (mtime: mtime, size: (attrs[.size] as? NSNumber)?.uint64Value ?? 0, tasks: cached.tasks)
        }

        private func replaceCachedTasks(filePath: String, text: String, day: Date, dayKey: String, keywords: ObsidianKeywordConfig) -> [ObsidianTask] {
            let parsed = ObsidianTaskParser.parse(text: text, filePath: filePath, day: day, dayKey: dayKey, keywords: keywords)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: filePath),
               let mtime = attrs[.modificationDate] as? Date {
                entries[filePath] = (mtime: mtime, size: (attrs[.size] as? NSNumber)?.uint64Value ?? 0, tasks: parsed)
            } else { entries.removeValue(forKey: filePath) }
            return parsed
        }

        func toggleDone(task: ObsidianTask, restoreKeyword: String, spec: ObsidianSpec?) -> Result<ObsidianTask, ObsidianWriteError> {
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
                restoreKeyword: restoreKeyword,
                keywords: activeKeywords(spec: spec)
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                do {
                    try updated.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                var copy = task
                copy.isDone = targetDone
                copy.keyword = targetDone ? "DONE" : restoreKeyword.uppercased()
                copy.rawLine = updated.updatedLine
                updateCachedTask(filePath: task.filePath, replacing: task.id, with: copy)
                return .success(copy)
            }
        }

        func setKeyword(task: ObsidianTask, keyword: String, spec: ObsidianSpec?) -> Result<ObsidianTask, ObsidianWriteError> {
            let url = URL(fileURLWithPath: task.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            let kwCfg = activeKeywords(spec: spec)
            switch ObsidianTaskParser.setKeyword(
                in: text,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                to: keyword,
                keywords: kwCfg
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                do {
                    try updated.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                let copy = ObsidianTask(
                    id: task.id,
                    filePath: task.filePath,
                    fileName: task.fileName,
                    day: task.day,
                    dayKey: task.dayKey,
                    lineIndex: task.lineIndex,
                    keyword: updated.normalizedKeyword,
                    isCheckbox: false,
                    isDone: kwCfg.doneSet.contains(updated.normalizedKeyword),
                    priority: task.priority,
                    title: task.title,
                    rawTitle: task.rawTitle,
                    childLineCount: task.childLineCount,
                    childLines: task.childLines,
                    timePrefix: task.timePrefix,
                    effectiveTimePrefix: task.effectiveTimePrefix,
                    isAgentRecord: task.isAgentRecord,
                    timeRangeText: task.timeRangeText,
                    origin: task.origin,
                    rawLine: updated.updatedLine
                )
                updateCachedTask(filePath: task.filePath, replacing: task.id, with: copy)
                return .success(copy)
            }
        }

        func setPriority(task: ObsidianTask, priority: TaskPriority?, spec: ObsidianSpec?) -> Result<ObsidianTask, ObsidianWriteError> {
            let url = URL(fileURLWithPath: task.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            switch ObsidianTaskParser.setPriority(
                in: text,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                priority: priority,
                keywords: activeKeywords(spec: spec)
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                do {
                    try updated.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                var copy = task
                copy.priority = priority
                copy.rawLine = updated.updatedLine
                updateCachedTask(filePath: task.filePath, replacing: task.id, with: copy)
                return .success(copy)
            }
        }

        func appendTask(spec: ObsidianSpec, title: String, priority: TaskPriority?, keyword: String) -> Result<ObsidianTask, ObsidianWriteError> {
            let fm = FileManager.default
            let vault = spec.resolvedVaultPath
            guard fm.fileExists(atPath: vault) else {
                return .failure(.writeFailed(L.s("找不到 Obsidian 库：\(vault)", "Can't find Obsidian vault: \(vault)")))
            }
            guard let today = ObsidianTaskParser.diaryPaths(
                vaultPath: vault,
                diaryFolder: spec.resolvedDiaryFolder,
                dateFormat: spec.resolvedDateFormat,
                days: 1,
                dayBoundary: spec.resolvedDayBoundary
            ).first else {
                return .failure(.writeFailed(L.s("无法解析今日日记路径", "Couldn't resolve today's diary path")))
            }

            let url = URL(fileURLWithPath: today.path)
            let dirURL = url.deletingLastPathComponent()
            let existingText: String
            if fm.fileExists(atPath: today.path) {
                do {
                    existingText = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            } else {
                do {
                    try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                existingText = ""
            }

            let normalizedKw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let effectiveKw = normalizedKw.isEmpty ? "TODO" : normalizedKw

            switch ObsidianTaskParser.appendTask(to: existingText, title: title, priority: priority, keyword: effectiveKw) {
            case .failure(let err):
                return .failure(err)
            case .success(let appended):
                do {
                    try appended.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                let keywords = resolveKeywords(spec: spec, fm: fm)
                let parsed = replaceCachedTasks(filePath: today.path, text: appended.updatedText, day: today.date, dayKey: today.dayKey, keywords: keywords)
                if let created = parsed.first(where: { $0.lineIndex == appended.insertedLineIndex }) {
                    return .success(created)
                }
                let fallbackTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                return .success(ObsidianTask(
                    id: "\(today.path):\(appended.insertedLineIndex)",
                    filePath: today.path,
                    fileName: url.lastPathComponent,
                    day: today.date,
                    dayKey: today.dayKey,
                    lineIndex: appended.insertedLineIndex,
                    keyword: effectiveKw,
                    isCheckbox: false,
                    isDone: keywords.doneSet.contains(effectiveKw),
                    priority: priority,
                    title: ObsidianTaskParser.cleanDisplayTitle(fallbackTitle),
                    rawTitle: ObsidianTaskParser.cleanEditableTitle(fallbackTitle),
                    childLineCount: 0,
                    timePrefix: nil,
                    rawLine: appended.insertedLine
                ))
            }
        }

        func appendOutline(
            spec: ObsidianSpec,
            rawText: String,
            priority: TaskPriority?,
            keyword: String,
            dayOffset: Int
        ) -> Result<[ObsidianTask], ObsidianWriteError> {
            let fm = FileManager.default
            let vault = spec.resolvedVaultPath
            guard fm.fileExists(atPath: vault) else {
                return .failure(.writeFailed(L.s("找不到 Obsidian 库：\(vault)", "Can't find Obsidian vault: \(vault)")))
            }
            let now = Date()
            guard let target = ObsidianTaskParser.diaryPath(
                vaultPath: vault,
                diaryFolder: spec.resolvedDiaryFolder,
                dateFormat: spec.resolvedDateFormat,
                dayOffset: dayOffset,
                referenceDate: now,
                dayBoundary: spec.resolvedDayBoundary
            ) else {
                return .failure(.writeFailed(L.s("无法解析目标日记路径", "Couldn't resolve target diary path")))
            }

            let keywords = resolveKeywords(spec: spec, fm: fm)
            let formattedLines = OutlineMarkdownFormatter.formatOutlineLines(
                rawText,
                defaultKeyword: keyword,
                priority: priority,
                keywords: keywords
            )
            guard !formattedLines.isEmpty else {
                return .failure(.writeFailed(L.s("待办内容不能为空", "Task content cannot be empty")))
            }

            let url = URL(fileURLWithPath: target.path)
            let existingText: String
            if fm.fileExists(atPath: target.path) {
                do {
                    existingText = try String(contentsOf: url, encoding: .utf8)
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            } else {
                do {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                let siblingText = ObsidianTaskParser.diaryPath(
                    vaultPath: vault,
                    diaryFolder: spec.resolvedDiaryFolder,
                    dateFormat: spec.resolvedDateFormat,
                    dayOffset: dayOffset - 1,
                    referenceDate: now,
                    dayBoundary: spec.resolvedDayBoundary
                ).flatMap { try? String(contentsOfFile: $0.path, encoding: .utf8) }
                existingText = ObsidianTaskParser.scaffoldNewDiaryContent(fromSibling: siblingText, targetDayKey: target.dayKey)
            }

            switch ObsidianTaskParser.appendLines(to: existingText, lines: formattedLines) {
            case .failure(let err):
                return .failure(err)
            case .success(let appended):
                do {
                    try appended.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                let parsed = replaceCachedTasks(filePath: target.path, text: appended.updatedText, day: target.date, dayKey: target.dayKey, keywords: keywords)
                let insertedRange = appended.insertedLineIndex..<(appended.insertedLineIndex + appended.insertedLines.count)
                return .success(parsed.filter { insertedRange.contains($0.lineIndex) })
            }
        }

        func moveToTomorrow(task: ObsidianTask, spec: ObsidianSpec) -> Result<ObsidianMoveResult, ObsidianWriteError> {
            let fm = FileManager.default
            let vault = spec.resolvedVaultPath
            guard fm.fileExists(atPath: vault) else {
                return .failure(.writeFailed(L.s("找不到 Obsidian 库：\(vault)", "Can't find Obsidian vault: \(vault)")))
            }
            guard let tomorrow = ObsidianTaskParser.diaryPath(
                vaultPath: vault,
                diaryFolder: spec.resolvedDiaryFolder,
                dateFormat: spec.resolvedDateFormat,
                dayOffset: 1,
                dayBoundary: spec.resolvedDayBoundary
            ) else {
                return .failure(.writeFailed(L.s("无法解析明天日记路径", "Couldn't resolve tomorrow's diary path")))
            }
            if task.filePath == tomorrow.path {
                return .failure(.writeFailed(L.s("该任务已在明天的日记里", "Task is already in tomorrow's diary")))
            }

            let sourceURL = URL(fileURLWithPath: task.filePath)
            let targetURL = URL(fileURLWithPath: tomorrow.path)
            let sourceText: String
            do {
                sourceText = try String(contentsOf: sourceURL, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            let targetText: String
            if fm.fileExists(atPath: tomorrow.path) {
                do {
                    targetText = try String(contentsOf: targetURL, encoding: .utf8)
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            } else {
                do {
                    try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                targetText = ObsidianTaskParser.scaffoldNewDiaryContent(fromSibling: sourceText, targetDayKey: tomorrow.dayKey)
            }

            switch ObsidianTaskParser.moveTaskBlock(
                from: sourceText,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                into: targetText
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let moved):
                // Write destination first so a failure never loses the task block.
                do {
                    try moved.updatedTarget.write(to: targetURL, atomically: true, encoding: .utf8)
                    entries.removeValue(forKey: tomorrow.path)
                    try moved.updatedSource.write(to: sourceURL, atomically: true, encoding: .utf8)
                    entries.removeValue(forKey: task.filePath)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                return .success(ObsidianMoveResult(movedLineCount: moved.movedLineCount, targetFilePath: tomorrow.path))
            }
        }

        func updateTitle(task: ObsidianTask, newTitle: String, spec: ObsidianSpec?) -> Result<ObsidianTask, ObsidianWriteError> {
            let url = URL(fileURLWithPath: task.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            switch ObsidianTaskParser.updateTitle(
                in: text,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                newTitle: newTitle,
                keywords: activeKeywords(spec: spec)
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let updated):
                do {
                    try updated.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                var copy = task
                copy.title = updated.cleanTitle
                copy.rawTitle = updated.rawTitle
                copy.rawLine = updated.updatedLine
                updateCachedTask(filePath: task.filePath, replacing: task.id, with: copy)
                return .success(copy)
            }
        }

        func delete(task: ObsidianTask, includeChildren: Bool) -> Result<Void, ObsidianWriteError> {
            let url = URL(fileURLWithPath: task.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }

            switch ObsidianTaskParser.deleteLine(
                in: text,
                lineIndex: task.lineIndex,
                expectedRawLine: task.rawLine,
                includeChildren: includeChildren
            ) {
            case .failure(let err):
                return .failure(err)
            case .success(let deleted):
                do {
                    try deleted.updatedText.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return .failure(.writeFailed(error.localizedDescription))
                }
                entries.removeValue(forKey: task.filePath)
                return .success(())
            }
        }

        private func activeKeywords(spec: ObsidianSpec?) -> ObsidianKeywordConfig {
            spec.map { resolveKeywords(spec: $0, fm: .default) } ?? keywordCache?.config ?? .default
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
                    doneKeywords: cfg.doneKeywords + (spec.doneKeywords ?? []),
                    activeKeywords: cfg.activeKeywords
                )
            }
            return cfg
        }
    }

    private let cache = Cache()

    func loadTasks(source: DiarySourceConfig, days: Int) async -> Result<DiaryLoadResult, BackendError> {
        guard let spec = source.obsidianSpec else {
            return .success(DiaryLoadResult(tasks: [], window: .nominal(days: days, boundary: source.resolvedDayBoundary)))
        }
        return await cache.load(spec: spec, days: days)
    }

    func activeKeywordConfig(source: DiarySourceConfig) async -> ObsidianKeywordConfig {
        guard let spec = source.obsidianSpec else { return .default }
        return await cache.activeKeywordConfig(spec: spec)
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        await cache.toggleDone(task: task, restoreKeyword: restoreKeyword, spec: source.obsidianSpec)
    }

    func setKeyword(task: ObsidianTask, keyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        await cache.setKeyword(task: task, keyword: keyword, spec: source.obsidianSpec)
    }

    func setPriority(task: ObsidianTask, priority: TaskPriority?, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        await cache.setPriority(task: task, priority: priority, spec: source.obsidianSpec)
    }

    func appendTask(source: DiarySourceConfig, title: String, priority: TaskPriority?, keyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.obsidianSpec else { return .failure(.writeFailed("未配置 Obsidian")) }
        return await cache.appendTask(spec: spec, title: title, priority: priority, keyword: keyword)
    }

    func appendOutline(source: DiarySourceConfig, rawText: String, priority: TaskPriority?, keyword: String, dayOffset: Int) async -> Result<[ObsidianTask], ObsidianWriteError> {
        guard let spec = source.obsidianSpec else { return .failure(.writeFailed("未配置 Obsidian")) }
        return await cache.appendOutline(spec: spec, rawText: rawText, priority: priority, keyword: keyword, dayOffset: dayOffset)
    }

    func moveToTomorrow(task: ObsidianTask, source: DiarySourceConfig) async -> Result<ObsidianMoveResult, ObsidianWriteError> {
        guard let spec = source.obsidianSpec else { return .failure(.writeFailed("未配置 Obsidian")) }
        return await cache.moveToTomorrow(task: task, spec: spec)
    }

    func updateTitle(task: ObsidianTask, newTitle: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        await cache.updateTitle(task: task, newTitle: newTitle, spec: source.obsidianSpec)
    }

    func delete(task: ObsidianTask, includeChildren: Bool, source: DiarySourceConfig) async -> Result<Void, ObsidianWriteError> {
        await cache.delete(task: task, includeChildren: includeChildren)
    }

    func open(task: ObsidianTask, source: DiarySourceConfig) {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: task.filePath)]
        if let url = components.url { NSWorkspace.shared.open(url) }
    }

    func openWikiLink(_ link: WikiLink, source: DiarySourceConfig) {
        guard let spec = source.obsidianSpec else { return }
        let target = link.obsidianTarget
        guard !target.isEmpty else { return }
        let vaultName = URL(fileURLWithPath: spec.resolvedVaultPath, isDirectory: true).lastPathComponent
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "vault", value: vaultName), URLQueryItem(name: "file", value: target)]
        if let url = components.url { NSWorkspace.shared.open(url) }
    }
}
