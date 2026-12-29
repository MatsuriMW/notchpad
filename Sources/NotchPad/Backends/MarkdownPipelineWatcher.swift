import Dispatch
import Foundation

/// Watches bound pipeline Markdown files and their parent directories so external edits
/// (including atomic save-and-rename) trigger a debounced refresh.
@MainActor
final class MarkdownPipelineWatcher {
    private final class WatchHandles: @unchecked Sendable {
        var dirSources: [String: DispatchSourceFileSystemObject] = [:]
        var fileSources: [String: DispatchSourceFileSystemObject] = [:]
        var debounceTasks: [String: Task<Void, Never>] = [:]

        func cancelDir(_ path: String) {
            dirSources.removeValue(forKey: path)?.cancel()
        }

        func cancelFile(_ path: String) {
            fileSources.removeValue(forKey: path)?.cancel()
        }

        func cancelDebounce(_ path: String) {
            debounceTasks.removeValue(forKey: path)?.cancel()
        }

        func cancelAll() {
            for task in debounceTasks.values { task.cancel() }
            debounceTasks.removeAll()
            for source in fileSources.values { source.cancel() }
            fileSources.removeAll()
            for source in dirSources.values { source.cancel() }
            dirSources.removeAll()
        }

        deinit {
            cancelAll()
        }
    }

    private struct FileFingerprint: Equatable {
        let inode: UInt64
        let mtime: Date
        let size: UInt64
    }

    private let queue = DispatchQueue(label: "io.github.jianing1117.notchpad.pipeline-watcher", qos: .utility)
    private let handles = WatchHandles()
    private let debounce: Duration
    private let onChange: (String) -> Void
    private var watchedFilePaths: Set<String> = []
    private var filesByDir: [String: Set<String>] = [:]
    private var fileFingerprints: [String: FileFingerprint] = [:]

    init(debounce: Duration = .milliseconds(500), onChange: @escaping (String) -> Void) {
        self.debounce = debounce
        self.onChange = onChange
    }

    deinit {
        handles.cancelAll()
    }

    func update(filePaths: [String]) {
        let nextFiles = Set(filePaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        if nextFiles == watchedFilePaths { return }

        let removedFiles = watchedFilePaths.subtracting(nextFiles)
        for path in removedFiles {
            handles.cancelFile(path)
            handles.cancelDebounce(path)
            fileFingerprints.removeValue(forKey: path)
        }

        watchedFilePaths = nextFiles
        var nextByDir: [String: Set<String>] = [:]
        for path in nextFiles {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
            nextByDir[dir, default: []].insert(path)
        }

        let removedDirs = Set(filesByDir.keys).subtracting(nextByDir.keys)
        for dir in removedDirs {
            handles.cancelDir(dir)
        }
        filesByDir = nextByDir

        for dir in nextByDir.keys where handles.dirSources[dir] == nil {
            handles.dirSources[dir] = makeDirSource(dirPath: dir)
        }
        for path in nextFiles where handles.fileSources[path] == nil {
            fileFingerprints[path] = readFingerprint(of: path)
            handles.fileSources[path] = makeFileSource(filePath: path)
        }
    }

    func stop() {
        handles.cancelAll()
        watchedFilePaths.removeAll()
        filesByDir.removeAll()
        fileFingerprints.removeAll()
    }

    private func makeDirSource(dirPath: String) -> DispatchSourceFileSystemObject? {
        makeSource(path: dirPath) { [weak self] needsReopen in
            Task { @MainActor [weak self] in
                guard let self, let tracked = self.filesByDir[dirPath] else { return }
                if needsReopen {
                    self.reopenDirectory(dirPath)
                }
                for filePath in tracked {
                    let previous = self.fileFingerprints[filePath]
                    let current = self.readFingerprint(of: filePath)
                    self.fileFingerprints[filePath] = current
                    if self.handles.fileSources[filePath] == nil || current?.inode != previous?.inode {
                        self.reopenFile(filePath)
                    }
                    if current != previous {
                        self.scheduleNotify(for: filePath)
                    }
                }
            }
        }
    }

    private func makeFileSource(filePath: String) -> DispatchSourceFileSystemObject? {
        makeSource(path: filePath) { [weak self] needsReopen in
            Task { @MainActor [weak self] in
                guard let self, self.watchedFilePaths.contains(filePath) else { return }
                self.fileFingerprints[filePath] = self.readFingerprint(of: filePath)
                if needsReopen {
                    self.reopenFile(filePath)
                }
                self.scheduleNotify(for: filePath)
            }
        }
    }

    private func readFingerprint(of path: String) -> FileFingerprint? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        let mtime = attrs[.modificationDate] as? Date ?? .distantPast
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return FileFingerprint(inode: inode, mtime: mtime, size: size)
    }

    private func reopenDirectory(_ dirPath: String) {
        handles.cancelDir(dirPath)
        guard filesByDir[dirPath] != nil else { return }
        handles.dirSources[dirPath] = makeDirSource(dirPath: dirPath)
    }

    private func reopenFile(_ filePath: String) {
        handles.cancelFile(filePath)
        guard watchedFilePaths.contains(filePath) else { return }
        handles.fileSources[filePath] = makeFileSource(filePath: filePath)
    }

    private func scheduleNotify(for filePath: String) {
        handles.cancelDebounce(filePath)
        let delay = debounce
        handles.debounceTasks[filePath] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.watchedFilePaths.contains(filePath) else { return }
            self.onChange(filePath)
        }
    }

    private func makeSource(
        path: String,
        handler: @escaping (_ needsReopen: Bool) -> Void
    ) -> DispatchSourceFileSystemObject? {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let mask: DispatchSource.FileSystemEvent = [.write, .rename, .delete, .extend, .attrib]
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: queue)
        source.setEventHandler { [weak source] in
            guard let source else { return }
            let flags = source.data
            let replaced = flags.contains(.rename) || flags.contains(.delete)
            handler(replaced)
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        return source
    }
}
