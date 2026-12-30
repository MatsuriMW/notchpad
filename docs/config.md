<p align="right">中文 · <a href="config.en.md">English</a></p>

# 配置说明

配置文件在 `~/Library/Application Support/NotchPad/config.json`。最方便的打开方式：点面板右上角齿轮进入设置后点 **编辑 config.json…**，或点 **⋯ › 编辑配置文件**。

改完保存，下次展开刘海就生效。如果写错了，面板顶上会出现一行黄字说明哪里有问题，同时先用默认配置顶着，不会丢数据。

> 用「文本编辑」改的话，它可能会把引号自动换成弯引号（“ ”）。刘海记能识别这种情况，不用担心。

## 整体结构

```json
{
  "language": "zh",
  "hotkey": "option+shift+n",
  "obsidian": { ... },
  "tabs": [ ... ],
  "panel": { "size": "large" }
}
```

- `language`（可选）：界面语言，`"zh"` 或 `"en"`。不写就跟系统语言走；也可以在内置设置或 **⋯ › 界面语言** 里切换，会自动重启。
- `hotkey`（可选）：全局唤醒/收起快捷键，默认 **`"option+shift+n"`**（`⌥⇧N`），支持在设置面板点击录制；设为 `""`、`"off"` 或 `"none"` 可关闭全局快捷键。通过全局快捷键唤起时，会自动关闭设置页、切到启用的 `todo` 模块并聚焦输入框（悬停刘海展开则保留上次模块且不抢焦点）。
- `obsidian`（可选）：Obsidian 日记任务抓取配置，供 `todo`、`doing` 和 `done` 模块使用。未配置时自动改绑 macOS 备忘录按天大纲笔记（见下方 `notesDiary`）。
- `notesDiary`（可选）：未配置 `obsidian` 时使用的 macOS 备忘录按天笔记配置。
- `tabs`：从左到右的模块 tab，最多 **8** 个，且至少保留 **1** 个启用（可在内置设置里上下移动顺序和开关）。
- `panel`（可选）：展开后面板尺寸，支持内置两档 `"size": "small"`（**`620 × 380`**）和 `"size": "large"`（**`740 × 460`**，默认）；可在面板顶栏右上角一键切换，或在 **设置 › 通用** 中切换并自动写回 `config.json`。仍兼容手动指定 `width` / `height` 覆盖尺寸（通过顶栏按钮或设置切回预设后会清理覆盖值）。

## Obsidian 日记配置 `obsidian`

| 字段 | 默认值 | 说明 |
|---|---|---|
| `vault` | （必填） | Vault 根目录路径，支持 `~`（例如 `"~/Documents/MyVault"`） |
| `diaryFolder` | `"日记"` | 日记目录路径（相对于 `vault`） |
| `dateFormat` | `"YYYY_MM_DD"` | 日记文件名日期格式（支持 `YYYY` / `MM` / `DD`） |
| `days` | `1` | 默认回溯最近几天（`1` 表示仅今天，支持范围 `1–90`，面板支持行内自定义天数；缺失日记日期会自动向更早日期倒推，最多补齐到 `N` 个已创建文件） |
| `dayPresets` | `[1, 3, 7]` | 面板上可快速切换的天数档位 |
| `dayStart` | `"00:00"` | 自定义日记日切时间（24 小时制 `HH:MM`，例如 `"07:00"` 表示 `00:00–06:59` 仍归属上一日记日；仅影响 `todo` 和 `done` 的日记归属，`calendar` 始终按自然日） |
| `openKeywords` | 无 | 额外补充的未完成任务关键词 |
| `doneKeywords` | 无 | 额外补充的已完成任务关键词 |
| `readLogseqTasksConfig` | `true` | 是否自动合并 `.obsidian/plugins/logseq-style-tasks/data.json` 中的关键词 |

> 读取日记时按文件修改时间（`mtime`）与文件大小做增量解析缓存，并监听当前日记目录与今日文件变化；`Todo` 与 `Done` 自动过滤 `🤖` AI 记录，`Doing` 会收录 Agent Deck 写入的活跃态 `🤖` 记录（如 `DOING`/`PAUSED`/`TOREVIEW`/`NEEDOK`/`DELEGATED`）并支持多层折叠轮次子块。

## macOS 备忘录按天大纲 `notesDiary`（无 Obsidian 自动兜底）

