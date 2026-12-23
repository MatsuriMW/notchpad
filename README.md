<p align="right">中文 · <a href="README.en.md">English</a></p>

# 刘海记 NotchPad

待办、日程、双链笔记和仓库 PR 需要一个随手就能打开、又不占屏幕的地方。刘海记是贴合 MacBook 刘海的轻量原生 Swift 面板：鼠标碰到刘海就展开，移开就收起，把 **Obsidian 日记待办**、**macOS 日历时间轴**、**Apple 提醒事项 / 备忘录** 和 **GitHub PR & Issue**（通过本机 `gh` CLI）拼进同一个黑色荧光面板里。

<p>
  <img src="docs/screenshots/zh-1-todo.png" width="49%" alt="Todo：置顶卡片、双通道录入、优先级与双链高亮">
  <img src="docs/screenshots/zh-2-calendar.png" width="49%" alt="日程：macOS 日历分类追踪、纵向时间轴与行内快速添加">
</p>
<p>
  <img src="docs/screenshots/zh-3-github.png" width="49%" alt="PR & Issue：按仓库分组、关注视图与筛选胶囊">
  <img src="docs/screenshots/zh-4-pipeline.png" width="49%" alt="流水线：选题 → 待拍 → 已拍">
</p>
<p>
  <img src="docs/screenshots/zh-5-done.png" width="49%" alt="Done：跨来源汇总已完成事项与快速补记">
  <img src="docs/screenshots/zh-settings.png" width="49%" alt="内置设置：模块排序开关、日记日切边界与日历分类">
</p>

