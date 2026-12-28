# Walkie-Talkie

A floating, screen-share-invisible macOS overlay for quick messages with teammates while you're heads-down. There are two parts:

| Folder | What it is |
| --- | --- |
| `server/` | A small WebSocket relay (Node 20+ and `ws`). It keeps rooms in memory and has a clean event router. |
| `macos/` | A Swift Package (Swift 5.10, macOS 14+): SwiftUI views hosted in an AppKit `NSPanel`. |

## Run it locally

### 1. Start the relay

```bash
cd server
npm install
npm start            # ws://localhost:8787/ws  (health check: http://localhost:8787/healthz)
npm test             # 12 integration tests over real sockets
```

You can override settings with environment variables: `PORT`, `MAX_MESSAGE_CHARS` (default 140), `REPLY_WINDOW_MS`, `CONFIRMATION_TTL_MS`, `THREAD_TTL_MS` (default 300000), `EMPTY_ROOM_TTL_MS`, `HEARTBEAT_TIMEOUT_MS`. See `server/src/config.js`.

To use it with teammates on the same network, start it with `HOST=0.0.0.0` (the default). Then have everyone set the server to `ws://<your-LAN-IP>:8787/ws` (click the gear icon in the lobby card).

### 2. Run the macOS app

You need Xcode 15.3 or newer (or a matching Swift toolchain) on macOS 14 Sonoma or later.

```bash
cd macos
swift run WalkieTalkie                 # quickest way to try it
# or build a real menu-bar .app:
./scripts/make-app.sh && open build/WalkieTalkie.app
# or open the package in Xcode:
open Package.swift                     # pick the WalkieTalkie scheme, then Run
swift test                             # unit + wire-compatibility tests
```

On first launch, a lobby card appears in the top-right corner. Enter your name, then click **Create room** and share the 6-character code, or type a code and click **Join**. The app remembers the room and rejoins it on the next launch. A walkie-talkie icon in the menu bar gives you the room code, Locked-In mode, corner, theme, size, the mention sound, Leave and Quit.

To try it by yourself, open a terminal as a second teammate:

```bash
cd server && node scripts/cli.js ABC234 Sam     # use your room code
```

Type a line to broadcast it, or start it with `!` to send a Confirmation. Use `/r <messageId> text` to reply, `/c <messageId>` to confirm and `/x <threadId>` to close a thread. IDs show up in the terminal output. Two copies of the app on the same Mac share one anonymous identity, so to test with a second real client, use another Mac or another macOS user account.

Or let two scripted teammates (Sam and Maya) walk you through replying and confirming. This uses its own relay, port and settings, so it does not touch your real room. Quit any running copy of the app first, because only one can own `⇧Tab`:

```bash
./scripts/demo.sh
```

### Keys

| Key | Action |
| --- | --- |
| `⇧Tab` (global) | Answer what is on screen: **confirm** a pinned Confirmation, or **reply** to a message. Press it twice on a Confirmation to confirm and then reply. With nothing showing, start a new message. Press it again to close the bar. It remembers the app you were in. |
| `Enter` | Send, close the bar and put focus back where you were typing |
| `Tab` | In a message or reply, turn **Confirmation** on or off (the circle in the input bar) |
| `⌘Enter` | Send as a **Confirmation** without turning the circle on |
| `Esc` | Clear the text, close the bar and put focus back |
| `@` | Autocomplete a teammate's name (↑/↓ to move, Tab/Enter to pick) |
| `⌥⇧Tab` (global) | Open or close History. This also turns off Locked-In mode. |

Note: a global `⇧Tab` hotkey takes over the normal "move focus back" shortcut in every app while Walkie-Talkie is running. That's what was asked for. The binding lives in `UserPreferences.summonHotkey` (stored as a Carbon key code and modifiers), so a Settings screen can change it later.

## How it behaves

