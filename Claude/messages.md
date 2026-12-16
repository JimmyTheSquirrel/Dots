# Messages — little messages between rock and Kit-Kat, on both apps

**Backend:** `Resources/Messages/messages.py` · unit `messages` from
`Modules/Server/messages.nix` · **:9562**, tailnet only
**Client:** `Resources/Glance/messages.js` (one script, BOTH apps) · styles in
`Resources/Glance/cards.css` (`.ms-*`, tokens)
**Where:** **a bar in the top bar**, on every view, of both apps: her MarsBar (`marsbar:1111`)
and rock's Asgard app (`asgard:8888`). Holding it opens a circle in the middle of the screen.
**Built:** 2026-12-11

Her request (2026-12-08): *"a lil floating icon in the bottom left of the screen that can be
pressed"* to message each other. rock: *"just a msg to show when the app is open so we can msg
each other stuff, need to be able to send ❤️ emojis and stuff"*. Then (rock, 2026-12-11: *"do
the push notifications"*) the **phone apps** put them in Android's notifications while they're
shut (*Phone notifications*, below). rock's phone runs a pre-1.4 build (2026-12-16: its *Ready for
messages* shows); the rest is not yet checked on a phone.

⭐ **Fleeting, not a chat** (rock, 2026-12-11): the first build was a chat sheet with bubbles,
days, *Seen* and *Take it back*, and rock found it *"too formal"*. He asked for *"a little popup
where messages are fleeting … press and hold a lil icon and you can drag up to send a heart,
left to send I love you, right to send a boop and down to exit"*, and then *"short tap still
lets us send a small message which does have short history (2 days?)"*. So the only history is
**the last two days**, in the box a tap opens, and the server forgets anything older. Don't add
the chat back (days of history, *Seen*, *Take it back*) without asking. (The chat is in git at
`90d2662` if it's ever wanted.) The right-hand way was a book 📖 for an hour: rock meant *boop*.

```
her phone ──► marsbar:1111/msg-api/* ──► tailscale serve ──┐
                                                           ├──► 127.0.0.1:9562 messages ──► state.json
rock's phone ──► asgard:8888/msg-api/* ──► asgard-app.py ──┘
             (the /events stream rides each app's one-connection mux)
```

---

## What it looks like

- **A bar in the top bar of both apps** (2026-12-16). rock asked first (*"move the chat to
  the top of the screen in the top bar, replacing the what's-watching thing … selecting I love
  you is too hard"*), and on seeing her round button still in the corner: *"i wanted to remove
  that and place it on the top bar"*, and yes, hers too. `loadScript(…, { into: "tb-msg" })`
  fills `#tb-msg` in each app's `index.html` with `.ms-fab.ms-bar`: the chat icon (a speech
  bubble with a heart) and *My Honey ❤️*. It took the place of what's playing in his top bar
  and what's on the TV in hers; Home's *Watching* / *On the TV* cards still have those. While
  messages are **waiting to pop up** it fills with the accent colour, pulses gently and
  carries a red count (*9+* past nine). A dashed amber edge means sends are waiting for Asgard.
  ⚠ With no `into`, or no such element, the script draws nothing: **there is no corner button
  any more.**
  - **Its name is whole or not there** (rock: *"no issues with phone screen size"*): half a
    name reads as broken, so `snug()` measures it. Short of room the top bar gets
    `.ms-tight` and each app's `app.css` drops **its own name** (*Asgard*, *MarsBar*), keeping
    the dot or the flower; still short, the bar is **just its icon** (`.ms-fab.snug`, a round
    button). Kit-Kat's top bar is tight at 360 px (most Samsungs), both at 320; from 384 px
    everything shows. Measured again whenever the bar's room changes (a rotation, *12:52 PM*
    being wider than *1:52 AM*), by a `ResizeObserver` that waits a frame, so it never loops.
