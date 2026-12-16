# Requests — Kit-Kat's list of changes and fixes, shared between both dashboards

**Backend:** `Resources/Requests-List/requests-list.py` · unit `requests-list` from
`Modules/Server/requests.nix` · **:9561**, tailnet only
**Client:** `Resources/Glance/requests.js` (one script, BOTH dashboards) · styles in
`Resources/Glance/cards.css` (`.rq-*`, tokens)
**Where:** her MarsBar app → the **Requests** tab · rock's Asgard app
(`asgard:8888`) → **Lists → Requests**, titled *Kit-Kat's requests* (`Claude/asgard-app.md`;
until 2026-12-10 the admin Glance's **Requests** page)
**Built:** 2026-12-08

Instead of word of mouth: she writes down what she'd like changed or fixed, **one thing per
entry**, on her MarsBar; rock sees the same list on his Requests page, copies what he's taking
on (numbered text, ready to paste into a Claude Code session) and takes those off.

**Deliberately just a list.** A first mockup had statuses (*new / working on it / done*),
replies and a bug-or-idea form; rock wanted it plainer — *"Don't need to be tracking stuff like
that since we'll be removing stuff as I send it to you for action"*. So: no statuses, no
threads, no categories. An entry is on the list until someone removes it. Don't add tracking
back without asking.

```
her phone ──► marsbar:1111/req-api/* ──► tailscale serve ──┐
                                                           ├──► 127.0.0.1:9561 requests-list ──► state.json
rock's browser ──► asgard:9561 (tailnet, CORS) ────────────┘        (one SSE stream per open card)
```

---

## Her card (MarsBar)

