# Messages — little messages between rock and Kit-Kat, on both apps

**Backend:** `Resources/Messages/messages.py` · unit `messages` from
`Modules/Server/messages.nix` · **:9562**, tailnet only
**Client:** `Resources/Glance/messages.js` (one script, BOTH apps) · styles in
`Resources/Glance/cards.css` (`.ms-*`, tokens)
**Where:** a round button **bottom-left on every view** of her MarsBar app (`marsbar:1111`)
and rock's Asgard app (`asgard:8888`), just above the navbar
**Built:** 2026-12-11

Her request (2026-12-08): *"a lil floating icon in the bottom left of the screen that can be
pressed"* to message each other. rock: *"just a msg to show when the app is open so we can msg
each other stuff, need to be able to send ❤️ emojis and stuff"*. So messages show **while an app
is open**: no phone notifications yet (see the end).

```
her phone ──► marsbar:1111/msg-api/* ──► tailscale serve ──┐
                                                           ├──► 127.0.0.1:9562 messages ──► state.json
rock's phone ──► asgard:8888/msg-api/* ──► asgard-app.py ──┘
             (the /events stream rides each app's one-connection mux)
```

---

## What it looks like

- **The button**: round, bottom-left above the navbar (`--ms-bottom`, set in each app's
  `app.css`), a speech bubble with a heart in it. With unread messages it fills with the accent
  colour, pulses gently and carries a red count (*9+* past nine).
- **A message that arrives with the chat shut** pops up beside the button for 7 s with the
  sender's name. Tap it to open the chat. Only messages that arrive **while the page is open**
  pop: the first snapshot after loading sets the high-water mark (`ui.lastN`), so old ones
  never do. Missed ones are counted on the button instead.
- **Hearts**: a message with a heart in it (❤️ 💕 😘 🥰 😍 and the coloured hearts, `LOVE`) sends
  a little burst of hearts floating up from the button, on both phones (from the box when the
  chat is open). None under *reduce motion*.
- **The chat** is a sheet from the bottom (a dialog on a desktop). Its parts:
  - The header: the other person's initial and name, and *Just the two of you* (or the offline
    note).
  - The messages as bubbles: yours on the right in the accent colour, theirs on the left on a
    tile, each with its time. *Today* / *Yesterday* / a weekday / a date separate the days.
    A message that is **only emoji (up to three)** is drawn big with no bubble.
  - **Seen** under your last message once the other person has opened the chat since.
  - A row of quick emoji: ❤️ 😘 🥰 😍 😂 🥺 🤗 👍 😴 🍕 ☕ 🛒. One tap sends it. The row scrolls,
    and its right edge fades to show that. The phone keyboard's own emoji work in the box too.
  - The box (*Message Rock* / *Message Kit-Kat*) and a send button. **Enter sends**,
    Shift+Enter is a new line, and the box grows to five or so lines.
- **Tap one of your own messages** for *Take it back*: it goes from both phones.
- Close with ✕, a tap outside, Esc, or **the phone's back button**. Opening the chat pushes a
  history entry (`{msOpen: 1}`) and back pops it, so back closes the chat and leaves the view
  where it was. The apps' own `popstate` → `apply(location.hash)` sees the same hash and
  changes nothing.
- Each view's end is padded (`html.has-ms #views`, in each `app.css`) so the last card can
  scroll clear of the button. Mid-list, rows scroll under it like any floating button.

The names come from the page: `loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them:
"Rock" })` in MarsBar's `app.js`, the other way round in rock's (`loadLists()`). `who` is
stamped on what that app sends, and it is how "mine" and "unread" are worked out, so the two
apps must use the same two spellings.

## The backend

`messages.py`, stdlib Python, the same shape as `requests-list.py`:

| | |
|---|---|
| `GET /state` | `{sid, v, msgs: [{id, n, by, text, at}], read: {who: n}}` |
| `GET /events` | SSE: `state` on connect and after every change, `ping` every 15 s |
| `POST /send {id, by, text}` | adds one; `n` is a running number the server hands out |
| `POST /read {by, n}` | *by has seen everything up to n*. Only ever moves forward |
| `POST /remove {ids}` | takes them back |

- Writes need `X-Dash: 1` (a cross-site form can't set it) and are **idempotent**. A send
  whose id is already there, or was taken back (`gone`, the last 400), does nothing. So the
  client's queue can retry a send that in fact landed.
- Sending marks your own message read for you.
- Text is trimmed to 1000 characters. Control characters and the bidi overrides are stripped.
  The joiners that hold emoji together (ZWJ, variation selectors) are kept, so 👩‍❤️‍👨 survives.
- **The last 300 messages** are kept. Older ones drop off.
- `sid` changes when a backup is restored, so an open app takes the restored (older) state
  instead of ignoring it as stale.

The client sends **optimistically**: a message shows at once (faded, *sending*), and the queue
posts one write at a time. With no network it waits and retries (2 s, doubling to 30 s), and the
header says *Offline: N waiting, sent when you're back*. A 4xx is dropped (it will never
succeed). A 5xx or network error is retried.

## State and backups

User data: `/var/lib/private/messages/state.json` (DynamicUser's StateDirectory). Backed up to
`/data/.state/backups/messages/` on every stop and nightly at 03:29. The first start of a fresh
install puts the latest back. By hand, on Asgard: `sudo messages-restore` (lists them),
`sudo messages-restore latest`. Same scheme as the shopping list and requests
(`Claude/shopping.md`).

## Phone notifications — not built

rock asked (2026-12-11) how hard notifications would be and whether they're a security risk.
The answer given:
- Not a risk if they stay self-hosted. The phone app keeps its own connection to Asgard over
  Tailscale, nothing is opened to the internet, and nothing goes through Google.
- What it costs:
  - Android insists on a permanent *connected* notification while it runs. It can be
    collapsed, not removed.
  - Some battery.
  - It works only while Tailscale is on.
  - On a Samsung the app's battery setting needs *Unrestricted*.
  - One app update on each phone (bump `code` in `_phone-app.nix`).
- **Firebase** push avoids the permanent notification but needs Google's libraries in the APK
  and sends every message through Google.

Built later, it would be a foreground service in `Resources/Phone-App/Main.java`. It needs
`POST_NOTIFICATIONS`, `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_REMOTE_MESSAGING` and a boot
receiver. It would hold `/msg-api/events` open and notify on a `state` with a new `n` from the
other person. Nothing on the server would change.

## Trying it without Asgard

```bash
MSG_PORT=19562 MSG_STATE=/tmp/msg.json python3 Resources/Messages/messages.py &
```

Add `"/msg-api":19562` to the app server's `APP_PROXY` and symlink `messages.js` into its
directory (`Claude/marsbar.md` → *Trying it without Asgard*). Two browser contexts, one per
app, make a conversation. ⚠ Headless Chromium draws rock's rain on a software renderer, so
slowly that taps on his app time out. Launch that browser with `--disable-webgl`.
