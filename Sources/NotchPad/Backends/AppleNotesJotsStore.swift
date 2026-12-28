import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 速记存在「备忘录 › iCloud › 配置里写的文件夹」里，一个想法一条笔记。
/// 走 ShellRunner 调用 osascript（并发读双管道 + 超时保护）。
@MainActor
final class AppleNotesJotsStore: JotBackend {
    func list(folder: String) async -> Result<[Jot], BackendError> {
        let script = """
        function run(argv) {
          const Notes = Application('Notes');
          const notes = folder(Notes, argv[0]).notes;
          const ids = notes.id(), texts = notes.plaintext(), dates = notes.creationDate();
          const out = [];
          for (let i = 0; i < ids.length; i++) out.push({ id: ids[i], text: texts[i], t: dates[i].getTime() });
          return JSON.stringify(out);
        }
        """
        let result = await Self.run(script, [folder])
        return result.flatMap { json in
            struct Row: Decodable { let id: String; let text: String; let t: Double }
            guard let data = json.data(using: .utf8),
                  let rows = try? JSONDecoder().decode([Row].self, from: data)
            else { return .failure(BackendError(message: L.s("读不懂备忘录返回的内容", "Unexpected reply from Notes"))) }
            return .success(rows.map {
                Jot(id: $0.id, text: Self.clean($0.text), date: Date(timeIntervalSince1970: $0.t / 1000))
            })
        }
    }

    func add(_ text: String, folder: String) async -> Result<Void, BackendError> {
        let script = """
        function run(argv) {
          const Notes = Application('Notes');
          folder(Notes, argv[0]).notes.push(Notes.Note({ body: argv[1] }));
          return 'ok';
        }
        """
        return await Self.run(script, [folder, Self.html(text)]).map { _ in () }
    }

    func open(id: String) async {
        let script = """
        function run(argv) {
          const Notes = Application('Notes');
          Notes.show(Notes.notes.byId(argv[0]));
          Notes.activate();
          return 'ok';
        }
        """
        _ = await Self.run(script, [id])
    }

    func delete(id: String) async {
        let script = """
        function run(argv) {
          const Notes = Application('Notes');
          Notes.delete(Notes.notes.byId(argv[0]));
          return 'ok';
        }
        """
        _ = await Self.run(script, [id])
    }

    // MARK: -

    nonisolated private static let helpers = """
    function account(Notes) {
      try { const a = Notes.accounts.byName('iCloud'); a.id(); return a; }
      catch (e) { return Notes.defaultAccount(); }
    }
    function folder(Notes, name) {
      const acc = account(Notes);
      const i = acc.folders.name().indexOf(name);
      if (i >= 0) return acc.folders[i];
      acc.folders.push(Notes.Folder({ name: name }));
      return acc.folders.byName(name);
    }
    """

    nonisolated private static func run(_ body: String, _ args: [String]) async -> Result<String, BackendError> {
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

    private static func html(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { line in
            let escaped = line
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return "<div>\(escaped.isEmpty ? "<br>" : escaped)</div>"
        }.joined()
    }

    private static func clean(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
