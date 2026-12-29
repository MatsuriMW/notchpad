import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for managing X accounts (credentials stored strictly in macOS Keychain) and Thread Composer preferences.
struct SettingsThreadCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var composer: ThreadComposerState

    @State private var addingAccount = false
    @State private var nameDraft = ""
    @State private var apiKeyDraft = ""
    @State private var apiSecretDraft = ""
    @State private var accessTokenDraft = ""
    @State private var accessSecretDraft = ""
    @State private var formError: String?
    @State private var fieldID = UUID()
    @FocusState private var focusedField: Bool

    var body: some View {
        if let tab = model.threadTabSpec ?? model.threadRawTabIndex.map({ model.config.tabs[$0] }) {
            SettingsCard(title: L.s("Thread Studio / X 发布", "Thread Studio / X"), icon: "at") {
                VStack(alignment: .leading, spacing: 8) {
                    let accounts = tab.xAccounts ?? []
                    if accounts.isEmpty && !addingAccount {
                        Text(L.s("未绑定 X 账号时，仍可使用编排器、预览和复制 THREAD START/END 草稿。密钥仅保存在 macOS 钥匙串。",
                                 "Without an X account you can still compose, preview, and copy THREAD START/END drafts. Keys live strictly in macOS Keychain."))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(accounts) { account in
                            accountRow(account, isDefault: tab.defaultXAccountID == account.id)
                        }
                    }

                    if addingAccount {
                        addAccountForm
                    } else {
                        Button {
                            resetDrafts()
                            addingAccount = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(L.s("添加 X 账号（存入钥匙串）", "Add X Account (Keychain)"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(Theme.cyan)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().overlay(Theme.hairline)

                    Toggle(L.s("X Premium 长推文（25,000 字）", "X Premium long posts (25,000 chars)"), isOn: Binding(
                        get: { tab.xPremiumLongPosts ?? false },
                        set: { val in model.updateThreadTab { $0.xPremiumLongPosts = val ? true : nil } }
                    ))
                    .font(.system(size: 11.5))

                    Toggle(L.s("粘贴长文时自动拆成串推", "Auto-split long pasted text"), isOn: Binding(
                        get: { tab.xAutoSplit ?? true },
                        set: { val in model.updateThreadTab { $0.xAutoSplit = val ? nil : false } }
                    ))
                    .font(.system(size: 11.5))

                    Toggle(L.s("发布后自动记入今日日记 DONE", "Log posted threads to today's diary DONE"), isOn: Binding(
                        get: { tab.xLogToDiary ?? true },
                        set: { val in model.updateThreadTab { $0.xLogToDiary = val ? nil : false } }
                    ))
                    .font(.system(size: 11.5))

                    HStack(spacing: 8) {
                        Text(L.s("日记标签", "Diary tag"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.dim)
                        TextField("#tweet", text: Binding(
                            get: { tab.xPostTag ?? "" },
                            set: { val in
                                model.updateThreadTab {
                                    let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                                    $0.xPostTag = trimmed.isEmpty ? nil : trimmed
                                }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(maxWidth: 140)
                        .focused($focusedField)
                        .onChange(of: focusedField) { _, f in model.setFieldFocused(fieldID, f) }
                    }
                }
            }
        } else {
            SettingsCard(title: L.s("Thread Studio / X 发布", "Thread Studio / X"), icon: "at") {
                HStack {
                    Text(L.s("在顶部增加多卡串推编排与预览模块。", "Add the connected thread composer and preview tab."))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dim)
                    Spacer()
                    Button {
                        model.addThreadTab()
                    } label: {
                        Text(L.s("添加 Thread 模块", "Add Thread Tab"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.cyan))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.config.tabs.count >= TabBarScrollPolicy.maxTabs)
                }
            }
        }
    }

    private func accountRow(_ account: XAccountProfile, isDefault: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Text(account.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
                if let handle = account.handle, !handle.isEmpty {
                    Text("@\(handle)")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.cyan)
                }
                if isDefault {
                    Text(L.s("默认", "Default"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.green)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.green.opacity(0.14)))
                }
                Spacer()
                Button {
                    let creds = model.demo
                        ? XOAuth1Credentials(consumerKey: "demo", consumerSecret: "demo", accessToken: "demo", accessTokenSecret: "demo")
                        : XKeychainStore.load(accountID: account.id)
                    composer.testAccount(account, credentials: creds) { handle in
                        model.updateThreadAccountHandle(id: account.id, handle: handle)
                    }
                } label: {
                    Text(composer.testingAccountID == account.id ? L.s("测试中…", "Testing…") : L.s("测试", "Test"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.dim)
                }
                .buttonStyle(.plain)
                .disabled(composer.testingAccountID == account.id)

                Button {
                    model.removeThreadAccount(id: account.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.pink.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help(L.s("移除账号并清理钥匙串", "Remove account and delete Keychain entry"))
            }
            if let notice = composer.accountTestNotice[account.id] {
                Text(notice.text)
                    .font(.system(size: 10.5))
                    .foregroundStyle(notice.isError ? Theme.pink : Theme.green)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))
    }

    private var addAccountForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(L.s("账号别名（例如 主号）", "Account label (e.g. Main)"), text: $nameDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            SecureField("API Key (Consumer Key)", text: $apiKeyDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            SecureField("API Key Secret", text: $apiSecretDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            SecureField("Access Token", text: $accessTokenDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            SecureField("Access Token Secret", text: $accessSecretDraft)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

            if let formError {
                Text(formError)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.pink)
            }

            HStack(spacing: 8) {
                Button(L.s("取消", "Cancel")) {
                    addingAccount = false
                    resetDrafts()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Theme.dim)

                Button {
                    let creds = XOAuth1Credentials(
                        consumerKey: apiKeyDraft,
                        consumerSecret: apiSecretDraft,
                        accessToken: accessTokenDraft,
                        accessTokenSecret: accessSecretDraft
                    )
                    guard !nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, creds.isComplete else {
                        formError = L.s("请填全账号名与 4 项密钥", "Enter account name and all 4 keys")
                        return
                    }
                    if model.saveThreadAccount(name: nameDraft, credentials: creds) != nil {
                        addingAccount = false
                        resetDrafts()
                    } else {
                        formError = L.s("写入钥匙串失败", "Failed to save to Keychain")
                    }
                } label: {
                    Text(L.s("保存到钥匙串", "Save to Keychain"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.cyan))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.32)))
        .onAppear { model.setFieldFocused(fieldID, true) }
        .onDisappear { model.setFieldFocused(fieldID, false) }
    }

    private func resetDrafts() {
        nameDraft = ""
        apiKeyDraft = ""
        apiSecretDraft = ""
        accessTokenDraft = ""
        accessSecretDraft = ""
        formError = nil
    }
}
