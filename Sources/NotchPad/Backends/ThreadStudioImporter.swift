import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Imports Thread Studio settings from `<vault>/.obsidian/plugins/thread-studio/data.json`
/// and optionally pulls OAuth 1.0a keys through the official Obsidian CLI into macOS Keychain.
/// Never reads Electron internal encryption files and never logs or persists secrets to disk.
enum ThreadStudioImporter {
    struct ImportOutcome {
        let accounts: [XAccountProfile]
        let defaultAccountID: String?
        let postTag: String?
        let autoSplit: Bool
        let premiumLongPosts: Bool
        let syncedKeyAccountCount: Int
        let missingKeyAccountCount: Int
        let cliUnavailable: Bool
        let summaryMessage: String
    }

    private struct PluginData: Decodable {
        struct RawAccount: Decodable {
            let id: String
            let name: String
        }
        let accounts: [RawAccount]?
        let defaultAccountId: String?
        let postTweetTag: String?
        let autoSplitTweets: Bool?
        let premiumLongPosts: Bool?
    }

    private struct SecretBlob: Decodable {
        let consumerKey: String?
        let consumerSecret: String?
        let accessToken: String?
        let accessTokenSecret: String?
    }

    private static let obsidianCLI = "/Applications/Obsidian.app/Contents/MacOS/obsidian"

    static func importFromVault(spec: ObsidianSpec, demo: Bool) async -> Result<ImportOutcome, BackendError> {
        let vaultURL = URL(fileURLWithPath: spec.resolvedVaultPath, isDirectory: true)
        let dataURL = vaultURL.appendingPathComponent(".obsidian/plugins/thread-studio/data.json")
        guard let data = try? Data(contentsOf: dataURL),
              let plugin = try? JSONDecoder().decode(PluginData.self, from: data)
        else {
            return .failure(BackendError(message: L.s(
                "未在库中找到 Thread Studio 配置（.obsidian/plugins/thread-studio/data.json）",
                "Thread Studio data.json not found in vault"
            )))
        }

        let accounts = (plugin.accounts ?? []).compactMap { raw -> XAccountProfile? in
            let id = raw.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return XAccountProfile(id: id, name: name, handle: name)
        }
        let postTag = plugin.postTweetTag?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTag = (postTag?.isEmpty == false) ? postTag : nil
        let autoSplit = plugin.autoSplitTweets ?? true
        let premium = plugin.premiumLongPosts ?? false

        if demo {
            return .success(ImportOutcome(
                accounts: accounts,
                defaultAccountID: plugin.defaultAccountId,
                postTag: normalizedTag,
                autoSplit: autoSplit,
                premiumLongPosts: premium,
                syncedKeyAccountCount: accounts.count,
                missingKeyAccountCount: 0,
                cliUnavailable: false,
                summaryMessage: L.s("已模拟导入 Thread Studio 配置", "Imported Thread Studio demo settings")
            ))
        }

        let vaultName = vaultURL.lastPathComponent
        var syncedKeys = 0
        var missingKeys = 0
        var cliUnavailable = false

        for account in accounts {
            switch await readSecretsViaObsidianCLI(vaultName: vaultName, accountID: account.id) {
            case .success(let creds) where creds.isComplete:
                if XKeychainStore.save(creds, accountID: account.id) {
                    syncedKeys += 1
                } else {
                    missingKeys += 1
                }
            case .success:
                missingKeys += 1
            case .failure(let readErr):
                if readErr == .cliUnavailable { cliUnavailable = true }
                missingKeys += 1
            }
        }

        let msg: String
        if accounts.isEmpty {
            msg = L.s("已同步基础偏好；Thread Studio 中暂无账号。", "Synced preferences; no accounts found in Thread Studio.")
        } else if syncedKeys == accounts.count {
            msg = L.s("已同步 \(syncedKeys) 个账号及钥匙串密钥，可直接一键发送。", "Synced \(syncedKeys) account(s) and Keychain keys — ready to post.")
        } else if cliUnavailable {
            msg = L.s(
                "已同步账号与标签；Obsidian CLI 未开启，请在 Obsidian 开启 CLI 后重试，或点「配置密钥」粘贴 4 项密钥。",
                "Synced account & tag. Enable Obsidian CLI to import keys, or click Add Keys."
            )
        } else {
            msg = L.s(
                "已同步 \(accounts.count) 个账号；\(missingKeys) 个账号缺少密钥，请点「配置密钥」补齐。",
                "Synced \(accounts.count) account(s); \(missingKeys) missing Keychain keys."
            )
        }

        return .success(ImportOutcome(
            accounts: accounts,
            defaultAccountID: plugin.defaultAccountId,
            postTag: normalizedTag,
            autoSplit: autoSplit,
            premiumLongPosts: premium,
            syncedKeyAccountCount: syncedKeys,
            missingKeyAccountCount: missingKeys,
            cliUnavailable: cliUnavailable,
            summaryMessage: msg
        ))
    }

    private enum SecretReadError: Error {
        case cliUnavailable
        case decodeFailed
    }

    /// Reads the 4 account secrets without leaking any secret value or raw stdout/stderr.
    private static func readSecretsViaObsidianCLI(
        vaultName: String,
        accountID: String
    ) async -> Result<XOAuth1Credentials, SecretReadError> {
        guard FileManager.default.isExecutableFile(atPath: obsidianCLI) else {
            return .failure(.cliUnavailable)
        }
        let safeID = accountID.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        guard !safeID.isEmpty, safeID == accountID else {
            return .failure(.decodeFailed)
        }
        let js = """
        const s = app.secretStorage;
        const p = "thread-studio-x-\(safeID)-";
        JSON.stringify({
          consumerKey: s?.getSecret(p + "api-key") || "",
          consumerSecret: s?.getSecret(p + "api-secret") || "",
          accessToken: s?.getSecret(p + "access-token") || "",
          accessTokenSecret: s?.getSecret(p + "access-token-secret") || ""
        });
        """
        let result = await ShellRunner.run(
            executable: obsidianCLI,
            arguments: ["vault=\(vaultName)", "eval", "code=\(js)"],
            timeout: 8
        )
        switch result {
        case .failure:
            return .failure(.cliUnavailable)
        case .success(let output):
            guard output.exitCode == 0 else {
                return .failure(.cliUnavailable)
            }
            let rawText = output.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let jsonStart = rawText.firstIndex(of: "{"),
                  let jsonEnd = rawText.lastIndex(of: "}"),
                  jsonStart <= jsonEnd,
                  let data = String(rawText[jsonStart...jsonEnd]).data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(SecretBlob.self, from: data)
            else {
                return .failure(.decodeFailed)
            }
            return .success(XOAuth1Credentials(
                consumerKey: decoded.consumerKey ?? "",
                consumerSecret: decoded.consumerSecret ?? "",
                accessToken: decoded.accessToken ?? "",
                accessTokenSecret: decoded.accessTokenSecret ?? ""
            ))
        }
    }
}
