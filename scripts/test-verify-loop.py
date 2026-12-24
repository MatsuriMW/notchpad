#!/usr/bin/env python3
"""Unit tests for scripts/verify-loop.py."""
from __future__ import annotations

import importlib.util
from pathlib import Path
import sys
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

    def test_core_changes_use_fast_path_without_app_bundle(self) -> None:
        plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPadCore/Theme/ThemeColorTone.swift"],
            mode="fast",
        )
        self.assertEqual([s["id"] for s in plan["steps"]], ["verify-fast"])
        self.assertFalse(plan["flags"]["visual_inspect_required"])

    def test_ui_and_theme_changes_require_full_verify_and_visual_flag(self) -> None:
        for file_path in (
            "Sources/NotchPad/Features/Settings/SettingsView.swift",
            "Sources/NotchPad/Infrastructure/Theme.swift",
            "Resources/presets/personal.json",
        ):
            plan = verify_loop.plan_verification(changed_files=[file_path], mode="fast")
            self.assertEqual([s["id"] for s in plan["steps"]], ["verify-sh"], file_path)
            self.assertTrue(plan["flags"]["visual_inspect_required"], file_path)
            self.assertTrue(plan["flags"]["dual_build_required"], file_path)

    def test_build_sh_and_script_changes(self) -> None:
        build_plan = verify_loop.plan_verification(changed_files=["build.sh"], mode="fast")
        self.assertEqual([s["id"] for s in build_plan["steps"]], ["verify-sh"])

        script_plan = verify_loop.plan_verification(changed_files=["scripts/verify-loop.py"], mode="fast")
        self.assertEqual(
            [s["id"] for s in script_plan["steps"]],
            ["test-lint-arch", "test-verify-loop", "lint-arch"],
        )

    def test_full_mode_with_snapshot_and_staged_diff(self) -> None:
        plan = verify_loop.plan_verification(
            changed_files=["Sources/NotchPad/Features/Todo/TodoView.swift"],
            mode="full",
            has_staged=True,
            snapshot_dir="/tmp/notchpad-snap",
        )
        self.assertEqual([s["id"] for s in plan["steps"]], ["verify-sh", "git-diff-check", "git-diff-cached-check"])
        self.assertIn("--snapshot", plan["steps"][0]["cmd"])
        self.assertIn("/tmp/notchpad-snap", plan["steps"][0]["cmd"])


if __name__ == "__main__":
    unittest.main()