- A **Requests** heading in the handwritten face (the shopping card's Dancing Script) with a
  line drawing — a notepad, a pencil that writes and a little bug that fidgets — and *N on the
  list* under it.
- A roomy box, *Something to fix, or something you'd like*, and **Add to the list**; under it
  *One thing per entry. Rock takes them off once he's on it.*
- The entries, **newest first**. Her own say only when (*Today*, *Yesterday*, *6 Dec*); rock's
  say *Added by Rock · 3 Dec*; a reworded one adds *· changed*.
- **Tap an entry to change its words** (Cancel / Save; Esc and Ctrl+Enter work on a keyboard).
  The open editor keeps her typing and focus while other changes arrive — the rows are keyed
  by id, and the open one is never repainted.
- **×** takes one off, with **Undo** in the toast.

## His page (Asgard)

`Requests`, a `slim` page after Shopping: the list card (rune *berkano*, a clipboard icon) and,
beside it, **What gets copied** (rune *inguz*, the copy icon).

- An **Add one yourself** line (Enter adds) — his show on hers as *Added by Rock*.
- A **tick** on every entry, **Tick all / Untick all**, and **Copy** — *Copy 2* with two
  ticked, *Copy all 6* with none.
- A **pencil** on every entry (2026-12-16, his request: *"edit button on requests to add
  context"*) opens the same editor hers has, roomier, headed *Kit-Kat · Today · add what Claude
  should know*. It changes the entry's words for **both** of them (it's `items/edit`, the whole
  text), so context added there also goes out with Copy, and her card shows *· changed*.
- After a copy: **Copied 2. Take them off the list? — Keep / Remove 2**. Remove takes them off
  her list too; Undo is in the toast. Ticking anything again drops the question.
- **What gets copied** shows exactly the text Copy puts on the clipboard:

  ```
  Requests from the dashboards (8 Dec 2026)

  1. Can the pantry be sorted by what we buy most?
     (Kit-Kat, 8 Dec)

  2. The PS5 controller says connected but nothing moves in Kodi.
     Only Forget and pairing it again fixes it.
     (Kit-Kat, 6 Dec)
  ```

⚠ **The clipboard on http.** Both dashboards (her MarsBar app, rock's app) are plain http, which is not a secure context, so
`navigator.clipboard` doesn't exist there. `copy()` uses it only when it does, and otherwise a
hidden textarea + `document.execCommand("copy")` — which works because it runs inside the
click. If even that fails, the toast says so and the text in *What gets copied* is selected,
ready for Ctrl+C. (Tested on a non-localhost http origin — `127.0.0.1` IS a secure context,
so testing on it proves nothing.)

⚠ **Seven tabs** (the admin Glance, gone 2026-12-10 — rock's app has five tabs, Requests under Lists). The Requests page made Asgard's nav seven tabs, and on a `slim` page the bar
is only 869px: TERMINAL ran under the colour picker. The tabs' side padding went 1.4em → 1em
and their letter-spacing 0.16em → 0.14em (`asgard.css` → `.nav-item`), which fits seven with
room to spare at every width. An **eighth page will overflow again** — measure before adding.

---

## From a terminal — and for Claude Code

`requests` (Sisyphus, admin only — `Modules/Shell/deploy-tools.nix`, body in
`Resources/Scripts/requests.sh`) reads the same list straight from Asgard, so "list the
requests" in a Claude Code session on Sisyphus needs no copy and paste:

```
requests              the list: the same numbered text Copy gives
requests done 1 3     take numbers 1 and 3 off (her card too)
requests done all     everything in the last listing
requests undo         put back what the last `done` took off
requests --json       the raw list
```

- The numbers are the **last listing's** (kept in `~/.cache/requests-last`), not the list as
  it is now — if she adds one between `requests` and `requests done 2`, nothing shifts, and
  `done` never touches an entry nobody has seen.
- It tries `asgard`, `asgard-1`, then the tailnet IP (`REQUESTS_HOSTS` overrides), like
  `minecraft-mods` — the 2026-11-23 `asgard-1` rename is why.
- ⛔ **Tailnet only.** A cloud Claude Code session (claude.ai/code) isn't on the tailnet and
  can't reach :9561, so there the way in is still Copy on the Requests page and a paste — or
  connect Sisyphus to the session with Remote Control, and the command runs there.

## The backend

`GET /events` (SSE: the whole list on connect and after every change, `ping` every 15 s) ·
`GET /state` · and four writes, each needing `X-Dash: 1` and answering `{ok, state}`:

| POST | body | |
|---|---|---|
| `/items/add` | `{id, text, by?}` | `id` is the client's own (`[a-z0-9]{6,16}`) |
| `/items/edit` | `{id, text}` | the whole new text; 404 *that one has been taken off the list* |
| `/items/remove` | `{ids: [...]}` | |
| `/items/restore` | `{items: [{id, text, by?, at?, edited?}]}` | Undo — back in its place in time |

**Every write is idempotent**, because the client queues what it couldn't send (her phone on
one bar) and retries. An add carries its id and does nothing if that id is on the list **or
was and has been removed** (`gone`, the last 400 removed ids) — so an add retried after rock
already took it off can never bring it back. Undo goes through restore, which is allowed to.

The client is **optimistic** the same way as `shopping.js`: the server's state is never
edited; what's drawn is that plus the queue of unconfirmed changes replayed on top; with no
network the card's foot says *Offline — 1 change waiting, sent when you're back*.

**Limits:** 200 entries (the add refuses with *the list is full*), 1000 characters an entry
(line breaks kept, at most one blank line), 20 for a name, 64 KB a body. Text is cleaned of
control and bidi characters; the client escapes everything it draws. CORS only for the
`_origins.nix` origins; :9561 is not in `allowedTCPPorts`.

## Data and backups

It is **user data**: `/var/lib/private/requests-list/state.json` (DynamicUser's
StateDirectory). The same scheme as the shopping list:

- backed up to **`/data/.state/backups/requests-list/`** (the 8TB, which a reinstall never
  formats) on **every stop** and nightly at **03:23**, 60 distinct versions kept;
- **restored by itself** on the first start of a fresh install (with a new `sid`, so open
  dashboards take it instead of ignoring it as stale);
- `sudo requests-list-restore` lists the backups; `… latest` or `… <file>` puts one back
  (the stop backs up what was there first, so a restore can itself be undone).

## Styling

`requests.js` builds the card from the **shopping list's parts** — `.sh-in`, `.sh-btn`,
`.sh-x`, `.sh-empty`, `.sh-foot`, `.sh-toast`, the `.sh-hero` heading and the `.sh-ill` line-art
classes — so her purple (and, while it lasted, the admin Glance's HUD squaring) reach it with no rules of their own. Its
own rules are `.rq-*` in `cards.css`, tokens only (never a literal colour); the drawing adds
`.rq-ill .bug` / `.pencil`, still for reduced motion via `.sh-ill *`. The two card icons were
`note` and `copy` in the admin Glance's `hud.py` (gone); rock's app draws its own.

⚠ Renaming an `.sh-*` class in the shopping card renames it here too.

## Running it by hand

```bash
REQ_PORT=9561 REQ_STATE=/tmp/req.json python3 Resources/Requests-List/requests-list.py
```

The client takes its API from `data-api` on its script tag — `req-api` in rock's app (a
mount the app proxies to :9561, so no CORS) and `/req-api` on MarsBar (her serve mount). To
try the app's copy locally, run `asgard-app.py` with `APP_PROXY` pointing `/req-api` at it
(`Claude/asgard-app.md` → Testing).

## Files

| File | What |
|---|---|
| `Resources/Requests-List/requests-list.py` | the backend |
| `Resources/Glance/requests.js` | the client, both dashboards |
| `Resources/Glance/cards.css` | `.rq-*` |
| `Modules/Server/requests.nix` | the unit, backups, nightly timer, `requests-list-restore` |
| `Resources/Asgard-App/app.js`, `index.html` | rock's copy: the Lists → Requests view and the script tag (`data-admin`, `data-who="Rock"`) |
| `Resources/MarsBar-App/index.html`, `app.js` | her copy: the Requests tab and the script tag (`data-who="Kit-Kat"`) |
| `Modules/Server/marsbar.nix` | her `/req-api` serve mount (and the app's stream proxy to it) |
| `Resources/Scripts/requests.sh` | the `requests` command (Sisyphus), packaged in `Modules/Shell/deploy-tools.nix` |
