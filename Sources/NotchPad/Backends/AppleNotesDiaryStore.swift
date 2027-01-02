import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Stores daily Markdown task outlines inside a dedicated Apple Notes folder when Obsidian is unconfigured.
/// Each logical day maps to one note (e.g. `NotchPad / 2026-12-29`) and reuses `ObsidianTaskParser` for safe edits.
@MainActor
final class AppleNotesDiaryStore: DiaryTaskBackend {
    private struct NotePayload: Decodable {
        let id: String
        let title: String
        let plaintext: String
    }

    private struct DayTarget: Sendable {
        let date: Date
        let dayKey: String
        let title: String
        let virtualPath: String
    }

    private struct MutationResult: Sendable {
        let tasks: [ObsidianTask]
        let updatedLine: String?
    }

    private actor Cache {
        private var notesByTitle: [String: (folder: String, id: String, markdown: String)] = [:]
        // Serializes read-modify-write cycles across `await` suspension points to prevent actor reentrancy lost updates.
        private let mutationGate = AsyncSerialGate()

        func load(spec: AppleNotesDiarySpec, days: Int) async -> Result<DiaryLoadResult, BackendError> {
            let folder = spec.resolvedFolder
            let now = Date()
            let calendar = Calendar.current
            let dateFormat = spec.resolvedDateFormat
            let boundary = spec.resolvedDayBoundary
            let candidates = DiaryWindowResolver.candidateNames(
                requestedDays: days,
                dateFormat: dateFormat,
                referenceDate: now,
                dayBoundary: boundary,
                calendar: calendar
            )
            let candidatesJSON = (try? String(data: JSONEncoder().encode(candidates), encoding: .utf8)) ?? "[]"

            let script = """
            function run(argv) {
              const Notes = Application('Notes');
              const acc = account(Notes);
              const folderName = argv[0];
              const candidates = JSON.parse(argv[1]);
              const limit = Math.max(1, parseInt(argv[2], 10) || 1);
              const names = acc.folders.name();
              const fi = names.indexOf(folderName);
              if (fi < 0) return JSON.stringify([]);
              const notes = acc.folders[fi].notes;
              const nNames = notes.name();
              const indexByName = new Map();
              for (let i = 0; i < nNames.length; i++) {
                if (!indexByName.has(nNames[i])) indexByName.set(nNames[i], i);
              }
              const out = [];
              for (let i = 0; i < candidates.length && out.length < limit; i++) {
                const title = candidates[i];
                if (!indexByName.has(title)) continue;
                const n = notes[indexByName.get(title)];
                out.push({ id: n.id(), title: title, plaintext: n.plaintext() });
              }
              return JSON.stringify(out);
            }
            """
            let result = await AppleNotesDiaryStore.runJXA(script, [folder, candidatesJSON, String(max(1, days))])
            switch result {
            case .failure(let err):
                return .failure(err)
            case .success(let json):
                guard let data = json.data(using: .utf8),
                      let rows = try? JSONDecoder().decode([NotePayload].self, from: data)
                else {
                    return .failure(BackendError(message: L.s("读不懂备忘录返回的内容", "Unexpected reply from Notes")))
                }
                var map: [String: NotePayload] = [:]
                for row in rows where map[row.title] == nil {
                    map[row.title] = row
                }
                let resolved = DiaryWindowResolver.resolve(
                    requestedDays: days,
                    existingNames: Set(map.keys),
                    dateFormat: dateFormat,
                    referenceDate: now,
                    dayBoundary: boundary,
                    calendar: calendar
                )
                let activeTitles = Set(resolved.targets.map(\.formattedName))
                notesByTitle = notesByTitle.filter { key, value in
                    value.folder != folder || activeTitles.contains(String(key.dropFirst(folder.count + 1)))
                }
                var all: [ObsidianTask] = []
                for target in resolved.targets {
                    guard let row = map[target.formattedName] else { continue }
                    let virtualPath = AppleNotesOutlineCodec.noteVirtualPath(folder: folder, dayKey: target.dayKey)
                    let md = AppleNotesOutlineCodec.decodePlaintextToMarkdown(plaintext: row.plaintext, expectedTitle: target.formattedName)
                    notesByTitle["\(folder)|\(target.formattedName)"] = (folder: folder, id: row.id, markdown: md)
                    let parsed = ObsidianTaskParser.parse(
                        text: md,
                        filePath: virtualPath,
                        day: target.date,
                        dayKey: target.dayKey,
                        keywords: .default,
                        origin: .appleNotes
                    )
                    all.append(contentsOf: parsed)
                }
                return .success(DiaryLoadResult(tasks: all, window: resolved.window))
            }
        }

        private func readMarkdown(folder: String, title: String) async -> Result<(id: String?, markdown: String), ObsidianWriteError> {
            let script = """
            function run(argv) {
              const Notes = Application('Notes');
              const acc = account(Notes);
              const fi = acc.folders.name().indexOf(argv[0]);
              if (fi < 0) return JSON.stringify(null);
              const notes = acc.folders[fi].notes;
              const idx = notes.name().indexOf(argv[1]);
              if (idx < 0) return JSON.stringify(null);
              return JSON.stringify({ id: notes[idx].id(), title: notes[idx].name(), plaintext: notes[idx].plaintext() });
            }
            """
            switch await AppleNotesDiaryStore.runJXA(script, [folder, title]) {
            case .failure(let err):
                return .failure(.fileUnreadable(err.message))
            case .success(let json):
                guard let data = json.data(using: .utf8) else {
                    return .failure(.fileUnreadable(L.s("备忘录返回无效数据", "Invalid reply from Notes")))
                }
                if json.trimmingCharacters(in: .whitespacesAndNewlines) == "null" {
                    return .success((id: nil, markdown: ""))
                }
                guard let row = try? JSONDecoder().decode(NotePayload.self, from: data) else {
                    return .failure(.fileUnreadable(L.s("无法解析备忘录内容", "Couldn't decode note")))
                }
                let md = AppleNotesOutlineCodec.decodePlaintextToMarkdown(plaintext: row.plaintext, expectedTitle: title)
                notesByTitle["\(folder)|\(title)"] = (folder: folder, id: row.id, markdown: md)
                return .success((id: row.id, markdown: md))
            }
        }

        private func writeMarkdown(folder: String, title: String, noteID: String?, markdown: String) async -> Result<String, ObsidianWriteError> {
            let html = AppleNotesOutlineCodec.encodeHTML(title: title, markdownBody: markdown)
            let script = """
            function run(argv) {
              const Notes = Application('Notes');
              const f = ensureFolder(Notes, argv[0]);
              const targetTitle = argv[1];
              const existingId = argv[2];
              const html = argv[3];
              if (existingId) {
                try {
                  const n = Notes.notes.byId(existingId);
                  n.body = html;
                  return n.id();
                } catch (e) {}
              }
              const idx = f.notes.name().indexOf(targetTitle);
              if (idx >= 0) {
                const n = f.notes[idx];
                n.body = html;
                return n.id();
              }
              const created = Notes.Note({ body: html });
              f.notes.push(created);
              const createdIdx = f.notes.name().indexOf(targetTitle);
              if (createdIdx >= 0) return f.notes[createdIdx].id();
              try { return created.id(); } catch (e) { return ''; }
            }
            """
            switch await AppleNotesDiaryStore.runJXA(script, [folder, title, noteID ?? "", html]) {
            case .failure(let err):
                return .failure(.writeFailed(err.message))
            case .success(let savedID):
                let trimmedID = savedID.trimmingCharacters(in: .whitespacesAndNewlines)
                notesByTitle["\(folder)|\(title)"] = (folder: folder, id: trimmedID, markdown: markdown)
                return .success(trimmedID)
            }
        }

        func appendTask(
            spec: AppleNotesDiarySpec,
            title: String,
            priority: TaskPriority?,
            keyword: String
        ) async -> Result<ObsidianTask, ObsidianWriteError> {
            await mutationGate.run {
                guard let today = Self.dayTarget(spec: spec, dayOffset: 0) else {
                    return .failure(.writeFailed(L.s("无法解析今日备忘录", "Couldn't resolve today's note")))
                }
                let folder = spec.resolvedFolder
                let existing: (id: String?, markdown: String)
                switch await self.readMarkdown(folder: folder, title: today.title) {
                case .failure(let err): return .failure(err)
                case .success(let val): existing = val
                }
                switch ObsidianTaskParser.appendTask(to: existing.markdown, title: title, priority: priority, keyword: keyword) {
                case .failure(let err):
                    return .failure(err)
                case .success(let appended):
                    if case .failure(let err) = await self.writeMarkdown(folder: folder, title: today.title, noteID: existing.id, markdown: appended.updatedText) {
                        return .failure(err)
                    }
                    let parsed = ObsidianTaskParser.parse(text: appended.updatedText, filePath: today.virtualPath, day: today.date, dayKey: today.dayKey, keywords: .default, origin: .appleNotes)
                    if let created = parsed.first(where: { $0.lineIndex == appended.insertedLineIndex }) {
                        return .success(created)
                    }
                    let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let fallbackKw = kw.isEmpty ? "TODO" : kw
                    return .success(ObsidianTask(
                        id: "\(today.virtualPath):\(appended.insertedLineIndex)",
                        filePath: today.virtualPath,
                        fileName: today.title,
                        day: today.date,
                        dayKey: today.dayKey,
                        lineIndex: appended.insertedLineIndex,
                        keyword: fallbackKw,
                        isCheckbox: false,
                        isDone: ObsidianKeywordConfig.default.doneSet.contains(fallbackKw),
                        priority: priority,
                        title: ObsidianTaskParser.cleanDisplayTitle(title),
                        rawTitle: ObsidianTaskParser.cleanEditableTitle(title),
                        timePrefix: nil,
                        origin: .appleNotes,
                        rawLine: appended.insertedLine
                    ))
                }
            }
        }

        func appendOutline(
            spec: AppleNotesDiarySpec,
            rawText: String,
            priority: TaskPriority?,
            keyword: String,
            dayOffset: Int
        ) async -> Result<[ObsidianTask], ObsidianWriteError> {
            await mutationGate.run {
                guard let target = Self.dayTarget(spec: spec, dayOffset: dayOffset) else {
                    return .failure(.writeFailed(L.s("无法解析目标备忘录", "Couldn't resolve target note")))
                }
                let lines = OutlineMarkdownFormatter.formatOutlineLines(rawText, defaultKeyword: keyword, priority: priority, keywords: .default)
                guard !lines.isEmpty else {
                    return .failure(.writeFailed(L.s("待办内容不能为空", "Task content cannot be empty")))
                }
                let folder = spec.resolvedFolder
                let existing: (id: String?, markdown: String)
                switch await self.readMarkdown(folder: folder, title: target.title) {
                case .failure(let err): return .failure(err)
                case .success(let val): existing = val
                }
                switch ObsidianTaskParser.appendLines(to: existing.markdown, lines: lines) {
                case .failure(let err):
                    return .failure(err)
                case .success(let appended):
                    if case .failure(let err) = await self.writeMarkdown(folder: folder, title: target.title, noteID: existing.id, markdown: appended.updatedText) {
                        return .failure(err)
                    }
                    let parsed = ObsidianTaskParser.parse(text: appended.updatedText, filePath: target.virtualPath, day: target.date, dayKey: target.dayKey, keywords: .default, origin: .appleNotes)
                    let range = appended.insertedLineIndex..<(appended.insertedLineIndex + appended.insertedLines.count)
                    return .success(parsed.filter { range.contains($0.lineIndex) })
                }
            }
        }

        func moveToTomorrow(task: ObsidianTask, spec: AppleNotesDiarySpec) async -> Result<ObsidianMoveResult, ObsidianWriteError> {
            await mutationGate.run {
                guard let tomorrow = Self.dayTarget(spec: spec, dayOffset: 1) else {
                    return .failure(.writeFailed(L.s("无法解析明日备忘录", "Couldn't resolve tomorrow's note")))
                }
                if task.filePath == tomorrow.virtualPath {
                    return .failure(.writeFailed(L.s("该任务已在明天的备忘录里", "Task is already in tomorrow's note")))
                }
                let folder = spec.resolvedFolder
                let srcTitle = Self.title(forDayKey: task.dayKey, day: task.day, spec: spec)
                let srcState: (id: String?, markdown: String)
                switch await self.readMarkdown(folder: folder, title: srcTitle) {
                case .failure(let err): return .failure(err)
                case .success(let val): srcState = val
                }
                let dstState: (id: String?, markdown: String)
                switch await self.readMarkdown(folder: folder, title: tomorrow.title) {
                case .failure(let err): return .failure(err)
                case .success(let val): dstState = val
                }
                switch ObsidianTaskParser.moveTaskBlock(from: srcState.markdown, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, into: dstState.markdown) {
                case .failure(let err): return .failure(err)
                case .success(let moved):
                    // Write destination first so a failure never loses the task block.
                    if case .failure(let err) = await self.writeMarkdown(folder: folder, title: tomorrow.title, noteID: dstState.id, markdown: moved.updatedTarget) {
                        return .failure(err)
                    }
                    if case .failure(let err) = await self.writeMarkdown(folder: folder, title: srcTitle, noteID: srcState.id, markdown: moved.updatedSource) {
                        return .failure(err)
                    }
                    return .success(ObsidianMoveResult(movedLineCount: moved.movedLineCount, targetFilePath: tomorrow.virtualPath))
                }
            }
        }

        func mutateLine(
            task: ObsidianTask,
            spec: AppleNotesDiarySpec,
            transform: @escaping @Sendable (String) -> Result<(updatedText: String, updatedLine: String?), ObsidianWriteError>
        ) async -> Result<MutationResult, ObsidianWriteError> {
            await mutationGate.run {
                let folder = spec.resolvedFolder
                let title = Self.title(forDayKey: task.dayKey, day: task.day, spec: spec)
                let existing: (id: String?, markdown: String)
                switch await self.readMarkdown(folder: folder, title: title) {
                case .failure(let err): return .failure(err)
                case .success(let val): existing = val
                }
                let transformed: (updatedText: String, updatedLine: String?)
                switch transform(existing.markdown) {
                case .failure(let err): return .failure(err)
                case .success(let val): transformed = val
                }
                if case .failure(let err) = await self.writeMarkdown(folder: folder, title: title, noteID: existing.id, markdown: transformed.updatedText) {
                    return .failure(err)
                }
                let parsed = ObsidianTaskParser.parse(
                    text: transformed.updatedText,
                    filePath: task.filePath,
                    day: task.day,
                    dayKey: task.dayKey,
                    keywords: .default,
                    origin: .appleNotes
                )
                return .success(MutationResult(tasks: parsed, updatedLine: transformed.updatedLine))
            }
        }

        func cachedNoteID(folder: String, title: String) -> String? {
            notesByTitle["\(folder)|\(title)"]?.id
        }

        static func dayTarget(spec: AppleNotesDiarySpec, dayOffset: Int, now: Date = Date(), calendar: Calendar = .current) -> DayTarget? {
            let folder = spec.resolvedFolder
            let start = spec.resolvedDayBoundary.logicalDay(for: now, calendar: calendar)
            guard let date = calendar.date(byAdding: .day, value: dayOffset, to: start) else { return nil }
            let dayKey = ObsidianLineScanner.formatDayKey(date, calendar: calendar)
            let title = AppleNotesOutlineCodec.formatNoteTitle(for: date, format: spec.resolvedDateFormat, calendar: calendar)
            return DayTarget(
                date: date,
                dayKey: dayKey,
                title: title,
                virtualPath: AppleNotesOutlineCodec.noteVirtualPath(folder: folder, dayKey: dayKey)
            )
        }

        private static let dayKeyFormatter: DateFormatter = {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd"
            return df
        }()

        static func title(forDayKey dayKey: String, day: Date, spec: AppleNotesDiarySpec) -> String {
            let resolvedDate = dayKeyFormatter.date(from: dayKey) ?? day
            return AppleNotesOutlineCodec.formatNoteTitle(for: resolvedDate, format: spec.resolvedDateFormat)
        }
    }

