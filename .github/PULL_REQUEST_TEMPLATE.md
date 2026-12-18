## Summary
- What does this PR change and why?

## Area Touched
- [ ] `macos/UI`
- [ ] `macos/Core`
- [ ] `macos/Services`
- [ ] `macos/Config` / `macos/App`
- [ ] `server/`
- [ ] Wire protocol (`server/src/protocol.js` + `macos/Sources/WalkieKit/Core/Protocol.swift`)
- [ ] Docs / CI / Tooling

## Coordination & Verification
- [ ] Ran `./scripts/check-conflicts.sh` against active remote branches
- [ ] Ran `cd server && npm test` (if `server/` changed)
- [ ] Ran `cd macos && swift test` (if `macos/` changed)
- [ ] Regenerated `server-frames.jsonl` via `dump-frames.js` (if wire protocol changed)
