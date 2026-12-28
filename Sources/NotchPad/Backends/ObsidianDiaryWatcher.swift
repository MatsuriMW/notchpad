import Dispatch
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Watches the active Obsidian diary folder and today's diary file so background writes
/// (e.g. from Agent Deck) refresh Doing/Todo/Done promptly with atomic-replace recovery.
@MainActor
final class ObsidianDiaryWatcher {
    private final class WatchHandles: @unchecked Sendable {
        var dirSource: DispatchSourceFileSystemObject?
        var fileSource: DispatchSourceFileSystemObject?
        var debounceTask: Task<Void, Never>?

        func cancelDir() {
            dirSource?.cancel()
            dirSource = nil
        }

        func cancelFile() {
            fileSource?.cancel()
            fileSource = nil
        }

        func cancelAll() {
            debounceTask?.cancel()
            debounceTask = nil
            cancelDir()
            cancelFile()
        }

        deinit {
            cancelAll()
        }
    }

    private let queue = DispatchQueue(label: "io.github.jianing1117.notchpad.diary-watcher", qos: .utility)
    private let handles = WatchHandles()
    private var watchedDirPath: String?
    private var watchedFilePath: String?
    private var onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    deinit {
        handles.cancelAll()
    }

    func update(spec: ObsidianSpec?) {
        guard let spec else {
            stop()
            return
        }
        let vault = spec.resolvedVaultPath
        let dirPath = URL(fileURLWithPath: vault, isDirectory: true)
            .appendingPathComponent(spec.resolvedDiaryFolder, isDirectory: true).path
        let filePath = ObsidianTaskParser.diaryPath(
            vaultPath: vault,
            diaryFolder: spec.resolvedDiaryFolder,
            dateFormat: spec.resolvedDateFormat,
            dayOffset: 0,
            dayBoundary: spec.resolvedDayBoundary
        )?.path

        if dirPath != watchedDirPath {
            handles.cancelDir()
            watchedDirPath = dirPath
            handles.dirSource = makeSource(path: dirPath) { [weak self] needsReopen in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if needsReopen {
                        self.reopenDirectory()
                    }
                    // Also reattach today's file descriptor in case it was just created or atomically replaced.
                    self.reopenFile()
                    self.scheduleNotify()
                }
            }
        }

        if filePath != watchedFilePath {
            handles.cancelFile()
            watchedFilePath = filePath
            if let filePath {
                handles.fileSource = makeSource(path: filePath) { [weak self] needsReopen in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if needsReopen {
                            self.reopenFile()
                        }
                        self.scheduleNotify()
                    }
                }
            }
        }
    }

    func stop() {
        handles.cancelAll()
        watchedDirPath = nil
        watchedFilePath = nil
    }

    private func reopenDirectory() {
        guard let path = watchedDirPath else { return }
        handles.cancelDir()
        handles.dirSource = makeSource(path: path) { [weak self] needsReopen in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if needsReopen { self.reopenDirectory() }
                self.reopenFile()
                self.scheduleNotify()
            }
        }
    }

    private func reopenFile() {
        guard let path = watchedFilePath else { return }
        handles.cancelFile()
        handles.fileSource = makeSource(path: path) { [weak self] needsReopen in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if needsReopen { self.reopenFile() }
                self.scheduleNotify()
            }
        }
    }

    private func scheduleNotify() {
        handles.debounceTask?.cancel()
        handles.debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.onChange()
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