    private let cache = Cache()

    func loadTasks(source: DiarySourceConfig, days: Int) async -> Result<DiaryLoadResult, BackendError> {
        guard let spec = source.notesSpec else {
            return .success(DiaryLoadResult(tasks: [], window: .nominal(days: days, boundary: source.resolvedDayBoundary)))
        }
        return await cache.load(spec: spec, days: days)
    }

    func activeKeywordConfig(source: DiarySourceConfig) async -> ObsidianKeywordConfig {
        .default
    }

    func appendTask(source: DiarySourceConfig, title: String, priority: TaskPriority?, keyword: String) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.writeFailed(L.s("无法解析今日备忘录", "Couldn't resolve today's note"))) }
        return await cache.appendTask(spec: spec, title: title, priority: priority, keyword: keyword)
    }

    func appendOutline(source: DiarySourceConfig, rawText: String, priority: TaskPriority?, keyword: String, dayOffset: Int) async -> Result<[ObsidianTask], ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.writeFailed(L.s("无法解析目标备忘录", "Couldn't resolve target note"))) }
        return await cache.appendOutline(spec: spec, rawText: rawText, priority: priority, keyword: keyword, dayOffset: dayOffset)
    }

    func moveToTomorrow(task: ObsidianTask, source: DiarySourceConfig) async -> Result<ObsidianMoveResult, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.writeFailed(L.s("无法解析明日备忘录", "Couldn't resolve tomorrow's note"))) }
        return await cache.moveToTomorrow(task: task, spec: spec)
    }

    private static func matchMutatedTask(
        in parsed: [ObsidianTask],
        updatedLine: String?,
        fallbackTask: ObsidianTask
    ) -> Result<ObsidianTask, ObsidianWriteError> {
        if let updatedLine,
           let matched = parsed.first(where: { $0.rawLine == updatedLine }) {
            return .success(matched)
        }
        if let matched = parsed.first(where: { $0.id == fallbackTask.id }) {
            return .success(matched)
        }
        if let updatedLine, let bullet = OutlineBulletCodec.parseBulletLine(updatedLine) {
            return .success(ObsidianTask(
                id: fallbackTask.id,
                filePath: fallbackTask.filePath,
                fileName: fallbackTask.fileName,
                day: fallbackTask.day,
                dayKey: fallbackTask.dayKey,
                lineIndex: fallbackTask.lineIndex,
                keyword: bullet.effectiveKeyword ?? "",
                isCheckbox: bullet.isCheckbox,
                isDone: bullet.isDone,
                priority: bullet.priority,
                title: bullet.cleanTitle.isEmpty ? bullet.rawTitle : bullet.cleanTitle,
                rawTitle: bullet.rawTitle,
                childLineCount: fallbackTask.childLineCount,
                childLines: fallbackTask.childLines,
                timePrefix: fallbackTask.timePrefix,
                effectiveTimePrefix: fallbackTask.effectiveTimePrefix,
                isAgentRecord: fallbackTask.isAgentRecord,
                timeRangeText: fallbackTask.timeRangeText,
                origin: fallbackTask.origin,
                rawLine: updatedLine
            ))
        }
        return .failure(.lineChanged)
    }

    func toggleDone(task: ObsidianTask, restoreKeyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.lineChanged) }
        let targetDone = !task.isDone
        let res = await cache.mutateLine(task: task, spec: spec) { md in
            ObsidianTaskParser.toggleLine(in: md, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, toDone: targetDone, restoreKeyword: restoreKeyword)
                .map { (updatedText: $0.updatedText, updatedLine: $0.updatedLine) }
        }
        return res.flatMap { Self.matchMutatedTask(in: $0.tasks, updatedLine: $0.updatedLine, fallbackTask: task) }
    }

    func setKeyword(task: ObsidianTask, keyword: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.lineChanged) }
        let res = await cache.mutateLine(task: task, spec: spec) { md in
            ObsidianTaskParser.setKeyword(in: md, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, to: keyword)
                .map { (updatedText: $0.updatedText, updatedLine: $0.updatedLine) }
        }
        return res.flatMap { Self.matchMutatedTask(in: $0.tasks, updatedLine: $0.updatedLine, fallbackTask: task) }
    }

    func setPriority(task: ObsidianTask, priority: TaskPriority?, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.lineChanged) }
        let res = await cache.mutateLine(task: task, spec: spec) { md in
            ObsidianTaskParser.setPriority(in: md, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, priority: priority)
                .map { (updatedText: $0.updatedText, updatedLine: $0.updatedLine) }
        }
        return res.flatMap { Self.matchMutatedTask(in: $0.tasks, updatedLine: $0.updatedLine, fallbackTask: task) }
    }

    func updateTitle(task: ObsidianTask, newTitle: String, source: DiarySourceConfig) async -> Result<ObsidianTask, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.lineChanged) }
        let res = await cache.mutateLine(task: task, spec: spec) { md in
            ObsidianTaskParser.updateTitle(in: md, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, newTitle: newTitle)
                .map { (updatedText: $0.updatedText, updatedLine: $0.updatedLine) }
        }
        return res.flatMap { Self.matchMutatedTask(in: $0.tasks, updatedLine: $0.updatedLine, fallbackTask: task) }
    }

    func delete(task: ObsidianTask, includeChildren: Bool, source: DiarySourceConfig) async -> Result<Void, ObsidianWriteError> {
        guard let spec = source.notesSpec else { return .failure(.lineChanged) }
        let res = await cache.mutateLine(task: task, spec: spec) { md in
            ObsidianTaskParser.deleteLine(in: md, lineIndex: task.lineIndex, expectedRawLine: task.rawLine, includeChildren: includeChildren)
                .map { (updatedText: $0.updatedText, updatedLine: nil) }
        }
        return res.map { _ in () }
    }

    func open(task: ObsidianTask, source: DiarySourceConfig) {
        guard let spec = source.notesSpec else { return }
        let folder = spec.resolvedFolder
        let title = Cache.title(forDayKey: task.dayKey, day: task.day, spec: spec)
        Task {
            let cachedID = await cache.cachedNoteID(folder: folder, title: title)
            let script = """
            function run(argv) {
              const Notes = Application('Notes');
              const folderName = argv[0];
              const title = argv[1];
              const noteId = argv[2];
              if (noteId) {
                try { Notes.show(Notes.notes.byId(noteId)); Notes.activate(); return 'ok'; } catch (e) {}
              }
              const acc = account(Notes);
              const fi = acc.folders.name().indexOf(folderName);
              if (fi < 0) { Notes.activate(); return 'missing-folder'; }
              const notes = acc.folders[fi].notes;
              const ni = notes.name().indexOf(title);
              if (ni >= 0) { Notes.show(notes[ni]); }
              Notes.activate();
              return 'ok';
            }
            """
            _ = await Self.runJXA(script, [folder, title, cachedID ?? ""])
        }
    }

    func openWikiLink(_ link: WikiLink, source: DiarySourceConfig) {}

    /// Lists existing Apple Notes folders (read-only) for the Settings folder picker.
    static func listFolders() async -> [String] {
        let script = """
        function run() {
          const Notes = Application('Notes');
          return JSON.stringify(account(Notes).folders.name());
        }
        """
        guard case .success(let json) = await runJXA(script, []),
              let data = json.data(using: .utf8),
              let names = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return names.sorted()
    }

    nonisolated private static let helpers = """
    function account(Notes) {
      try { const a = Notes.accounts.byName('iCloud'); a.id(); return a; }
      catch (e) { return Notes.defaultAccount(); }
    }
    function ensureFolder(Notes, name) {
      const acc = account(Notes);
      const i = acc.folders.name().indexOf(name);
      if (i >= 0) return acc.folders[i];
      acc.folders.push(Notes.Folder({ name: name }));
      return acc.folders.byName(name);
    }
    """

    nonisolated private static func runJXA(_ body: String, _ args: [String]) async -> Result<String, BackendError> {
        let result = await ShellRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-l", "JavaScript", "-e", helpers + "\n" + body] + args,
            timeout: 15
        )
        switch result {
        case .success(let res):
            if res.exitCode == 0 {
                return .success(res.stdoutString)
            }
            let stderr = res.stderrString
            let denied = stderr.contains("-1743") || stderr.contains("-10004")
            return .failure(BackendError(message: stderr, denied: denied))
        case .failure(.timedOut):
            return .failure(BackendError(message: L.s("备忘录响应超时", "Notes request timed out")))
        case .failure(.cancelled):
            return .failure(BackendError(message: L.s("备忘录操作已取消", "Notes request cancelled")))
        case .failure(.launchFailed(let msg)):
            return .failure(BackendError(message: msg))
        }
    }
}
