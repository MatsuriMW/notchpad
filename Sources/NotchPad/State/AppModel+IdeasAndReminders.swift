import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    func openObsidianWikiLink(_ link: WikiLink) {
        guard diarySource.isObsidian else { return }
        obsidian.openWikiLink(link, source: diarySource, demo: demo, collapse: collapse)
    }

    /// Sends an important task or idea directly to Apple Reminders, optionally armed with a timed alarm.
    func sendImportantToReminders(
        title: String,
        priority: TaskPriority? = nil,
        dueDate: Date? = nil,
        targetList: String? = nil
    ) {
        let normalized = OutlineMarkdownFormatter.normalizeSingleLineSubmission(title)
        guard !normalized.isEmpty else { return }
        let listName = targetList ?? primaryReminderListName ?? L.s("提醒事项", "Reminders")

        if reminders.state == .denied {
            CaptureToastHUD.shared.show(
                L.s("未授权访问「提醒事项」，请在系统设置中开启", "Reminders access is off — enable it in System Settings"),
                isError: true
            )
            return
        }

        let toastMessage: String = {
            if let dueDate {
                let formatted = ReminderScheduleFormatter.display(for: dueDate, zh: L.zh).text
                return L.s("已设提醒 · \(formatted)", "Reminder set · \(formatted)")
            }
            return L.s("已发送到提醒事项", "Sent to Apple Reminders")
        }()

        let showWriteResult: (TodoItem?) -> Void = { item in
            if item != nil {
                CaptureToastHUD.shared.show(toastMessage)
            } else {
                CaptureToastHUD.shared.show(
                    L.s("无法写入「提醒事项」", "Couldn't write to Apple Reminders"),
                    isError: true
                )
            }
        }

        if reminders.state == .ready {
            reminders.add(normalized, list: listName, priority: priority, dueDate: dueDate, onAdded: showWriteResult)
            return
        }

        Task {
            await reminders.connect()
            guard reminders.state == .ready else {
                CaptureToastHUD.shared.show(
                    L.s("无法写入「提醒事项」", "Couldn't write to Apple Reminders"),
                    isError: true
                )
                return
            }
            reminders.add(normalized, list: listName, priority: priority, dueDate: dueDate, onAdded: showWriteResult)
        }
    }

    func convertIdeaToDiary(rawOutline: String, keyword: String = "TODO") {
        let isObsidian = diarySource.isObsidian
        let normalizedKW = keyword.uppercased()
        obsidian.appendOutline(rawOutline, priority: nil, targetDay: .today, source: diarySource, keyword: normalizedKW) { result in
            switch result {
            case .success:
                let msg: String
                if normalizedKW == "DOING" {
                    msg = isObsidian
                        ? L.s("已转为今日日记 DOING", "Moved to today's diary as DOING")
                        : L.s("已转为今日备忘录 DOING", "Moved to today's note as DOING")
                } else {
                    msg = isObsidian
                        ? L.s("已转为今日日记 TODO", "Moved to today's diary as TODO")
                        : L.s("已转为今日备忘录 TODO", "Moved to today's note as TODO")
                }
                CaptureToastHUD.shared.show(msg)
            case .failure(let err):
                CaptureToastHUD.shared.show(err.message, isError: true)
            }
        }
    }

    func promoteIdeaToTopicNote(
        title: String,
        childLines: [String],
        item: MarkdownPipelineItem? = nil,
        spec: TabSpec? = nil
    ) {
        guard let obs = diarySource.obsidianSpec else {
            CaptureToastHUD.shared.show(
                L.s("仅在配置 Obsidian 后支持生成独立笔记", "Standalone notes require an Obsidian vault"),
                isError: true
            )
            return
        }
        guard !demo else {
            CaptureToastHUD.shared.show(L.s("演示模式：已模拟生成独立笔记", "Demo: simulated standalone note creation"))
            return
        }

        let cleanTitle = MarkdownLinePrimitives.cleanDisplayTitle(title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        let fileStem = sanitizeTopicFileStem(cleanTitle)
        let fm = FileManager.default
        let vaultURL = URL(fileURLWithPath: obs.resolvedVaultPath, isDirectory: true).standardizedFileURL
        let vaultPath = vaultURL.path

        func resolveInsideVault(_ rawRelative: String) -> URL? {
            let trimmed = rawRelative.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let candidate: URL
            if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
                candidate = URL(fileURLWithPath: NSString(string: trimmed).expandingTildeInPath).standardizedFileURL
            } else {
                candidate = vaultURL.appendingPathComponent(trimmed).standardizedFileURL
            }
            guard candidate.path == vaultPath || candidate.path.hasPrefix(vaultPath + "/") else {
                return nil
            }
            return candidate
        }

        let customFolder = spec?.promoteFolder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let topicDirURL = (!customFolder.isEmpty ? resolveInsideVault(customFolder) : nil)
            ?? vaultURL.appendingPathComponent("选题", isDirectory: true).standardizedFileURL
        let isTopicDirInsideVault = topicDirURL.path == vaultPath || topicDirURL.path.hasPrefix(vaultPath + "/")
        if !customFolder.isEmpty && isTopicDirInsideVault && !fm.fileExists(atPath: topicDirURL.path) {
            try? fm.createDirectory(at: topicDirURL, withIntermediateDirectories: true)
        }
        let baseDir = (isTopicDirInsideVault && fm.fileExists(atPath: topicDirURL.path)) ? topicDirURL : vaultURL
        let targetURL = baseDir.appendingPathComponent("\(fileStem).md")

        if fm.fileExists(atPath: targetURL.path) {
            performOpenExistingLocalOrObsidianFile(targetURL.path)
            CaptureToastHUD.shared.show(L.s("已打开已有笔记：\(fileStem).md", "Opened existing note: \(fileStem).md"))
            return
        }

        let customTemplate = spec?.promoteTemplate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let templateURL: URL = (!customTemplate.isEmpty ? resolveInsideVault(customTemplate) : nil)
            ?? vaultURL
                .appendingPathComponent("Templates", isDirectory: true)
                .appendingPathComponent("选题.md")
        let body = buildTopicNoteContent(
            title: cleanTitle,
            rawTitle: title,
            childLines: childLines,
            templateURL: templateURL
        )

        do {
            try body.write(to: targetURL, atomically: true, encoding: .utf8)
            if let item, let spec {
                let backlink = "- [[\(fileStem)]]"
                let alreadyLinked = item.childLines.contains { $0.contains("[[\(fileStem)]]") }
                if !alreadyLinked {
                    pipelineFiles.appendChildLine(item, childText: backlink, spec: spec) { result in
                        if case .failure(let err) = result {
                            CaptureToastHUD.shared.show(
                                L.s("已创建笔记，但回链写入失败：\(err.localizedMessage)", "Note created, but backlink failed: \(err.localizedMessage)"),
                                isError: true
                            )
                        }
                    }
                }
            }
            performOpenExistingLocalOrObsidianFile(targetURL.path)
            CaptureToastHUD.shared.show(L.s("已生成独立笔记：\(fileStem).md", "Created note: \(fileStem).md"))
        } catch {
            CaptureToastHUD.shared.show(
                L.s("生成独立笔记失败：\(error.localizedDescription)", "Couldn't create note: \(error.localizedDescription)"),
                isError: true
            )
        }
    }

    func groupedPipelineItems<Item>(
        _ items: [Item],
        rawTitle: (Item) -> String,
        pinKey: (Item) -> String,
        timestamp: (Item) -> Date,
        stableID: (Item) -> String
    ) -> [(key: TodoWikiLinkGroupKey, items: [Item])] {
        let cal = Calendar.current
        let boundary = diaryDayBoundary
        return TodoWikiLinkGrouping.group(
            items,
            rawTitle: rawTitle,
            sortKey: { item in
                let key = pinKey(item)
                let pinned = pins.isPinned(key)
                let ts = timestamp(item)
                return TodoSortKey(
                    isPinned: pinned,
                    pinnedAt: pinned ? pins.pinnedDate(key) : nil,
                    priority: nil,
                    day: boundary.logicalDay(for: ts, calendar: cal),
                    timestamp: ts,
                    obsidianFilePath: nil,
                    obsidianLineIndex: nil,
                    stableID: stableID(item)
                )
            }
        )
    }

    private func sanitizeTopicFileStem(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r")
        let replaced = raw.unicodeScalars.map { forbidden.contains($0) ? " " : String($0) }.joined()
        let collapsed = replaced
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let fallback = collapsed.isEmpty ? L.s("新选题", "New Topic") : collapsed
        return String(fallback.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func buildTopicNoteContent(
        title: String,
        rawTitle: String,
        childLines: [String],
        templateURL: URL
    ) -> String {
        let childBlock = childLines.isEmpty ? "" : childLines.joined(separator: "\n") + "\n"
        if let template = try? String(contentsOf: templateURL, encoding: .utf8), !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var content = template
            if let range = content.range(of: "- 一句话：") {
                content.insert(contentsOf: rawTitle.trimmingCharacters(in: .whitespacesAndNewlines), at: range.upperBound)
            }
            if !childBlock.isEmpty {
                if let range = content.range(of: "- ## 素材\n\t- ") {
                    content.replaceSubrange(range, with: "- ## 素材\n\(childBlock)")
                } else if let range = content.range(of: "## 素材") {
                    content.insert(contentsOf: "\n\(childBlock)", at: range.upperBound)
                } else {
                    content += "\n\n## 素材\n\(childBlock)"
                }
            }
            return content
        }

        var lines = [
            "---",
            "status: 想法",
            "---",
            "",
            "# \(title)",
            "",
            "- 一句话：\(rawTitle.trimmingCharacters(in: .whitespacesAndNewlines))",
            "- 为什么值得做：",
            "",
            "## 素材",
        ]
        if !childLines.isEmpty {
            lines.append(contentsOf: childLines)
        } else {
            lines.append("- ")
        }
        lines.append("")
        lines.append("## 大纲")
        lines.append("- ")
        lines.append("")
        return lines.joined(separator: "\n")
    }
}
