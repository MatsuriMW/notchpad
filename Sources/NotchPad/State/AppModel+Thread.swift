import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    var threadTabSpec: TabSpec? {
        visibleTabs.first { $0.type == .thread }
    }

    var threadRawTabIndex: Int? {
        config.tabs.firstIndex { $0.type == .thread }
    }

    func addThreadTab() {
        guard threadRawTabIndex == nil, config.tabs.count < TabBarScrollPolicy.maxTabs else { return }
        var updated = config
        let newTab = TabSpec(
            type: .thread,
            title: L.s("发送到X", "Post to X"),
            color: ThemeColorTone.cyanHex,
            xAutoSplit: true,
            xLogToDiary: true
        )
        updated.tabs.append(newTab)
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func updateThreadTab(mutate: (inout TabSpec) -> Void) {
        guard let rawIdx = threadRawTabIndex else { return }
        var updated = config
        mutate(&updated.tabs[rawIdx])
        persistConfigUpdate(updated, preserveRawTabIndex: activeRawTabIndex())
    }

    func saveThreadAccount(
        name: String,
        credentials: XOAuth1Credentials,
        existingID: String? = nil,
        handle: String? = nil
    ) -> XAccountProfile? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let accountID = existingID ?? XAccountProfile.makeSafeID()
        if !demo {
            guard XKeychainStore.save(credentials, accountID: accountID) else { return nil }
        }
        let profile = XAccountProfile(id: accountID, name: trimmedName, handle: handle)
        updateThreadTab { tab in
            var accounts = tab.xAccounts ?? []
            if let idx = accounts.firstIndex(where: { $0.id == accountID }) {
                accounts[idx].name = trimmedName
                if let handle { accounts[idx].handle = handle }
            } else {
                accounts.append(profile)
            }
            tab.xAccounts = accounts
            if tab.defaultXAccountID == nil || tab.defaultXAccountID?.isEmpty == true {
                tab.defaultXAccountID = accountID
            }
        }
        if threadComposer.selectedAccountID.isEmpty {
            threadComposer.selectedAccountID = accountID
        }
        threadComposer.setCredentialPresent(demo || credentials.isComplete, for: accountID)
        return profile
    }

    func removeThreadAccount(id: String) {
        if !demo {
            XKeychainStore.delete(accountID: id)
        }
        updateThreadTab { tab in
            var accounts = tab.xAccounts ?? []
            accounts.removeAll { $0.id == id }
            tab.xAccounts = accounts.isEmpty ? nil : accounts
            if tab.defaultXAccountID == id {
                tab.defaultXAccountID = accounts.first?.id
            }
        }
        threadComposer.setCredentialPresent(false, for: id)
        if let spec = threadTabSpec ?? threadRawTabIndex.map({ config.tabs[$0] }) {
            threadComposer.syncSelectedAccount(with: spec)
        } else {
            threadComposer.refreshCredentialCache(for: [])
        }
    }

    func updateThreadAccountHandle(id: String, handle: String) {
        updateThreadTab { tab in
            guard var accounts = tab.xAccounts,
                  let idx = accounts.firstIndex(where: { $0.id == id }),
                  accounts[idx].handle != handle
            else { return }
            accounts[idx].handle = handle
            tab.xAccounts = accounts
        }
    }

    func logPostedThreadToDiary(firstPost: String, url: String, tag: String?) {
        let entry = XThreadDocument.formatDiaryDoneEntry(firstPostText: firstPost, tweetURL: url, tag: tag)
        obsidian.append(entry, priority: nil, source: diarySource, keyword: "DONE")
    }
}
