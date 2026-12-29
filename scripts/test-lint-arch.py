#!/usr/bin/env python3
"""Adversarial self-tests for scripts/lint-arch.py."""

from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("lint_arch", SCRIPT_DIR / "lint-arch.py")
assert SPEC and SPEC.loader
lint_arch = importlib.util.module_from_spec(SPEC)
sys.modules["lint_arch"] = lint_arch
SPEC.loader.exec_module(lint_arch)


def write_file(root: Path, rel: str, content: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


class LintArchTests(unittest.TestCase):
    def test_real_repo_passes(self) -> None:
        violations = lint_arch.check_repo(SCRIPT_DIR.parent)
        self.assertEqual(violations, [], "\n".join(v.format() for v in violations))

    def test_core_pure_foundation_and_public_types(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPadCore/Bad/Leak.swift",
                "import Foundation\nimport AppKit\nstruct Hidden {}\nprivate struct OkPrivate {}\n",
            )
            write_file(
                root,
                "Sources/NotchPadCore/Good/Clean.swift",
                "import Foundation\npublic struct Visible {}\n",
            )
            rules = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertIn(("Sources/NotchPadCore/Bad/Leak.swift", "core-pure-foundation"), rules)
            self.assertIn(("Sources/NotchPadCore/Bad/Leak.swift", "core-public-types"), rules)
            self.assertNotIn(("Sources/NotchPadCore/Good/Clean.swift", "core-public-types"), rules)

    def test_popover_boundary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = "Sources/NotchPad/"
            write_file(root, base + "Features/Calendar/Bad.swift", "button.popover(isPresented: $open) {}")
            write_file(root, base + "Components/Horizon/Bad.swift", "view\n    .popover /* tooltip */\n    (item: $item) {}")
            write_file(root, base + "Components/Hint.swift", 'Text(".popover(") // .popover(\nview.overlay { label }')
            write_file(root, base + "Components/Allowed.swift", "// lint-allow: no-swiftui-popover -- legacy interactive picker\nview.popover(isPresented: $open) {}")
            write_file(root, base + "Components/BareAllow.swift", "// lint-allow: no-swiftui-popover\nview.popover(isPresented: $open) {}")
            write_file(root, base + "App/ReminderSchedulePresentation.swift", "popover(isPresented: flag) {}")
            violations = lint_arch.check_repo(root)
            hits = [(v.path, v.line) for v in violations if v.rule == "no-swiftui-popover"]
            self.assertCountEqual(hits, [
                (base + "Features/Calendar/Bad.swift", 1),
                (base + "Components/Horizon/Bad.swift", 2),
                (base + "Components/BareAllow.swift", 2),
            ])
            bare_reason = [(v.path, v.rule) for v in violations if v.rule == "reasoned-lint-allow"]
            self.assertIn((base + "Components/BareAllow.swift", "reasoned-lint-allow"), bare_reason)

    def test_no_tiny_menu_overlay(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = "Sources/NotchPad/"
            write_file(
                root,
                base + "Components/BadMenu.swift",
                "Menu {\n    Button(\"A\") {}\n} label: {\n    Color.white.opacity(0.001)\n}\n",
            )
            write_file(
                root,
                base + "Features/Todo/BadClear.swift",
                "Menu { Button(\"A\") {} } label: { Color.clear }\n",
            )
            write_file(
                root,
                base + "Features/Todo/BadBlackAndPrimary.swift",
                "Menu {\n    Button(\"A\") { if true { } }\n} label: {\n    Color.black.opacity(0.001)\n}\n"
                "Menu(content: {\n    Button(\"B\") {}\n}, label: { Color.primary.opacity(0.01) })\n",
            )
            write_file(
                root,
                base + "Components/GoodMenu.swift",
                "Menu { Button(\"A\") {} } label: { Text(\"Open\") }\n"
                "Button { } label: { Color.clear }\n"
                "Toggle(isOn: $on) { } label: { Color.white.opacity(0.001) }\n"
                "DropdownMenuTrigger(entries: { [] }) { _ in Text(\"Sort\") }\n",
            )
            write_file(
                root,
                base + "Components/AllowedMenu.swift",
                "Menu {\n    Button(\"A\") {}\n// lint-allow: no-tiny-menu-overlay -- legacy AppKit workaround\n} label: {\n    Color.white.opacity(0.001)\n}\n",
            )
            write_file(
                root,
                base + "Components/BareAllowMenu.swift",
                "Menu {\n    Button(\"A\") {}\n// lint-allow: no-tiny-menu-overlay\n} label: {\n    Color.white.opacity(0.001)\n}\n",
            )
            violations = lint_arch.check_repo(root)
            hits = [(v.path, v.line) for v in violations if v.rule == "no-tiny-menu-overlay"]
            self.assertCountEqual(hits, [
                (base + "Components/BadMenu.swift", 3),
                (base + "Features/Todo/BadClear.swift", 1),
                (base + "Features/Todo/BadBlackAndPrimary.swift", 3),
                (base + "Features/Todo/BadBlackAndPrimary.swift", 8),
                (base + "Components/BareAllowMenu.swift", 4),
            ])
            bare_reason = [(v.path, v.rule) for v in violations if v.rule == "reasoned-lint-allow"]
            self.assertIn((base + "Components/BareAllowMenu.swift", "reasoned-lint-allow"), bare_reason)

    def test_dual_build_canimport(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(root, "Sources/NotchPad/App/Bad.swift", "import NotchPadCore\n")
            write_file(
                root,
                "Sources/NotchPad/App/Good.swift",
                "#if canImport(NotchPadCore)\nimport NotchPadCore\n#endif\n",
            )
            rules = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertIn(("Sources/NotchPad/App/Bad.swift", "dual-build-canimport"), rules)
            self.assertNotIn(("Sources/NotchPad/App/Good.swift", "dual-build-canimport"), rules)

    def test_single_eventkit_store(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPad/Infrastructure/EventKitHub.swift",
                "import EventKit\nlet s = EKEventStore()\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Backends/CalendarStore.swift",
                "import EventKit\nlet other = EKEventStore\n()\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Calendar/Bad.swift",
                "import EventKit\n",
            )
            write_file(
                root,
                "Tests/NotchPadTests/BadEventKitTest.swift",
                "let store = EKEventStore()\n",
            )
            write_file(
                root,
                "Tests/NotchPadTests/AllowedEventKitTest.swift",
                "// lint-allow: single-eventkit-store -- unit test constructing detached EKReminder\nlet store = EKEventStore()\n",
            )
            rules = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertNotIn(("Sources/NotchPad/Infrastructure/EventKitHub.swift", "single-eventkit-store"), rules)
            self.assertIn(("Sources/NotchPad/Backends/CalendarStore.swift", "single-eventkit-store"), rules)
            self.assertIn(("Sources/NotchPad/Features/Calendar/Bad.swift", "single-eventkit-store"), rules)
            self.assertIn(("Tests/NotchPadTests/BadEventKitTest.swift", "single-eventkit-store"), rules)
            self.assertNotIn(("Tests/NotchPadTests/AllowedEventKitTest.swift", "single-eventkit-store"), rules)

    def test_safe_subprocess_and_reasoned_suppressions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPadCore/Runtime/ShellRunner.swift",
                "import Foundation\nlet p = Process()\nlet d = pipe.readDataToEndOfFile()\n",
            )
            write_file(
                root,
                "Sources/NotchPad/App/Bad.swift",
                "let p = Process()\n// lint-allow: safe-subprocess\nlet q = Process()\n// swiftlint:disable force_cast\n",
            )
            write_file(
                root,
                "Sources/NotchPad/App/Allowed.swift",
                "// lint-allow: safe-subprocess -- detached relaunch\nlet p = Process()\n",
            )
            violations = lint_arch.check_repo(root)
            pairs = {(v.path, v.rule) for v in violations}
            self.assertNotIn(("Sources/NotchPadCore/Runtime/ShellRunner.swift", "safe-subprocess"), pairs)
            self.assertIn(("Sources/NotchPad/App/Bad.swift", "safe-subprocess"), pairs)
            self.assertIn(("Sources/NotchPad/App/Bad.swift", "reasoned-lint-allow"), pairs)
            self.assertNotIn(("Sources/NotchPad/App/Allowed.swift", "safe-subprocess"), pairs)
            self.assertNotIn(("Sources/NotchPad/App/Allowed.swift", "reasoned-lint-allow"), pairs)

    def test_theme_color_boundary_and_legacy_neon(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPad/Infrastructure/Theme.swift",
                "let c = Color(hex: \"#68C28E\")\n",
            )
            write_file(
                root,
                "Sources/NotchPadCore/Theme/ThemeColorTone.swift",
                "import Foundation\npublic let old = \"#42FF8C\"\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/BadColorHex.swift",
                "let a = Color(hex: \"#68C28E\")\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/BadLegacyNeon.swift",
                "let b = \"#42ff8c\"\n",
            )
            write_file(
                root,
                "Resources/presets/bad.json",
                "{\"color\": \"#42ff8c\"}\n",
            )
            write_file(
                root,
                "Resources/presets/good.json",
                "{\"color\": \"#68C28E\"}\n",
            )
            violations = lint_arch.check_repo(root)
            pairs = {(v.path, v.rule) for v in violations}
            self.assertNotIn(("Sources/NotchPad/Infrastructure/Theme.swift", "theme-color-boundary"), pairs)
            self.assertNotIn(("Sources/NotchPadCore/Theme/ThemeColorTone.swift", "theme-color-boundary"), pairs)
            self.assertNotIn(("Resources/presets/good.json", "theme-color-boundary"), pairs)
            color_hex_msgs = [
                v.message
                for v in violations
                if v.path == "Sources/NotchPad/Features/Todo/BadColorHex.swift" and v.rule == "theme-color-boundary"
            ]
            legacy_neon_msgs = [
                v.message
                for v in violations
                if v.path == "Sources/NotchPad/Features/Todo/BadLegacyNeon.swift" and v.rule == "theme-color-boundary"
            ]
            preset_msgs = [
                v.message
                for v in violations
                if v.path == "Resources/presets/bad.json" and v.rule == "theme-color-boundary"
            ]
            self.assertTrue(any("Color(hex:)" in m for m in color_hex_msgs), color_hex_msgs)
            self.assertTrue(any("legacy neon hex" in m for m in legacy_neon_msgs), legacy_neon_msgs)
            self.assertTrue(any("legacy neon hex" in m for m in preset_msgs), preset_msgs)

    def test_visible_tabs_editing_keycap_and_file_size(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPad/Features/Settings/SettingsModulesCard.swift",
                "let t = model.config.tabs\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/Bad.swift",
                "let t = model.config.tabs\nmodel.editing = false\nText(\"⌘⏎\")\n  .font(.system(size: 10, design: .monospaced))\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/Huge.swift",
                "\n".join(["let x = 1"] * 565) + "\n",
            )
            write_file(
                root,
                "Sources/NotchPad/State/HugeState.swift",
                "\n".join(["let x = 1"] * 355) + "\n",
            )
            write_file(
                root,
                "Sources/NotchPadCore/Huge/HugeCore.swift",
                "import Foundation\n" + "\n".join(["public let x = 1"] * 605) + "\n",
            )
            pairs = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertNotIn(("Sources/NotchPad/Features/Settings/SettingsModulesCard.swift", "visible-tabs-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/Features/Todo/Bad.swift", "visible-tabs-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/Features/Todo/Bad.swift", "no-raw-editing-write"), pairs)
            self.assertIn(("Sources/NotchPad/Features/Todo/Bad.swift", "no-monospaced-keycap"), pairs)
            self.assertIn(("Sources/NotchPad/Features/Todo/Huge.swift", "file-size-guard"), pairs)
            self.assertIn(("Sources/NotchPad/State/HugeState.swift", "file-size-guard"), pairs)
            self.assertIn(("Sources/NotchPadCore/Huge/HugeCore.swift", "file-size-guard"), pairs)

    def test_build_sh_hygiene(self) -> None:
        cases = [
            (
                "COPYFILE_DISABLE=1 ditto --norsrc -c -k --keepParent app zip\n",
                "Contents/Resources/LICENSE",
            ),
            (
                "cp LICENSE Contents/Resources/LICENSE\nCOPYFILE_DISABLE=1 ditto -c -k --keepParent app zip\n",
                "--norsrc",
            ),
            (
                "cp LICENSE Contents/Resources/LICENSE\nditto --norsrc -c -k --keepParent app zip\n",
                "COPYFILE_DISABLE=1",
            ),
        ]
        for content, expected_msg in cases:
            with self.subTest(expected=expected_msg):
                with tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    write_file(root, "build.sh", content)
                    hygiene = [v for v in lint_arch.check_repo(root) if v.rule == "build-and-hygiene"]
                    self.assertTrue(
                        any(expected_msg in v.message for v in hygiene),
                        hygiene,
                    )

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "build.sh",
                "cp LICENSE Contents/Resources/LICENSE\nCOPYFILE_DISABLE=1 ditto --norsrc -c -k --keepParent app zip\n",
            )
            self.assertEqual(lint_arch.check_repo(root), [])

    def test_fold_focus_network_and_app_backend_size(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/BadFold.swift",
                "@State private var collapsedGroups: Set<String> = []\n@State var expandedRows = false\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Settings/AllowedFocus.swift",
                "// lint-allow: focus-ownership -- bring modal picker to front\nNSApp.activate(ignoringOtherApps: true)\n",
            )
            write_file(
                root,
                "Sources/NotchPad/App/FocusCoordinator.swift",
                "let f = NSWorkspace.shared.frontmostApplication\nNSApp.activate(ignoringOtherApps: true)\n",
            )
            write_file(
                root,
                "Sources/NotchPad/App/BadFocus.swift",
                "NSApp.activate(ignoringOtherApps: true)\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Backends/GoodNet.swift",
                "let s = URLSession.shared\n",
            )
            write_file(
                root,
                "Sources/NotchPad/State/BadNet.swift",
                "let s = URLSession.shared\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Backends/HugeBackend.swift",
                "\n".join(["let x = 1"] * 605) + "\n",
            )
            pairs = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertIn(("Sources/NotchPad/Features/Todo/BadFold.swift", "fold-state-ownership"), pairs)
            self.assertNotIn(("Sources/NotchPad/Features/Settings/AllowedFocus.swift", "focus-ownership"), pairs)
            self.assertNotIn(("Sources/NotchPad/App/FocusCoordinator.swift", "focus-ownership"), pairs)
            self.assertIn(("Sources/NotchPad/App/BadFocus.swift", "focus-ownership"), pairs)
            self.assertNotIn(("Sources/NotchPad/Backends/GoodNet.swift", "backend-network-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/State/BadNet.swift", "backend-network-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/Backends/HugeBackend.swift", "file-size-guard"), pairs)

    def test_diary_source_boundary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_file(
                root,
                "Sources/NotchPad/Features/Todo/BadObsidian.swift",
                "let o = model.config.obsidian\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Components/BadObsidian.swift",
                "let o = model.config.obsidian\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Settings/SettingsCaptureCard.swift",
                "let o = model.config.obsidian\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Doing/AllowedObsidian.swift",
                "// lint-allow: diary-source-boundary -- explicit vault path inspection\nlet o = model.config.obsidian\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Pipeline/PipelineTabView.swift",
                "let o = model.config.obsidian\n",
            )
            write_file(
                root,
                "Sources/NotchPad/Features/Settings/SettingsPipelineCard.swift",
                "let o = model.config.obsidian\n",
            )
            pairs = {(v.path, v.rule) for v in lint_arch.check_repo(root)}
            self.assertIn(("Sources/NotchPad/Features/Todo/BadObsidian.swift", "diary-source-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/Components/BadObsidian.swift", "diary-source-boundary"), pairs)
            self.assertIn(("Sources/NotchPad/Features/Settings/SettingsCaptureCard.swift", "diary-source-boundary"), pairs)
            self.assertNotIn(("Sources/NotchPad/Features/Doing/AllowedObsidian.swift", "diary-source-boundary"), pairs)
            self.assertNotIn(("Sources/NotchPad/Features/Pipeline/PipelineTabView.swift", "diary-source-boundary"), pairs)
            self.assertNotIn(("Sources/NotchPad/Features/Settings/SettingsPipelineCard.swift", "diary-source-boundary"), pairs)

    def test_check_staged_files_guard(self) -> None:
        import importlib.util
        import os
        import subprocess
        import sys
        from unittest import mock

        spec = importlib.util.spec_from_file_location(
            "check_staged_files",
            Path(__file__).resolve().parent / "check-staged-files.py",
        )
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        sys.modules["check_staged_files"] = mod
        spec.loader.exec_module(mod)

        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            def git(*args: str) -> None:
                res = subprocess.run(
                    ["git", *args],
                    cwd=root,
                    env=env,
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    timeout=30,
                    check=False,
                )
                self.assertEqual(res.returncode, 0, res.stderr or res.stdout)

            git("init", "-q")
            git("config", "user.email", "test@example.com")
            git("config", "user.name", "Test")
            (root / "seed.txt").write_text("ok\n", encoding="utf-8")
            git("add", "seed.txt")
            git("commit", "-qm", "seed")

            (root / "大图.png").write_bytes(b"x" * (1100 * 1024))
            git("add", "大图.png")
            (root / "大图.png").write_bytes(b"small")

            with mock.patch.dict(os.environ, env, clear=True):
                blocked = mod.validate_staged_files(root=root, allow_large=False)
                self.assertFalse(blocked["ok"])
                self.assertTrue(any("大图.png" in err for err in blocked["errors"]))

                bypassed = mod.validate_staged_files(root=root, allow_large=True)
                self.assertTrue(bypassed["ok"])
                self.assertTrue(bypassed["warnings"])

                # Exact 1024 * 1024 boundary passes; +1 byte fails.
                git("reset", "-q", "HEAD", "大图.png")
                (root / "大图.png").unlink()
                (root / "exact.bin").write_bytes(b"a" * (1024 * 1024))
                git("add", "exact.bin")
                exact_res = mod.validate_staged_files(root=root, allow_large=False)
                self.assertTrue(exact_res["ok"], exact_res["errors"])

                (root / "over.bin").write_bytes(b"a" * (1024 * 1024 + 1))
                git("add", "over.bin")
                over_res = mod.validate_staged_files(root=root, allow_large=False)
                self.assertFalse(over_res["ok"])
                self.assertTrue(any("over.bin" in err for err in over_res["errors"]))

            # Raw status parsing covers rename/copy destination and skips delete/symlink/submodule.
            sha_a = "a" * 40
            sha_b = "b" * 40
            raw_sample = "\0".join([
                f":100644 100644 {sha_a} {sha_b} R100", "old.txt", "renamed.bin",
                f":100644 100644 {sha_a} {sha_b} C100", "src.txt", "copied.bin",
                f":100644 000000 {sha_a} {'0' * 40} D", "deleted.bin",
                f":000000 120000 {'0' * 40} {sha_b} A", "link.bin",
                f":000000 160000 {'0' * 40} {sha_b} A", "submod",
                "",
            ])
            self.assertEqual(
                mod.parse_raw_staged_entries(raw_sample),
                [("renamed.bin", sha_b), ("copied.bin", sha_b)],
            )

            # Missing blob size in cat-file output fails closed.
            git("reset", "-q", "HEAD")
            (root / "exact.bin").unlink()
            (root / "over.bin").unlink()
            (root / "seed.txt").write_text("changed\n", encoding="utf-8")
            git("add", "seed.txt")
            orig_run = mod._git_run

            def fake_git_run(r: Path, args: list[str], *, input_text: str | None = None):
                if args and args[0] == "cat-file":
                    return subprocess.CompletedProcess(args=args, returncode=0, stdout="deadbeef missing\n", stderr="")
                return orig_run(r, args, input_text=input_text)

            with mock.patch.dict(os.environ, env, clear=True), mock.patch.object(mod, "_git_run", side_effect=fake_git_run):
                missing_res = mod.validate_staged_files(root=root, allow_large=False)
            self.assertFalse(missing_res["ok"])
            self.assertTrue(any("Unable to determine staged blob size" in err for err in missing_res["errors"]))

    def test_generic_filename_ratchet(self) -> None:
        repo_root = SCRIPT_DIR.parent
        for rel_dir in lint_arch.SEMANTIC_DIR_HINTS:
            self.assertTrue((repo_root / rel_dir).is_dir(), f"Missing hinted directory: {rel_dir}")
        self.assertEqual(lint_arch.LEGACY_GENERIC_FILES, frozenset())

        violations = lint_arch.check_generic_filename_ratchet(
            repo_root,
            [
                "Sources/NotchPadCore/Utils.swift",
                "Sources/NotchPad/State/Helpers.swift",
                "Sources/NotchPad/Features/Manager.swift",
                "Sources/NotchPad/State/Manager.swift",
                "./Sources/NotchPad/State/Manager.swift",
                "Sources/NotchPad//State/Manager.swift",
                "Sources/NotchPad/Features/Calendar/Service.swift",
                "Sources/NotchPad/Backends/AppleNotesDiaryStore.swift",
                "Sources/NotchPadCore/Calendar/CalendarService.swift",
            ],
        )
        hit_paths = [v.path for v in violations]
        self.assertCountEqual(
            hit_paths,
            [
                "Sources/NotchPadCore/Utils.swift",
                "Sources/NotchPad/State/Helpers.swift",
                "Sources/NotchPad/Features/Manager.swift",
                "Sources/NotchPad/State/Manager.swift",
            ],
        )
        for v in violations:
            self.assertEqual(v.rule, "generic-filename-ratchet")
            for rel_dir in lint_arch.SEMANTIC_DIR_HINTS:
                self.assertIn(rel_dir, v.message)

        bypass_only = lint_arch.check_generic_filename_ratchet(
            repo_root,
            [
                "./Sources/NotchPad/State/Manager.swift",
                "Sources/NotchPad//Features/Controller.swift",
                "Sources/NotchPadCore\\./Service.swift",
            ],
        )
        self.assertCountEqual(
            [v.path for v in bypass_only],
            [
                "Sources/NotchPad/State/Manager.swift",
                "Sources/NotchPad/Features/Controller.swift",
                "Sources/NotchPadCore/Service.swift",
            ],
        )

        stale = lint_arch.check_generic_filename_ratchet(
            repo_root,
            ["Sources/NotchPad/Features/Calendar/Service.swift"],
            legacy_set=frozenset({
                "Sources/NotchPadCore/GhostUtils.swift",
                "Sources/NotchPad/Features/Calendar/Service.swift",
            }),
        )
        self.assertEqual(len(stale), 2)
        self.assertTrue(all("stale LEGACY_GENERIC_FILES" in v.message for v in stale))


if __name__ == "__main__":
    unittest.main(verbosity=2)
