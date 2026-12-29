import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoXApiBackend: XPostBackend {
    func verifyAccount(credentials: XOAuth1Credentials) async -> Result<XVerifiedUser, BackendError> {
        .success(XVerifiedUser(id: "demo-user", name: L.s("马自立", "Matsuri"), username: "Matsurimywaifu"))
    }

    func postThread(
        posts: [XThreadPostDraft],
        credentials: XOAuth1Credentials,
        username: String?
    ) async -> Result<[XPostedTweet], BackendError> {
        let user = username ?? "Matsurimywaifu"
        let posted = posts.enumerated().map { idx, post in
            XPostedTweet(id: "1899999999999999\(idx)", text: post.text, username: user)
        }
        return .success(posted)
    }

    static func sampleDraft() -> [XThreadPostDraft] {
        L.zh
            ? [
                XThreadPostDraft(text: "刚把 #ThreadStudio 的多卡串推编排器搬进了刘海记。鼠标碰到顶部刘海就能直接写串推、实时预览，还能一键导出 Obsidian `THREAD START/END` 草稿。"),
                XThreadPostDraft(text: "顺手修好了两个高频痛点：\n1. 顶部 Tab 栏现在支持滚轮 + 触控板丝滑横滑，放宽到 12 个模块\n2. 今天/3天/7天会自动倒推补齐已创建的日记文件\nhttps://github.com/MatsuriMW/notchpad"),
            ]
            : [
                XThreadPostDraft(text: "Just ported #ThreadStudio's connected thread composer right into NotchPad. Hover the notch to draft threads, preview the timeline, or copy clean Obsidian THREAD START/END blocks."),
                XThreadPostDraft(text: "Also fixed two daily papercuts:\n1. Top TabBar now scrolls smoothly with mouse wheel & trackpad (up to 12 tabs)\n2. Diary lookback auto-backfills missing days with existing files\nhttps://github.com/MatsuriMW/notchpad"),
            ]
    }
}
