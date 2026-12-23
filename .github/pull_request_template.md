## Summary / Intent Contract

- What problem does this change solve and what is the intended behavior?
- Keep changes focused and scoped to the task.

## Scope

- [ ] `Sources/NotchPadCore/` (pure Foundation logic)
- [ ] `Sources/NotchPad/App/` or `Core/`
- [ ] `Sources/NotchPad/Stores/`
- [ ] `Sources/NotchPad/Views/`
- [ ] `Tests/NotchPadTests/`
- [ ] `.github/` or docs

## Invariants (`CONTRIBUTING.md`)

- [ ] Dual build compatibility (`public` in `NotchPadCore` + `#if canImport(NotchPadCore)` in `NotchPad`)
- [ ] Obsidian writebacks preserve line endings, metadata, AI filtering, and Agent Deck section boundaries
- [ ] External CLI calls route through `ShellRunner.run(...)`
- [ ] Keyboard/focus handlers respect `NSTextView.hasMarkedText()` and multi-field focus
- [ ] No personal paths, private vault names, or secrets in tracked files

## Verification

- [ ] `swift test`
- [ ] `./build.sh`
- [ ] Demo snapshot checked (if UI changed)

## Notes

- Exact commands run and any follow-up or non-blocking notes.
