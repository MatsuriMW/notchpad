#!/usr/bin/env python3
"""Diff-routed verification runner for NotchPad with atomic timed steps."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

DEFAULT_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BRANCHES = {"main", "master"}
VISUAL_EXACT_FILES = {
    "Sources/NotchPad/Infrastructure/Theme.swift",
    "Sources/NotchPad/Infrastructure/L10n.swift",
    "Sources/NotchPad/App/NotchController.swift",
    "Sources/NotchPad/App/Snapshot.swift",
}

ANSI_OSC_RE = re.compile(r"\x1b\]8;;.*?(?:\x1b\\|\x07)")
ANSI_CSI_RE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
SWIFT_DIAG_RE = re.compile(r"(?:^|\s)\S+:\d+(?::\d+)?:\s*error:\s+")
LINT_VIOLATION_RE = re.compile(r"^\[[a-z0-9-]+\]\s+\S+:\d+:")
NOISY_WRAPPER_RE = re.compile(
    r"^(?:error:\s*(?:SwiftCompile\b|Build failed\b|fatalError\b|emit-module\b)|Failed frontend command:)",
    re.IGNORECASE,
)


def strip_ansi(text: str) -> str:
    return ANSI_CSI_RE.sub("", ANSI_OSC_RE.sub("", text))


def extract_top_errors(text: str, limit: int = 5) -> list[str]:
    """Return high-signal diagnostic lines, skipping noisy build wrappers and ANSI codes."""
    cleaned_lines = [strip_ansi(line).strip() for line in str(text or "").splitlines()]
    cleaned_lines = [line for line in cleaned_lines if line]

    high_signal: list[str] = []
    fallback: list[str] = []
    seen: set[str] = set()

    def push(bucket: list[str], line: str) -> None:
        snippet = line[:240]
        if snippet not in seen:
            seen.add(snippet)
            bucket.append(snippet)

    for line in cleaned_lines:
        if NOISY_WRAPPER_RE.match(line):
            continue
        low = line.lower()
        if (
            SWIFT_DIAG_RE.search(line)
            or LINT_VIOLATION_RE.match(line)
            or ("test case" in low and "failed" in low)
            or line.startswith(("FAIL:", "ERROR:", "AssertionError"))
            or ("xctest" in low and "failed" in low)
            or "xctassert" in low
            or "xctfail" in low
        ):
            push(high_signal, line)
            continue
        if low.startswith(("fail", "error", "traceback")) or "error:" in low or "violation" in low:
            push(fallback, line)

    results = (high_signal + fallback)[:limit]
    if not results and cleaned_lines:
        return [cleaned_lines[-1][:240]]
    return results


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
    worktree_files: list[str] | None = None,
    mode: str = "fast",
    has_staged: bool = False,
    snapshot_dir: str | None = None,
    lang: str = "zh",
    snapshot_transparent: bool = False,
    branch: str | None = None,
    has_worktree_changes: bool = False,
) -> dict[str, object]:
    normalized = sorted({normalize_rel_path(f) for f in changed_files if normalize_rel_path(f)})
    bundle_scope = (
        set(normalized)
        if worktree_files is None
        else {normalize_rel_path(f) for f in worktree_files if normalize_rel_path(f)}
    )
    flags = {
        "visual_inspect_required": False,
        "dual_build_required": False,
        "fallback_used": False,
        "dirty_on_default_branch": bool(branch in DEFAULT_BRANCHES and has_worktree_changes),
    }

    needs_swift_test = False
    needs_bundle_build = False
    needs_script_tests = False
    needs_lint_arch = False
    matched_sources: set[str] = set()

    for rel in normalized:
        if rel.startswith(("Sources/NotchPadCore/", "Tests/")):
            needs_swift_test = True
            needs_lint_arch = True
            matched_sources.add(rel)
        elif (
            rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/", "Sources/NotchPad/Backends/Demo/"))
            or rel in VISUAL_EXACT_FILES
            or rel.startswith("Resources/presets/")
        ):
            needs_swift_test = True
            needs_lint_arch = True
            flags["visual_inspect_required"] = True
            flags["dual_build_required"] = True
            if rel.startswith("Resources/") and rel in bundle_scope:
                needs_bundle_build = True
            matched_sources.add(rel)
        elif rel.startswith("Sources/NotchPad/"):
            needs_swift_test = True
            needs_lint_arch = True
            flags["dual_build_required"] = True
            matched_sources.add(rel)
        elif rel in {"build.sh", "Info.plist", "Package.swift"} or rel.startswith("Resources/"):
            needs_swift_test = True
            needs_lint_arch = True
            if rel in bundle_scope:
                needs_bundle_build = True
            flags["dual_build_required"] = True
            matched_sources.add(rel)

        if (rel.startswith("scripts/") and rel.endswith(".py")) or rel == "scripts/verify.sh":
            needs_script_tests = True
            needs_lint_arch = True
        elif rel.startswith(("docs/", ".agents/")) or rel in {"README.md", "README.en.md"}:
            needs_lint_arch = True

    unmapped_sources = [rel for rel in normalized if rel.startswith("Sources/") and rel not in matched_sources]
    if mode == "fast" and unmapped_sources:
        flags["fallback_used"] = True
        needs_swift_test = True
        needs_lint_arch = True

    if mode in {"full", "release"}:
        run_script_tests = True
        run_lint_arch = True
        run_swift_test = True
        run_swift_build = True
        run_build_app = mode == "full"
        run_build_release = mode == "release"
        run_release_check = mode == "release"
        run_snapshot = bool(snapshot_dir)
    else:
        run_script_tests = needs_script_tests or needs_swift_test
        run_lint_arch = needs_lint_arch or needs_swift_test
        run_swift_test = needs_swift_test
        run_build_app = needs_bundle_build or bool(snapshot_dir)
        run_build_release = False
        run_release_check = False
        run_swift_build = flags["dual_build_required"] and not run_build_app
        run_snapshot = bool(snapshot_dir)

    steps: list[dict[str, object]] = []
    if run_script_tests:
        steps.append(_make_step("test-lint-arch", "python3 scripts/test-lint-arch.py", ["python3", "scripts/test-lint-arch.py"]))
        steps.append(_make_step("test-verify-loop", "python3 scripts/test-verify-loop.py", ["python3", "scripts/test-verify-loop.py"]))
    if run_lint_arch:
        steps.append(_make_step("lint-arch", "python3 scripts/lint-arch.py", ["python3", "scripts/lint-arch.py"]))
    if run_swift_test:
        steps.append(_make_step("swift-test", "swift test", ["swift", "test"], strip_git_env=True))
    if run_swift_build:
        steps.append(_make_step("swift-build", "swift build", ["swift", "build"], strip_git_env=True))
    if run_build_app:
        steps.append(
            _make_step(
                "build-app",
                "./build.sh + bundle check",
                [
                    "/bin/zsh",
                    "-c",
                    "./build.sh && test -x build/NotchPad.app/Contents/MacOS/NotchPad && test -f build/NotchPad.app/Contents/Resources/LICENSE",
                ],
                strip_git_env=True,
            )
        )
    if run_build_release:
        steps.append(
            _make_step(
                "build-release",
                "./build.sh --release",
                ["./build.sh", "--release"],
                strip_git_env=True,
            )
        )
    if run_release_check:
        steps.append(
            _make_step(
                "release-artifact-check",
                "python3 scripts/verify-loop.py --check-release-artifacts",
                ["python3", "scripts/verify-loop.py", "--check-release-artifacts"],
                strip_git_env=True,
            )
        )
    if run_snapshot and snapshot_dir:
        snap_cmd = ["./scripts/verify.sh", "--snapshot-only", "--snapshot", snapshot_dir, "--lang", lang]
        if snapshot_transparent:
            snap_cmd.append("--snapshot-transparent")
        steps.append(_make_step("snapshot", " ".join(snap_cmd), snap_cmd, strip_git_env=True))

    if mode in {"full", "release"}:
        steps.append(
            _make_step("git-diff-check", "git diff --check", ["git", "-c", "core.quotepath=false", "diff", "--no-ext-diff", "--check"])
        )
        if has_staged:
            steps.append(
                _make_step(
                    "check-staged-files",
                    "python3 scripts/check-staged-files.py",
                    ["python3", "scripts/check-staged-files.py"],
                )
            )
            steps.append(
                _make_step(
                    "git-diff-cached-check",
                    "git diff --cached --check",
                    ["git", "-c", "core.quotepath=false", "diff", "--cached", "--no-ext-diff", "--check"],
                )
            )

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


def collect_git_changes(
    root: Path,
    base_override: str | None,
    *,
    worktree_only: bool = False,
) -> dict[str, object]:
    branch_res = _run_git(root, ["rev-parse", "--abbrev-ref", "HEAD"])
    branch = branch_res.stdout.strip() if branch_res.returncode == 0 else "unknown"

    status_res = _run_git(root, ["status", "--porcelain=v1", "-uall"])
    if status_res.returncode != 0:
        raise RuntimeError(f"git status failed: {(status_res.stderr or status_res.stdout).strip()}")
    status = parse_status_porcelain(status_res.stdout)
    worktree_files: list[str] = []
    if status["has_changes"]:
        diff_res = _run_git(root, ["diff", "--no-ext-diff", "--name-only", "HEAD"])
        diff_files = (
            [normalize_rel_path(line) for line in diff_res.stdout.splitlines() if normalize_rel_path(line)]
            if diff_res.returncode == 0
            else []
        )
        worktree_files = sorted(set(diff_files) | set(status["untracked"]) | set(status["changed"]))  # type: ignore[arg-type]

    base = base_override or "main"
    include_branch_diff = not worktree_only and (bool(base_override) or branch not in DEFAULT_BRANCHES)
    branch_files: list[str] = []
    branch_diff_used = False
    if include_branch_diff:
        diff_res = _run_git(root, ["diff", "--no-ext-diff", "--name-only", f"{base}...HEAD"])
        if diff_res.returncode == 0:
            branch_files = sorted({normalize_rel_path(line) for line in diff_res.stdout.splitlines() if normalize_rel_path(line)})
            branch_diff_used = True
        elif not status["has_changes"]:
            raise RuntimeError(f"git diff {base}...HEAD failed: {(diff_res.stderr or diff_res.stdout).strip()}")

    changed = sorted(set(branch_files) | set(worktree_files))
    if branch_diff_used and status["has_changes"]:
        diff_base = f"{base}...HEAD+worktree"
    elif branch_diff_used:
        diff_base = f"{base}...HEAD"
    elif status["has_changes"]:
        diff_base = "HEAD+worktree"
    elif worktree_only:
        diff_base = "worktree-only"
    else:
        diff_base = f"{base}...HEAD"

    return {
        "branch": branch,
        "diffBase": diff_base,
        "hasWorktreeChanges": bool(status["has_changes"]),
        "hasStaged": bool(status["has_staged"]),
        "changedFiles": changed,
        "worktreeFiles": worktree_files,
    }


def verify_release_artifacts(
    root: Path,
    *,
    lipo_runner=None,
) -> tuple[bool, list[str], dict[str, object]]:
    """Validate built universal NotchPad.app and dist/NotchPad-<version>.zip integrity."""
    errors: list[str] = []
    info: dict[str, object] = {}

    root_plist_path = root / "Info.plist"
    if not root_plist_path.is_file():
        return False, [f"missing root Info.plist: {root_plist_path}"], info

    try:
        root_plist = plistlib.loads(root_plist_path.read_bytes())
    except Exception as exc:
        return False, [f"failed to parse root Info.plist: {exc}"], info

    version = str(root_plist.get("CFBundleShortVersionString") or "").strip()
    build_number = str(root_plist.get("CFBundleVersion") or "").strip()
    if not version or not build_number:
        return False, ["root Info.plist missing CFBundleShortVersionString or CFBundleVersion"], info
    info["version"] = version
    info["build"] = build_number

    app_dir = root / "build" / "NotchPad.app"
    app_plist_path = app_dir / "Contents" / "Info.plist"
    if not app_plist_path.is_file():
        errors.append(f"missing bundle Info.plist: {app_plist_path}")
    else:
        try:
            app_plist = plistlib.loads(app_plist_path.read_bytes())
            app_ver = str(app_plist.get("CFBundleShortVersionString") or "").strip()
            app_build = str(app_plist.get("CFBundleVersion") or "").strip()
            if app_ver != version or app_build != build_number:
                errors.append(
                    f"bundle Info.plist mismatch: expected {version} ({build_number}), got {app_ver} ({app_build})"
                )
        except Exception as exc:
            errors.append(f"failed to parse bundle Info.plist: {exc}")

    binary_path = app_dir / "Contents" / "MacOS" / "NotchPad"
    if not binary_path.is_file():
        errors.append(f"missing executable: {binary_path}")
    elif not os.access(binary_path, os.X_OK):
        errors.append(f"binary is not executable: {binary_path}")
    else:
        runner = lipo_runner or (
            lambda p: subprocess.run(
                ["lipo", "-info", str(p)],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                check=False,
            )
        )
        res = runner(binary_path)
        lipo_out = ((res.stdout or "") + " " + (res.stderr or "")).strip()
        info["lipo"] = lipo_out
        if res.returncode != 0:
            errors.append(f"lipo -info failed ({res.returncode}): {lipo_out}")
        else:
            arches = set(lipo_out.rsplit(":", 1)[-1].split())
            missing_arches = sorted({"arm64", "x86_64"} - arches)
            if missing_arches:
                errors.append(f"universal binary missing architecture(s): {', '.join(missing_arches)} (got: {lipo_out})")

    license_path = app_dir / "Contents" / "Resources" / "LICENSE"
    if not license_path.is_file() or license_path.stat().st_size == 0:
        errors.append(f"missing or empty bundle LICENSE: {license_path}")

    zip_path = root / "dist" / f"NotchPad-{version}.zip"
    info["zipPath"] = str(zip_path)
    if not zip_path.is_file():
        errors.append(f"missing release archive: {zip_path}")
    else:
        try:
            with zipfile.ZipFile(zip_path, "r") as zf:
                names = zf.namelist()
                info["zipEntries"] = len(names)
                for required in (
                    "NotchPad.app/Contents/Resources/LICENSE",
                    "NotchPad.app/Contents/MacOS/NotchPad",
                ):
                    if required not in names:
                        errors.append(f"release archive missing required entry: {required}")
                junk = [
                    name
                    for name in names
                    if Path(name).name.startswith("._") or "__MACOSX" in Path(name).parts
                ]
                if junk:
                    errors.append(f"release archive contains macOS metadata file(s): {', '.join(junk[:5])}")
        except zipfile.BadZipFile as exc:
            errors.append(f"corrupt release archive {zip_path}: {exc}")

    return len(errors) == 0, errors, info


def prune_old_verify_dirs(base_dir: Path, keep: int = 10) -> int:
    """Keep only the newest `keep` notchpad-verify-* directories under `base_dir`."""
    try:
        candidates = sorted(
            (p for p in base_dir.glob("notchpad-verify-*") if p.is_dir()),
            key=lambda p: p.stat().st_mtime_ns,
            reverse=True,
        )
    except OSError:
        return 0
    removed = 0
    for old_dir in candidates[max(keep, 0):]:
        try:
            shutil.rmtree(old_dir)
            removed += 1
        except OSError:
            continue
    return removed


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
    shot_passed = any(
        item.get("id") == "snapshot" and item.get("status") == "PASS"
        for item in step_results
    )
    if not shot_passed:
        return None
    after_mtime_ns = _manifest_mtime_ns(snapshot_dir)
    if after_mtime_ns is None or after_mtime_ns == before_mtime_ns:
        return None
    return _read_shot_manifest(snapshot_dir)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Diff-routed verification runner for NotchPad.")
    parser.add_argument("--mode", choices=("fast", "full", "release"), default="fast")
    parser.add_argument("--base", default=None)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--worktree-only", action="store_true")
    parser.add_argument("--snapshot", default=None)
    parser.add_argument("--lang", choices=("zh", "en", "both"), default="zh")
    parser.add_argument("--snapshot-transparent", action="store_true")
    parser.add_argument("--check-release-artifacts", action="store_true")
    opts = parser.parse_args(argv)

    if opts.check_release_artifacts:
        ok, errors, info = verify_release_artifacts(DEFAULT_ROOT)
        if opts.json:
            print(json.dumps({"ok": ok, "errors": errors, **info}, ensure_ascii=False, indent=2))
        elif ok:
            print(
                f"✓ release artifacts OK: NotchPad {info.get('version')} ({info.get('build')}) "
                f"| {info.get('zipPath')} ({info.get('zipEntries')} entries) | {info.get('lipo')}"
            )
        else:
            print("✗ release artifact check failed:", file=sys.stderr)
            for err in errors:
                print(f"  - {err}", file=sys.stderr)
        return 0 if ok else 1

    git_info = collect_git_changes(DEFAULT_ROOT, opts.base, worktree_only=opts.worktree_only)
    plan = plan_verification(
        changed_files=git_info["changedFiles"],  # type: ignore[arg-type]
        worktree_files=git_info["worktreeFiles"],  # type: ignore[arg-type]
        mode=opts.mode,
        has_staged=bool(git_info["hasStaged"]),
        snapshot_dir=opts.snapshot,
        lang=opts.lang,
        snapshot_transparent=opts.snapshot_transparent,
        branch=str(git_info["branch"]),
        has_worktree_changes=bool(git_info["hasWorktreeChanges"]),
    )

    if opts.dry_run:
        payload = {
            "repo": "notchpad",
            "dryRun": True,
            "branch": git_info["branch"],
            "diffBase": git_info["diffBase"],
            "changedFiles": git_info["changedFiles"],
            **plan,
        }
        if opts.json:
            print(json.dumps(payload, ensure_ascii=False, indent=2))
        else:
            print(f"DRY-RUN notchpad ({opts.mode}) branch={git_info['branch']} diffBase={git_info['diffBase']} files={len(git_info['changedFiles'])}")  # type: ignore[arg-type]
            if plan["flags"]["dirty_on_default_branch"]:  # type: ignore[index]
                print(f"WARN: working tree has uncommitted changes on '{git_info['branch']}' — switch to a feature branch before committing.")
            for step in plan["steps"]:  # type: ignore[attr-defined]
                tag = f"SKIP ({step['skipReason']})" if step["skipReason"] else "PLAN"
                print(f"  [{tag}] {step['id']}: {step['label']}")
        return 0

    tmp_root = Path(tempfile.gettempdir())
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H-%M-%SZ")
    log_dir = tmp_root / f"notchpad-verify-{stamp}-{os.getpid()}"
    log_dir.mkdir(parents=True, exist_ok=True)
    prune_old_verify_dirs(tmp_root, keep=10)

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
                "topErrors": [],
                "firstError": None,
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
                "topErrors": [],
                "firstError": None,
            })
            continue

        log_path = log_dir / f"{idx:02d}-{step['id']}.log"
        env = _strip_git_env(dict(os.environ)) if step["stripGitEnv"] else dict(os.environ)
        if not opts.json:
            print(f"  [RUN ] {str(step['id']).ljust(22)} {step['label']}…", flush=True)
        started = time.monotonic()
        try:
            res = subprocess.run(
                step["cmd"],
                cwd=DEFAULT_ROOT,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=600,
                check=False,
            )
            combined = res.stdout or ""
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
        if not opts.json:
            tag = "PASS" if ok else "FAIL"
            print(f"  [{tag}] {str(step['id']).ljust(22)} {duration_ms / 1000:.2f}s", flush=True)
        top_errors = [] if ok else extract_top_errors(combined, limit=5)
        step_results.append({
            "id": step["id"],
            "label": step["label"],
            "status": "PASS" if ok else "FAIL",
            "durationMs": duration_ms,
            "exitCode": exit_code,
            "logPath": str(log_path),
            "topErrors": top_errors,
            "firstError": top_errors[0] if top_errors else None,
        })
        if not ok:
            failed = True

    shot_manifest = _read_fresh_shot_manifest(opts.snapshot, step_results, manifest_mtime_before)
    total_duration_ms = sum(int(item.get("durationMs") or 0) for item in step_results)
    summary = {
        "repo": "notchpad",
        "ok": not failed,
        "mode": opts.mode,
        "platform": sys.platform,
        "branch": git_info["branch"],
        "diffBase": git_info["diffBase"],
        "changedFiles": git_info["changedFiles"],
        "flags": plan["flags"],
        "logDir": str(log_dir),
        "steps": step_results,
        "metrics": {"totalDurationMs": total_duration_ms},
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
        print(f"Branch: {git_info['branch']} | Diff base: {git_info['diffBase']} ({len(git_info['changedFiles'])} file(s))")  # type: ignore[arg-type]
        if plan["flags"]["dirty_on_default_branch"]:  # type: ignore[index]
            print(f"WARN: uncommitted changes on '{git_info['branch']}' — create/checkout a feature branch before committing.")
        for item in step_results:
            extra = f"({item['reason']})" if item["status"] == "SKIP" else f"{item['durationMs'] / 1000:.2f}s -> {item['logPath']}"  # type: ignore[operator]
            print(f"  [{item['status']}] {str(item['id']).ljust(22)} {item['label']}  {extra}")
            for err in (item.get("topErrors") or [])[:3]:  # type: ignore[union-attr]
                print(f"         error: {err}")
        if shot_manifest:
            print(f"Shots written ({len(shot_manifest['shots'])}): {summary['shotsManifestPath']}")  # type: ignore[arg-type]
            for shot in shot_manifest["shots"]:  # type: ignore[attr-defined]
                print(f"  - {shot['path']} ({shot['bytes']} B)")
        if plan["flags"]["visual_inspect_required"] and not opts.snapshot:  # type: ignore[index]
            print("HINT: visual_inspect_required=true -> run python3 scripts/verify-loop.py --mode full --snapshot /tmp/notchpad-snap --lang both")
        print(f"Metrics: totalDurationMs={total_duration_ms}")
        print(f"Summary: {summary_path}")

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
