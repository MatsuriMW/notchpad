import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
protocol ReleaseUpdateBackend: AnyObject {
    func fetchLatestRelease(repo: String, currentVersion: String) async -> Result<ReleaseInfo, BackendError>
}

@MainActor
final class ReleaseUpdateStore: ReleaseUpdateBackend {
    func fetchLatestRelease(repo: String, currentVersion: String) async -> Result<ReleaseInfo, BackendError> {
        guard let url = ReleaseUpdateParser.latestReleaseAPIURL(repo: repo) else {
            return .failure(BackendError(message: L.s("无效的仓库地址", "Invalid repository URL")))
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NotchPad/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(BackendError(message: L.s("网络响应异常", "Unexpected network response")))
            }
            if http.statusCode == 404 {
                return .failure(BackendError(message: L.s("暂未找到已发布版本", "No published release found")))
            }
            guard (200...299).contains(http.statusCode) else {
                return .failure(BackendError(message: L.s("检查失败（HTTP \(http.statusCode)）", "Check failed (HTTP \(http.statusCode))")))
            }
            guard let info = ReleaseUpdateParser.parseLatestRelease(from: data) else {
                return .failure(BackendError(message: L.s("无法解析版本信息", "Couldn't parse release info")))
            }
            return .success(info)
        } catch {
            return .failure(BackendError(message: L.s("检查失败：\(error.localizedDescription)", "Check failed: \(error.localizedDescription)")))
        }
    }
}
