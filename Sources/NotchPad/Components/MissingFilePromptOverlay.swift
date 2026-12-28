import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// In-panel confirmation card shown whenever opening a local file path that does not exist yet.
struct MissingFilePromptOverlay: View {
    let prompt: MissingFilePrompt
    let onConfirm: () -> Void
    let onCopy: (() -> Void)?
    let onCancel: () -> Void

    private var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if prompt.targetPath.hasPrefix(home + "/") {
            return "~" + String(prompt.targetPath.dropFirst(home.count))
        }
        return prompt.targetPath
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)

            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Image(systemName: prompt.isDirectory ? "folder.badge.plus" : "doc.badge.plus")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.cyan.opacity(0.14)))

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(prompt.isDirectory
                            ? L.s("文件夹不存在，是否新建？", "Folder not found — create it?")
                            : L.s("文件不存在，是否新建？", "File not found — create it?"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text(templateHint)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.dim)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 3) {
                    PathDisplayLabel(
                        rawPath: displayPath,
                        fontSize: 11,
                        directoryColor: Theme.dim,
                        fileColor: Theme.text,
                        lineLimit: 2,
                        maxDirectoryLength: 42
                    )
                    .help(prompt.targetPath)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.5))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                )

                HStack(spacing: 8) {
                    Button(action: onCancel) {
                        Text(L.s("取消 (Esc)", "Cancel (Esc)"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if let onCopy {
                        Button(action: onCopy) {
                            Text(L.s("仅复制", "Copy only"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.text.opacity(0.86))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Theme.field))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    Button(action: onConfirm) {
                        Text(L.s("新建并打开 (⏎)", "Create & Open (⏎)"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4.5)
                            .background(Capsule().fill(Theme.cyan))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .frame(maxWidth: 420)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color(white: 0.09))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.hairline.opacity(1.8), lineWidth: 1))
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 6)
            )
            .padding(.horizontal, 20)
        }
        .transition(.opacity.animation(.easeOut(duration: 0.1)))
    }

    private var templateHint: String {
        switch prompt.sourceKind {
        case .generic:
            return prompt.isDirectory
                ? L.s("将创建缺失的目录并打开。", "Creates the missing directory and opens it.")
                : L.s("将创建空白文件并自动打开。", "Creates an empty file and opens it automatically.")
        case .pinned(let heading):
            return L.s("将生成含「## \(heading)」模板的文件并打开。", "Creates a file with a “## \(heading)” section and opens it.")
        case .pipeline:
            return L.s("将按流水线阶段标题生成模板文件并打开。", "Creates a file with stage headings and opens it.")
        }
    }
}