当未配置 `obsidian` 时，刘海记会自动绑定 macOS 备忘录（优先 iCloud 账户），在指定文件夹内按逻辑日创建和读写 Markdown 大纲笔记（例如 `NotchPad / 2026-12-29`），完整支持 `Todo` / `Doing` / `Done`、多行大纲折叠、今天/明天与状态切换。

| 字段 | 默认值 | 说明 |
|---|---|---|
| `folder` | `"NotchPad"` | 备忘录文件夹名（可在设置页直接修改或挑选已有文件夹） |
| `dateFormat` | `"YYYY-MM-DD"` | 按天笔记标题日期格式（支持 `YYYY` / `MM` / `DD`） |
| `days` | `1` | 默认回溯最近几天（`1–90`；缺失日期会自动向更早日期倒推，最多补齐到 `N` 个已创建笔记） |
| `dayPresets` | `[1, 3, 7]` | 面板上可快速切换的天数档位 |
| `dayStart` | `"00:00"` | 自定义逻辑日切时间（`HH:MM`，仅影响 `todo`、`doing`、`done`，不影响 `calendar`） |

## 每个 tab 都有的字段

| 字段 | 必填 | 说明 |
|---|---|---|
| `type` | ✓ | 积木类型：`todo`、`doing`、`calendar`、`github`、`done`、`pipeline`、`sections`、`jots` |
| `title` | ✓ | tab 上显示的名字，越短越好 |
| `enabled` | | 是否启用，默认 `true`。在内置设置里关闭后会写成 `false` |
| `color` | | 这个 tab 的强调色，比如 `"#68C28E"`。不写就按顺序用默认低饱和哑光色板（旧版荧光色值会自动柔化） |
| `placeholder` | | 输入框里的提示文字 |

## 统一待办 `todo`

合并 Obsidian（或未配置时的 macOS 备忘录）最近 N 天日记中未开始的任务与 Apple 提醒事项；`DOING` / `PAUSE` / `PAUSED` 等进行中或暂停任务只出现在 `doing` 模块，不混入 `todo`。支持本地置顶（保存在 `~/Library/Application Support/NotchPad/pinned-todos.json`）和 `A / B / C` 优先级（`[#A/#B/#C]` ↔ 提醒事项优先级 `1 / 5 / 9`），按 **置顶 → A → B → C → 普通** 排序。

## 进行中 `doing`

专门展示 `DOING`、`NOW`、`IN-PROGRESS`、`PAUSE`、`PAUSED`（以及 Logseq 配置的 `additionalActiveKeywords`）手动任务，并追踪 Obsidian 日记中 Agent Deck 自动写入的活跃态 `🤖` 记录（含 `TOREVIEW`、`NEEDOK`、`DELEGATED`、`HITLIMIT`、`ERRORED` 及可折叠轮次子块）。未配置 Obsidian 时自动读写 macOS 备忘录按天笔记中的进行中/暂停任务。

输入框支持双通道写入：`⏎` 追加到今日 Obsidian 日记；`⌘⏎` 写入 Apple 提醒事项。

| 字段 | 说明 |
|---|---|
| `list` | 可选。单列表模式下对应的 Apple 提醒事项列表名 |
| `sections` | 可选。多段提醒事项列表配置（每项为 `{ "title": "显示名", "list": "列表名", "color": "#D47E9E" }`） |
| `pinned` | 可选。顶部只读 Markdown 置顶卡片，见下方说明 |

## 日程时间轴 `calendar`

追踪指定的 macOS 系统日历分类，按 **自然日（`00:00–24:00`）** 纵向排列事件并显示当前时间指示线与全天事件胶囊。支持行内自然语言快速添加事件（如 `明天 14:00-15:30 评审`、`下午3点半 牙医`、`全天 假期`），实时显示解析结果预览胶囊。

| 字段 | 默认值 | 说明 |
|---|---|---|
| `calendars` | 空（不追踪任何日历） | 要追踪的日历分类数组；支持写日历名称（如 `["日历"]`）或系统日历 ID（在内置设置里勾选同名日历时会自动写入 ID 消歧）；留空时不显示日历事件 |
| `days` | `1` | 默认显示未来几天（支持范围 `1–365`，面板支持行内自定义天数） |
| `dayPresets` | `[1, 3, 7, 30]` | 面板上可快速切换的天数档位 |

> 也可以在内置设置面板里直接按需授权并勾选要追踪的 macOS 日历分类；日程与提醒事项共享同一个 `EventKitHub`（`EKEventStore`），按 `800ms` 防抖刷新。

## GitHub 追踪 `github`