- **Hold it: a circle in the middle of the screen** (`.ms-ring`; Kit-Kat, 2026-12-16: *"the
  circle in the middle with the top side of the circle being the close but to open the menu
  its holding down the top little bar"*; rock: the same on his). After 240 ms held, or as
  soon as the finger moves 12 px, the page dims, the bar lights up in the accent (its header
  is lifted over the dim, `.ms-over`) and the circle opens in **four parts** (`.ms-fan`):
  - **✕ on top** (grey: it only closes), **I love you** left, **Boop!** right (the words in
    the handwriting font), **❤️ at the bottom**. `WAYS` in `messages.js`, each a quarter
    round its `at`.
  - **Slide onto a part and let go** to send it. It goes by **where the finger is**
    (`wayAt()`): in that part's quarter, from a little way into the hole in the middle to
    28 px past its edge (`REACH`, so an overshoot still counts). The part under the finger
    fills with the accent and steps out, with a tiny buzz. Letting go on ✕ closes.
  - **Let go on no part and it stays open** (`stay()`, `.ms-ring.stay`, which takes the taps
    itself): **tap a part** to send it, or **✕, the middle or anywhere else** to close; so do
    a press on the top bar (which then does nothing else), Esc, and the phone's **back
    button** (it pushes a history entry, `{msRing: 1}`, and takes it back on any close; its
    own step back is skipped, `ui.backing`). A tap's `touchend` is cancelled, or the
    browser's click after it would land on the page under the closing circle.
  - What was sent lifts off and fades (`.ms-fly`).
  - `circle()` draws it each time it opens, and again on a rotation: SVG quarter rings
    (corners rounded by a stroke of their own colour, tinted with the accent), in the middle
    of the screen (lower on a short one, so it clears the top bar), as big as the phone
    allows (a 176 px radius at most, 148 on a 320 px phone, about 120 on a phone on its
    side). Its geometry is px for that reason, and the words scale with it (`--fk`).
  - ⚠ **Nothing may touch a part's edge** (rock, of the counts the half-circle had: *"make
    sure the numbers don't hit that line"*). `settle()` places each word after it's drawn: it
    measures it 3 px bigger all round (emoji and the handwriting draw past their boxes) and
    12% bigger again (a picked part grows), and tries spots from the middle of its part
    outwards until it clears the outer edge by 12 px, the hole and the sides by 8; where no
    spot does, it is a size smaller (`--sk`, ×0.9 a step) and it tries again. So *I love you*
    comes out a little smaller than *Boop!*. It runs again once the fonts load. Checked on
    both apps on six phones (Galaxy S9+ and S8, Pixel 7, iPhone 15 Pro Max, and a Galaxy S8
    and an iPhone SE on their side), every part picked and not: no word nearer an edge than
    12 px; and every way in and out (slide and let go, slide past an edge, slide onto ✕, let
    go and tap a part, ✕, outside, the middle, the bar, Back) did what it says, with no click
    reaching the page.
  - Before: for a day (2026-12-16) a half-circle hung under the bar, picked by the direction
    of the drag (down-left, down, down-right), with the counts on it (in git at `6575665`);
    before that a full ring round the button, once with a fourth part, down ✕ Close, which
    went because it looked as if you had to pick it (in git at `f9dae70`). From her old
    corner button, *I love you* meant dragging to 13 px from the screen's left edge.
  - These are plain messages (`❤️`, `I love you`, `Boop!`), so the other side shows them like
    any other. `WAYS` in `messages.js` is the list. The phone notifications send the same
    *I love you* (`Notify.LOVE`). A typed *boop* counts too (`BOOP_RE`).
- **Tap it** (or Enter/Space on a keyboard): a box (`.ms-box`) drops down from the bar with
  **the last two days** (`.ms-log`, `KEEP_S`) and a line to type one:
  - Theirs on the left on a tile, yours on the right in the accent, each with its time; *Today* /
    *Yesterday* where the day changes. Only emoji (up to three) is drawn big with no bubble;
    *I love you* and *Boop!* in the handwriting font. It scrolls, and opens at the newest.
  - **Enter sends**, Shift+Enter is a new line. The box **stays open** after a send, and the
    message joins the list. Emoji come from the phone's keyboard.
  - While it's open, what comes in **goes straight into the list** (and counts as read) instead
    of popping up. Hearts and boops still do their thing.
  - Close with ✕, a tap outside, Esc or the phone's back button (it pushes a history entry,
    `{msOpen: 1}`). It hangs from the top, so the keyboard never covers it. In the phone app it
    holds the notifications bell and Android's tip line (*Phone notifications*, below).
  - ⚠ Focus is fiddly here, and both traps were hit: the box moves as the line gains or loses
    focus, so (1) the bar cancels `touchend`, or the browser's mouse events after a tap land
    on the box (now over the bar) and drop the focus, and (2) the box's buttons cancel
    `mousedown`, or the line's blur moves the box out from under the finger and the tap on ✕ is
    lost. The blur's re-fit also waits 200 ms.
