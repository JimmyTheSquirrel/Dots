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
is open**, and then (rock, the same day: *"do the push notifications"*) the **phone apps** put
them in Android's notifications while they're shut, with Reply and ❤️ on the notification
(*Phone notifications*, below). ⚠ **Not yet run on a phone.**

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
  - The header: **My Honey ❤️** with a heart for the avatar, and *Just the two of you* (or the
    offline note). Both chats call the other person that (below).
  - The messages as bubbles: yours on the right in the accent colour, theirs on the left on a
    tile, each with its time. *Today* / *Yesterday* / a weekday / a date separate the days.
    A message that is **only emoji (up to three)** is drawn big with no bubble.
  - **Seen** under your last message once the other person has opened the chat since.
  - Emoji come from the phone keyboard. A row of twelve quick ones sat above the box at first;
    rock dropped it the same day ("we can send using our own keyboards").
  - The box (*Message My Honey ❤️*) and a send button. **Enter sends**,
    Shift+Enter is a new line, and the box grows to five or so lines.
- **Tap one of your own messages** for *Take it back*: it goes from both phones.
- Close with ✕, a tap outside, Esc, or **the phone's back button**. Opening the chat pushes a
  history entry (`{msOpen: 1}`) and back pops it, so back closes the chat and leaves the view
  where it was. The apps' own `popstate` → `apply(location.hash)` sees the same hash and
  changes nothing.
- Each view's end is padded (`html.has-ms #views`, in each `app.css`) so the last card can
  scroll clear of the button. Mid-list, rows scroll under it like any floating button.

The names come from the page: `loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them:
"Rock", call: "My Honey ❤️" })` in MarsBar's `app.js`, the other way round in rock's
(`loadLists()`). `who` is stamped on what that app sends, and it is how "mine" and "unread" are
worked out, so the two apps must use the same two spellings.

`call` is only what the chat **shows** for the other person: the header, its avatar (the name's
emoji, or its first letter), the box's placeholder and the pop-up by the button. rock asked for
*My Honey ❤️* both ways (2026-12-11): in the chat, and then in the phone notifications too
(the APK's own `call`, below). It is never stored or sent, so the backend, the shopping list and
requests still say *Rock* / *Kit-Kat*.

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

## Phone notifications (the phone apps, 2026-12-11)

**Self-hosted, no Google.** Each phone app runs a foreground service,
`Resources/Phone-App/Notify.java`, that holds the same stream the chat uses open:
`<app url>msg-api/events?ping=270`. For Kit-Kat that is `marsbar:1111` (the serve mount); for
rock, `asgard:8888` (asgard-app.py's proxy). Nothing new is opened to the internet, and it
works only while Tailscale is on. Reply and ❤️ POST `send` then `read` the way the page does
(`X-Dash: 1`), so a reply from the notification also shows *Seen* on the other phone.

What it shows:
- A message from **the other person** that this phone hasn't read: `n > read[who]`.
- One notification for all of them: title the name, the latest message as the text, up to six
  lines when expanded, and the count. Tapping it opens the app **with the chat open**
  (`window.AsgardMessages.open()`, or `__asgardOpenChat` when the page is still loading).
- It **sounds only for something new**. A number higher than the last one it notified is kept
  in the app's prefs. On the very first connection, and when the conversation starts afresh (a
  new `sid`), everything already there counts as old.
- Gone once read anywhere: a `read` on this phone's name clears it on the next `state`.
- Opening the app clears it too (the page shows the count). Swiping it away or opening the app
  keeps it gone until a **new** message comes. Messages taken back update a notification that is
  still showing, quietly.
- Nothing while the app is on screen: the page pops it itself.

Who's who comes from the APK: `my.phoneApps.<name>.who/.them` → `assets/app.properties`, spelt as
`app.js` gives `messages.js` (*Rock* / *Kit-Kat*). An app with no `who` has no notifications.
What the notifications **call** the other person is `my.phoneApps.<name>.call` (*My Honey ❤️* on
both, like the chat; empty means `them`): the title, *Ready for messages from …*, the reply box
and *Not sent*. `them` still decides whose messages are whose. ⚠ `app.properties` is read as
**UTF-8** (`load(Reader)`), because plain `Properties.load(InputStream)` is Latin-1 and would
garble the heart.

What it costs, as told to rock before it was built:
- Android insists on a *Ready for messages from …* notification while the listener runs. It sits
  in its own channel, **Staying connected**, at the lowest importance. Hold it and turn that
  channel off to hide it; messages still come.
- A little battery. It is why the phone asks for a ping only every **270 s**: each one wakes the
  phone. The chat's own stream pings every 15 s. It reconnects 5 s after a drop, backs off to
  5 min while Asgard can't be reached, and retries at once when the network changes (Tailscale
  coming back). Two missed pings (10 min) count as a dead connection.
  - The proxy holds such a stream for up to 660 s of quiet (`STREAM_IDLE_ALONE` in
    asgard-app.py). The mux's 75 s would cut every phone off.
  - `?ping=` takes 15 to 600 (`messages.py`).
- A **Samsung** puts the listener to sleep unless the app's battery setting is *Unrestricted*.
  The chat asks for it (below).

**In the chat** (the phone app only; `messages.js` → `phone()`/`paintPhone()`, which asks the
app's `AsgardPhone.notifyState()` for `{able, on, allowed, unrestricted}`):
- A **bell** in the header turns notifications on or off **for this phone** (`setNotify`; on by
  default).
- When Android has them off: *Android has notifications off for this app…* with **Turn on**.
  That is Android's own question while it will still ask, and the app's notification settings
  once it won't.
- When the app isn't exempt from battery optimisation: *So messages reach you while the phone
  sleeps…* with **Allow** (Android's own dialog) and **Not now** (remembered in that phone's
  `localStorage`, `ms-bg-later`).
- The first open of the new build asks for notification permission once (Android 13+).

The Android parts:
- Service type **`specialUse`**, chosen over `dataSync` and `remoteMessaging`: `dataSync` may
  not start at boot on Android 15 and is capped at 6 h a day.
- `Boot.java` starts the listener after a restart and after an update (`MY_PACKAGE_REPLACED`).
  Opening the app does too.
- A listener the system killed and can't restart in the foreground stops rather than crash. The
  next open, boot or update brings it back.
- See `Claude/phone-apps.md`.

**Firebase** (Google's push) was the other way. It needs no permanent notification, but it puts
Google's libraries in the APK and sends every message through Google. Not used.

## Trying it without Asgard

```bash
MSG_PORT=19562 MSG_STATE=/tmp/msg.json python3 Resources/Messages/messages.py &
```

Add `"/msg-api":19562` to the app server's `APP_PROXY` and symlink `messages.js` into its
directory (`Claude/marsbar.md` → *Trying it without Asgard*). Two browser contexts, one per
app, make a conversation. ⚠ Headless Chromium draws rock's rain on a software renderer, so
slowly that taps on his app time out. Launch that browser with `--disable-webgl`.
