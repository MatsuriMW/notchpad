import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Discovers existing Obsidian diary Markdown files via a single directory scan and resolves backfill windows.
enum ObsidianDiaryFileLocator {
    static func resolveTargets(
        spec: ObsidianSpec,
        days: Int,
        fm: FileManager = .default,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (targets: [(date: Date, dayKey: String, path: String)], window: DiaryLookbackWindow) {
        let format = spec.resolvedDateFormat
        let folderURL = URL(fileURLWithPath: spec.resolvedVaultPath, isDirectory: true)
            .appendingPathComponent(spec.resolvedDiaryFolder, isDirectory: true)
        let existing = collectExistingRelativeNames(folderURL: folderURL, dateFormat: format, fm: fm)
        let resolved = DiaryWindowResolver.resolve(
            requestedDays: days,
            existingNames: existing,
            dateFormat: format,
            fileExtension: "md",
            referenceDate: referenceDate,
            dayBoundary: spec.resolvedDayBoundary,
            calendar: calendar
        )
        let mapped = resolved.targets.map { target in
            (
                date: target.date,
                dayKey: target.dayKey,
                path: folderURL.appendingPathComponent("\(target.formattedName).md").path
            )
        }
        return (targets: mapped, window: resolved.window)
    }

    static func latestExistingDiaryPath(
        spec: ObsidianSpec,
        fm: FileManager = .default,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        resolveTargets(spec: spec, days: 1, fm: fm, referenceDate: referenceDate, calendar: calendar).targets.first?.path
    }

    private static func collectExistingRelativeNames(
        folderURL: URL,
        dateFormat: String,
        fm: FileManager
    ) -> Set<String> {
        let normalizedFormat = dateFormat.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !normalizedFormat.contains("/") {
            guard let items = try? fm.contentsOfDirectory(atPath: folderURL.path) else {
                return []
            }
            return Set(items.filter { $0.hasSuffix(".md") })
        }

        let maxDepth = normalizedFormat.filter { $0 == "/" }.count + 1
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        let basePath = folderURL.standardizedFileURL.path
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        var names = Set<String>()
        while let url = enumerator.nextObject() as? URL {
            let level = enumerator.level
            if level > maxDepth {
                enumerator.skipDescendants()
                continue
            }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                if level >= maxDepth {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard url.pathExtension == "md" else { continue }
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(prefix) else { continue }
            names.insert(String(full.dropFirst(prefix.count)))
        }
        return names
    }
}
