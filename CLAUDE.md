# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

macOS menu-bar app that switches keyboard input source per app/window. Swift/Cocoa/Carbon, no dependencies or package manager.

## Build & test

```bash
xcodebuild -project KeyMinder.xcodeproj -scheme KeyMinder -configuration Debug build
xcodebuild test -project KeyMinder.xcodeproj -scheme KeyMinder
xcodebuild test -project KeyMinder.xcodeproj -scheme KeyMinder -only-testing:KeyMinderTests/KeyMinderTests/<name>
```

Unit tests use swift-testing (`import Testing`, `#expect`), not XCTest.

The app requires Accessibility permission and can't be verified headlessly — behaviour changes need a manual run.

## Working agreements

- `/find-docs` for library/framework/API docs instead of assumptions or training data.
- `/ponytail:ponytail` for coding tasks (writing, adding, refactoring, fixing, reviewing).
- KISS and SOLID. Prefer reusing existing functionality over new code.
- Comments: only when necessary. Single-line max 1 line, explaining **why** not what. Multi-line max 3 lines, only for a non-obvious constraint, workaround, or hidden assumption. Never for future features, reminders, or restating the code. Needing a long comment means the code should be refactored instead.