> 本仓库基于上游 [Jianing1117/notchpad](https://github.com/Jianing1117/notchpad) 演进，沿用 MIT 许可。个人按自己的节奏维护，欢迎 fork 改成你自己的版本。

## 它能做什么

- **碰一下就展开**：鼠标移到刘海，面板从刘海里长出来；移开就收起。正在打字、编辑条目或打开设置面板时不会误收起。没有刘海的 Mac 或外接显示器会在菜单栏正中留出一块隐形热区。
- **七种模块化积木，自由拼成 tab**（最多 8 个，默认尺寸 `740 × 460`，顺序和开关都能在内置设置里调）：
  - **Todo 统一待办（`todo`）**：合并 Obsidian 最近 N 天日记里的非 AI 人工任务（支持 `今天` / `3天` / `7天` 与行内自定义 `1–90` 天回溯范围，支持通过 `obsidian.dayStart` 如 `"07:00"` 自定义日记日切边界；自动过滤 `🤖` AI 日志及其子行和 `<!-- ad-turn:` 标记）与 Apple 提醒事项；不配置 `obsidian` 时也可纯粹配合 Apple 提醒事项使用。支持本地置顶（`pinned-todos.json`）和 `A / B / C` 优先级（`[#A]`/`[#B]`/`[#C]` 与提醒事项优先级 `1 / 5 / 9` 双向映射），统一按 **置顶 → A → B → C → 普通** 排序；顶部可选只读 Markdown 置顶卡片（`pinned`）。
  - **日程时间轴（`calendar`）**：追踪指定的 macOS 日历分类（按名称或 `来源 / 名称` 匹配，未指定时显示全部可见日历），按 **自然日（`00:00–24:00`）** 纵向排列事件并渲染当前时间线与全天胶囊；支持 `今天` / `3天` / `7天` / `30天` 与行内自定义 `1–365` 天范围。内置自然语言行内快速添加（如 `明天 14:00-15:30 评审`、`下午3点半 牙医`、`全天 假期`），实时显示解析预览胶囊。
  - **PR & Issue 追踪（`github`）**：复用本机已登录的 `gh` CLI，通过 GraphQL 批量拉取指定仓库（`scope: "repos"`，默认）或**整个账号**（`scope: "account"`，自动涵盖本人名下所有未归档 `OWNER` 仓库及新建仓库）的开放 PR 和 Issue；全账号模式下支持 `includeForks`（默认 `true`）、`excludeRepos` 排除列表，并可将 `repos` 作为额外追加的外部仓库一并合并。提供关注视图（自动标出外部真人 PR、CI 失败、合并冲突、待审/需修改）和顶部 tab 琥珀色提示点；支持按仓库折叠分组、仓库筛选胶囊和隐藏 Bot 开关。
  - **Done 已完成汇总（`done`）**：按天聚合近期 Obsidian 非 AI `DONE` 任务和 Apple 提醒事项已完成项，支持直接快速补记已完成事项（`⏎` 记入今日 Obsidian `DONE`，未配置 Obsidian 时写入 Apple 提醒事项；`⌘⏎` 记入 Apple 提醒事项），以及撤销完成、内联编辑、双链跳转与删除。
  - **流水线（`pipeline`）**：几段按顺序往下走（如 选题 → 待拍 → 已拍），点圆圈往下一段走或直接拖过去；可用 `showDone: false` 隐藏底部完成区。
  - **分段清单（`sections`）**：几段并列的 Apple 提醒事项待办（如四象限），可选顶部只读置顶卡片。
  - **速记（`jots`）**：一句话写进 Apple 备忘录，自动记下时间，也支持语音听写。
- **双通道快速录入**（Todo 输入框）：
  - `⏎` 追加到今日 Obsidian 日记（自动插在 `<!-- agent-deck:layout:start -->` 等布局块之前，保留文件原有换行风格）。
  - `⌘⏎` 写入 Apple 提醒事项。
  - 兼容中文输入法，组词期间按回车不会误提交。
- **结构化内联编辑与安全删除**：
  - 点击条目展开内联编辑卡：显示来源标签，支持切换 `[A][B][C]` 优先级、置顶开关、打开来源、保存 / 取消 / 删除。
  - 编辑 Obsidian 任务时保留行尾元数据与非尾部 HTML 注释；删除带子行的任务前会弹出内联二次确认，避免误删。
- **Obsidian 双链特化**：
  - 自动解析 `[[Note]]`、`[[Note|Alias]]`、`[[Note#Heading]]`、`[[Note#Heading|Alias]]`、`[[Note#^block]]`。
  - 列表行内以 Obsidian 紫高亮加下划线渲染；内联编辑卡里提供实时可点击的双链芯片；右键菜单也可直接通过 `obsidian://open` 打开对应笔记、标题或块。
- **PR & Issue 右键直达原链接**：
  - 左键或右键 / `Control+Click` 条目直接打开对应 PR / Issue 页面。
  - 右键 / `Control+Click` 仓库标题或顶部仓库筛选胶囊，直接打开该仓库 GitHub 主页。
- **内置设置面板**：点面板右上角齿轮图标或 **⋯ › 设置…** 打开，可直接调整模块顺序（上/下移）、开关各模块（至少保留 1 个启用，禁用 GitHub 模块时同步停止轮询）、设置 Obsidian 默认回溯天数与日记日切边界（`dayStart`）、按需勾选要追踪的 macOS 日历分类、切换 GitHub 追踪范围（整个账号 / 指定仓库）与「包含 Fork 仓库」开关、切换中英文、开关开机启动、打开 `config.json` 或切换预设。所有修改原子写回配置文件。

## 缓存与刷新策略

刘海记不会在后台高频空转轮询，且在面板收起时通过 `RefreshGate` 避免无意义的后台重绘与刷新：

| 数据源 | 刷新与缓存策略 |
|---|---|
| Obsidian 日记 | 按文件修改时间（`mtime`）增量解析缓存，无后台高频定时器 |
| GitHub PR & Issue | 启动秒读磁盘快照缓存（`~/Library/Caches/NotchPad/github-snapshot.json`），默认每 `300` 秒（最低 `60` 秒）合并查询一次；展开面板带 `60` 秒节流 |
| Apple 提醒事项与日历 | 共享单一 `EventKitHub`（`EKEventStore`），监听系统 `EKEventStoreChanged` 事件并做 `800ms` 防抖 |
| 手动刷新 | 每个视图都有 `↻` 刷新按钮，顶部菜单提供 **⋯ › 刷新全部** |

## 安装

需要 macOS 14 或更新版本。

1. 到 [Releases](../../releases) 下载最新的 `NotchPad-x.y.z.zip`，解压后把「刘海记」拖进「应用程序」文件夹。
2. 第一次打开会被 macOS 拦住，因为本 App 没有付费的 Apple Developer ID 签名。任选一种方式放行：
   - 双击打开，看到提示后点「完成」；再打开 **系统设置 › 隐私与安全性**，拉到最下面点「仍要打开」并输入开机密码。
   - 或在终端运行：
     ```bash
     xattr -dr com.apple.quarantine /Applications/NotchPad.app
     ```
3. 首次使用会按需请求以下权限：

   | 权限 / 依赖 | 为什么需要 |
   |---|---|
   | 提醒事项 | Todo、流水线、分段清单和 Done 中的提醒事项数据存在这里 |
   | 日历（按需） | 仅在启用 `calendar`（日程时间轴）模块或设置页读取日历分类时请求，用于读取与快速添加所选分类的事件 |
   | 控制「备忘录」 | 速记模块把一句话存成备忘录笔记 |
   | 文件 / 文稿文件夹（按需） | 读置顶卡片，或读写 Obsidian 日记目录时才会请求 |
   | 本机 `gh` CLI（可选） | 仅在启用 `github`（PR & Issue）模块时需要，直接复用 `gh auth login` 登录态 |

4. 开机自启：在内置设置里打开 **开机时启动**（或 **⋯ › 开机时启动**）。

## 快捷键与常用操作

| 操作 | 作用 |
|---|---|
| `⏎` | Todo：记入今日 Obsidian 日记（未配置 Obsidian 时写入提醒事项）；Done：补记已完成项；日程：自然语言快速创建日历事件；其他模块：保存条目 |
| `⌘⏎` | Todo / Done：记入 Apple 提醒事项 |
| `⌥⏎` | 速记：换行 |
| `⌘1` .. `⌘N` | 切换当前已启用的模块 tab |
| `Esc` | 分层退出：输入法组词 → 取消内联编辑 → 关闭设置面板 → 收起刘海 |
| 右键 / `Control+Click` | PR & Issue：条目直达 PR/Issue 链接，仓库标题/筛选胶囊直达仓库主页；Todo / 流水线 / 分段：移动、编辑、打开双链或删除 |
| 拖拽 | 在流水线或分段清单里拖到别的段；拖到其他 App 会粘贴条目标题 |

- **速记**：点进输入框记下当前时间；点话筒或按键盘上的 🎤 键语音输入；列表只显示第一句，点一下在备忘录里打开全文。
- **手机上**：直接使用 iPhone 自带的「提醒事项」和「备忘录」，刘海记建好的列表和文件夹会通过 iCloud 自动同步。

## 配置与定制

日常调整优先用右上角齿轮进入内置设置面板；需要配置 `obsidian` 目录、`github` 追踪仓库或增删 tab 时，点 **⋯ › 编辑配置文件**（或直接编辑 `~/Library/Application Support/NotchPad/config.json`），保存后下次展开刘海即生效。切换预设时原配置会自动备份为 `config.backup.json`。

一份常见组合的片段如下：

```json
{
  "obsidian": {
    "vault": "~/Documents/MyVault",
    "diaryFolder": "日记",
    "dateFormat": "YYYY_MM_DD",
    "days": 1,
    "dayPresets": [1, 3, 7],
    "dayStart": "07:00"
  },
  "tabs": [
    {
      "type": "todo",
      "title": "Todo",
      "color": "#FF61B3",
      "list": "待办",
      "pinned": { "title": "本月重点", "file": "goals.md", "heading": "本月重点" }
    },
    {
      "type": "calendar",
      "title": "日程",
      "color": "#B399FF",
      "calendars": ["日历"],
      "days": 1,
      "dayPresets": [1, 3, 7, 30]
    },
    {
      "type": "github",
      "title": "PR & Issue",
      "color": "#4DD9FF",
      "scope": "account",
      "includeForks": true,
      "repos": ["owner/external-repo"],
      "refreshInterval": 300,
      "hideBots": false
    }
  ]
}
```

完整字段说明与更多例子见 [docs/config.md](docs/config.md)。

## 从源码编译与测试

需要 Xcode 或 Command Line Tools（`xcode-select --install`）。

```bash
swift test             # 运行 NotchPadCore 核心逻辑单元测试
./build.sh             # 生成 build/NotchPad.app
./build.sh --release   # Apple 芯片 + Intel 通用版，打包成 dist/NotchPad-<版本>.zip
```

也可以用 Xcode 打开 `Package.swift`。常用调试启动参数见 `Sources/NotchPad/App/AppDelegate.swift`：

- `--demo`：使用内置示例数据，不碰提醒事项、备忘录、Obsidian 和 GitHub。
- `--preset personal|creator|student|minimal`：只在内存里加载指定预设，不读写 `config.json`。
- `--lang zh|en`：临时指定界面语言。
- `--expanded`：启动后直接展开并固定（按 `Esc` 收起）。
- `--tab N`：从第 N 个可见 tab 开始（从 1 开始计数）。
- `--snapshot DIR`：把每个可见 tab 与设置页导出成 PNG 图片后退出。
- `--snapshot-transparent`：配合 `--snapshot` 输出透明底的刘海面板 PNG，便于合成宣传图。
- `--debug`：打印展开与收起日志。
- `--set-language zh|en`：修改配置文件中的界面语言后退出。

欢迎提交 PR 或分享预设，协作说明见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 隐私

- 默认完全离线在本地运行，没有账号、没有统计、没有第三方中转服务器。
- 只有当你启用并配置 `github`（PR & Issue）模块时，才会调用本机 `gh` CLI 向 GitHub GraphQL 查询你显式列出的仓库。
- 置顶卡片始终只读，从不写入。
- 对 Obsidian 日记的写回只在你主动新增、勾选、改优先级、编辑或删除时以原子方式操作对应位置，并校验原行内容以防止并发覆盖。
- 速记只会新建备忘录笔记，从不改写已有笔记；删除会移入备忘录的「最近删除」。

## 已知限制

- Apple 备忘录没有开放第三方写入接口，速记通过系统 `osascript` 控制备忘录 App 实现；首次读取时若备忘录未启动，会在后台被拉起。
- 没有付费 Apple Developer ID 签名：首次安装需手动放行；自行重新编译后系统可能会再次请求权限。
- PR & Issue 模块依赖本机已安装并登录 `gh` CLI。

## 许可

[MIT](LICENSE)