复用本机已登录的 `gh` CLI，通过 GraphQL 批量获取指定仓库或整个账号下活跃仓库的开放 PR 与 Issue，并缓存磁盘快照（`~/Library/Caches/NotchPad/github-snapshot.json`）实现启动秒显。

| 字段 | 默认值 | 说明 |
|---|---|---|
| `scope` | `"repos"` | 追踪模式：`"repos"` 仅追踪 `repos` 中列出的仓库；`"account"` 自动追踪当前 `gh` 登录账号名下（`OWNER`）所有未归档仓库，新建仓库会自动纳入 |
| `repos` | 无 | 仓库数组，格式为 `["owner/repo", ...]`。在 `"repos"` 模式下为追踪列表；在 `"account"` 模式下作为额外追加的外部仓库 |
| `includeForks` | `true` | `"account"` 模式下是否包含 Fork 仓库（也可在内置设置面板切换） |
| `excludeRepos` | 无 | 排除列表，格式为 `["owner/repo", ...]`（不区分大小写），同时作用于账号仓库和额外仓库 |
| `ghPath` | 自动查找 | 可选。手动指定 `gh` 可执行文件路径 |
| `refreshInterval` | `300` | 后台静默刷新间隔（秒），最低 `60` 秒 |
| `hideBots` | `false` | 启动时是否默认隐藏 Bot 账号发起的 PR/Issue |

> 禁用该 tab 后会同步停止后台轮询；面板内支持按仓库折叠、顶部筛选胶囊（含「今天处理完的 PR」分类，按 `obsidian.dayStart` 日切线统计今天已合并/已关闭的 PR 且不计入开放数量与角标）、隐藏 Bot 切换和手动 `↻` 刷新；右键或 `Control+Click` 条目直达 PR/Issue 页面，右键仓库标题或筛选胶囊直达仓库主页。

## 已完成汇总 `done`

按天聚合近期 Obsidian 非 AI `DONE` 任务与 Apple 提醒事项完成项，支持直接快速补记已完成事项（`⏎` 记入今日 Obsidian `DONE`，未配置 Obsidian 时写入 Apple 提醒事项；`⌘⏎` 记入 Apple 提醒事项），以及撤销完成、内联编辑、双链跳转与删除。

| 字段 | 默认值 | 说明 |
|---|---|---|
| `days` | 跟随 `obsidian.days` | 默认展示最近几天的已完成事项 |

## 流水线 `pipeline`

几段按顺序往下走，最后一段之后是「完成」。点圆圈往下一段走；完成的点一下会退回原来那段。未绑定文件时使用 Apple 提醒事项；绑定本地 Markdown 文件后支持两种同步模式（`"headings"` 按标题搬移，或 `"tags"` 保持原分组原地改写行内标签），并内置 `DispatchSource` 文件实时监听与 `(mtime, size)` 双指纹缓存。

| 字段 | 说明 |
|---|---|
| `file` | 可选。绑定一个自定义 Markdown 文件路径（支持 `/`、`~`，或相对于 Obsidian Vault / 配置目录；支持 `{{YYYY}}`、`{{MM}}`、`{{M}}` 月度模板占位符，自动跟随 `obsidian.dayStart` 逻辑月并在工具栏切换上/下月）；留空时使用 Apple 提醒事项。也可在内置设置「流水线文件绑定」中直接选择、新建或解绑 |
| `newFileTemplate` | 可选。绑定文件不存在、首次写入或确认新建时自动写入的初始内容模板（支持 `{{YYYY}}`、`{{MM}}`、`{{M}}`，适合月度日记 YAML frontmatter） |
| `pipelineMode` | 可选。`"headings"`（默认，按 `## 阶段名` 搬移条目）、`"tags"`（保留原有 `## 分组` 标题，原地改写 `#<stageTagPrefix>/<stage>` 行内标签；展示与全局搜索会自动隐藏标签，并把活跃推进阶段排在初始阶段前）或 `"checklist"`（单文件清单模式：解析全文件顶层列表项并原地切换 `- [ ]` / `- [x]`，底部可折叠「已完成」区） |
| `stageTagPrefix` | 可选（`tags` 模式）。行内阶段标签前缀，默认 `"status"`，对应 `#status/<stage>` |
| `omitFirstStageTag` | 可选（`tags` 模式）。布尔值，默认 `true`。无阶段标签的条目归入第 0 阶段；退回第 0 阶段时移除阶段标签 |
| `excludedStageTags` | 可选（`tags` 模式）。需从主视图与完成区隐藏的终态标签名数组，例如 `["archived"]` |
| `filterTags` | 可选。顶部固定的筛选标签胶囊，如 `["#video", "#article"]`；省略时自动从文件中聚合最多 5 个高频非阶段标签 |
| `defaultCaptureTags` | 可选。通过输入框新增顶层条目时自动附加的标签（若已包含则不重复追加） |
| `stages` | 从上到下的几段，每段是 `{ "title": "显示名", "list": "提醒事项列表名", "tag": "行内阶段标签名" }`。`list` 与 `tag` 不写时均默认与 `title` 一样 |
| `doneTitle` | 「完成」那一段叫什么，比如 `"已发布"`。默认只显示最近 10 条（筛选/搜索时展示全部命中） |
| `doneTag` | 可选（`tags` 模式）。完成态对应的行内标签名，默认同 `doneTitle` |
| `showDone` | 布尔值，默认 `true`。设为 `false` 可隐藏底部的完成区 |
| `promoteFolder` | 可选。右键「生成独立笔记…」的目标子目录（相对于 Obsidian Vault） |
| `promoteTemplate` | 可选。右键「生成独立笔记…」使用的模板相对路径（相对于 Obsidian Vault） |

