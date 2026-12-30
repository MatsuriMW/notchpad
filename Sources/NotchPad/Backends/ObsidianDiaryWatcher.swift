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
        var fallbackFileSource: DispatchSourceFileSystemObject?
        var debounceTask: Task<Void, Never>?

        func cancelDir() {
            dirSource?.cancel()
            dirSource = nil
        }

        func cancelFile() {
            fileSource?.cancel()
            fileSource = nil
        }

        func cancelFallbackFile() {
            fallbackFileSource?.cancel()
            fallbackFileSource = nil
        }

        func cancelAll() {
            debounceTask?.cancel()
            debounceTask = nil
            cancelDir()
            cancelFile()
            cancelFallbackFile()
        }

        deinit {
            cancelAll()
        }
    }

    private let queue = DispatchQueue(label: "io.github.jianing1117.notchpad.diary-watcher", qos: .utility)
    private let handles = WatchHandles()
    private var activeSpec: ObsidianSpec?
    private var watchedDirPath: String?
    private var watchedFilePath: String?
    private var watchedFallbackPath: String?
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
        activeSpec = spec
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
                    // Also reattach today's file descriptor (or latest fallback) in case files changed.
                    self.reopenFile()
                    self.scheduleNotify()
                }
            }
        }

        if filePath != watchedFilePath {
            watchedFilePath = filePath
            reopenFile()
        } else if handles.fileSource == nil {
            reopenFile()
        }
    }

    func stop() {
        handles.cancelAll()
        activeSpec = nil
        watchedDirPath = nil
        watchedFilePath = nil
        watchedFallbackPath = nil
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
        handles.cancelFile()
        if let path = watchedFilePath {
            let todaySource = makeSource(path: path) { [weak self] needsReopen in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if needsReopen { self.reopenFile() }
                    self.scheduleNotify()
                }
            }
            if let todaySource {
                handles.fileSource = todaySource
                handles.cancelFallbackFile()
                watchedFallbackPath = nil
                return
            }
        }

        guard let spec = activeSpec,
              let fallbackPath = ObsidianDiaryFileLocator.latestExistingDiaryPath(spec: spec)
        else {
            handles.cancelFallbackFile()
            watchedFallbackPath = nil
            return
        }
        if fallbackPath == watchedFallbackPath && handles.fallbackFileSource != nil {
            return
        }
        handles.cancelFallbackFile()
        watchedFallbackPath = fallbackPath
        handles.fallbackFileSource = makeSource(path: fallbackPath) { [weak self] needsReopen in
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
