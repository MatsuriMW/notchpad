---
name: verify
description: NotchPad 施工交付默认闭环（可修可复测）。凡修改 Swift 源码、主题/资源、构建脚本、门禁脚本或测试，向用户汇报完成或执行 `gh pr ready` 前必须加载并跑完本 Skill。
---

# Verify Closed Loop (`notchpad`)

施工交付默认闭环（可修可复测），由 [scripts/verify-loop.py](../../../scripts/verify-loop.py) 轻量封装既有的 `scripts/verify.sh`。

## 1. 内循环：按改动自动路由快验

```sh
python3 scripts/verify-loop.py --mode fast
```

调试路由命中可用干跑模式：

```sh
python3 scripts/verify-loop.py --mode fast --dry-run --json
```

- 仅改 `Sources/NotchPadCore/**` 或 `Tests/**` → 自动走 `./scripts/verify.sh --fast`（跳过 `./build.sh`）。
- 改动 `Sources/NotchPad/**`、`build.sh` 或资源 → 自动走完整 `./scripts/verify.sh`（覆盖 SPM 与单模块 `swiftc` 双构建模式）。

## 2. 视觉必检协议（UI / Theme 改动）

当 `flags.visual_inspect_required === true`：

```sh
python3 scripts/verify-loop.py --mode full --snapshot /tmp/notchpad-snap
```

仅读取 `/tmp/notchpad-snap/last-run-shots.json` 中列出的本轮新生成 PNG 进行目视检查，**严禁**误读目录内残留的历史旧图。

## 3. 交卷前全量门禁与仓库红线

```sh
python3 scripts/verify-loop.py --mode full
```

- **双远程隔离**：所有推送与 PR 一律指向 `origin`（个人 fork），**严禁**推往 `upstream`。
- **本机排除文件红线**：不得将本地规范文档或草稿目录纳入 Git 跟踪（`lint-arch.py` 会强制拦截）。
- **止损**：任一步失败最多自修 **2–3 轮**；仍红带临时日志路径停手汇报，严禁删测试或添加无理由 `lint-allow` / `swiftlint:disable`。