在提醒事项模式下，每一段是一个列表，「完成」就是勾掉。所以在手机上把一条从「待规划」列表移到「进行中」列表，刘海里它也会跟着换段。

`"tags"` 模式示例（配合通用 Markdown 分组文件使用）：

```json
{
  "type": "pipeline",
  "title": "Ideas",
  "color": "#68C28E",
  "pipelineMode": "tags",
  "file": "ContentPipeline.md",
  "stageTagPrefix": "status",
  "omitFirstStageTag": true,
  "excludedStageTags": ["archived"],
  "filterTags": ["#video", "#article"],
  "defaultCaptureTags": ["#video"],
  "showDone": true,
  "doneTitle": "Published",
  "stages": [
    { "title": "Draft", "tag": "draft" },
    { "title": "In Progress", "tag": "in-progress" },
    { "title": "Recorded", "tag": "recorded" }
  ]
}
```

## URL Scheme

刘海记注册了轻量 `notchpad://` URL Scheme，方便与 Keyboard Maestro、Raycast 或快捷指令联动：

| URL | 作用 |
|---|---|
| `notchpad://toggle` | 等价于全局热键展开/收起面板 |
| `notchpad://tab?name=<TabTitle>` | 展开并切换到同名可见 Tab（需 URL 编码） |
| `notchpad://shield?enabled=1\|0\|toggle` | 开启、关闭或切换演示/录制免打扰锁 |
| `notchpad://cue?action=stop` | 退出当前刘海提词聚焦条 |

> **安全边界与平台说明**：URL Scheme 仅限轻量 UI 与模式切换，拒绝接受任何文件路径或执行磁盘写入。开启免打扰锁时会禁用顶部悬停展开并把窗体 `sharingType` 设为 `.none`；由于 macOS 14+ ScreenCaptureKit 在部分全屏采集模式下可能忽略 `sharingType`，请以「禁用悬停展开」作为硬防穿帮兜底，正式录屏前建议试录确认。

## 分段清单 `sections`

几段并列的 Apple 提醒事项待办。点圆圈勾掉，勾掉的沉到这一段下面，只显示今天勾掉的。

| 字段 | 说明 |
|---|---|
| `sections` | 几段，每段是 `{ "title": "显示名", "list": "列表名", "color": "#D47E9E" }`。`list`、`color` 都可以不写 |
| `pinned` | 可选。置顶卡片，见下面 |

只有一段时，不显示段落标题，看起来就是一个普通的待办清单。

### 置顶卡片 `pinned`

在 `todo` 或 `sections` 顶上显示一个 Markdown 文件里某个标题下面的列表，只读，从不写入。

| 字段 | 说明 |
|---|---|
| `file` | 文件路径。以 `/` 或 `~` 开头是完整路径；否则指配置文件旁边的文件，比如 `"goals.md"` |
| `heading` | 读哪个标题下面的内容，比如 `"本月重点"`。只要标题里包含这几个字就算 |
| `title` | 卡片上显示的名字，不写就用 `heading` |

文件里这样写：

```markdown
## 本月重点 (2026-10)
- 【IP】每周发两条内容
- 【学习】把剪辑课学完
- [x] 已经做完的会变灰、划掉
```

