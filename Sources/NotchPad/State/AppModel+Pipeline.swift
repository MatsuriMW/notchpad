import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    func resolvedPipelineMonth(for spec: TabSpec) -> PipelineMonthPeriod? {
        guard spec.isMonthlyTemplate else { return nil }
        return pipelineFiles.resolvedMonth(for: spec, boundary: diaryDayBoundary)
    }

    func resolvedPipelineFilePath(for spec: TabSpec) -> String? {
        let month = resolvedPipelineMonth(for: spec)
        return spec.resolvedPipelineFilePath(
            obsidian: diarySource.obsidianSpec,
            month: month,
            boundary: diaryDayBoundary
        )
    }

    func refreshPipelineFile(for spec: TabSpec, force: Bool = false) {
        guard let filePath = resolvedPipelineFilePath(for: spec) else { return }
        pipelineFiles.refresh(
            filePath: filePath,
            spec: spec,
            month: resolvedPipelineMonth(for: spec),
            boundary: diaryDayBoundary,
            force: force
        )
    }

    func syncPipelineWatchers() {
        let targets = visibleTabs.compactMap { spec -> (filePath: String, spec: TabSpec)? in
            guard spec.type == .pipeline,
                  let filePath = resolvedPipelineFilePath(for: spec)
            else { return nil }
            return (filePath: filePath, spec: spec)
        }
        pipelineFiles.updateWatchers(targets: targets, demo: demo)
    }

    func activePipelineSpecForEditing() -> TabSpec? {
        if let childPath = pipelineFiles.editingChild?.filePath {
            if let matched = visibleTabs.first(where: { spec in
                guard spec.type == .pipeline, let path = resolvedPipelineFilePath(for: spec) else { return false }
                return path == childPath
            }) {
                return matched
            }
        }
        guard let id = pipelineFiles.editingItemID else { return nil }
        return visibleTabs.first { spec in
            guard spec.type == .pipeline, let path = resolvedPipelineFilePath(for: spec) else { return false }
            return id.hasPrefix(path + ":")
        }
    }
}
