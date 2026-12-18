# Agent Collaboration Guide

This repository is developed concurrently by multiple people and their coding agents. Follow these rules so parallel work stays clean, isolated, and conflict-free.

## 1. Branch & Merge Rules (Mandatory)

- **Never commit or push directly to `main`.** Always work on a feature branch and merge through a Pull Request.
- **Branch naming:** `<your-name>/<area>-<short-slug>`
  - Examples: `robin/ui-settings-panel`, `tony/server-redis-store`, `robin/protocol-typing-indicator`
  - Areas: `macos-ui`, `macos-core`, `macos-services`, `macos-config`, `server`, `protocol`, `ci`, `docs`
- **Start fresh from `origin/main`:**
  ```bash
  git fetch origin
  git checkout -b <your-name>/<area>-<short-slug> origin/main
  ```
- **Never force-push `main` or another person's branch.** Never delete a branch you did not create.
- **Keep PRs small and single-purpose.** One feature, fix, or refactor per branch.

## 2. Check for Overlaps Before Editing

Before modifying files, check what other remote branches are currently touching:

```bash
./scripts/check-conflicts.sh [optional paths you plan to edit...]
```

- If another active branch is already modifying the same files, **stop and tell the user** before editing those files so both people can coordinate or sequence the PRs.
- Keep your changes scoped strictly to the task. Do **not** reformat, rename, or refactor unrelated files — broad formatting diffs create avoidable merge conflicts across parallel agents.

## 3. Codebase Lanes & Shared Hotspots

Divide parallel tasks across independent folders whenever possible:

| Lane | Path | Notes |
| --- | --- | --- |
| macOS UI | `macos/Sources/WalkieKit/UI/` | SwiftUI views, overlay panel/controller |
| macOS Core | `macos/Sources/WalkieKit/Core/` | Models, session logic, mention parsing, pop arbiter |
| macOS Services | `macos/Sources/WalkieKit/Services/` | Transport, auth, hotkeys, idle monitor, audio |
| macOS Config | `macos/Sources/WalkieKit/Config/` | Theme tokens, preferences, constants |
| Server Relay | `server/src/` | Router, relay handlers, auth |
| Server Storage & Transport | `server/src/store/`, `server/src/transport/` | Repository and fan-out implementations |

### Shared Hotspots (Coordinate Before Heavy Edits)

Keep edits to these files minimal and additive; prefer adding a new file/type over rewriting existing ones:

- **Wire protocol (cross-cutting):**
  - `server/src/protocol.js`
  - `macos/Sources/WalkieKit/Core/Protocol.swift`
  - `macos/Tests/WalkieKitTests/Fixtures/server-frames.jsonl`
  - `macos/Tests/WalkieKitTests/WireCompatibilityTests.swift`
- **Composition & shared state:**
  - `macos/Sources/WalkieKit/App/AppCoordinator.swift`
  - `macos/Sources/WalkieKit/Core/RoomSession.swift`
  - `macos/Sources/WalkieKit/Config/UserPreferences.swift`
  - `macos/Sources/WalkieKit/Config/WalkieTheme.swift`
  - `server/src/relay.js`
  - `server/src/router.js`

### Wire Protocol Rule

If a change alters WebSocket message shapes or event types:

1. Update **both** `server/src/protocol.js` and `macos/Sources/WalkieKit/Core/Protocol.swift` in the same PR.
2. Regenerate the fixture from `server/`:
   ```bash
   cd server && node scripts/dump-frames.js ../macos/Tests/WalkieKitTests/Fixtures/server-frames.jsonl
   ```
3. Run both test suites so wire compatibility is verified before opening the PR.

## 4. Verification Before Pushing

Run the relevant test suite(s) before pushing your branch:

- **Server changes (`server/`):**
  ```bash
  cd server && npm test
  ```
- **macOS changes (`macos/`):**
  ```bash
  cd macos && swift test
  ```
- **Protocol or cross-cutting changes:** run **both** suites and re-run `./scripts/check-conflicts.sh`.

## 5. One-Time Local Setup (Per Developer Machine)

Enable the local `pre-push` hook that prevents accidental pushes to `main`:

```bash
./scripts/install-hooks.sh
```