- 每行开头的 `【IP】` 或 `[IP]` 会显示成左边的小标签。
- 标题里写上年月（`2026-10`），过了这个月，卡片上会提示「该更新了」。
- 文件在 Obsidian 库里的话，点卡片右上角的 ↗ 会用 Obsidian 打开。

## 速记 `jots`

| 字段 | 说明 |
|---|---|
| `folder` | 存到备忘录里哪个文件夹（在 iCloud 账户下），不写就用 `title`。没有这个文件夹会自动建 |

每条速记是一条单独的笔记，第一行就是笔记标题。

## 发送到X `thread`（公版默认关闭）

在顶部模块开关中开启「发送到X」即可使用串推编排、实时预览与一键发送；公版预设默认配置为 `"enabled": false`。

| 字段 | 默认值 | 说明 |
|---|---|---|
| `enabled` | 公版预设 `false` | 设为 `false` 时隐藏在顶部 TabBar 之外，可在设置页随时开启 |
| `xAccounts` | `[]` | X 账号元数据列表（仅存账号 `id`、`name`、`handle`，**绝不存放密钥**） |
| `defaultXAccountID` | 无 | 默认发推账号 ID |
| `xPremiumLongPosts` | `false` | 是否启用 X Premium 长推文（25,000 字上限） |
| `xAutoSplit` | `true` | 粘贴长文时是否自动拆分成串推 |
| `xLogToDiary` | `true` | 发送成功后是否自动记录到今日日记 `DONE` |
| `xPostTag` | 无 | 自动记入日记时附加的标签（例如 `"#tweet"`） |

> 4 项 OAuth 1.0a 凭据（`API Key`、`API Key Secret`、`Access Token`、`Access Token Secret`）仅保存在本机 macOS 钥匙串中，不写入 `config.json`。未配置密钥时仍可正常编写、预览与复制草稿，并会显示配置引导。

## 小提示

- **列表不存在会自动建**，建在提醒事项的默认账户里（一般是 iCloud）。
- **改列表名要两边一起改**：先在「提醒事项」里把列表改名，再改配置里的 `list`。只改配置的话，会新建一个空列表，原来的条目还留在旧列表里。
- 不同 tab 可以用同一个列表。
- 在 **设置 › 通用 › 场景预设与备份** 或 **⋯ › 场景预设** 中切换内置场景（全能工作台 / 专注执行 / 创作者 / 极简）采用无损合并：仅调整模块顺序与显隐，完整保留 `obsidian`、`notesDiary`、`hotkey`、`panel`、`language` 与已匹配模块的个人绑定，未展示模块设为隐藏而非删除。支持保存「我的预设」（完整配置存档），并在切换前自动滚动留存最近 5 份历史快照（兼容识别并恢复旧版 `config.backup.json`）。

## 完整示例

包含 Obsidian 统一待办、GitHub PR & Issue、流水线与 Done 汇总：

```json
{
  "language": "zh",
  "panel": { "width": 740, "height": 460 },
  "obsidian": {
    "vault": "~/Documents/MyVault",
    "diaryFolder": "日记",
    "dateFormat": "YYYY_MM_DD",
    "days": 1,
    "dayPresets": [1, 3, 7],
    "dayStart": "07:00",
    "readLogseqTasksConfig": true
  },
  "tabs": [
    {
      "type": "todo",
      "title": "Todo",
      "color": "#D47E9E",
      "list": "待办",
      "pinned": {
        "title": "本月重点",
        "file": "~/Documents/MyVault/goals.md",
        "heading": "本月重点"
      }
    },
    {
      "type": "calendar",
      "title": "日程",
      "color": "#9E8EC9",
      "calendars": ["日历"],
      "days": 1,
      "dayPresets": [1, 3, 7, 30]
    },
    {
      "type": "github",
      "title": "PR & Issue",
      "color": "#6FB6CC",
      "repos": ["owner/repo-a", "owner/repo-b"],
      "refreshInterval": 300,
      "hideBots": false
    },
    {
      "type": "pipeline",
      "title": "Ideas",
      "color": "#68C28E",
      "placeholder": "新选题，回车保存",
      "stages": [
        { "title": "选题", "list": "选题" },
        { "title": "待拍", "list": "待拍" }
      ],
      "doneTitle": "已拍",
      "showDone": false
    },
    {
      "type": "done",
      "title": "Done",
      "color": "#D6B46A",
      "days": 3
    }
  ]
}
```