- **Overlay.** It's a borderless, transparent `NSPanel` with `level = .floating` and `[.canJoinAllSpaces, .fullScreenAuxiliary]`, so it shows over full-screen apps and on every Space. It isn't a notification, so Do Not Disturb doesn't hide it. `sharingType = .none` hides everything (icons, pops, history and the input bar) from Zoom, Meet, Discord and screenshots.
- **Click-through.** The panel keeps `ignoresMouseEvents = true` by default. Each interactive view reports its frame through a SwiftUI preference (`overlayRegion(_:)`). Global and local mouse monitors turn mouse handling on only while the pointer is over one of those frames. That same check drives hover, which pauses a pop's fade timer.
- **Corners.** Drag the avatar cluster anywhere. When you let go, it snaps to the nearest corner of that screen's `visibleFrame`, which sits below the menu bar and clear of the Dock. Content always stacks from the corner toward the center: top corners grow downward, bottom corners grow upward.
- **Icon state.** Up to 4 teammates are shown in full. With 5 or more, you see the 3 most recently active plus a `+N` circle. Teammates who have been idle for 5 minutes (system idle time, sampled every 20 seconds) appear dimmed and desaturated. Hover the cluster to see the History and **Truly Locked In** buttons. Locked-In mode hides the overlay but keeps the socket connected. To leave it, use the menu bar icon or `⌥⇧Tab`.
- **Conversation pops.** Replying keeps the message on screen, and you type on the next line of its card. Your reply and any answers join the same card (the last 4 lines). While you type, the countdown stops and other messages wait their turn. The teammate cluster steps aside while a message is showing.
- **Input bar.** What you type looks like the messages you receive: a "You" line in the same card, in the same corner. A reply is typed right in the card of the message it answers. Long messages wrap and the bar grows downward (upward in the bottom corners), so you always see the whole message. When you send, the message shoots off to the right and the word "Sent" flashes in its place, all in about half a second.
- **One pop at a time.** A normal message fades after 6 seconds, with a shrinking bar. Hovering pauses the fade and shows **Reply**. When several arrive together they take turns: each stays at least 2 seconds, and the last one gets its full 6. Mentions and Confirmations go to the front of the line and are never dropped. If more than 10 normal messages are waiting, the oldest are skipped. Mentions play a quiet "Tink" (you can turn this off). Everything else is silent.
- **Failed sends.** If the server turns a message down or the connection drops before it answers, a "Not sent" card shows the message and the reason.
- **Confirmation.** It stays pinned until you press `⇧Tab` or click the button. The card then shows **Confirmed** and fades after 6 seconds, like a normal message. Press `⇧Tab` again in that time to reply, which starts a thread. Confirming sends a silent check back, and History shows who has confirmed and who is still pending. It clears once everyone confirms. A reply in a thread can be a confirmation too: the card shows the thread above it, and closing the thread does not cancel it.
- **Mini threads.** Replying to a pop turns that message into a thread in History. It clears for everyone 5 minutes after its last message, or as soon as anyone clicks **Close**. It stays while a confirmation in it is still waiting on someone. The person who closes it gets a 3-second "Thread closed — Undo" bar. After that, the server deletes the thread for everyone and sends the room a fading "{Name} deleted thread" note.
- **Name colors.** In History, each person has their own pastel name color, and keeps it for as long as you are in the room. With more than 8 people, some share.
- **History order.** Messages still waiting for confirmation come first, newest at the top, followed by threads with the latest activity first. The window grows to a fixed height, then scrolls.
- **Limits.** The 140-character cap is enforced in the UI (a live counter) and again on the server, which replies with a `too_long` error. There is no send cooldown.

## Architecture

```
macos/Sources/WalkieKit/
  Core/      Models, wire Protocol (ClientEvent / ServerEvent), PopArbiter + FadeTimer,
             MentionParser, RoomSession (the messaging engine, @Observable)
  Services/  RoomTransport protocol + WebSocketRoomTransport, AuthProvider + AnonymousAuthProvider,
             IdleTimeMonitor, GlobalHotkeyManager (Carbon), FocusRestorer, NudgePlayer
  UI/        OverlayPanel, OverlayController (placement, click-through, key loop),
             OverlayRootView, IconStateView, MessagePopView, HistoryStateView, InputBarView, LobbyView
  Config/    WalkieTheme tokens + ThemeRegistry + EnvironmentKey, UserPreferences (UserDefaults),
             KeyCombo, ScreenCorner, AppConstants
  App/       AppCoordinator (composition root), StatusMenuController
macos/Sources/WalkieTalkie/  @main entry point (accessory app, no Dock icon)

server/src/
  index.js / server.js   HTTP + WebSocket bootstrap; every dependency is injectable
  router.js              type -> handler event router; ProtocolError -> `error` frame
  relay.js               handlers: join_room, leave_room, presence_update, send_message,
                         confirm_message, reply_thread, close_thread, heartbeat
  store/                 RoomRepository interface (async) + InMemoryRoomRepository
  transport/             LocalHub fan-out (swap for Redis pub/sub) + Connection
  auth.js                AuthRegistry + AnonymousAuthVerifier (add Google here)
```

Extension points:

- **Themes.** Views never hardcode colors, radii, spacing, opacities, materials, fonts, sizes or durations. All of them come from `@Environment(\.walkieTheme)`. To add a theme, add a `WalkieTheme` to `ThemeRegistry.all`. `uiScale` multiplies every metric. A Settings window only needs to bind to `UserPreferences`, and the overlay updates live.
- **Transport.** `RoomSession` only talks to the `RoomTransport` protocol, and the tests use a mock. A different transport is a single new class plus one line in `AppCoordinator`.
- **Auth.** `AuthProvider` produces the `AuthCredentials` sent with `join_room`. The server picks a verifier from `auth.provider`. A Google sign-in would be a `GoogleAuthProvider` on the client and a `GoogleAuthVerifier` on the server, with no change to the messaging engine.
- **Storage and scale-out.** Handlers only use the async `RoomRepository` and the `hub.publish` interface. A Redis or Postgres repository plus a Redis pub/sub hub would let you run several relay instances.

## Privacy

Normal messages are never written anywhere. The relay keeps each one in memory for 2 minutes (`REPLY_WINDOW_MS`) so a teammate can reply to it, which turns it into a thread. After that, it's gone. Confirmations and threads live only in the relay's memory. They disappear when they're resolved or closed, when a thread has been quiet for 5 minutes, when a room has been empty for 30 minutes, or when the relay restarts.

## Wire protocol

Every frame is `{"type": "...", "data": {...}}`, and timestamps are epoch milliseconds. IDs (`room_…`, `usr_…`, `msg_…`, `thr_…`) are opaque strings. `server/scripts/dump-frames.js` records a real session to `macos/Tests/WalkieKitTests/Fixtures/server-frames.jsonl`, and the Swift tests decode every frame in it. If you change the protocol, re-run the script.
