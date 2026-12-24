#!/usr/bin/env python3
"""Unit tests for scripts/verify-loop.py."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest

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
            ["test-lint-arch", "test-verify-loop", "lint-arch", "swift-test"],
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
            ["test-lint-arch", "test-verify-loop", "lint-arch", "swift-test", "build-app", "snapshot", "git-diff-check", "git-diff-cached-check"],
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


if __name__ == "__main__":
    unittest.main()
