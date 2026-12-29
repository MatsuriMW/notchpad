#!/usr/bin/env python3
"""Unit tests for scripts/verify-loop.py."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

SCRIPT_PATH = Path(__file__).resolve().parent / "verify-loop.py"
SPEC = importlib.util.spec_from_file_location("verify_loop", SCRIPT_PATH)
assert SPEC and SPEC.loader
verify_loop = importlib.util.module_from_spec(SPEC)
sys.modules["verify_loop"] = verify_loop
SPEC.loader.exec_module(verify_loop)


class VerifyLoopTests(unittest.TestCase):
    def test_parse_status_porcelain(self) -> None:
        parsed = verify_loop.parse_status_porcelain(
            "\n".join([
                " M Sources/NotchPad/Infrastructure/Theme.swift",
                "M  scripts/verify.sh",
                "R  Sources/Old.swift -> Sources/New.swift",
                "?? scripts/verify-loop.py",
            ])
        )
        self.assertTrue(parsed["has_changes"])
        self.assertTrue(parsed["has_staged"])
        self.assertEqual(parsed["untracked"], ["scripts/verify-loop.py"])
        self.assertEqual(
            parsed["changed"],
            [
                "Sources/New.swift",
                "Sources/NotchPad/Infrastructure/Theme.swift",
                "scripts/verify-loop.py",
                "scripts/verify.sh",
            ],
        )

    def test_extract_top_errors_strips_ansi_and_skips_wrappers(self) -> None:
        sample = "\n".join([
            "error: SwiftCompile normal arm64 /tmp/Foo.swift failed with a nonzero exit code.",
            "/Users/dev/notchpad/Sources/Foo.swift:42:17: \x1b[1;31merror:\x1b[0m extra argument 'onOpenLink' in call",
            "error: Build failed",
            "error: fatalError",
            "\x1b]8;;https://example.com\x1b\\warning: unused\x1b]8;;\x1b\\",
        ])
        errors = verify_loop.extract_top_errors(sample)
        self.assertEqual(len(errors), 1)
        self.assertIn("Foo.swift:42:17: error: extra argument 'onOpenLink'", errors[0])
        self.assertNotIn("\x1b", errors[0])

    def test_core_and_ui_fast_mode_skip_bundle_build(self) -> None:
        core_plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPadCore/Theme/ThemeColorTone.swift"],
            mode="fast",
        )
        self.assertEqual(
            [s["id"] for s in core_plan["steps"]],
            ["test-lint-arch", "test-verify-loop", "lint-arch", "swift-test"],
        )
        self.assertFalse(core_plan["flags"]["visual_inspect_required"])

        ui_plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Features/Settings/SettingsView.swift"],
            mode="fast",
        )
        self.assertEqual(
            [s["id"] for s in ui_plan["steps"]],
            ["test-lint-arch", "test-verify-loop", "lint-arch", "swift-test", "swift-build"],
        )
        self.assertTrue(ui_plan["flags"]["visual_inspect_required"])
        self.assertTrue(ui_plan["flags"]["dual_build_required"])

    def test_build_sh_preset_and_explicit_snapshot_include_build_app(self) -> None:
        build_plan = verify_loop.plan_verification(changed_files=["build.sh"], mode="fast")
        self.assertIn("build-app", [s["id"] for s in build_plan["steps"]])

        preset_plan = verify_loop.plan_verification(changed_files=["Resources/presets/creator.zh.json"], mode="fast")
        self.assertIn("build-app", [s["id"] for s in preset_plan["steps"]])
        self.assertTrue(preset_plan["flags"]["visual_inspect_required"])

        snap_fast = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Features/Todo/TodoTabView.swift"],
            mode="fast",
            snapshot_dir="/tmp/snap",
            lang="both",
            snapshot_transparent=True,
        )
        step_ids = [s["id"] for s in snap_fast["steps"]]
        self.assertIn("build-app", step_ids)
        self.assertIn("snapshot", step_ids)
        snap_step = next(s for s in snap_fast["steps"] if s["id"] == "snapshot")
        self.assertIn("both", snap_step["cmd"])
        self.assertIn("--snapshot-transparent", snap_step["cmd"])

    def test_script_only_and_branch_warning(self) -> None:
        script_plan = verify_loop.plan_verification(
            changed_files=["scripts/verify-loop.py"],
            mode="fast",
            branch="main",
            has_worktree_changes=True,
        )
        self.assertEqual(
            [s["id"] for s in script_plan["steps"]],
            ["test-lint-arch", "test-verify-loop", "lint-arch"],
        )
        self.assertTrue(script_plan["flags"]["dirty_on_default_branch"])

        feature_plan = verify_loop.plan_verification(
            changed_files=["scripts/verify-loop.py"],
            mode="fast",
            branch="feat/something",
            has_worktree_changes=True,
        )
        self.assertFalse(feature_plan["flags"]["dirty_on_default_branch"])

    def test_full_mode_atomic_steps_and_staged_diff(self) -> None:
        plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Features/Todo/TodoTabView.swift"],
            mode="full",
            has_staged=True,
            snapshot_dir="/tmp/notchpad-snap",
            lang="en",
        )
        self.assertEqual(
            [s["id"] for s in plan["steps"]],
            ["test-lint-arch", "test-verify-loop", "lint-arch", "swift-test", "swift-build", "build-app", "snapshot", "git-diff-check", "check-staged-files", "git-diff-cached-check"],
        )

    def test_prune_old_verify_dirs_keeps_newest(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            for idx in range(5):
                d = base / f"notchpad-verify-run-{idx}"
                d.mkdir()
                ts = 1_700_000_000 + idx * 10
                os.utime(d, (ts, ts))
            removed = verify_loop.prune_old_verify_dirs(base, keep=2)
            self.assertEqual(removed, 3)
            remaining = sorted(p.name for p in base.iterdir())
            self.assertEqual(remaining, ["notchpad-verify-run-3", "notchpad-verify-run-4"])

    def test_read_fresh_shot_manifest_rejects_stale_or_unrun(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            snap_dir = Path(tmp)
            manifest_path = snap_dir / "last-run-shots.json"
            manifest_path.write_text(
                json.dumps({"generatedAt": "2026-01-01T00:00:00Z", "outDir": tmp, "shots": [{"name": "old", "path": "old.png", "bytes": 1}]}),
                encoding="utf-8",
            )
            before_ns = verify_loop._manifest_mtime_ns(tmp)
            self.assertIsNotNone(before_ns)

            self.assertIsNone(
                verify_loop._read_fresh_shot_manifest(tmp, [{"id": "swift-test", "status": "PASS"}], None)
            )
            self.assertIsNone(
                verify_loop._read_fresh_shot_manifest(tmp, [{"id": "snapshot", "status": "FAIL"}], before_ns)
            )
            self.assertIsNone(
                verify_loop._read_fresh_shot_manifest(tmp, [{"id": "snapshot", "status": "PASS"}], before_ns)
            )
            loaded = verify_loop._read_fresh_shot_manifest(tmp, [{"id": "snapshot", "status": "PASS"}], (before_ns or 0) - 1)
            self.assertIsNotNone(loaded)
            assert loaded is not None
            self.assertEqual(loaded["shots"][0]["name"], "old")

    def test_extract_top_errors_prioritizes_columnless_xctfail(self) -> None:
        sample = "\n".join([
            "error: generic fallback failure",
            "/Users/dev/notchpad/Tests/NotchPadTests/SampleTests.swift:42: error: -[NotchPadTests.SampleTests testFoo] : XCTFail failed - boom",
        ])
        errors = verify_loop.extract_top_errors(sample)
        self.assertEqual(len(errors), 2)
        self.assertIn("SampleTests.swift:42: error:", errors[0])
        self.assertIn("XCTFail failed - boom", errors[0])
        self.assertEqual(errors[1], "error: generic fallback failure")

    def test_visual_exact_files_and_mixed_unmapped_fallback(self) -> None:
        expected_visual_exact = {
            "Sources/NotchPad/Infrastructure/Theme.swift",
            "Sources/NotchPad/Infrastructure/L10n.swift",
            "Sources/NotchPad/App/NotchController.swift",
            "Sources/NotchPad/App/Snapshot.swift",
        }
        self.assertEqual(verify_loop.VISUAL_EXACT_FILES, expected_visual_exact)
        for visual_path in sorted(verify_loop.VISUAL_EXACT_FILES):
            plan = verify_loop.plan_verification(changed_files=[visual_path], mode="fast")
            self.assertTrue(plan["flags"]["visual_inspect_required"], visual_path)

        backend_plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Backends/GitHubStore.swift"],
            mode="fast",
        )
        self.assertFalse(backend_plan["flags"]["visual_inspect_required"])

        demo_plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Backends/Demo/DemoDiaryBackend.swift"],
            mode="fast",
        )
        self.assertTrue(demo_plan["flags"]["visual_inspect_required"])

        mixed_plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPadCore/Foo.swift", "Sources/NewTarget/Bar.swift"],
            mode="fast",
        )
        self.assertTrue(mixed_plan["flags"]["fallback_used"])
        self.assertEqual(mixed_plan["unmappedSources"], ["Sources/NewTarget/Bar.swift"])

    def test_verify_sh_ci_and_loop_gates_stay_in_sync(self) -> None:
        repo_root = Path(__file__).resolve().parent.parent
        verify_sh = (repo_root / "scripts" / "verify.sh").read_text(encoding="utf-8")
        ci_yml = (repo_root / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")

        self.assertTrue(verify_sh.endswith("\n"), "scripts/verify.sh must end with a newline")
        self.assertIn('rm -f "$SNAPSHOT_DIR/last-run-shots.json"', verify_sh)
        self.assertIn("./scripts/verify.sh", ci_yml)

        full_plan = verify_loop.plan_verification(changed_files=[], mode="full")
        step_cmd_text = "\n".join(" ".join(step["cmd"]) for step in full_plan["steps"])
        for token in (
            "scripts/test-lint-arch.py",
            "scripts/test-verify-loop.py",
            "scripts/lint-arch.py",
            "swift test",
            "swift build",
            "./build.sh",
            "build/NotchPad.app/Contents/MacOS/NotchPad",
            "build/NotchPad.app/Contents/Resources/LICENSE",
        ):
            self.assertIn(token, verify_sh)
            self.assertIn(token, step_cmd_text)

        verify_sh_scripts = set(re.findall(r"python3 (scripts/[A-Za-z0-9_.-]+\.py)", verify_sh))
        loop_full_scripts = set(re.findall(r"python3 (scripts/[A-Za-z0-9_.-]+\.py)", step_cmd_text))
        self.assertTrue(verify_sh_scripts)
        self.assertEqual(loop_full_scripts, verify_sh_scripts)

    def test_collect_git_changes_unions_branch_diff_and_worktree(self) -> None:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, env, clear=True):
            repo = Path(tmp)

            def git(*args: str) -> None:
                res = subprocess.run(
                    ["git", *args],
                    cwd=repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    check=False,
                )
                self.assertEqual(res.returncode, 0, f"git {' '.join(args)} failed: {res.stderr or res.stdout}")

            git("init", "-b", "main")
            git("config", "user.email", "test@example.com")
            git("config", "user.name", "Test")
            (repo / "README.md").write_text("base\n", encoding="utf-8")
            git("add", "README.md")
            git("commit", "-m", "base")

            git("checkout", "-b", "feat/x")
            core_file = repo / "Sources" / "NotchPadCore" / "A.swift"
            core_file.parent.mkdir(parents=True, exist_ok=True)
            core_file.write_text("public struct A {}\n", encoding="utf-8")
            git("add", "Sources/NotchPadCore/A.swift")
            git("commit", "-m", "add A")

            (repo / "README.md").write_text("dirty\n", encoding="utf-8")

            union_info = verify_loop.collect_git_changes(repo, None)
            self.assertEqual(union_info["diffBase"], "main...HEAD+worktree")
            self.assertTrue(union_info["hasWorktreeChanges"])
            self.assertEqual(union_info["changedFiles"], ["README.md", "Sources/NotchPadCore/A.swift"])

            wt_info = verify_loop.collect_git_changes(repo, None, worktree_only=True)
            self.assertEqual(wt_info["diffBase"], "HEAD+worktree")
            self.assertEqual(wt_info["changedFiles"], ["README.md"])

    def test_nightly_fuzz_workflow_rejects_integer_overflow(self) -> None:
        workflow_path = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "nightly-fuzz.yml"
        workflow_text = workflow_path.read_text(encoding="utf-8")
        marker = '        run: |\n'
        self.assertIn(marker, workflow_text)
        raw_block = workflow_text.split(marker, 1)[1]
        lines = []
        for line in raw_block.splitlines():
            if not line.startswith("          "):
                break
            stripped = line[10:]
            if stripped.startswith('echo "Running CoreParsersAndPolicyFuzzTests'):
                break
            lines.append(stripped)
        validation_script = "\n".join(lines) + "\n"
        self.assertIn("UInt64.max", validation_script)
        self.assertIn("Int.max", validation_script)

        cases = [
            ("", "", 0, ""),
            ("0", "1", 0, ""),
            ("18446744073709551615", "9223372036854775807", 0, ""),
            ("00000000000000000000018446744073709551615", "0000000000000000000009223372036854775807", 0, ""),
            ("18446744073709551616", "400", 1, "exceeds UInt64.max"),
            ("9" * 5000, "400", 1, "exceeds UInt64.max"),
            ("42", "9223372036854775808", 1, "exceeds Int.max"),
            ("42", "9" * 5000, 1, "exceeds Int.max"),
            ("42", "0", 1, "expected positive integer"),
            ("-1", "400", 1, "expected non-negative integer"),
            ("abc", "400", 1, "expected non-negative integer"),
        ]
        for seed, iters, expected_code, expected_stderr in cases:
            env = dict(os.environ)
            env["INPUT_SEED"] = seed
            env["INPUT_ITERS"] = iters
            res = subprocess.run(
                ["bash", "-c", validation_script],
                env=env,
                capture_output=True,
                text=True,
                encoding="utf-8",
                check=False,
            )
            self.assertEqual(
                res.returncode,
                expected_code,
                f"seed={seed[:24]!r} iters={iters[:24]!r} rc={res.returncode} stderr={res.stderr!r}",
            )
            if expected_stderr:
                self.assertIn(
                    expected_stderr,
                    res.stderr,
                    f"seed={seed[:24]!r} iters={iters[:24]!r} stderr={res.stderr!r}",
                )

    def test_summary_metrics_total_duration_ms_and_stdout(self) -> None:
        from contextlib import redirect_stdout
        import io
        from unittest import mock

        with tempfile.TemporaryDirectory() as tmp:
            fake_git = {
                "branch": "feat/test",
                "diffBase": "main...HEAD",
                "hasWorktreeChanges": False,
                "hasStaged": False,
                "changedFiles": ["scripts/verify-loop.py"],
                "worktreeFiles": [],
            }
            fake_plan = {
                "mode": "fast",
                "steps": [
                    verify_loop._make_step("step-a", "Step A", ["python3", "-c", "pass"]),
                    verify_loop._make_step("step-b", "Step B", ["python3", "-c", "pass"]),
                    verify_loop._make_step("step-skip", "Skipped", [], skip_reason="noop"),
                ],
                "flags": {
                    "visual_inspect_required": False,
                    "dual_build_required": False,
                    "fallback_used": False,
                    "dirty_on_default_branch": False,
                },
                "unmappedSources": [],
            }
            fake_proc = subprocess.CompletedProcess(args=[], returncode=0, stdout="ok\n")
            buf = io.StringIO()
            with (
                mock.patch.object(verify_loop.tempfile, "gettempdir", return_value=tmp),
                mock.patch.object(verify_loop, "collect_git_changes", return_value=fake_git),
                mock.patch.object(verify_loop, "plan_verification", return_value=fake_plan),
                mock.patch.object(verify_loop.subprocess, "run", return_value=fake_proc),
                mock.patch.object(verify_loop.time, "monotonic", side_effect=[10.0, 10.125, 20.0, 20.25]),
                redirect_stdout(buf),
            ):
                rc = verify_loop.main(["--mode", "fast"])

            self.assertEqual(rc, 0)
            stdout = buf.getvalue()
            self.assertIn("Metrics: totalDurationMs=375", stdout)
            summaries = list(Path(tmp).glob("notchpad-verify-*/summary.json"))
            self.assertEqual(len(summaries), 1)
            payload = json.loads(summaries[0].read_text(encoding="utf-8"))
            self.assertEqual(payload.get("metrics"), {"totalDurationMs": 375})

    def test_fast_mode_scopes_bundle_build_to_worktree_files(self) -> None:
        branch_only = verify_loop.plan_verification(
            changed_files=["Package.swift", "Sources/NotchPad/Features/Calendar/Agenda.swift"],
            worktree_files=["Sources/NotchPad/Features/Calendar/Agenda.swift"],
            mode="fast",
        )
        branch_ids = [s["id"] for s in branch_only["steps"]]
        self.assertIn("swift-build", branch_ids)
        self.assertNotIn("build-app", branch_ids)

        wt_touched = verify_loop.plan_verification(
            changed_files=["Package.swift", "Sources/NotchPad/Features/Calendar/Agenda.swift"],
            worktree_files=["Package.swift"],
            mode="fast",
        )
        wt_ids = [s["id"] for s in wt_touched["steps"]]
        self.assertIn("build-app", wt_ids)
        self.assertNotIn("swift-build", wt_ids)

    def test_release_mode_plan_and_artifact_verification(self) -> None:
        import plistlib
        import zipfile

        plan = verify_loop.plan_verification(changed_files=[], mode="release")
        self.assertEqual(
            [s["id"] for s in plan["steps"]],
            [
                "test-lint-arch",
                "test-verify-loop",
                "lint-arch",
                "swift-test",
                "swift-build",
                "build-release",
                "release-artifact-check",
                "git-diff-check",
            ],
        )

        def write_plist(path: Path, version: str, build: str) -> None:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(plistlib.dumps({
                "CFBundleShortVersionString": version,
                "CFBundleVersion": build,
            }))

        def write_zip(path: Path, entries: list[str]) -> None:
            path.parent.mkdir(parents=True, exist_ok=True)
            with zipfile.ZipFile(path, "w") as zf:
                for entry in entries:
                    zf.writestr(entry, "data")

        good_lipo = lambda _p: subprocess.CompletedProcess(
            args=[], returncode=0, stdout="Architectures in the fat file: NotchPad are: x86_64 arm64\n", stderr=""
        )
        arm_only_lipo = lambda _p: subprocess.CompletedProcess(
            args=[], returncode=0, stdout="Non-fat file: /tmp/x86_64-build/NotchPad is architecture: arm64\n", stderr=""
        )

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_plist(root / "Info.plist", "1.15.0", "19")
            app = root / "build" / "NotchPad.app" / "Contents"
            write_plist(app / "Info.plist", "1.15.0", "19")
            binary = app / "MacOS" / "NotchPad"
            binary.parent.mkdir(parents=True, exist_ok=True)
            binary.write_bytes(b"bin")
            binary.chmod(0o755)
            lic = app / "Resources" / "LICENSE"
            lic.parent.mkdir(parents=True, exist_ok=True)
            lic.write_text("MIT\n", encoding="utf-8")
            zip_path = root / "dist" / "NotchPad-1.15.0.zip"
            write_zip(zip_path, [
                "NotchPad.app/Contents/MacOS/NotchPad",
                "NotchPad.app/Contents/Resources/LICENSE",
            ])

            ok, errors, _ = verify_loop.verify_release_artifacts(root, lipo_runner=good_lipo)
            self.assertTrue(ok, errors)

            # Missing x86_64 fails
            ok, errors, _ = verify_loop.verify_release_artifacts(root, lipo_runner=arm_only_lipo)
            self.assertFalse(ok)
            self.assertTrue(any("x86_64" in e for e in errors), errors)

            # Version mismatch fails
            write_plist(app / "Info.plist", "1.14.0", "18")
            ok, errors, _ = verify_loop.verify_release_artifacts(root, lipo_runner=good_lipo)
            self.assertFalse(ok)
            self.assertTrue(any("mismatch" in e for e in errors), errors)
            write_plist(app / "Info.plist", "1.15.0", "19")

            # AppleDouble junk in zip fails
            write_zip(zip_path, [
                "NotchPad.app/Contents/MacOS/NotchPad",
                "NotchPad.app/Contents/Resources/LICENSE",
                "NotchPad.app/Contents/Resources/._LICENSE",
            ])
            ok, errors, _ = verify_loop.verify_release_artifacts(root, lipo_runner=good_lipo)
            self.assertFalse(ok)
            self.assertTrue(any("metadata" in e for e in errors), errors)

            # Missing LICENSE in zip fails
            write_zip(zip_path, ["NotchPad.app/Contents/MacOS/NotchPad"])
            ok, errors, _ = verify_loop.verify_release_artifacts(root, lipo_runner=good_lipo)
            self.assertFalse(ok)
            self.assertTrue(any("LICENSE" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