- **What comes in pops up** under the bar, centred (`.ms-pop`), with the sender's name, then
  floats back up into it and fades. One at a time: the next waits its turn. A short one stays 4 s, a long one up to
  12 s, an emoji-only one (drawn big), an *I love you* or a *Boop!* (in the handwriting font)
  4.5 s. Tap it to skip.
- **Read** means popped up, or shown in the open box, on a phone that's looking (the page
  visible, the circle shut). That is what clears the other phone's count and this phone's
  notification.
- **Opening the app** pops up what came while it was shut: the **last five** unread ones. Older
  ones are just marked read as those pop.
- **Hearts**: a message with a heart in it (❤️ 💕 😘 🥰 😍 and the coloured hearts, `LOVE`), or
  an *I love you* (`LOVE_RE`), sends a little burst of hearts floating up from the bottom of the screen, on
  both phones. A **boop** squishes and wobbles the other phone's bar (`.booped`) and buzzes
  it. None of it under *reduce motion*, which also turns off the other animations (the buzz
  stays).
- **The counts: hearts, I love yous and boops**, **a secret** (Kit-Kat's request, 2026-12-16,
  hearts as *"a secret feature"*; rock the same day: one count *for you both*, and then boops
  and I love yous too, **each its own**). Every message either of them sends counts one towards each of
  the three it is, however many it holds:
  - a **heart**: `HEART_RE` in `messages.py`, ❤ ♥ ❣ and the coloured and sparkly hearts,
    **not** 💔, and not the faces (😘 🥰 😍);
  - an **I love you**: `LOVE_RE`, *I love you* (or *u*) anywhere, or a message starting
    *love you* / *love ya*; not *I love your …*;
  - a **boop**: `BOOP_RE`, *boop* (*booop* …) anywhere.
  So *I love you ❤️* is one I love you and one heart. They are `KINDS` in `messages.py`.
  - ⭐ **No number is shown anywhere** and the snapshot doesn't carry them: only `cheer`, the
    last milestone of each, comes down. For a day they were shown on the half-circle while the
    bar was held (*37 · next 50*, an arc filling to the next milestone; rock's ask), then rock:
    *"she did want that to be hidden, that's on me"*. Don't show them again without asking
    (the code is in git at `6575665`).
  - At **10, 20, 50, 100, 200, 500, 1000, 2000, 5000 …** of any of them both phones set off
    **fireworks** (a canvas over everything, the last rocket bursting into a heart) and a note
    in the lower middle, *100 / hearts ❤️* (or *I love yous*, *boops*) */ sent between you
    two*, for 6.5 s or until tapped. The server keeps the last milestone of each (`cheer`).
  - Each phone goes off **once** per milestone of each (`localStorage["ms-cheer"]` for hearts,
    `"ms-cheer-love"`, `"ms-cheer-boop"`), a moment after the message that got there, once
    nothing is popping up and the circle is shut (`milestone()`, `cheer()` in
    `messages.js`); two at once go one after the other. One that's over two days old when a
    phone first sees it (a fresh install) is only noted. Under *reduce motion* the note shows
    without the fireworks.
  - They started counting from the messages still kept when each count first ran (two days'
    worth; the hearts' count was briefly a lone `hearts`, which `load()` moves into
    `counts`), and forgetting a message doesn't take its count off.

The names come from the page: `loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them:
"Rock", call: "My Honey ❤️", into: "tb-msg" })` in MarsBar's `app.js`, the other way round in rock's
(`loadLists()`). `who` is stamped on what that app sends, and it is how "mine" and "unread" are
worked out, so the two apps must use the same two spellings.

`call` is only what the screen **shows** for the other person: the name on a pop, the box's
placeholder. (The list has no names: left is them, right is you.) rock asked for *My Honey ❤️* both ways (2026-12-11), and in the phone notifications
too (the APK's own `call`, below). It is never stored or sent, so the backend, the shopping list
and requests still say *Rock* / *Kit-Kat*.

## The backend

`messages.py`, stdlib Python, the same shape as `requests-list.py`:

| | |
|---|---|
| `GET /state` | `{sid, v, msgs: [{id, n, by, text, at}], read: {who: n}, cheer: {heart\|love\|boop: {m, at}}}`, never the counts (a secret, kept in `state.json`) |
| `GET /events` | SSE: `state` on connect and after every change, `ping` every 15 s |
| `POST /send {id, by, text}` | adds one; `n` is a running number the server hands out |
| `POST /read {by, n}` | *by has seen everything up to n*. Only ever moves forward |
| `POST /remove {ids}` | takes them back |

- Writes need `X-Dash: 1` (a cross-site form can't set it) and are **idempotent**. A send
  whose id is already there, or was taken back (`gone`, the last 400), does nothing. So the
  client's queue can retry a send that in fact landed.
- Sending marks your own message read for you.
- A send adds one to each count it is (`kinds()`) and moves that kind's `cheer` on at a
  milestone. A retried send does nothing, so it can't count twice.
- Text is trimmed to 1000 characters. Control characters and the bidi overrides are stripped.
  The joiners that hold emoji together (ZWJ, variation selectors) are kept, so 👩‍❤️‍👨 survives.
- **Two days**, then a message is forgotten (`KEEP_SECONDS`, rock's two days): on start, on
  every send and by an hourly sweep that pushes the new state to the open apps. Never more than
  300 either. A forgotten id goes into `gone` like a taken-back one, so a very late retry of its
  send can't bring it back. The backups therefore hold two days at most.
- `sid` changes when a backup is restored, so an open app takes the restored (older) state
  instead of ignoring it as stale.

The client sends **optimistically** and queues: one write at a time. With no network it waits and
retries (2 s, doubling to 30 s); the bar gets a dashed edge and the box says *Waiting for
Asgard. It sends when it's back.* A 4xx is dropped (it will never succeed). A 5xx or network
error is retried.

`remove` (take back) is still in the backend, but nothing in the apps uses it since the chat went.

## State and backups

User data: `/var/lib/private/messages/state.json` (DynamicUser's StateDirectory). Backed up to
`/data/.state/backups/messages/` on every stop and nightly at 03:29. The first start of a fresh
install puts the latest back. By hand, on Asgard: `sudo messages-restore` (lists them),
`sudo messages-restore latest`. Same scheme as the shopping list and requests
(`Claude/shopping.md`).

## Phone notifications (the phone apps, 2026-12-11)

**Self-hosted, no Google.** Each phone app runs a foreground service,
`Resources/Phone-App/Notify.java`, that holds the same stream the page uses open:
`<app url>msg-api/events?ping=270`. For Kit-Kat that is `marsbar:1111` (the serve mount); for
rock, `asgard:8888` (asgard-app.py's proxy). Nothing new is opened to the internet, and it
works only while Tailscale is on. ❤️, *I love you* (1.2) and Reply POST `send` then `read` the
way the page does (`X-Dash: 1`), so answering from the notification also counts as reading.

What it shows:
- A message from **the other person** that this phone hasn't read: `n > read[who]`.
- One notification for all of them: title the name, the latest message as the text, up to six
  lines when expanded, and the count. Tapping it opens the app, where the unread ones pop up by
  themselves. If none is waiting (read on the other phone, say) it opens the box on the last two
  days, without the keyboard (`window.AsgardMessages.open()`, or `__asgardOpenChat` when the
  page is still loading).
- It **sounds only for something new**. A number higher than the last one it notified is kept
  in the app's prefs. On the very first connection, and when the conversation starts afresh (a
  new `sid`), everything already there counts as old.
- Gone once read anywhere: a `read` on this phone's name clears it on the next `state`.
- Opening the app clears it too (the page pops them up). Swiping it away or opening the app
  keeps it gone until a **new** message comes. Messages taken back update a notification that is
  still showing, quietly.
- Nothing while the app is on screen: the page pops it itself.

Who's who comes from the APK: `my.phoneApps.<name>.who/.them` → `assets/app.properties`, spelt as
`app.js` gives `messages.js` (*Rock* / *Kit-Kat*). An app with no `who` has no notifications.
What the notifications **call** the other person is `my.phoneApps.<name>.call` (*My Honey ❤️* on
both, like the page; empty means `them`): the title, *Ready for messages from …*, the reply box
and *Not sent*. `them` still decides whose messages are whose. ⚠ `app.properties` is read as
**UTF-8** (`load(Reader)`), because plain `Properties.load(InputStream)` is Latin-1 and would
garble the heart.

What it costs, as told to rock before it was built:
- Android insists on a *Ready for messages from …* notification while the listener runs. It sits
  in its own channel, **Staying connected**, and that channel switched off hides it for good;
  messages still come.
  - **1.4 (2026-12-16, Kit-Kat: it was "permanent"):** a **tap on it opens that one switch**
    (Android's page for the channel), the message box offers **Hide it** (below), and it is
    posted **once per run** of the listener. Before, every app open and every tap of Reply or ❤️
    started the service again and re-posted it, so a swipe never stuck. A start while it is
    already in the foreground needs no second `startForeground`; Android only asks one that
    isn't. `setOngoing(true)` is gone, so Android 13 lets it be swiped too.
  - ⚠ **Back on every app open?** Then the phone runs a build from **before 1.4**: its text
    says *Hold this to hide it* (1.4's says *Tap to hide this*). rock's phone did, 2026-12-16.
    Update it (the app's **Settings** card, once Asgard has 1.4), or, on any build, **hold the
    notification and switch off *Staying connected*** — that hides it for good and messages
    still come.
  - ⚠ **No app can start it hidden.** Android raises a foreground service's channel to LOW the
    first time it posts, whether the app made it MIN (it was) or NONE, unless the **user** has
    set the channel's importance since. So it has to be her switch; don't try a new channel at
    NONE to dodge it.
- A little battery. It is why the phone asks for a ping only every **270 s**: each one wakes the
  phone. The page's own stream pings every 15 s. It reconnects 5 s after a drop, backs off to
  5 min while Asgard can't be reached, and retries at once when the network changes (Tailscale
  coming back). Two missed pings (10 min) count as a dead connection.
  - The proxy holds such a stream for up to 660 s of quiet (`STREAM_IDLE_ALONE` in
    asgard-app.py). The mux's 75 s would cut every phone off.
  - `?ping=` takes 15 to 600 (`messages.py`).
- A **Samsung** puts the listener to sleep unless the app's battery setting is *Unrestricted*.
  The message box asks for it (below).

**In the message box** (tap the bar; the phone app only; `messages.js` →
`phone()`/`paintPhone()`, which asks the app's `AsgardPhone.notifyState()` for `{able, on,
allowed, unrestricted, link}`):
- A **bell** at the top turns notifications on or off **for this phone** (`setNotify`; on by
  default).
- When Android has them off: *Android has notifications off for this app…* with **Turn on**.
  That is Android's own question while it will still ask, and the app's notification settings
  once it won't.
- When the app isn't exempt from battery optimisation: *So messages reach you while the phone
  sleeps…* with **Allow** (Android's own dialog) and **Not now** (remembered in that phone's
  `localStorage`, `ms-bg-later`).
- While *Ready for messages* still shows (`link`, 1.4: the listener runs and the channel isn't
  off): *The "Ready for messages" notification can go…* with **Hide it** (`hideLink()`: the
  channel's page in Android's Settings) and **Keep it** (`ms-link-keep`). Back from Settings
  with it off, the app's `onResume` has the box look again and the line goes. It comes after
  the two above: notifications that work matter more than a quiet shade.
- The first open of the new build asks for notification permission once (Android 13+).
- The circle's buzz is `navigator.vibrate`, which a WebView ignores without the `VIBRATE`
  permission (1.2 has it; no prompt).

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

Add `"/msg-api":19562` to the app server's `APP_PROXY` (rock's server needs **all** its mounts:
the mux answers 400 to a stream it doesn't carry, and then no stream works) and symlink `messages.js` into its
directory (`Claude/marsbar.md` → *Trying it without Asgard*). Two browser contexts, one per
app, make a conversation. ⚠ Headless Chromium draws rock's rain on a software renderer, so
slowly that taps on his app time out. Launch that browser with `--disable-webgl`.

The drag needs real touch pointer events: Playwright's `touchscreen` only taps, so send
`Input.dispatchTouchEvent` (touchStart / touchMove / touchEnd) through a CDP session on a
`hasTouch` context.
