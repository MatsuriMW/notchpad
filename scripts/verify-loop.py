#!/usr/bin/env python3
"""Lightweight diff-routed verification runner for NotchPad."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

DEFAULT_ROOT = Path(__file__).resolve().parent.parent


def normalize_rel_path(file_path: str) -> str:
    text = str(file_path or "").replace("\\", "/").strip()
    while text.startswith("./"):
        text = text[2:]
    while "//" in text:
        text = text.replace("//", "/")
    return text


def parse_status_porcelain(stdout: str) -> dict[str, object]:
    changed: list[str] = []
    untracked: list[str] = []
    has_staged = False

    for raw_line in str(stdout or "").splitlines():
        if len(raw_line) < 4:
            continue
        x = raw_line[0]
        y = raw_line[1]
        file_part = raw_line[3:]
        if " -> " in file_part:
            file_part = file_part.split(" -> ", 1)[1]
        rel = normalize_rel_path(file_part)
        if not rel:
            continue
        changed.append(rel)
        if x not in {" ", "?"}:
            has_staged = True
        if x == "?" and y == "?":
            untracked.append(rel)

    return {
        "has_changes": bool(changed),
        "has_staged": has_staged,
        "changed": sorted(set(changed)),
        "untracked": sorted(set(untracked)),
    }


def _make_step(
    step_id: str,
    label: str,
    cmd: list[str],
    *,
    skip_reason: str | None = None,
    strip_git_env: bool = False,
) -> dict[str, object]:
    return {
        "id": step_id,
        "label": label,
        "cmd": cmd,
        "skipReason": skip_reason,
        "stripGitEnv": strip_git_env,
    }


def plan_verification(
    *,
    changed_files: list[str],
    mode: str = "fast",
    has_staged: bool = False,
    snapshot_dir: str | None = None,
) -> dict[str, object]:
    normalized = sorted({normalize_rel_path(f) for f in changed_files if normalize_rel_path(f)})
    flags = {
        "visual_inspect_required": False,
        "dual_build_required": False,
        "fallback_used": False,
    }

    needs_core_fast = False
    needs_full_verify = False
    needs_script_tests = False
    needs_lint_arch = False
    matched_sources: set[str] = set()

    for rel in normalized:
        if rel.startswith(("Sources/NotchPadCore/", "Tests/")):
            needs_core_fast = True
            matched_sources.add(rel)
        elif rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")) or rel == "Sources/NotchPad/Infrastructure/Theme.swift" or rel.startswith("Resources/presets/"):
            needs_full_verify = True
            flags["visual_inspect_required"] = True
            flags["dual_build_required"] = True
            matched_sources.add(rel)
        elif rel.startswith("Sources/NotchPad/") or rel in {"build.sh", "Info.plist", "Package.swift"} or rel.startswith("Resources/"):
            needs_full_verify = True
            flags["dual_build_required"] = True
            matched_sources.add(rel)

        if (rel.startswith("scripts/") and rel.endswith(".py")) or rel == "scripts/verify.sh":
            needs_script_tests = True
            needs_lint_arch = True
        elif rel.startswith(("docs/", ".agents/")) or rel in {"README.md", "README.en.md"}:
            needs_lint_arch = True

    unmapped_sources = [rel for rel in normalized if rel.startswith("Sources/") and rel not in matched_sources]
    if mode == "fast" and unmapped_sources and not needs_core_fast and not needs_full_verify:
        flags["fallback_used"] = True
        needs_core_fast = True

    steps: list[dict[str, object]] = []
    if mode == "full":
        verify_cmd = ["./scripts/verify.sh"]
        if snapshot_dir:
            verify_cmd.extend(["--snapshot", snapshot_dir])
        steps.extend([
            _make_step("verify-sh", " ".join(verify_cmd), verify_cmd, strip_git_env=True),
            _make_step("git-diff-check", "git diff --check", ["git", "-c", "core.quotepath=false", "diff", "--no-ext-diff", "--check"]),
        ])
        if has_staged:
            steps.append(
                _make_step(
                    "git-diff-cached-check",
                    "git diff --cached --check",
                    ["git", "-c", "core.quotepath=false", "diff", "--cached", "--no-ext-diff", "--check"],
                )
            )
    else:
        if needs_full_verify:
            verify_cmd = ["./scripts/verify.sh"]
            if snapshot_dir:
                verify_cmd.extend(["--snapshot", snapshot_dir])
            steps.append(_make_step("verify-sh", " ".join(verify_cmd), verify_cmd, strip_git_env=True))
        elif needs_core_fast:
            steps.append(_make_step("verify-fast", "./scripts/verify.sh --fast", ["./scripts/verify.sh", "--fast"], strip_git_env=True))
        else:
            if needs_script_tests:
                steps.extend([
                    _make_step("test-lint-arch", "python3 scripts/test-lint-arch.py", ["python3", "scripts/test-lint-arch.py"]),
                    _make_step("test-verify-loop", "python3 scripts/test-verify-loop.py", ["python3", "scripts/test-verify-loop.py"]),
                ])
            if needs_lint_arch:
                steps.append(_make_step("lint-arch", "python3 scripts/lint-arch.py", ["python3", "scripts/lint-arch.py"]))

        if not steps:
            reason = "no changed files detected" if not normalized else "no matching verification rules"
            steps.append(_make_step("no-changes", "no verification steps required", [], skip_reason=reason))

    return {
        "mode": mode,
        "steps": steps,
        "flags": flags,
        "unmappedSources": unmapped_sources,
    }


def _strip_git_env(env: dict[str, str]) -> dict[str, str]:
    return {k: v for k, v in env.items() if not k.startswith("GIT_")}


def _run_git(root: Path, args: list[str], timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-c", "core.quotepath=false", *args],
        cwd=root,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
        check=False,
    )


def collect_git_changes(root: Path, base_override: str | None) -> dict[str, object]:
    status_res = _run_git(root, ["status", "--porcelain=v1", "-uall"])
    if status_res.returncode != 0:
        raise RuntimeError(f"git status failed: {(status_res.stderr or status_res.stdout).strip()}")
    status = parse_status_porcelain(status_res.stdout)
    if status["has_changes"]:
        diff_res = _run_git(root, ["diff", "--no-ext-diff", "--name-only", "HEAD"])
        diff_files = [normalize_rel_path(line) for line in diff_res.stdout.splitlines() if normalize_rel_path(line)] if diff_res.returncode == 0 else []
        changed = sorted(set(diff_files) | set(status["untracked"]) | set(status["changed"]))  # type: ignore[arg-type]
        return {
            "diffBase": "HEAD+worktree",
            "hasStaged": bool(status["has_staged"]),
            "changedFiles": changed,
        }
    base = base_override or "main"
    diff_res = _run_git(root, ["diff", "--no-ext-diff", "--name-only", f"{base}...HEAD"])
    if diff_res.returncode != 0:
        raise RuntimeError(f"git diff {base}...HEAD failed: {(diff_res.stderr or diff_res.stdout).strip()}")
    changed = sorted({normalize_rel_path(line) for line in diff_res.stdout.splitlines() if normalize_rel_path(line)})
    return {"diffBase": f"{base}...HEAD", "hasStaged": False, "changedFiles": changed}


def _extract_first_error(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    for line in lines:
        low = line.lower()
        if low.startswith(("fail", "error", "traceback", "assertionerror")) or "error:" in low or "violation" in low:
            return line[:220]
    return lines[-1][:220] if lines else ""


def _read_shot_manifest(snapshot_dir: str | None) -> dict[str, object] | None:
    if not snapshot_dir:
        return None
    manifest_path = Path(snapshot_dir) / "last-run-shots.json"
    if not manifest_path.is_file():
        return None
    try:
        return json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _manifest_mtime_ns(snapshot_dir: str | None) -> int | None:
    if not snapshot_dir:
        return None
    manifest_path = Path(snapshot_dir) / "last-run-shots.json"
    if not manifest_path.is_file():
        return None
    try:
        return manifest_path.stat().st_mtime_ns
    except OSError:
        return None


def _read_fresh_shot_manifest(
    snapshot_dir: str | None,
    step_results: list[dict[str, object]],
    before_mtime_ns: int | None,
) -> dict[str, object] | None:
    if not snapshot_dir:
        return None
    verify_passed = any(item.get("id") == "verify-sh" and item.get("status") == "PASS" for item in step_results)
    if not verify_passed:
        return None
    after_mtime_ns = _manifest_mtime_ns(snapshot_dir)
    if after_mtime_ns is None or after_mtime_ns == before_mtime_ns:
        return None
    return _read_shot_manifest(snapshot_dir)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Diff-routed verification runner for NotchPad.")
    parser.add_argument("--mode", choices=("fast", "full"), default="fast")
    parser.add_argument("--base", default=None)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--snapshot", default=None)
    opts = parser.parse_args(argv)

    git_info = collect_git_changes(DEFAULT_ROOT, opts.base)
    plan = plan_verification(
        changed_files=git_info["changedFiles"],  # type: ignore[arg-type]
        mode=opts.mode,
        has_staged=bool(git_info["hasStaged"]),
        snapshot_dir=opts.snapshot,
    )

    if opts.dry_run:
        payload = {
            "repo": "notchpad",
            "dryRun": True,
            "diffBase": git_info["diffBase"],
            "changedFiles": git_info["changedFiles"],
            **plan,
        }
        if opts.json:
            print(json.dumps(payload, ensure_ascii=False, indent=2))
        else:
            print(f"DRY-RUN notchpad ({opts.mode}) diffBase={git_info['diffBase']} files={len(git_info['changedFiles'])}")  # type: ignore[arg-type]
            for step in plan["steps"]:  # type: ignore[attr-defined]
                tag = f"SKIP ({step['skipReason']})" if step["skipReason"] else "PLAN"
                print(f"  [{tag}] {step['id']}: {step['label']}")
        return 0

    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H-%M-%SZ")
    log_dir = Path(tempfile.gettempdir()) / f"notchpad-verify-{stamp}-{os.getpid()}"
    log_dir.mkdir(parents=True, exist_ok=True)

    step_results: list[dict[str, object]] = []
    failed = False
    manifest_mtime_before = _manifest_mtime_ns(opts.snapshot)

    for idx, step in enumerate(plan["steps"], start=1):  # type: ignore[arg-type]
        if step["skipReason"]:
            step_results.append({
                "id": step["id"],
                "label": step["label"],
                "status": "SKIP",
                "durationMs": 0,
                "exitCode": 0,
                "reason": step["skipReason"],
                "logPath": None,
            })
            continue
        if failed:
            step_results.append({
                "id": step["id"],
                "label": step["label"],
                "status": "SKIP",
                "durationMs": 0,
                "exitCode": None,
                "reason": "previous step failed",
                "logPath": None,
            })
            continue

        log_path = log_dir / f"{idx:02d}-{step['id']}.log"
        env = _strip_git_env(dict(os.environ)) if step["stripGitEnv"] else dict(os.environ)
        started = time.monotonic()
        try:
            res = subprocess.run(
                step["cmd"],
                cwd=DEFAULT_ROOT,
                env=env,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=600,
                check=False,
            )
            combined = "\n".join(part for part in (res.stdout, res.stderr) if part)
            exit_code = res.returncode
        except subprocess.TimeoutExpired as exc:
            combined = f"Timed out after {exc.timeout}s"
            exit_code = 124
        except OSError as exc:
            combined = str(exc)
            exit_code = 127
        duration_ms = int((time.monotonic() - started) * 1000)
        log_path.write_text(combined, encoding="utf-8")

        ok = exit_code == 0
        step_results.append({
            "id": step["id"],
            "label": step["label"],
            "status": "PASS" if ok else "FAIL",
            "durationMs": duration_ms,
            "exitCode": exit_code,
            "logPath": str(log_path),
            "firstError": None if ok else _extract_first_error(combined),
        })
        if not ok:
            failed = True

    shot_manifest = _read_fresh_shot_manifest(opts.snapshot, step_results, manifest_mtime_before)
    summary = {
        "repo": "notchpad",
        "ok": not failed,
        "mode": opts.mode,
        "platform": sys.platform,
        "diffBase": git_info["diffBase"],
        "changedFiles": git_info["changedFiles"],
        "flags": plan["flags"],
        "logDir": str(log_dir),
        "steps": step_results,
        "shots": shot_manifest["shots"] if shot_manifest else [],
        "shotsManifestPath": str(Path(opts.snapshot) / "last-run-shots.json") if shot_manifest and opts.snapshot else None,
    }
    summary_path = log_dir / "summary.json"
    summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    if opts.json:
        print(json.dumps({**summary, "summaryPath": str(summary_path)}, ensure_ascii=False, indent=2))
    else:
        status_tag = "PASS" if summary["ok"] else "FAIL"
        print(f"\n=== notchpad verify ({opts.mode}) [{status_tag}] ===")
        print(f"Diff base: {git_info['diffBase']} ({len(git_info['changedFiles'])} file(s))")  # type: ignore[arg-type]
        for item in step_results:
            extra = f"({item['reason']})" if item["status"] == "SKIP" else f"{item['durationMs'] / 1000:.2f}s -> {item['logPath']}"  # type: ignore[operator]
            print(f"  [{item['status']}] {str(item['id']).ljust(22)} {item['label']}  {extra}")
            if item.get("firstError"):
                print(f"         first error: {item['firstError']}")
        if shot_manifest:
            print(f"Shots written ({len(shot_manifest['shots'])}): {summary['shotsManifestPath']}")  # type: ignore[arg-type]
            for shot in shot_manifest["shots"]:  # type: ignore[attr-defined]
                print(f"  - {shot['path']} ({shot['bytes']} B)")
        if plan["flags"]["visual_inspect_required"] and not opts.snapshot:  # type: ignore[index]
            print("HINT: visual_inspect_required=true -> run ./scripts/verify.sh --snapshot /tmp/notchpad-snap and inspect only PNGs listed in last-run-shots.json.")
        print(f"Summary: {summary_path}")

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
