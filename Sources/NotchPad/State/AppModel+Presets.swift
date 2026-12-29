import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    func refreshPresetLibrary() {
        guard !demo && fixedPreset == nil else { return }
        userPresets = ConfigPresetStore.listUserPresets()
        configSnapshots = ConfigPresetStore.listSnapshots()
    }

    @discardableResult
    func applyBuiltInPreset(_ preset: BuiltInScenePreset) -> Bool {
        let template = ConfigStore.preset(preset.rawValue).config
        let merged = ConfigPresetEngine.mergeBuiltInPreset(template: template, into: config)
        let reason = L.s("切换至「\(preset.title)」前", "Before switching to \(preset.title)")
        let snapshotWarning = recordSnapshotIfPersisted(reason: reason)
        if !demo && fixedPreset == nil {
            ConfigStore.ensurePinnedTemplates(merged)
        }
        guard persistConfigUpdate(merged, preserveRawTabIndex: nil) else {
            refreshPresetLibrary()
            return false
        }
        if let snapshotWarning { setConfigNotice(snapshotWarning) }
        refreshPresetLibrary()
        CaptureToastHUD.shared.show(
            L.s("已切换为「\(preset.title)」（个人设置已保留）", "Switched to \(preset.title) (personal settings preserved)")
        )
        return true
    }

    @discardableResult
    func saveCurrentAsUserPreset(name: String, updatingID: String? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if demo || fixedPreset != nil {
            let now = Date()
            if let updatingID, let idx = userPresets.firstIndex(where: { $0.id == updatingID }) {
                userPresets[idx].name = trimmed
                userPresets[idx].updatedAt = now
                userPresets[idx].config = config
            } else {
                let item = UserPreset(
                    id: UUID().uuidString.lowercased(),
                    name: trimmed,
                    createdAt: now,
                    updatedAt: now,
                    config: config
                )
                userPresets.insert(item, at: 0)
            }
            return true
        }

        do {
            _ = try ConfigPresetStore.saveUserPreset(name: trimmed, config: config, existingID: updatingID)
            refreshPresetLibrary()
            return true
        } catch {
            setConfigNotice(L.s("保存预设失败：\(error.localizedDescription)", "Couldn't save preset: \(error.localizedDescription)"))
            return false
        }
    }

    @discardableResult
    func applyUserPreset(_ preset: UserPreset) -> Bool {
        let next = ConfigPresetEngine.applyUserPreset(preset, onto: config)
        let reason = L.s("应用「\(preset.name)」前", "Before applying “\(preset.name)”")
        let snapshotWarning = recordSnapshotIfPersisted(reason: reason)
        guard persistConfigUpdate(next, preserveRawTabIndex: nil) else {
            refreshPresetLibrary()
            return false
        }
        if let snapshotWarning { setConfigNotice(snapshotWarning) }
        refreshPresetLibrary()
        CaptureToastHUD.shared.show(L.s("已应用预设「\(preset.name)」", "Applied preset “\(preset.name)”"))
        return true
    }

    func deleteUserPreset(_ preset: UserPreset) {
        if demo || fixedPreset != nil {
            userPresets.removeAll { $0.id == preset.id }
            return
        }
        do {
            try ConfigPresetStore.deleteUserPreset(id: preset.id)
            refreshPresetLibrary()
        } catch {
            setConfigNotice(L.s("删除预设失败：\(error.localizedDescription)", "Couldn't delete preset: \(error.localizedDescription)"))
        }
    }

    @discardableResult
    func restoreConfigSnapshot(_ snapshot: ConfigSnapshot) -> Bool {
        let restored = ConfigPresetStore.restoreSnapshot(snapshot)
        var snapshotWarning: String?
        if config != restored {
            snapshotWarning = recordSnapshotIfPersisted(reason: L.s("恢复快照前", "Before restoring snapshot"))
        }
        guard persistConfigUpdate(restored, preserveRawTabIndex: nil) else {
            refreshPresetLibrary()
            return false
        }
        if let snapshotWarning { setConfigNotice(snapshotWarning) }
        refreshPresetLibrary()
        CaptureToastHUD.shared.show(L.s("已恢复配置快照", "Config snapshot restored"))
        return true
    }

    private func recordSnapshotIfPersisted(reason: String) -> String? {
        if demo || fixedPreset != nil {
            let snap = ConfigSnapshot(
                id: UUID().uuidString.lowercased(),
                createdAt: Date(),
                reason: reason,
                config: config
            )
            configSnapshots = Array(([snap] + configSnapshots).prefix(ConfigPresetStore.maxSnapshots))
            return nil
        }
        do {
            _ = try ConfigPresetStore.recordSnapshot(config: config, reason: reason)
            return nil
        } catch {
            return L.s(
                "配置已切换，但自动快照保存失败：\(error.localizedDescription)",
                "Config updated, but automatic snapshot failed: \(error.localizedDescription)"
            )
        }
    }
}
