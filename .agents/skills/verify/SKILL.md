---
name: verify
description: NotchPad 施工交付默认闭环（可修可复测）。凡修改 Swift 源码、主题/资源、构建脚本、门禁脚本或测试，向用户汇报完成或执行 `gh pr ready` 前必须加载并跑完本 Skill。
---

# Verify Closed Loop (`notchpad`)

施工交付默认闭环（可修可复测），由 [scripts/verify-loop.py](../../../scripts/verify-loop.py) 编排原子化、独立计时的验证步骤；`scripts/verify.sh` 保持 CI 100% 兼容并支持 `--snapshot-only` 与 `--lang zh|en|both`。

## 1. 内循环：极速快验（~4 秒）

```sh
python3 scripts/verify-loop.py --mode fast
```

调试路由命中可用干跑模式：

```sh
python3 scripts/verify-loop.py --mode fast --dry-run --json
```

- 改动 `Sources/NotchPadCore/**` 或 `Tests/**` → 执行 `test-lint-arch` + `test-verify-loop` + `lint-arch` + `swift-test`。
- 改动 `Sources/NotchPad/**`（含 App/Features/Components/State/Backends）→ 在上述基础上自动补跑增量 `swift-build`（约 3–5 秒），避免只测 `NotchPadCore` 漏掉 App 目标类型错误；跳过耗时 ~45s 的 `build.sh`，并准确输出 `visual_inspect_required` 与 `dual_build_required` 标志。
- 改动 `build.sh`、`Package.swift`、`Info.plist` 或 `Resources/**` → 即便在 `fast` 模式也自动补跑 `build-app`。
- 在 `fast` 模式显式传入 `--snapshot <dir>` → 自动补跑 `build-app` + `snapshot`，不会静默跳过。
- `--mode full` 额外强制跑齐 `swift-test` + `swift-build` + `build-app` 双构建门禁；若工作区含暂存改动，额外执行 `check-staged-files` 与 `git-diff-cached-check`。
- 失败时自动剥除 ANSI/OSC-8 转义码并过滤 `SwiftCompile` / `Build failed` 包装行，直接输出 `topErrors`（前 3–5 条真实诊断行），日志合并 stderr/stdout 保留真实时序，并在临时目录自动清理只保留最近 10 次记录。
- 若当前位于 `main`/`master` 且工作区有未提交改动，会输出 `WARN` 提醒并写入 `flags.dirty_on_default_branch`。
- 非默认分支默认汇总 `base...HEAD` 与工作区未提交改动的并集，防漏测同分支已提交代码；单步调试可显式加 `--worktree-only`。

## 2. 视觉必检协议（UI / Theme 改动）

当 `flags.visual_inspect_required === true`：

```sh
python3 scripts/verify-loop.py --mode full --snapshot /tmp/notchpad-snap --lang both
```

支持透传 `--snapshot-transparent` 与 `--lang zh|en|both`。仅读取 `/tmp/notchpad-snap/last-run-shots.json` 中列出的本轮新生成 PNG 进行目视检查（涵盖 `zh`/`en` 各 tab、`todo-editing`、`todo-grouped`、`doing-expanded`、`notes-mode-{todo,doing,editing,settings}`、`github-handled`、`pipeline-file`、`missing-file-prompt`、`small-*` 及 `settings-*` 分段），**严禁**误读目录内残留的历史旧图。

## 3. 交卷前全量门禁与仓库红线

```sh
python3 scripts/verify-loop.py --mode full
```

- **双远程隔离**：所有推送与 PR 一律指向 `origin`（个人 fork），**严禁**推往 `upstream`。
- **本机排除文件红线**：不得将本地规范文档或草稿目录纳入 Git 跟踪（`lint-arch.py` 会强制拦截）。
- **止损**：任一步失败最多自修 **2–3 轮**；仍红带临时日志路径停手汇报，严禁删测试或添加无理由 `lint-allow` / `swiftlint:disable`。
