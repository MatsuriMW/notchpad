import AppKit
#if canImport(NotchPadCore)
import NotchPadCore
#endif

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?
    private var pendingURLs: [URL] = []

    /// 启动参数（调试、截图用）/ launch arguments (for debugging and screenshots):
    ///   --demo           用内置示例数据，不碰提醒事项和备忘录 / sample data, never touches Reminders or Notes
    ///   --preset NAME    只在内存里用某个预设，不读写配置文件 / use a preset in memory, don't read or write config.json
    ///   --lang zh|en     指定界面语言 / force the UI language
    ///   --expanded       启动后直接展开并固定（Esc 收起）/ start expanded and pinned (Esc to close)
    ///   --tab N          从第 N 个 tab 开始（从 1 数）/ start on tab N (1-based)
    ///   --snapshot DIR   把每个 tab 存成 PNG 然后退出 / save each tab as a PNG, then quit
    ///   --debug          打印展开、收起 / log expand and collapse
    ///   --set-language zh|en  改配置里的界面语言然后退出 / set the UI language in the config, then quit
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let code = value("--set-language") {
            ConfigStore.setLanguage(code)
            exit(0)
        }
        if args.contains("--import-thread-studio") {
            runThreadStudioImportAndExit()
            return
        }
        NSApp.mainMenu = makeMainMenu()

        let model = AppModel(demo: args.contains("--demo"), preset: value("--preset"))
        if let n = value("--tab").flatMap(Int.init), (1...model.visibleTabs.count).contains(n) {
            model.tabIndex = n - 1
        }
        if let dir = value("--snapshot") {
            model.start()
            Snapshot.run(model: model, to: URL(fileURLWithPath: dir))
            return
        }
        let controller = NotchController(model: model)
        self.controller = controller
        model.start()
        if args.contains("--expanded") { controller.expand(pin: true) }
        if !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs.removeAll()
            for url in urls {
                MainActor.assumeIsolated { controller.handleIncomingURL(url) }
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let controller else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            MainActor.assumeIsolated {
                controller.handleIncomingURL(url)
            }
        }
    }

    /// 没有菜单栏也要挂一个 Edit 菜单，否则输入框里 ⌘C / ⌘V / ⌘A / ⌘Z 不生效
    /// An Edit menu is needed even without a menu bar, or ⌘C / ⌘V / ⌘A / ⌘Z won't work in text fields
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L.s("退出刘海记", "Quit NotchPad"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: L.s("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L.s("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: L.s("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L.s("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L.s("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L.s("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        return main
    }

    private func runThreadStudioImportAndExit() {
        Task { @MainActor in
            var cfg = ConfigStore.load().config
            guard let obsSpec = cfg.obsidian else {
                fputs("ERROR: Obsidian vault is not configured in config.json\n", stderr)
                exit(1)
            }
            let importResult = await ThreadStudioImporter.importFromVault(spec: obsSpec, demo: false)
            switch importResult {
            case .failure(let err):
                fputs("ERROR: \(err.message)\n", stderr)
                exit(1)
            case .success(let outcome):
                var threadTab = cfg.tabs.first(where: { $0.type == .thread }) ?? TabSpec(
                    type: .thread,
                    title: L.s("发送到X", "Post to X"),
                    color: ThemeColorTone.cyanHex,
                    xAutoSplit: true,
                    xLogToDiary: true
                )
                if !outcome.accounts.isEmpty {
                    threadTab.xAccounts = outcome.accounts
                }
                if let defID = outcome.defaultAccountID, !defID.isEmpty {
                    threadTab.defaultXAccountID = defID
                }
                threadTab.xPostTag = outcome.postTag
                threadTab.xAutoSplit = outcome.autoSplit ? nil : false
                threadTab.xPremiumLongPosts = outcome.premiumLongPosts ? true : nil

                if let idx = cfg.tabs.firstIndex(where: { $0.type == .thread }) {
                    cfg.tabs[idx] = threadTab
                } else {
                    cfg.tabs.append(threadTab)
                }

                print("IMPORT: \(outcome.summaryMessage)")
                var verifyFailed = outcome.cliUnavailable || outcome.missingKeyAccountCount > 0
                if let primaryID = threadTab.defaultXAccountID ?? threadTab.xAccounts?.first?.id {
                    let creds = XKeychainStore.load(accountID: primaryID)
                    if creds.isComplete {
                        let verify = await XApiStore().verifyAccount(credentials: creds)
                        switch verify {
                        case .success(let user):
                            if var accounts = threadTab.xAccounts,
                               let i = accounts.firstIndex(where: { $0.id == primaryID }) {
                                accounts[i].handle = user.username
                                threadTab.xAccounts = accounts
                                if let tIdx = cfg.tabs.firstIndex(where: { $0.type == .thread }) {
                                    cfg.tabs[tIdx] = threadTab
                                }
                            }
                            print("VERIFIED: @\(user.username)")
                        case .failure(let err):
                            fputs("VERIFY_ERROR: \(err.message)\n", stderr)
                            verifyFailed = true
                        }
                    } else {
                        verifyFailed = true
                    }
                }
                try? ConfigStore.save(cfg)
                exit(verifyFailed ? 1 : 0)
            }
        }
    }
}
