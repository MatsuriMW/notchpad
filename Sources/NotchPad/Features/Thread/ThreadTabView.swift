import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Connected X/Twitter thread composer tab ported from Thread Studio.
struct ThreadTabView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var composer: ThreadComposerState
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let limit = (spec.xPremiumLongPosts ?? false)
            ? XWeightedTextCounter.maxPremiumLength
            : XWeightedTextCounter.maxStandardLength
        let autoSplit = spec.xAutoSplit ?? true
        let accounts = spec.xAccounts ?? []
        let activeAccount = composer.activeAccount(in: spec)
        let hasCreds = composer.hasCompleteCredentials(for: activeAccount)
        let activeCount = composer.nonEmptyPosts.count
        let canPost = hasCreds && composer.canSubmit(limit: limit)

        VStack(spacing: 8) {
            HStack(spacing: 6) {
                modeToggle(accent: accent)

                if accounts.count > 1 {
                    accountMenu(accounts: accounts, active: activeAccount)
                } else if let account = activeAccount {
                    Text(account.handle.map { "@\($0)" } ?? account.name)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.field))
                }

                if spec.xPremiumLongPosts ?? false {
                    Text("25k")
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(accent.opacity(0.14)))
                        .help(L.s("已开启 X Premium 长推文（25,000 字）", "X Premium long posts enabled (25,000 chars)"))
                }

                Spacer(minLength: 4)

                Button {
                    composer.copyObsidianThread()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.field))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L.s("复制为 Obsidian THREAD START/END 草稿", "Copy as Obsidian THREAD START/END draft"))

                if activeCount > 0 {
                    Button {
                        composer.clearDraft()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Theme.field))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("清空当前草稿", "Clear current draft"))
                }

                if hasCreds {
                    if composer.confirmingSend {
                        Button {
                            composer.confirmingSend = false
                        } label: {
                            Text(L.s("取消", "Cancel"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(Capsule().fill(Theme.field))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        composer.requestSendOrConfirm(
                            spec: spec,
                            onVerifiedHandle: { id, handle in
                                model.updateThreadAccountHandle(id: id, handle: handle)
                            },
                            onPostedToDiary: { firstPost, tweetURL in
                                model.logPostedThreadToDiary(firstPost: firstPost, url: tweetURL, tag: spec.xPostTag)
                            }
                        )
                    } label: {
                        HStack(spacing: 4) {
                            if composer.sending {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else {
                                Image(systemName: composer.confirmingSend ? "exclamationmark.circle.fill" : "paperplane.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            Text(sendLabel(count: activeCount))
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(composer.confirmingSend ? Color.black : (canPost ? Color.black : Theme.faint))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(composer.confirmingSend ? Theme.amber : (canPost ? accent : Theme.field)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canPost || composer.sending)
                } else {
                    Button {
                        model.settingsSection = .sync
                        model.showingSettings = true
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "key")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(L.s("配置 X 账号", "Set up X"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Theme.field))
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.8))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            if let notice = composer.statusNotice {
                statusBanner(text: notice.text, isError: notice.isError, urls: composer.lastPostedURLs)
            }

            if composer.previewMode {
                ThreadPreviewView(
                    posts: composer.nonEmptyPosts,
                    account: activeAccount,
                    accent: accent
                )
            } else {
                composeRail(accent: accent, limit: limit, autoSplit: autoSplit)
            }
        }
        .onAppear {
            composer.syncSelectedAccount(with: spec)
        }
    }

    private func modeToggle(accent: Color) -> some View {
        HStack(spacing: 2) {
            modeChip(title: L.s("写作", "Write"), active: !composer.previewMode, accent: accent) {
                withAnimation(.easeOut(duration: 0.14)) { composer.previewMode = false }
            }
            modeChip(title: L.s("预览", "Preview"), active: composer.previewMode, accent: accent) {
                withAnimation(.easeOut(duration: 0.14)) { composer.previewMode = true }
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.field))
    }

    private func modeChip(title: String, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.black : Theme.dim)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(active ? accent : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func accountMenu(accounts: [XAccountProfile], active: XAccountProfile?) -> some View {
        Menu {
            ForEach(accounts) { account in
                Button {
                    composer.selectedAccountID = account.id
                    composer.persistDraft()
                } label: {
                    let label = account.handle.map { "\(account.name) (@\($0))" } ?? account.name
                    if account.id == active?.id {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(label)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(active?.handle.map { "@\($0)" } ?? active?.name ?? L.s("账号", "Account"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Theme.field))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func sendLabel(count: Int) -> String {
        if composer.sending {
            return L.s("发布中…", "Posting…")
        }
        if composer.confirmingSend {
            return count > 1
                ? L.s("确认发布 \(count) 条?", "Post \(count)?")
                : L.s("确认发布?", "Confirm?")
        }
        return count > 1
            ? L.s("发布 (\(count))", "Post (\(count))")
            : L.s("发布", "Post")
    }

    private func statusBanner(text: String, isError: Bool, urls: [String]) -> some View {
        let tint = isError ? Theme.pink : Theme.green
        return HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.text.opacity(0.9))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let first = urls.first, let url = URL(string: first) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Text(L.s("打开 ↗", "Open ↗"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tint.opacity(0.1))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.7))
        )
    }

    private func composeRail(accent: Color, limit: Int, autoSplit: Bool) -> some View {
        let query = search.activeQuery
        let indexed = composer.posts.enumerated().filter { _, post in
            query.isEmpty || query.score(primary: post.text) != nil
        }

        return ScrollView {
            VStack(spacing: 6) {
                ForEach(indexed, id: \.element.id) { idx, _ in
                    ThreadPostCard(
                        model: model,
                        composer: composer,
                        postIndex: idx,
                        totalCount: composer.posts.count,
                        limit: limit,
                        autoSplit: autoSplit,
                        accent: accent
                    )
                }

                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        composer.addPost()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(L.s("添加下一条串推", "Add post to thread"))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 0.9, dash: [4, 3]))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 6)
        }
        .scrollIndicators(.never)
    }
}
