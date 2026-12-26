--!nonstrict
-- The window. Everything it shows comes from the service's "status" and "job"
-- state (see service.luau); everything it does goes back as a "cmd", except
-- three things it does itself because they are its own business: reading a
-- kept build's review again, listing generations, and writing an answer
-- (a password goes straight from the field into the job's answer file).

local F = require("./lib/fmt.luau")
local M = require("./lib/model.luau")
local U = require("./lib/ui.luau")
local CFG = require("./config.luau")
local kids = F.kids

-- ── what it knows ───────────────────────────────────────────────────────────
local status = noctalia.state.get("status")
local job = noctalia.state.get("job")
local statusError = noctalia.state.get("status_error")
local refreshing = noctalia.state.get("refreshing") == true

local isOpen = false
local page = "overview"
local filter = "all"
local reviews = {} -- host → a kept build's review, read again
local reviewBusy = {}
local gens = {} -- host → generations
local gensBusy = {}
local hovered = nil
local toast = nil -- { text, t, bad }
local confirm = nil -- { title, text, glyph, yes, danger, run }
local answerText = ""
local answered = "" -- the answer file just written, until the job moves on
local seeded = ""
local tick = 0
local seq = 0
local controlBusy = false

local render -- below

-- ── talking to the service ──────────────────────────────────────────────────
local function send(op, extra)
  seq += 1
  local c = extra or {}
  c.op = op
  c.seq = `{noctalia.nowMs()}-{seq}`
  noctalia.state.set("cmd", c)
end

local function run(...)
  send("run", { argv = { ... } })
end

local function say(text, bad)
  toast = { text = text, t = F.now(), bad = bad }
  render()
end

local function go(p)
  page = p
  filter = "all"
  confirm = nil
  render()
end

local function hereName(): string
  local h = M.here(status)
  return h and h.name or ""
end

local function quick(args, cb, timeout)
  local argv = { CFG.tui, "--json" }
  F.extend(argv, args)
  return noctalia.runAsync(argv, function(r)
    local evs = {}
    for _, line in ipairs(F.lines(r.stdout)) do
      local d = noctalia.json.decode(line)
      if type(d) == "table" and d.ev then
        evs[d.ev] = d
      end
    end
    cb(evs, r)
  end, timeout or 60000)
end

local function fetchReview(name)
  if reviewBusy[name] then
    return
  end
  reviewBusy[name] = true
  render()
  quick({ "review", name }, function(evs)
    reviewBusy[name] = nil
    local rv = evs.review
    if rv and not rv.same then
      reviews[name] = rv
      filter = "all"
    elseif rv then
      say(`{name}'s kept build is exactly what it runs, so it's gone.`)
      send("refresh")
    else
      say((evs["end"] and evs["end"].title) or "Couldn't read the changes", true)
      send("refresh")
    end
    render()
  end)
end

local function fetchGens(name)
  if gensBusy[name] then
    return
  end
  gensBusy[name] = true
  render()
  quick({ "generations", name }, function(evs)
    gensBusy[name] = nil
    gens[name] = evs.generations and evs.generations.generations or {}
    render()
  end)
end

local function discard(name)
  reviews[name] = nil
  quick({ "discard", name }, function()
    say(`Forgot {name}'s build. Nothing on {name} changed.`)
    send("refresh")
  end, 15000)
  render()
end

local function rain(args)
  if controlBusy then
    return
  end
  controlBusy = true
  render()
  local argv = { "rainglass" }
  F.extend(argv, args)
  noctalia.runAsync(argv, function(_r)
    noctalia.runAsync({ "rainglass", "status" }, function(r2)
      controlBusy = false
      local d = noctalia.json.decode(r2.stdout or "")
      if type(d) == "table" and status and status.control then
        status.control.rain = d
      end
      render()
    end, 8000)
  end, 15000)
end

-- ── answering a job's question ──────────────────────────────────────────────
local function answer(ask, value, cancel)
  if not ask or not ask.answer then
    return
  end
  local body = noctalia.json.encode(cancel and { cancel = true } or { answer = value or "" })
  local tmp = ask.answer .. ".tmp"
  local ok = noctalia.writeFile(tmp, body)
  if ok then
    noctalia.renameFile(tmp, ask.answer)
  end
  answered = ask.answer
  answerText = ""
  render()
end

-- ── little pieces ───────────────────────────────────────────────────────────
local HOST_LOOK = {
  Sisyphus = { glyph = "device-desktop", tint = "primary" },
  Elektra = { glyph = "device-desktop", tint = "tertiary" },
  Asgard = { glyph = "server", tint = "secondary" },
  Apollo = { glyph = "usb", tint = "on_surface_variant" },
}

local function look(h)
  return HOST_LOOK[h and h.name or ""] or { glyph = (h and h.mode == "stick") and "usb" or "device-desktop", tint = "primary" }
end

-- A spinner made of three dots, stepped by update() while something runs.
local function spinner(color)
  local out = {}
  for i = 0, 2 do
    table.insert(out, U.dot(color or U.ACCENT, 6))
    out[#out].props.opacity = ((tick + 3 - i) % 3 == 0) and 1 or 0.3
  end
  return ui.row({ gap = 4, align = "center" }, out)
end

-- Online is green and offline red, wherever a machine shows: its dot in the
-- sidebar, its pill on its page and on the overview. On the tailnet but not
-- answering ssh is amber; not looked at yet stays grey. The stick is green
-- when it's there to use either way: plugged in here, or booted somewhere and
-- on the tailnet (the terminal's dot says the same: home.py's machine_glyph).
local function netColor(h)
  if h.mode == "stick" then
    return ((h.mount and h.mount ~= "") or h.online) and U.good() or U.BAD
  end
  if h.state == "here" or h.state == "online" then
    return U.good()
  elseif h.state == "unreachable" then
    return U.warn()
  elseif h.state == "offline" then
    return U.BAD
  end
  return U.MUTED
end

local function netPill(h)
  local c = netColor(h)
  if h.mode == "stick" then
    if h.mount and h.mount ~= "" then
      return U.pill("Plugged in", c)
    end
    return U.pill(h.online and "Booted · on the tailnet" or "Not plugged in", c)
  end
  if h.state == "here" then
    return U.pill("This machine · online", c)
  elseif h.state == "online" then
    return U.pill("Online", c)
  elseif h.state == "unreachable" then
    return U.pill("Online · no ssh", c)
  elseif h.state == "offline" then
    return U.pill(h.seen and `Offline · seen {F.ago(h.seen)}` or "Offline", c)
  end
  return U.pill("Unknown", c)
end

-- What a machine is up to, in a few words: text, colour, glyph. Only the
-- Overview's machine cards show it, a quarter of the page wide: about 24
-- characters fit on the line, so keep the fixed ones under that.
local function hostState(h)
  local jh = M.jobHost(job)
  if job and jh == h.name then
    local ph = M.phase(job)
    if ph == "build" then
      return `Building · {F.pct(M.progress(job))}`, U.ACCENT, nil
    elseif ph == "ask" then
      return "Waiting for your password", U.warn(), "lock"
    elseif ph == "activate" then
      return M.action(job) == "boot" and "Setting the next boot" or "Switching", U.ACCENT, nil
    elseif ph == "review" then
      return `{F.plural(M.changes(job.review), "change")} to review`, U.warn(), "eye"
    elseif ph == "buildfail" then
      return "The build failed", U.BAD, "alert-triangle"
    elseif ph == "actfail" then
      return "The switch failed", U.BAD, "alert-triangle"
    elseif ph == "done" then
      return job.fin and job.fin.title or "Done", U.good(), "check"
    end
  end
  if h.mode == "stick" then
    return "Boot it to install", U.MUTED, "moon"
  end
  if M.kept(h) then
    return "Built · not switched yet", U.warn(), "eye"
  end
  if h.state == "offline" then
    return "Not on the tailnet", U.MUTED, "moon"
  end
  if h.state == "unreachable" then
    return "ssh doesn't answer", U.warn(), "alert-triangle"
  end
  local needs = M.needs(h)
  if needs == "rebuild" then
    return "Needs a rebuild", U.warn(), "hammer"
  end
  if (h.failed or 0) > 0 then
    return `{F.plural(h.failed, "unit")} failed`, U.BAD, "alert-triangle"
  end
  if needs == "reboot" then
    return "Needs a reboot", U.warn(), "power"
  elseif needs == "checking" then
    return "Checking it", U.MUTED, nil
  elseif needs == "unsure" then
    return "Couldn't check it", U.warn(), "help"
  elseif needs == "fine" then
    return "Up to date", U.good(), "check"
  end
  return "", U.MUTED, nil
end

-- Beside a machine's name: a word when there's something to do about it, else
-- just the dot. Words only: a bare number there never says what it counts.
local function sideBadge(h)
  local jh = M.jobHost(job)
  if job and jh == h.name then
    local ph = M.phase(job)
    if ph == "build" then
      return U.badge(F.pct(M.progress(job)))
    elseif ph == "ask" then
      return U.badge("password", U.warn())
    elseif ph == "review" then
      return U.badge("review", U.warn())
    elseif ph == "activate" then
      return spinner()
    elseif ph == "buildfail" or ph == "actfail" then
      return U.badge("failed", U.BAD)
    end
  end
  if M.kept(h) then
    return U.badge("built", U.warn())
  end
  local needs = M.needs(h)
  if needs == "rebuild" or needs == "reboot" then
    return U.badge(needs, U.warn())
  end
  return U.dot(netColor(h), 8)
end

-- ── the frame: header, sidebar, the page ────────────────────────────────────
local function header()
  local here = M.here(status)
  return ui.row({ gap = 12, align = "center", paddingH = 20, paddingV = 12 }, kids(
    U.text("DOTS", { size = 18, color = U.ACCENT, weight = "bold" }),
    U.text("system-rebuild", { size = 14, weight = "bold" }),
    here and U.small(`on {here.name} · {status.user or ""}`),
    ui.spacer({ flexGrow = 1 }),
    refreshing and spinner(U.MUTED),
    U.small(refreshing and "looking now" or (status and `looked {F.ago(status.t)}` or "")),
    U.btn(nil, "refresh", function()
      send("refresh")
    end, { size = "sm", tooltip = "Look at every machine again" }),
    U.btn(nil, "help", function()
      go("help")
    end, { size = "sm", tooltip = "How this works" }),
    U.btn(nil, "x", function()
      panel.close()
    end, { size = "sm", tooltip = "Close (Esc). Anything running keeps running." })
  ))
end

local function navItem(id, glyph, label, badge, tint)
  local sel = page == id
  local key = "nav-" .. id
  return ui.row({
    key = key,
    gap = 10,
    align = "center",
    paddingH = 12,
    paddingV = 8,
    radius = 10,
    fill = sel and U.a(U.ACCENT, 0.16) or (hovered == key and "surface_container_high" or nil),
    onClick = function()
      go(id)
    end,
    onHover = function(state)
      if state == "true" then
        hovered = key
      elseif hovered == key then
        hovered = nil
      end
      render()
    end,
  }, kids(
    ui.glyph({ name = glyph, size = 17, color = sel and U.ACCENT or (tint or U.MUTED) }),
    U.text(label, { size = 13, weight = sel and "bold" or "normal", grow = 1 }),
    badge
  ))
end

local function group(label)
  return ui.row({ paddingH = 12 }, { U.small(string.upper(label), nil, { size = 10, weight = "bold" }) })
end

-- What a running job is doing this second, in one line, for the places with
-- room for only one (the sidebar card, the Overview's banner): its own words
-- while it has some (a flake update's input, a download), else the last thing
-- it printed, else its clock.
local function jobNow(j)
  local p = j.progress or {}
  if p.now and p.now ~= "" then
    return p.now
  end
  local clock = p.elapsed and F.dur(p.elapsed) or nil
  local step = F.find(j.steps, function(s)
    return s.state == "running"
  end)
  if step then
    local what = (step.what and step.what ~= "") and ` · {step.what}` or ""
    return `{F.title(step.name)}{what}{clock and ` · {clock}` or ""}`
  end
  local lines = j.lines or {}
  if #lines > 0 and lines[#lines] ~= "" then
    return lines[#lines]
  end
  return clock and `Working · {clock}` or "Working"
end

local function sideFoot()
  local kind, host, text = M.headline(status, job)
  if job and (kind == "build" or kind == "activate" or kind == "running" or kind == "ask") then
    local frac = M.progress(job)
    return U.card(kids(
      ui.row({ gap = 8, align = "center" }, kids(
        kind == "ask" and ui.glyph({ name = "lock", size = 14, color = U.warn() }) or spinner(),
        U.text(text, { size = 12, weight = "bold", grow = 1, lines = 2 })
      )),
      kind == "build" and U.bar(frac, U.ACCENT, 4),
      U.small(kind == "build" and `{F.pct(frac)} · no password yet` or kind == "ask" and "needs your answer" or jobNow(job),
        nil, { size = 11, lines = 3 })
    ), {
      padding = 12,
      gap = 8,
      fill = "surface_container_high",
      onClick = function()
        go(host ~= "" and host or (M.MAINT[job.verb] and "maint" or job.verb == "stream" and "control" or "overview"))
      end,
    })
  end
  local repo = status and status.repo or {}
  local clean = (repo.dirty or 0) == 0
  -- A short bold line that always fits, then the branch and commit in small
  -- type, wrapping if the branch is long (on Sisyphus it's "main"). Nothing is
  -- cut off with …: rock reads that as text that didn't fit, and it was, twice
  -- (a long branch on one bold line; the count pushed off a shared line).
  local sub = `{repo.branch or "main"} · {F.short(repo.head)}`
    .. ((repo.ahead or 0) > 0 and ` · ↑{repo.ahead} to push` or "")
    .. ((repo.behind or 0) > 0 and ` · ↓{repo.behind} to pull` or "")
  return U.card({
    ui.row({ gap = 8, align = "center" }, {
      U.dot(clean and U.good() or U.warn(), 7),
      U.text(clean and "Repo · clean" or `Repo · {F.plural(repo.dirty, "file")} to commit`, { size = 12, weight = "bold", grow = 1 }),
    }),
    U.small(sub, nil, { size = 11, lines = 3 }),
  }, { padding = 12, gap = 6, fill = "surface_container_high" })
end

local function sidebar()
  local items = { navItem("overview", "layout-dashboard", "Overview"), group("Machines") }
  for _, h in ipairs(M.hosts(status)) do
    table.insert(items, navItem(h.name, look(h).glyph, h.name, sideBadge(h), look(h).tint))
  end
  local ctl = status and status.control
  if ctl and (ctl.rain or ctl.wallpaper or ctl.stream) then
    table.insert(items, group("This desktop"))
    table.insert(items, navItem("control", "adjustments", "Control",
      ctl.rain and ctl.rain.raining and ui.glyph({ name = "cloud-rain", size = 14, color = U.ACCENT }) or nil))
  end
  table.insert(items, group("Repo & store"))
  table.insert(items, navItem("maint", "tool", "Maintenance",
    job and M.MAINT[job.verb] and (job.running and spinner() or job.ask and U.badge("?", U.warn())) or nil))
  table.insert(items, navItem("history", "history", "History"))
  table.insert(items, ui.spacer({ flexGrow = 1 }))
  table.insert(items, sideFoot())
  return ui.column({ width = 240, gap = 4, padding = 12 }, items)
end

-- ── the question sheet: a password, a yes/no, a choice, a line of text ──────
local function askSheet()
  local ask = job and job.ask
  if not ask then
    return nil
  end
  local sending = answered == ask.answer
  local here = hereName()
  -- Whose sudo it is: the ask names it for a switch; for anything else (a clean-up
  -- over ssh) it's the machine the job is about, else this one.
  local where = (ask.host and ask.host ~= "") and ask.host or M.jobHost(job)
  if where == "" then
    where = (job.host and job.host ~= "") and job.host or here
  end
  local remote = where ~= here
  local user = ask.user or (M.host(status, where) and M.host(status, where).user) or nil
  local whereText = remote and `on {where}` or "here"
  local body = {}
  if ask.kind == "password" then
    local whose = not remote and "your password" or (user and `{user}'s password on {where}` or `the sudo password on {where}`)
    table.insert(body, U.cardHead("lock", U.ACCENT, job.title ~= "" and F.title(job.title) or "A password, please",
      `It needs {whose}`))
    if job.verb == "activate" and job.kept then
      local k = job.kept
      table.insert(body, U.kv({
        { "Build", `{F.short(k.rev)} · {k.subject or ""}` },
        { "Then", M.action(job) == "boot" and "it boots into this next time; nothing restarts now"
          or "it runs this straight away; what changed restarts" },
      }))
    end
    if ask.retry then
      table.insert(body, U.callout("alert-triangle", U.BAD, "That wasn't it", "Try again. sudo gives three goes."))
    end
    table.insert(body, ui.input({
      key = `pw-{job.id}-{ask.n}`,
      password = true,
      focus = true,
      placeholder = "Password",
      controlSize = "lg",
      enabled = not sending,
      onChange = function(v)
        answerText = v
      end,
      onSubmit = function(v)
        answer(ask, v)
      end,
    }))
    table.insert(body, U.note("shield-lock", `Goes straight to sudo {whereText}. Never shown, never kept.`))
    table.insert(body, U.buttons({
      U.btn("Cancel", nil, function()
        answer(ask, nil, true)
      end, { enabled = not sending }),
      U.primary(sending and "Checking" or (job.verb == "activate" and (M.action(job) == "boot" and "Set the next boot" or "Switch") or "OK"),
        "lock", function()
          answer(ask, answerText)
        end, { enabled = not sending }),
    }))
  elseif ask.kind == "yesno" then
    local long = string.find(ask.prompt or "", "yes/no", 1, true) ~= nil
    table.insert(body, U.cardHead("help-circle", U.warn(), "It's asking", nil))
    table.insert(body, U.text(ask.prompt or "", { size = 12, mono = true, lines = 6 }))
    table.insert(body, U.buttons({
      U.btn("No", nil, function()
        answer(ask, long and "no" or "n")
      end, { enabled = not sending }),
      U.primary("Yes", nil, function()
        answer(ask, long and "yes" or "y")
      end, { enabled = not sending }),
    }))
  elseif ask.kind == "choice" then
    table.insert(body, U.cardHead(ask.danger and "alert-triangle" or "help-circle", ask.danger and U.BAD or U.ACCENT,
      ask.prompt or "Go ahead?", ask.detail))
    -- The way out first, the way on last (on the right), as everywhere else here.
    local safeBtns, goBtns = {}, {}
    for _, c in ipairs(ask.choices or {}) do
      local safe = c[1] == "no" or c[1] == "cancel" or c[1] == "skip"
      table.insert(safe and safeBtns or goBtns, U.btn(c[2] or c[1], nil, function()
        answer(ask, c[1])
      end, { variant = safe and "outline" or (ask.danger and "destructive" or "primary"), enabled = not sending }))
    end
    table.insert(body, U.buttons(F.extend(safeBtns, goBtns)))
  else -- text
    if seeded ~= ask.answer then
      seeded = ask.answer
      answerText = ask.default or ""
    end
    table.insert(body, U.cardHead("pencil", U.ACCENT, ask.prompt or "A line of text", nil))
    table.insert(body, ui.input({
      key = `txt-{job.id}-{ask.n}`,
      value = ask.default or "",
      focus = true,
      controlSize = "lg",
      enabled = not sending,
      onChange = function(v)
        answerText = v
      end,
      onSubmit = function(v)
        answer(ask, v)
      end,
    }))
    table.insert(body, U.buttons({
      U.btn("Cancel", nil, function()
        answer(ask, nil, true)
      end, { enabled = not sending }),
      U.primary("OK", "check", function()
        answer(ask, answerText)
      end, { enabled = not sending }),
    }))
  end
  return U.card(body, { key = "ask", padding = 20, gap = 14, border = U.a(U.ACCENT, 0.55) })
end

-- A local "are you sure?" before something that can't be taken back.
local function confirmSheet()
  local c = confirm
  if not c then
    return nil
  end
  return U.card({
    U.cardHead(c.glyph or "alert-triangle", c.danger and U.BAD or U.warn(), c.title, c.text),
    U.buttons({
      U.btn("Cancel", nil, function()
        confirm = nil
        render()
      end),
      U.btn(c.yes, nil, function()
        confirm = nil
        c.run()
        render()
      end, { variant = c.danger and "destructive" or "primary" }),
    }),
  }, { key = "confirm", padding = 20, gap = 14, border = U.a(c.danger and U.BAD or U.warn(), 0.55) })
end

-- ── any job, as a card: steps, what it said, its result ─────────────────────
-- One input of a running flake update (flakemon.py's as_dict rows).
local function flakeRow(r)
  local moved, fetching, failed = r.state == "moved", r.state == "fetching", r.state == "failed"
  local c = moved and U.good() or failed and U.BAD or U.MUTED
  -- a moved input's new date only comes with the lock file, at the very end
  local what = moved and `{r.old ~= "" and r.old or "?"} → {r.new ~= "" and r.new or `new commit {r.rev}`}`
    or fetching and `new commit {r.rev} · {F.bytes(r.bytes)}{(r.rate or 0) > 1024 and ` · {F.bytes(r.rate)}/s` or ""}`
    or failed and "didn't update"
    or "asking GitHub"
  return ui.row({ gap = 10, align = "center" }, {
    (fetching or r.state == "asking") and spinner()
      or ui.glyph({ name = moved and "arrow-up" or "x", size = 15, color = c }),
    U.text(r.name, { size = 13, weight = "bold", width = 160, lines = 2 }),
    U.text(what, { size = 12, color = c, grow = 1, lines = 2 }),
  })
end

-- What a running maintenance job is doing this second (jsonmode's
-- maint_progress). Without it a quiet step — a flake update, optimising the
-- store — looks exactly like a hung one.
local function maintNow(p)
  local now = (p.now and p.now ~= "") and p.now or nil
  local last = (p.last and p.last ~= "") and p.last or nil
  local rows = {
    ui.row({ gap = 10, align = "center" }, kids(
      spinner(),
      U.text(now or last or "Working", { size = 13, weight = "bold", grow = 1, lines = 3, mono = not now and last ~= nil }),
      U.small(F.dur(p.elapsed or 0), nil, { size = 12 })
    )),
  }
  local fl = p.flake
  if fl then
    table.insert(rows, U.bar(p.frac or 0, U.ACCENT, 6))
    table.insert(rows, U.small(`{fl.done} of {fl.total} inputs checked`
      .. ((fl.moved or 0) > 0 and ` · {F.plural(fl.moved, "new commit")} so far` or "")))
    for _, r in ipairs(fl.rows or {}) do
      table.insert(rows, flakeRow(r))
    end
  elseif not now and (p.quiet or 0) >= 10 then
    table.insert(rows, U.note("clock", `Nothing new for {F.dur(p.quiet)}. It's still going: some steps, like optimising the store, print nothing until they finish.`))
  end
  return ui.column({ gap = 8, key = "now" }, rows)
end

-- A clean-up ends by listing what still holds on to the store (nix-gc.sh), which is
-- worth reading when it went well, too: how many of its last lines that is.
local function leftOver(lines: { string }?): number
  for i, line in ipairs(lines or {}) do
    if string.find(line, "Still on the disk", 1, true) then
      return #lines - i + 1
    end
  end
  return 0
end

local function jobCard(j)
  local out = {}
  local running = j.running
  local fin = j.fin or {}
  local tint = running and U.ACCENT or (fin.ok and U.good() or U.BAD)
  table.insert(out, U.cardHead(running and "loader-2" or (fin.ok and "circle-check" or "alert-triangle"), tint,
    running and (j.title ~= "" and F.title(j.title) or "Starting") or F.title(fin.title or (fin.ok and "Done" or "That didn't work")),
    running and (j.stopping and "stopping" or j.sub) or fin.next,
    running and spinner() or nil))
  -- the stages it declared (maintenance jobs) or the steps it reported
  local stepRows = {}
  for _, s in ipairs(j.steps or {}) do
    local c = s.state == "done" and U.good() or s.state == "failed" and U.BAD or s.state == "running" and U.ACCENT or U.MUTED
    table.insert(stepRows, ui.row({ gap = 8, align = "center" }, kids(
      ui.glyph({ name = s.state == "done" and "check" or s.state == "failed" and "x" or "point-filled", size = 14, color = c }),
      U.text(F.title(s.name), { size = 13, weight = "bold" }),
      s.what ~= "" and U.small(s.what)
    )))
  end
  if #stepRows > 0 then
    table.insert(out, ui.row({ gap = 18 }, stepRows))
  end
  if running and j.progress and j.progress.kind == "maint" then
    table.insert(out, maintNow(j.progress))
  end
  -- what it said, as notes (sections, spins, ok/warn lines). A section with
  -- nothing under it yet is only a heading for what the live block shows.
  local notes = {}
  local list = j.notes or {}
  for i, n in ipairs(list) do
    local after = list[i + 1]
    if n.kind == "section" and (after == nil or after.kind == "section") then
      continue
    elseif n.kind == "section" then
      table.insert(notes, U.text(n.text, { size = 12, weight = "bold", color = U.MUTED }))
    else
      -- "↑ nixpkgs  7dcdd87 → 4ca9964 …" (a flake update's "What moved") reads green
      local up, down = string.sub(n.text, 1, 4) == "↑ ", string.sub(n.text, 1, 4) == "↓ "
      local g = up and "arrow-up" or down and "arrow-down" or n.kind == "ok" and "check" or n.kind == "bad" and "x"
        or n.kind == "warn" and "alert-triangle" or n.kind == "spin" and "loader-2" or "point"
      local c = (up or n.kind == "ok") and U.good() or (down or n.kind == "bad") and U.BAD
        or n.kind == "warn" and U.warn() or U.MUTED
      if up or down then                    -- its columns are spaced for a terminal: dots here
        n = { kind = n.kind, text = (string.gsub(string.sub(n.text, 5), "%s%s+", " · ")) }
      end
      table.insert(notes, ui.row({ gap = 8, align = "center" }, {
        ui.glyph({ name = g, size = 13, color = c }),
        U.text(n.text, { size = 12, grow = 1, lines = 3 }),
      }))
    end
  end
  if #notes > 0 then
    table.insert(out, ui.column({ gap = 5 }, notes))
  end
  if #(j.lines or {}) > 0 and (running or not fin.ok) then
    table.insert(out, U.log(j.lines, running and 8 or 12))
  elseif j.kind == "gc" and leftOver(j.lines) > 0 then
    table.insert(out, U.log(j.lines, leftOver(j.lines)))
  end
  if fin.tail and #fin.tail > 0 then
    table.insert(out, U.log(fin.tail, 12))
  end
  -- its result card (maintenance jobs)
  local card = j.card
  if card and not running then
    local rows = {}
    for _, r in ipairs(card.rows or {}) do
      table.insert(rows, { r[1] ~= "" and r[1] or " ", r[2] })
    end
    if #rows > 0 then
      table.insert(out, U.kv(rows))
    end
    if card.tiles and #card.tiles > 0 then
      local stats = {}
      for _, t in ipairs(card.tiles) do
        table.insert(stats, U.stat(t[1], t[2], t[3]))
      end
      table.insert(out, U.stats(stats))
    end
  end
  local btns = {}
  if running then
    table.insert(btns, U.btn(j.stopping and "Stopping" or "Stop", "player-stop", function()
      send("stop")
    end, { enabled = not j.stopping and not j.pending }))
  else
    if fin.next and string.sub(fin.next, 1, 6) == "build:" then
      local h = string.sub(fin.next, 7)
      table.insert(btns, U.primary(`Build & review {h}`, "hammer", function()
        send("dismiss")
        page = h
        run("build", h)
      end))
    end
    table.insert(btns, U.btn("Done", "check", function()
      send("dismiss")
    end))
  end
  table.insert(out, U.buttons(btns))
  return U.card(out, { key = "job", gap = 12 })
end

-- ── a machine: build → review → switch ──────────────────────────────────────
local function stepCaps(h, cur, review)
  local here = hereName()
  local remote = h.name ~= here
  local caps = {
    remote and `here on {here} · no password` or "here · no password",
    "every package that changes",
    remote and `asks for {h.user}'s password on {h.name}` or "asks for your password",
  }
  if cur >= 1 and job and job.fin and job.verb == "build" then
    caps[1] = "built"
  end
  if review then
    caps[2] = `{F.plural(M.changes(review), "change")} to read`
  end
  return caps
end

local function stageRows(j)
  local p = j.progress or {}
  local phase = p.phase or "evaluating"
  local reviewStep = F.find(j.steps, function(s)
    return s.name == "review"
  end)
  local function row(state, name, detail, right)
    local c = state == "done" and U.good() or state == "on" and U.ACCENT or U.MUTED
    return ui.row({ gap = 10, align = "center", paddingV = 3 }, kids(
      ui.row({ width = 18, align = "center", justify = "center" }, {
        state == "done" and ui.glyph({ name = "check", size = 14, color = c })
          or state == "on" and spinner()
          or U.dot(U.a(U.MUTED, 0.5), 6),
      }),
      U.text(name, { size = 13, weight = state == "on" and "bold" or "normal", width = 90,
        color = state == "idle" and U.MUTED or U.TEXT }),
      U.small(detail or "", nil, { grow = 1, lines = 2 }),
      right and U.small(right)
    ))
  end
  local evalState = phase == "evaluating" and "on" or "done"
  local fetchN, fetchOf = (p.fetch or {})[1] or 0, (p.fetch or {})[2] or 0
  local buildN, buildOf = (p.builds or {})[1] or 0, (p.builds or {})[2] or 0
  local working = phase == "building"
  local bytes = p.bytes or {}
  local rows = {
    row(evalState, "Evaluate", evalState == "on" and (p.detail ~= "" and p.detail or "reading the flake")
      or `rock-{j.host}`),
    row(phase == "evaluating" and "idle" or (fetchN >= fetchOf and phase ~= "evaluating") and "done" or "on", "Fetch",
      fetchOf > 0 and `{fetchN} of {fetchOf} from the cache{(bytes[2] or 0) > 0 and ` · {F.bytes(bytes[1])} of {F.bytes(bytes[2])}` or ""}`
        or (working and "nothing to fetch" or "")),
    row(phase == "evaluating" and "idle" or (phase == "done" and "done" or (working and buildN < buildOf and "on" or (working and "on" or "done"))),
      "Build", buildOf > 0 and `{buildN} of {buildOf} derivations` or (working and "nothing to build" or "")),
    row(reviewStep and (reviewStep.state == "done" and "done" or "on") or "idle", "Compare", "dix, with what it runs"),
  }
  return ui.column({ gap = 2 }, rows)
end

local function cleanName(n)
  n = string.gsub(n or "", "^/nix/store/", "")
  n = string.gsub(n, "^[0-9a-z]+%-", "", 1)
  n = string.gsub(n, "%.drv$", "")
  return n
end

local function buildView(h)
  local j = job
  local p = j.progress or {}
  local frac = M.progress(j)
  local here = hereName()
  local out = {
    U.card({ U.steps(0, stepCaps(h, 0)) }, { padding = 14 }),
  }
  local running = {}
  for _, b in ipairs(p.running or {}) do
    table.insert(running, ui.row({ gap = 10, align = "center" }, kids(
      spinner(),
      U.text(cleanName(b.name), { size = 12, mono = true, grow = 1, lines = 2 }),
      b.phase and b.phase ~= "" and U.small(b.phase),
      U.small(F.clock(b.secs))
    )))
  end
  local usual = j.usual and ` · usually {F.dur(j.usual)}` or ""
  table.insert(out, U.card(kids(
    ui.row({ gap = 12, align = "center" }, {
      ui.column({ gap = 3, flexGrow = 1 }, {
        U.title(j.pending and `Starting {h.name}'s build` or `Building {h.name} here on {here}`, 15),
        U.note("lock", `Nothing on {h.name} changes until you've read the changes.`),
      }),
      ui.column({ gap = 2, align = "end" }, {
        U.text(F.pct(frac), { size = 22, weight = "bold", color = U.ACCENT }),
        U.small(`{F.clock(p.elapsed or 0)}{usual}`),
      }),
    }),
    U.bar(frac, U.ACCENT, 8),
    stageRows(j),
    #running > 0 and ui.column({ gap = 4 }, running),
    U.log(#(p.tail or {}) > 0 and p.tail or j.lines or {}, 6)
  ), { key = "build" }))
  table.insert(out, U.buttons({
    U.btn(j.stopping and "Stopping" or "Stop", "player-stop", function()
      send("stop")
    end, { enabled = not j.stopping and not j.pending, tooltip = "Stop the build. Nothing has changed anywhere yet." }),
    U.btn("Hide", "eye-off", function()
      panel.close()
    end, { tooltip = "Close the panel. You'll get a notification when it's built." }),
  }))
  return out
end

local function reviewView(h, rv, fresh)
  local out = {}
  local k = rv.kept or {}
  local action = function(verb)
    reviews[h.name] = nil
    if fresh then
      send("dismiss")
    end
    run("activate", h.name, verb)
  end
  table.insert(out, U.card({ U.steps(1, stepCaps(h, 1, rv)) }, { padding = 14 }))
  local n = M.changes(rv)
  -- dix compares package NAMES and VERSIONS. A change that only rewrites a
  -- config derivation — a systemd unit, a unit's start script, /etc, a
  -- generated JSON — keeps its name and has no version, so dix reports
  -- nothing. Most changes in this repo are exactly that, and "0 packages"
  -- alone reads as "your edit didn't land". deploy.py's rebuilt() counts them.
  local pkgN = 0
  for _, v in pairs(rv.counts or {}) do
    pkgN += v
  end
  local cfgN = (rv.config and #rv.config) or 0
  local changesValue = F.plural(pkgN, "package")
  if pkgN == 0 and cfgN > 0 then
    changesValue = `{cfgN} rebuilt`
  end
  local fetched = (k.fetched or 0) > 0 and ` · {k.fetched} fetched` or ""
  table.insert(out, U.stats(kids(
    U.stat("Changes", changesValue, (pkgN == 0 and cfgN > 0) and "config, not packages" or nil,
      nil, U.counts(rv.counts)),
    rv.size_new ~= "" and U.stat("Closure", rv.size_new, rv.size_diff ~= "" and `{rv.size_diff} different` or nil),
    U.stat("Build", F.dur(k.took), `{k.built or 0} built{fetched}`),
    U.stat("Generation", rv.generation and tostring(rv.generation) or "?",
      rv.generation and `{h.name} runs it now · this is {rv.generation + 1}` or nil)
  )))
  if (k.dirty or 0) > 0 then
    table.insert(out, U.callout("pencil", U.warn(), `Built from ~/Dots with {F.plural(k.dirty, "uncommitted change")}`,
      `Commit {F.short(k.rev)} plus what wasn't committed yet: what you switch to isn't on GitHub.`))
  end
  -- an update a live switch could leave half done (the kernel, a graphics
  -- driver, glibc, the desktop itself): said before the list, and At next boot
  -- becomes the main button
  local risky = rv.risks and #rv.risks > 0
  if risky then
    table.insert(out, U.risks(rv.risks))
  end
  if not rv.readable then
    table.insert(out, U.callout("info-circle", U.MUTED, "No package list this time",
      rv.note ~= "" and rv.note or "dix couldn't compare the two systems, so all there is to read is the commits."))
  else
    -- the filter chips, each in its kind's colour: what goes up or arrives in
    -- green, down or away in red
    local seg = {}
    for _, f in ipairs({ { "all", nil, "All", n }, { "U", "↑", "Upgraded" }, { "D", "↓", "Downgraded" }, { "A", "+", "Added" },
      { "R", "−", "Removed" }, { "C", "~", "Changed" } }) do
      local count = f[4] or (rv.counts and rv.counts[f[1]]) or 0
      if f[1] == "all" or count > 0 then
        local key = "chip-" .. f[1]
        table.insert(seg, U.chip({
          key = key,
          mark = f[2],
          word = f[3],
          count = count,
          color = f[1] == "all" and U.ACCENT or U.kindColor(f[1]),
          selected = filter == f[1],
          hover = hovered == key,
          onClick = function()
            filter = f[1]
            render()
          end,
          onHover = function(state)
            if state == "true" then
              hovered = key
            elseif hovered == key then
              hovered = nil
            end
            render()
          end,
        }))
      end
    end
    table.insert(out, U.card({
      U.cardHead("package", U.ACCENT, "Packages", rv.generation and `dix, comparing generation {rv.generation} with the build`
        or "dix, comparing what it runs with the build"),
      ui.row({ gap = 6 }, seg),
      U.diff(rv.rows, filter),
    }, { key = "pkgs" }))
  end
  -- What dix cannot show (see the comment above the Changes stat): the store
  -- paths the build has and the running system doesn't, which for a config
  -- change is the ONLY evidence your edit is in there.
  if cfgN > 0 then
    local lines = {}
    for i, name in ipairs(rv.config) do
      if i > 12 then
        break
      end
      table.insert(lines, U.small(name))
    end
    if cfgN > 12 then
      table.insert(lines, U.small(`and {cfgN - 12} more`))
    end
    table.insert(out, U.card({
      U.cardHead("hammer", U.ACCENT, "Rebuilt, no version moved",
        pkgN > 0 and `{cfgN} more that dix has nothing to say about: config, not packages`
          or `{cfgN} things changed. No package moved, so the package list above is empty`),
      ui.column({ gap = 2 }, lines),
    }, { key = "cfg" }))
  end
  if rv.commits and #rv.commits > 0 then
    table.insert(out, U.card({
      U.cardHead("git-commit", U.ACCENT, "In this build", `{F.plural(#rv.commits, "commit")} {h.name} doesn't run yet`),
      U.commits(rv.commits, 12),
    }))
  end
  local whose = h.name == hereName() and "your password" or `{h.user}'s password on {h.name}`
  local switchNow = function()
    action("switch")
  end
  local atBoot = function()
    action("boot")
  end
  table.insert(out, U.card({
    U.buttons({
      U.btn("Not now", nil, function()
        reviews[h.name] = nil
        if fresh then
          send("dismiss")
        end
        say(`The build is kept. Nothing on {h.name} changed.`)
      end, { tooltip = "Keep the build and switch some other time" }),
      -- the main one on the right: Switch now, or At next boot when it's safer
      risky and U.btn("Switch now", "lock", switchNow) or U.btn("At next boot", "power", atBoot),
      risky and U.primary("At next boot", "power", atBoot) or U.primary("Switch now", "lock", switchNow),
    }, U.note("lock", `Both ask for {whose}.`)),
  }, { padding = 12, fill = "surface_container_high" }))
  return out
end

local function sameView(h)
  local k = job.review and job.review.kept or {}
  return {
    U.card({ U.steps(1, stepCaps(h, 1)) }, { padding = 14 }),
    U.card({
      U.cardHead("circle-check", U.good(), `Identical to what {h.name} runs`,
        `Nothing to switch. It took {F.dur(k.took)}{(k.built or 0) == 0 and ", all of it already in the store" or ""}.`),
      U.buttons({ U.primary("Done", "check", function()
        send("dismiss")
      end) }),
    }),
  }
end

local function failedView(h)
  local fin = job.fin or {}
  local out = {}
  local errs = {}
  for _, e in ipairs(fin.errors or {}) do
    table.insert(errs, U.text(e, { size = 12, mono = true, lines = 12 }))
  end
  table.insert(out, U.card(kids(
    U.cardHead("alert-triangle", U.BAD, fin.title or "That didn't work", fin.next),
    #errs > 0 and ui.column({ gap = 6, fill = U.a(U.BAD, 0.07), radius = 10, padding = 12 }, errs),
    #(fin.tail or {}) > 0 and U.log(fin.tail, 12),
    #(fin.tail or {}) == 0 and #(job.lines or {}) > 0 and U.log(job.lines, 12),
    U.buttons({
      U.btn("Back", "chevron-left", function()
        send("dismiss")
      end),
      job.verb == "build" and U.primary("Build again", "hammer", function()
        send("dismiss")
        run("build", h.name)
      end) or nil,
    })
  ), { key = "failed", border = U.a(U.BAD, 0.45) }))
  return out
end

local function switchView(h)
  local j = job
  local boot = M.action(j) == "boot"
  local out = { U.card({ U.steps(2, stepCaps(h, 2), M.action(j)) }, { padding = 14 }) }
  local stepRows = {}
  for _, s in ipairs(j.steps or {}) do
    local state = s.state == "done" and "done" or s.state == "failed" and "failed" or "on"
    local c = state == "done" and U.good() or state == "failed" and U.BAD or U.ACCENT
    table.insert(stepRows, ui.row({ gap = 10, align = "center", paddingV = 3 }, kids(
      ui.row({ width = 18, align = "center", justify = "center" }, {
        state == "on" and spinner() or ui.glyph({ name = state == "done" and "check" or "x", size = 14, color = c }),
      }),
      U.text(F.title(s.name == "boot" and "set the next boot" or s.name), { size = 13, weight = "bold", width = 140 }),
      U.small(s.what or "", nil, { grow = 1, lines = 2 })
    )))
  end
  table.insert(out, U.card(kids(
    ui.row({ gap = 12, align = "center" }, {
      ui.column({ gap = 3, flexGrow = 1 }, {
        U.title(j.title ~= "" and j.title or (boot and `Setting {h.name}'s next boot` or `Switching {h.name}`), 15),
        U.note("lock", "Password accepted. This can't be stopped halfway, so it finishes."),
      }),
      spinner(),
    }),
    #stepRows > 0 and ui.column({ gap = 2 }, stepRows),
    U.log(j.lines or {}, 10)
  ), { key = "switch" }))
  return out
end

local function unitsRow(label, list, color)
  if not list or #list == 0 then
    return nil
  end
  local chips, widths = {}, {}
  for i, u in ipairs(list) do
    if i > 16 then
      table.insert(chips, U.small(`+{#list - 16} more`))
      table.insert(widths, 70)
      break
    end
    table.insert(chips, ui.row({ fill = U.a(color, 0.12), radius = 6, paddingH = 7, paddingV = 2 }, {
      U.text(u, { size = 11, mono = true, color = color }),
    }))
    table.insert(widths, #u * 7 + 14)   -- 11px mono is under 7px a character
  end
  return ui.column({ gap = 6 }, {
    U.small(label, nil, { size = 11, weight = "bold" }),
    U.flow(chips, widths, 820),          -- the page is ~900px wide inside a card
  })
end

local function doneView(h)
  local fin = job.fin or {}
  local act = fin.activation or {}
  local k = fin.kept or {}
  local boot = M.action(job) == "boot"
  local out = { U.card({ U.steps(3, { "built", "read", boot and "set" or "live" }, M.action(job)) }, { padding = 14 }) }
  local took = job.finT and job.t and (job.finT - job.t) or nil
  table.insert(out, U.card(kids(
    U.cardHead("circle-check", U.good(), fin.title or "Done", fin.next),
    U.stats(kids(
      act.gen_after and U.stat("Generation", tostring(act.gen_after), act.gen_before and `was {act.gen_before}` or nil),
      took and U.stat(boot and "Set in" or "Switched in", F.dur(took), k.took and `after a {F.dur(k.took)} build` or nil),
      (act.copied or 0) > 0 and U.stat("Copied", tostring(act.copied), `paths to {h.name}`),
      not boot and U.stat("Restarted", tostring(#(act.restarted or {})), `{#(act.started or {})} started · {#(act.stopped or {})} stopped`)
    )),
    not boot and unitsRow("Restarted", act.restarted, U.ACCENT),
    not boot and unitsRow("Started", act.started, U.good()),
    unitsRow("Failed", act.failed, U.BAD),
    (boot or act.kernel_stale) and U.callout(boot and "power" or "alert-triangle", boot and U.ACCENT or U.warn(),
      boot and `{h.name} boots into it next time` or "Its new kernel waits for a reboot",
      boot and `Nothing on {h.name} has changed yet. Restart it when nobody's in the middle of something.`
        or `Everything else is live. Restart {h.name} when nobody's in the middle of something.`,
      U.btn(`Reboot {h.name}`, "power", function()
        confirm = { title = `Reboot {h.name} now?`,
          text = boot and "Everything on it stops and comes back up on the new generation."
            or "Everything on it stops and comes back up on the new kernel.",
          yes = "Reboot", glyph = "power", run = function()
            send("dismiss")
            run("reboot", h.name)
          end }
        render()
      end, { size = "sm" })),
    U.buttons({ U.primary("Done", "check", function()
      send("dismiss")
    end) })
  ), { key = "done" }))
  return out
end

local function actFailView(h)
  local fin = job.fin or {}
  local act = fin.activation or {}
  return { U.card(kids(
    U.cardHead("alert-triangle", U.BAD, fin.title or "It didn't switch", fin.next),
    act.retry and act.retry ~= "" and U.small(act.retry),
    unitsRow("Failed", act.failed, U.BAD),
    U.log(job.lines or {}, 12),
    U.buttons({
      U.btn("Back", "chevron-left", function()
        send("dismiss")
      end),
      M.kept(h) and U.primary("Read the changes again", "eye", function()
        send("dismiss")
        fetchReview(h.name)
      end) or nil,
    })
  ), { key = "actfail", border = U.a(U.BAD, 0.45) }) }
end

local function genList(h)
  local list = gens[h.name]
  if not list then
    -- listing them is an ssh look, so a machine that's away can't be asked
    local away = h.state == "offline" or h.state == "unreachable"
    local note = h.generation and `{h.name} runs generation {h.generation}`
      or away and `{h.name} has to be online to list them` or ""
    return U.buttons({ U.btn(gensBusy[h.name] and "Looking" or "Show generations", "stack-2", function()
      fetchGens(h.name)
    end, { size = "sm", enabled = not away and not gensBusy[h.name] }) }, U.small(note))
  end
  local rows = {}
  for i, g in ipairs(list) do
    if i > 12 then
      break
    end
    table.insert(rows, ui.row({ key = `g{g.number}`, gap = 12, align = "center", paddingV = 4 }, kids(
      U.text(tostring(g.number), { size = 14, weight = "bold", width = 44 }),
      ui.column({ gap = 1, flexGrow = 1 }, {
        U.text(g.t and noctalia.formatTime("%a %d %b · %H:%M", math.floor(g.t)) or "", { size = 12 }),
        U.small(g.kernel ~= "" and `kernel {g.kernel}` or "", nil, { size = 11 }),
      }),
      g.current and U.pill("Running", U.good()) or U.btn("Boot into", "power", function()
        confirm = { title = `Boot {h.name} into generation {g.number} next time?`,
          text = "Nothing changes until it restarts. Its newer generations stay, so you can come back.",
          yes = "Set it", glyph = "power", run = function()
            run("bootgen", h.name, tostring(g.number))
          end }
        render()
      end, { size = "sm" })
    )))
  end
  return ui.column({ gap = 2 }, rows)
end

-- Does it need a rebuild, in a sentence, and why. The commits under it are what's
-- new in the repo since it was last switched, whoever they're for: they're there to
-- be read, and it's the sentence that says whether they change this machine.
local function needsBody(h)
  local needs, n = M.needs(h), M.commits(h)
  local dep = h.deployed or {}
  local runs = (dep.rev and dep.rev ~= "") and `{F.short(dep.rev)}, switched {F.ago(dep.t)}` or nil
  if needs == "rebuild" then
    local why
    if n > 0 then
      why = `{F.plural(n, "commit")} in the repo since it was last switched, {F.ago(dep.t)}:`
    elseif h.waiting and (status.repo and status.repo.dirty or 0) > 0 then
      why = "What's new is in ~/Dots and not committed yet."
    elseif not h.waiting then
      why = "What it runs wasn't switched from here, so there's no list of what's new."
    end
    return ui.column({ gap = 8 }, kids(
      U.note("hammer", "Needs a rebuild: building it now would change it.", U.warn()),
      why and U.small(why, nil, { lines = 3 }),
      n > 0 and U.commits(h.waiting, 6)
    ))
  elseif needs == "fine" then
    local since = n == 1 and " The commit since then doesn't change it." or n > 1 and ` The {n} commits since then don't change it.` or ""
    return ui.column({ gap = 6 }, kids(
      U.note("check", "Up to date: building it now would change nothing.", U.good()),
      runs and h.waiting and U.small(`Runs {runs}.{since}`, nil, { lines = 3 })
    ))
  elseif needs == "reboot" then
    return U.note("power", h.next_boot and "Its new build starts at the next boot, so a reboot finishes it."
      or "Up to date, except that its new kernel waits for a reboot.", U.warn())
  elseif needs == "checking" then
    return ui.row({ gap = 10, align = "center" }, { spinner(), U.small("Checking whether it needs a rebuild") })
  elseif needs == "unsure" then
    return U.callout("help", U.warn(), "Couldn't tell whether it needs a rebuild", h.why)
  end
  return U.note("info-circle", runs and `Last switched from here {F.ago(dep.t)}, to {F.short(dep.rev)}. Build it to see what would change.`
    or "Build it to see what would change.")
end

local function machineIdle(h)
  local out = {}
  if h.looked then
    table.insert(out, U.stats(kids(
      U.stat("Generation", tostring(h.generation or "?"), h.gen_time and `switched {F.ago(h.gen_time)}` or nil),
      U.stat("System", h.os ~= "" and `NixOS {h.os}` or "NixOS", h.kernel_stale and "a reboot is due" or h.kernel,
        h.kernel_stale and U.warn() or nil),
      U.stat("Up", F.uptime(h.uptime), nil),
      U.stat("Services", (h.failed or 0) > 0 and F.plural(h.failed, "failed unit") or "all fine", nil,
        (h.failed or 0) > 0 and U.BAD or U.good())
    )))
  elseif h.state ~= "here" then
    table.insert(out, U.callout("moon", U.MUTED, h.state == "offline" and `{h.name} isn't on the tailnet` or `{h.name} doesn't answer ssh`,
      "You can still build it here and read the changes. Switching needs it online."))
  end
  -- Deploy
  local body
  if reviewBusy[h.name] then
    body = ui.row({ gap = 10, align = "center" }, { spinner(), U.small("Reading the changes") })
  elseif M.kept(h) then
    local k = h.kept
    body = U.callout("eye", U.warn(), "Built, and kept",
      `{F.short(k.rev)} · built {F.ago(k.t)}. Nothing on {h.name} has changed; read the changes, then switch.`,
      ui.row({ gap = 8 }, {
        U.btn("Forget it", "trash", function()
          confirm = { title = `Forget {h.name}'s build?`, text = "It's only deleted from the store at the next clean-up.",
            yes = "Forget it", glyph = "trash", run = function()
              discard(h.name)
            end }
          render()
        end, { size = "sm" }),
        U.primary("Review the changes", "eye", function()
          fetchReview(h.name)
        end, { size = "sm" }),
      }))
  else
    body = needsBody(h)
  end
  local usual = h.usual and `usually {F.dur(h.usual)}` or nil
  local whose = h.name == hereName() and "your" or `{h.user}'s`
  table.insert(out, U.card(kids(
    U.cardHead("hammer", U.ACCENT, "Deploy", "build here, read the changes, then switch", usual and U.small(usual)),
    U.steps(-1, stepCaps(h, -1)),
    body,
    not M.kept(h) and U.buttons({
      U.primary("Build & review", "hammer", function()
        run("build", h.name)
      end, { size = "lg", enabled = not (job and job.running) }),
    }, U.note("lock", `Nothing on {h.name} changes until you've read the changes and typed {whose} password.`)),
    -- A kept build can be stale (more commits since): building again replaces it.
    M.kept(h) and U.buttons({
      U.btn("Build again", "hammer", function()
        run("build", h.name)
      end, { enabled = not (job and job.running), tooltip = "A new build replaces the kept one" }),
    }, U.note("lock", `Switching asks for {whose} password.`))
  ), { key = "deploy" }))
  -- Generations + housekeeping. Each chore is a line of its own, its button on
  -- the right: three buttons side by side ran out of the card (a row in
  -- noctalia never shrinks what's in it).
  local care = { U.cardHead("tool", U.ACCENT, "Housekeeping", h.name) }
  local function chore(glyph, title, text, btn)
    return ui.row({ gap = 10, align = "center" }, {
      ui.glyph({ name = glyph, size = 16, color = U.MUTED }),
      ui.column({ gap = 1, flexGrow = 1 }, { U.text(title, { size = 13, weight = "bold" }), U.small(text, nil, { size = 11 }) }),
      btn,
    })
  end
  if h.state ~= "here" and h.target and h.target ~= "" then
    table.insert(care, chore("terminal-2", "A shell on it", `ssh {h.target}, in a terminal`, U.btn("Open", "terminal-2", function()
      noctalia.runInTerminal(`ssh {F.sh(h.target)}`)
    end, { size = "sm" })))
  end
  table.insert(care, chore("trash", "Clean up", "old generations, then the store", U.btn("Clean up", "trash", function()
    go("maint")
    run("gc", h.name)
  end, { size = "sm", enabled = not (job and job.running) })))
  if h.looked then
    table.insert(care, chore("power", "Reboot", "everything on it stops and comes back up", U.btn("Reboot", "power", function()
      confirm = { title = `Reboot {h.name} now?`, text = "Everything on it stops and comes back up.", yes = "Reboot",
        glyph = "power", run = function()
          run("reboot", h.name)
        end }
      render()
    end, { size = "sm", enabled = not (job and job.running) })))
  end
  table.insert(out, ui.row({ gap = 14 }, {
    U.card({ U.cardHead("stack-2", U.ACCENT, "Generations", "newest first"), genList(h) }, { grow = 1 }),
    U.card(care, { grow = 1 }),
  }))
  return out
end

local function pageMachine(h)
  local lk = look(h)
  local out = {
    U.pageHead(lk.glyph, lk.tint, h.name, `{h.role or ""} · {h.user}@{string.lower(h.name)}`, netPill(h)),
  }
  local jh = M.jobHost(job)
  local mine = job and jh == h.name
  if mine and job.ask then
    table.insert(out, askSheet())
    return out
  end
  if confirm then
    table.insert(out, confirmSheet())
  end
  if mine and (job.verb == "build" or job.verb == "activate") then
    local ph = M.phase(job)
    if ph == "build" then
      return F.extend(out, buildView(h))
    elseif ph == "review" and job.review then
      return F.extend(out, reviewView(h, job.review, true))
    elseif ph == "same" then
      return F.extend(out, sameView(h))
    elseif ph == "buildfail" then
      return F.extend(out, failedView(h))
    elseif ph == "activate" then
      return F.extend(out, switchView(h))
    elseif ph == "done" then
      return F.extend(out, doneView(h))
    elseif ph == "actfail" then
      return F.extend(out, actFailView(h))
    end
  end
  if mine then -- bootgen, reboot: shown above the usual page
    table.insert(out, jobCard(job))
  end
  if reviews[h.name] then
    return F.extend(out, reviewView(h, reviews[h.name], false))
  end
  return F.extend(out, machineIdle(h))
end

-- ── Apollo: the stick ───────────────────────────────────────────────────────
local function pageApollo(h)
  local out = {
    U.pageHead("usb", U.MUTED, "Apollo", "The deployer and rescue stick · rock-Apollo", netPill(h)),
    U.callout("info-circle", U.ACCENT, "Boot the stick on the machine you're installing",
      "It joins the tailnet by itself. Installing wipes that machine's disks, so it happens in a terminal, where you type the machine's name to go ahead."),
  }
  if noctalia.commandExists("apollo-iso") then
    local function row(glyph, title, text, label, cmd)
      return ui.row({ gap = 12, align = "center" }, {
        U.tile(glyph, U.ACCENT, 32),
        ui.column({ gap = 2, flexGrow = 1 }, { U.text(title, { size = 13, weight = "bold" }), U.small(text) }),
        U.btn(label, "terminal-2", function()
          noctalia.runInTerminal(cmd)
        end, { size = "sm", tooltip = "Opens in a terminal" }),
      })
    end
    table.insert(out, U.card({
      U.cardHead("usb", U.ACCENT, "The stick", h.mount and h.mount ~= "" and `mounted at {h.mount}` or "not plugged in"),
      row("download", "Write the ISO", "Build Apollo and copy it onto the Ventoy stick", "Run", "apollo-iso"),
      row("key", "Put the tailnet key on it", "From sops, so the booted stick joins by itself", "Run", "apollo-key"),
      row("plug-connected", "Connect to it", "Wait for the booted stick, then ssh in", "Connect", "apollo-connect"),
      row("device-desktop", "Install a machine from it", "In the terminal app's Apollo menu (wipes that machine)", "Open", CFG.tui),
    }))
  else
    table.insert(out, U.small("The Apollo commands are only on Sisyphus."))
  end
  return out
end

-- ── the overview ────────────────────────────────────────────────────────────
local function hero()
  local kind, host, text = M.headline(status, job)
  local h = M.host(status, host)
  local function open(label, glyph, primary)
    local f = function()
      go(host ~= "" and host or (job and M.MAINT[job.verb] and "maint" or job and job.verb == "stream" and "control" or "overview"))
    end
    return primary and U.primary(label, glyph, f) or U.btn(label, glyph, f)
  end
  if kind == "build" then
    return U.card({
      U.cardHead("hammer", U.ACCENT, `{text} · {F.pct(M.progress(job))}`, `Nothing on {host} changes until you've read the changes.`,
        open(`Open {host}`, "chevron-right")),
      U.bar(M.progress(job), U.ACCENT, 6),
    }, { border = U.a(U.ACCENT, 0.4) })
  elseif kind == "ask" then
    return U.card({ U.cardHead("lock", U.warn(), text, "It's waiting for your answer.", open("Answer it", "chevron-right", true)) },
      { border = U.a(U.warn(), 0.5) })
  elseif kind == "activate" or kind == "running" then
    return U.card({ U.cardHead("loader-2", U.ACCENT, text, job and jobNow(job) or "Working on it.", open("Open", "chevron-right")) },
      { border = U.a(U.ACCENT, 0.4) })
  elseif kind == "review" then
    return U.card({ U.cardHead("eye", U.warn(), text,
      `Read them, then switch. Switching asks for {h and h.name ~= hereName() and `{h.user}'s password on {host}` or "your password"}.`,
      open("Review the changes", "eye", true)) }, { border = U.a(U.warn(), 0.5) })
  elseif kind == "failed" then
    return U.card({ U.cardHead("alert-triangle", U.BAD, text, job.fin and job.fin.next, open("See what happened", "chevron-right")) },
      { border = U.a(U.BAD, 0.45) })
  elseif kind == "done" then
    return U.card({ U.cardHead("circle-check", U.good(), text, job.fin and job.fin.next, ui.row({ gap = 8 }, {
      open("See the summary", "chevron-right"),
      U.btn(nil, "x", function()
        send("dismiss")
      end, { tooltip = "Dismiss" }),
    })) })
  elseif kind == "kept" then
    return U.card({ U.cardHead("eye", U.warn(), text, `Built and kept, not switched. Nothing on {host} has changed.`,
      U.primary("Review the changes", "eye", function()
        page = host
        fetchReview(host)
      end)) }, { border = U.a(U.warn(), 0.5) })
  elseif kind == "rebuild" then
    -- The first one that needs it, with any others named beside it.
    local others = M.needing(status, "rebuild")
    table.remove(others, 1)
    local also = #others > 0 and `So {#others == 1 and "does" or "do"} {F.names(others)}. ` or ""
    local n = M.commits(h)
    return U.card(kids(
      U.cardHead("hammer", U.warn(), `{host} needs a rebuild`,
        `{also}Nothing on {host} changes until you've read the changes.`,
        ui.row({ gap = 8 }, {
          open(`Open {host}`, nil),
          U.primary("Build & review", "hammer", function()
            page = host
            run("build", host)
          end, { enabled = not (job and job.running) }),
        })),
      n > 0 and U.small(`{F.plural(n, "commit")} in the repo since it was last switched:`),
      n > 0 and U.commits(h.waiting, 4)
    ), { border = U.a(U.warn(), 0.4) })
  elseif kind == "reboot" then
    return U.card({ U.cardHead("power", U.warn(), text, "The new build is in place, and a reboot finishes it.",
      open(`Open {host}`, "chevron-right")) }, { border = U.a(U.warn(), 0.4) })
  elseif kind == "unsure" then
    return U.card({ U.cardHead("help", U.warn(), text, h and h.why, open(`Open {host}`, "chevron-right")) },
      { border = U.a(U.warn(), 0.4) })
  elseif kind == "checking" then
    return U.card({ U.cardHead("search", U.ACCENT, text,
      "Nix works out what each machine would be, ten seconds or so each, and only again when the repo changes.", spinner()) })
  end
  local repo = status and status.repo or {}
  return U.card({ U.cardHead("circle-check", U.good(), "Everything is up to date",
    `Building any machine it could reach would change nothing ({repo.branch or "main"}, {F.short(repo.head)}).`,
    U.btn("History", "history", function()
      go("history")
    end)) })
end

local function machineCard(h)
  local lk = look(h)
  local text, color, glyph = hostState(h)
  local key = "mc-" .. h.name
  local rows
  if h.mode == "stick" then
    rows = { { "Stick", h.mount and h.mount ~= "" and "plugged in" or h.online and "booted · on the tailnet" or "not plugged in" } }
  else
    rows = {
      { "Generation", h.generation and tostring(h.generation) or "–" },
      { "Switched", h.gen_time and F.ago(h.gen_time) or "–" },
      { "Kernel", h.kernel ~= "" and h.kernel or "–" },
    }
  end
  local kv = {}
  for _, r in ipairs(rows) do
    table.insert(kv, ui.row({ gap = 6 }, {
      U.small(r[1], nil, { size = 11, width = 74 }),
      U.text(r[2], { size = 12, grow = 1, lines = 2 }),
    }))
  end
  return U.card(kids(
    ui.row({ gap = 10, align = "center" }, {
      U.tile(lk.glyph, lk.tint, 32),
      ui.column({ gap = 1, flexGrow = 1 }, { U.text(h.name, { size = 14, weight = "bold" }), U.small(h.role or "", nil, { size = 11, lines = 2 }) }),
    }),
    U.hug(netPill(h)),
    ui.column({ gap = 3 }, kv),
    text ~= "" and ui.row({ gap = 6, align = "center" }, kids(
      glyph and ui.glyph({ name = glyph, size = 13, color = color }) or spinner(color),
      U.text(text, { size = 12, color = color, weight = "bold", grow = 1, lines = 2 })
    ))
  ), {
    key = key,
    grow = 1,
    gap = 10,
    padding = 14,
    fill = hovered == key and "surface_container_high" or "surface_container",
    onClick = function()
      go(h.name)
    end,
    onHover = function(state)
      if state == "true" then
        hovered = key
      elseif hovered == key then
        hovered = nil
      end
      render()
    end,
  })
end

local HISTORY_GLYPH = {
  switch = "refresh", boot = "power", build = "hammer", update = "download", sync = "git-merge",
  gc = "trash", check = "list-check", clone = "git-branch", books = "book", reset = "arrow-back-up",
}

local function historyRow(r)
  local ok = r.ok
  local words = r.host ~= "" and `{r.host} · {r.result ~= "" and r.result or r.kind}` or (r.result ~= "" and r.result or r.kind)
  local sub = F.title(r.kind)
  if (r.changed or 0) > 0 then
    sub ..= ` · {F.plural(r.changed, "change")}`
  end
  if (r.built or 0) > 0 then
    sub ..= ` · {r.built} built`
  end
  return ui.row({ gap = 12, align = "center", paddingV = 4 }, {
    U.tile(HISTORY_GLYPH[r.kind] or "point", ok and U.ACCENT or U.BAD, 30),
    ui.column({ gap = 1, flexGrow = 1 }, {
      U.text(F.title(words), { size = 13, weight = "bold", lines = 2 }),
      U.small(sub, nil, { size = 11 }),
    }),
    ui.column({ gap = 1, align = "end" }, {
      U.small(F.ago(r.t), nil, { size = 11 }),
      U.text(F.dur(r.took), { size = 12, weight = "bold", color = ok and U.TEXT or U.BAD }),
    }),
  })
end

local function pageOverview()
  local out = {}
  local repo = status and status.repo or {}
  local clean = (repo.dirty or 0) == 0
  table.insert(out, U.pageHead("layout-dashboard", U.ACCENT, "Overview", "The machines, this desktop, and the repo they're all built from",
    U.pill(`{repo.branch or "main"} · {clean and "clean" or F.plural(repo.dirty or 0, "change")}`, clean and U.good() or U.warn())))
  if confirm then
    table.insert(out, confirmSheet())
  end
  table.insert(out, hero())
  local cards = {}
  for _, h in ipairs(M.hosts(status)) do
    table.insert(cards, machineCard(h))
  end
  table.insert(out, U.sectionTitle("Machines", "online or not from the tailnet; the rest from a quick ssh"))
  table.insert(out, ui.row({ gap = 12 }, cards))
  -- repo · store · this desktop
  local inputsAge = status and status.inputs and F.ago(status.inputs) or ""
  local repoCard = U.card({
    U.cardHead("git-branch", U.ACCENT, "Repo", repo.label or "~/Dots"),
    U.kv({
      { "Last commit", `{F.short(repo.head)} {repo.subject or ""}` },
      { "GitHub", ((repo.ahead or 0) + (repo.behind or 0)) == 0 and "up to date" or `↑{repo.ahead or 0} ↓{repo.behind or 0}` },
      { "Inputs", inputsAge ~= "" and `flake.lock from {inputsAge}` or "" },
    }, 96),
    ui.row({ gap = 8 }, {
      U.btn("Git sync", "git-merge", function()
        go("maint")
        run("sync")
      end, { size = "sm", enabled = not (job and job.running) }),
      U.btn("Update inputs", "download", function()
        go("maint")
        run("update")
      end, { size = "sm", enabled = not (job and job.running) }),
    }),
  }, { grow = 1.5 })
  local store = status and status.store or {}
  local here = M.here(status)
  local storeCard = U.card({
    U.cardHead("database", U.ACCENT, "Store", here and `{here.name} · /nix` or "/nix"),
    U.text(store.human and store.human ~= "" and `{store.human} free` or "–", { size = 18, weight = "bold" }),
    U.btn("Clean up", "trash", function()
      go("maint")
      if here then
        run("gc", here.name)
      end
    end, { size = "sm", enabled = not (job and job.running) }),
  }, { grow = 1 })
  local row3 = { repoCard, storeCard }
  local ctl = status and status.control
  if ctl and (ctl.rain or ctl.stream) then
    local lines = {}
    if ctl.rain then
      table.insert(lines, ui.row({ gap = 10, align = "center" }, {
        ui.glyph({ name = "cloud-rain", size = 16, color = U.MUTED }),
        U.text(ctl.rain.raining and `Rain · {ctl.rain.preset or "on"}` or "Rain · dry", { size = 13, grow = 1 }),
        ui.toggle({ checked = ctl.rain.raining == true, enabled = not controlBusy, onChange = function()
          rain({ "toggle" })
        end }),
      }))
    end
    if ctl.stream then
      table.insert(lines, ui.row({ gap = 10, align = "center" }, {
        ui.glyph({ name = "broadcast", size = 16, color = U.MUTED }),
        U.text(`Streaming · {ctl.stream.on == "both" and "Wolf and Sunshine" or ctl.stream.on == "off" and "off" or F.title(ctl.stream.on)}`, { size = 13, grow = 1 }),
      }))
    end
    table.insert(row3, U.card(kids(
      U.cardHead("adjustments", "tertiary", "This desktop", "quick switches", U.btn("All", "chevron-right", function()
        go("control")
      end, { size = "sm" })),
      ui.column({ gap = 8 }, lines)
    ), { grow = 1 }))
  end
  table.insert(out, ui.row({ gap = 12 }, row3))
  local hist = {}
  for i, r in ipairs(status and status.history or {}) do
    if i > 4 then
      break
    end
    table.insert(hist, historyRow(r))
  end
  if #hist > 0 then
    table.insert(out, U.card(F.extend({
      U.cardHead("history", U.ACCENT, "Recent", "the same history the terminal app keeps", U.btn("All history", "chevron-right", function()
        go("history")
      end, { size = "sm" })),
    }, hist)))
  end
  return out
end

-- ── Control: this desktop ───────────────────────────────────────────────────
local function pageControl()
  local out = { U.pageHead("adjustments", "tertiary", "Control", "This desktop's own switches") }
  local ctl = status and status.control or {}
  if job and job.verb == "stream" then
    if job.ask then
      table.insert(out, askSheet())
      return out
    end
    table.insert(out, jobCard(job))
  end
  if ctl.rain then
    local r = ctl.rain
    local presets = {}
    for _, p in ipairs({ "drizzle", "rain", "downpour", "storm" }) do
      table.insert(presets, U.btn(F.title(p), nil, function()
        rain({ "preset", p })
      end, { size = "sm", variant = (r.raining and r.preset == p) and "primary" or "outline", enabled = not controlBusy }))
    end
    table.insert(out, U.card({
      U.cardHead("cloud-rain", U.ACCENT, "Rain on the glass", "both screens · Mod+Shift+R",
        ui.toggle({ checked = r.raining == true, enabled = not controlBusy, onChange = function()
          rain({ "toggle" })
        end })),
      ui.row({ gap = 8, align = "center" }, F.extend({ U.small("Preset", nil, { width = 70 }) }, presets)),
      ui.row({ gap = 10, align = "center" }, {
        U.small("Lightning", nil, { width = 70 }),
        ui.toggle({ checked = r.lightning == true, enabled = r.raining == true and not controlBusy, onChange = function(v)
          rain({ "set", "lightning", v == "true" and "on" or "off" })
        end }),
        U.btn("Flash", "bolt", function()
          rain({ "flash" })
        end, { size = "sm", enabled = r.raining == true and not controlBusy }),
        ui.spacer({ flexGrow = 1 }),
      }),
      -- The view through the glass wandering slowly (my.rainglass.drift).
      ui.row({ gap = 10, align = "center" }, {
        U.small("Drift", nil, { width = 70 }),
        ui.toggle({ checked = r.drift == true, enabled = r.raining == true and not controlBusy, onChange = function(v)
          rain({ "set", "drift", v == "true" and "on" or "off" })
        end }),
        ui.spacer({ flexGrow = 1 }),
      }),
    }))
  end
  if ctl.wallpaper then
    table.insert(out, U.card({
      U.cardHead("photo", "tertiary", "Wallpaper", "skwd's picker, on both screens", U.btn("Open the picker", "photo", function()
        noctalia.runAsync({ "skwd-wall-v2" })
        panel.close()
      end, { size = "sm" })),
    }))
  end
  if ctl.stream then
    local s = ctl.stream
    local busy = job and job.running
    -- A row per server: they run side by side, so each is a switch of its own.
    local function server(id, name, about)
      return s[id] and ui.row({ gap = 10, align = "center" }, {
        ui.column({ gap = 2, flexGrow = 1 }, { U.text(name, { size = 13, weight = "medium" }), U.small(about) }),
        ui.toggle({ checked = s.on == id or s.on == "both", enabled = not busy, onChange = function(v)
          run("stream", id, v == "true" and "on" or "off")
        end }),
      })
    end
    table.insert(out, U.card(kids(
      U.cardHead("broadcast", U.good(), "Streaming", "the Moonlight servers · both start by themselves"),
      server("wolf", "Wolf", "games on the TV · asks your password"),
      server("sunshine", "Sunshine", "this desktop, on your phone"),
      U.note("clock", "Off lasts until the next boot.")
    )))
  end
  return out
end

-- ── Maintenance ─────────────────────────────────────────────────────────────
local function pageMaint()
  local out = { U.pageHead("tool", U.ACCENT, "Maintenance", "The repo, the flake inputs and the store") }
  if job and M.MAINT[job.verb] then
    if job.ask then
      table.insert(out, askSheet())
    end
    table.insert(out, jobCard(job))
  end
  local busy = job and job.running
  local repo = status and status.repo or {}
  local function action(glyph, title, sub, label, f, o)
    o = o or {}
    return U.card({
      U.cardHead(glyph, o.tint or U.ACCENT, title, sub, U.btn(label, o.glyph, f, {
        key = `act:{title}`, size = "sm", variant = o.variant, enabled = not busy,
      })),
    }, { grow = 1, border = o.border })
  end
  table.insert(out, ui.row({ gap = 12 }, {
    action("git-merge", "Git sync", (repo.dirty or 0) > 0 and `commit {F.plural(repo.dirty, "change")} · pull --rebase · push`
      or "pull --rebase · push", "Sync", function()
      run("sync")
    end),
    action("download", "Flake inputs", status and status.inputs and `flake.lock from {F.ago(status.inputs)}` or "nix flake update",
      "Update", function()
        run("update")
      end),
  }))
  local gcs = {}
  for _, h in ipairs(M.machines(status)) do
    if h.state == "here" or h.state == "online" then
      table.insert(gcs, U.btn(h.name, "trash", function()
        run("gc", h.name)
      end, { size = "sm", enabled = not busy }))
    end
  end
  table.insert(out, U.card({
    U.cardHead("trash", U.ACCENT, "Clean up", "delete old generations, optimise the store, prune docker", ui.row({ gap = 8 }, gcs)),
    U.note("info-circle", "Asks before it deletes anything. Each machine keeps its newest generation, and the one it was started from."),
  }))
  table.insert(out, ui.row({ gap = 12 }, {
    action("list-check", "Check hosts", "every host evaluates · builds nothing", "Run", function()
      run("check")
    end),
    action("book", "Books", "Asgard's ebooks → ~/Books", "Sync", function()
      run("books")
    end),
  }))
  table.insert(out, action("arrow-back-up", "Reset to GitHub", "make ~/Dots exactly GitHub's main (keeps a copy first)", "Reset",
    function()
      run("reset")
    end, { tint = U.BAD, variant = "destructive", border = U.a(U.BAD, 0.35) }))
  return out
end

local function pageHistory()
  local rows = {}
  for _, r in ipairs(status and status.history or {}) do
    table.insert(rows, historyRow(r))
  end
  if #rows == 0 then
    table.insert(rows, U.small("Nothing yet. Every build, switch and clean-up lands here, from here or from the terminal."))
  end
  return {
    U.pageHead("history", U.ACCENT, "History", "Newest first · shared with the terminal app"),
    U.card(rows, { gap = 4 }),
  }
end

local HELP = [[
**One machine at a time: build, read, then switch.**

1. **Build & review** builds the machine *here*, as you. No password, and nothing on that machine changes.
2. The build is kept, and you read every package that would change (dix), the kernel, and the commits in it.
3. **Switch now** or **At next boot** asks for the password: yours here, or the machine's own user's over ssh. It goes straight from the field into sudo and is never kept.

When the build changes something a live switch can leave half old and half new (a new kernel, the graphics driver, glibc or the login modules, systemd, or niri, Hyprland or noctalia themselves), the review says **Next boot is safer this time** and why, and **At next boot** becomes the main button. **Switch now** still works.

**rebuild** beside a machine means building it now would change it. That's worked out, not guessed: Nix says which system the repo makes for it, uncommitted changes included, and that's compared with the one it runs. Commits that are only notes, or for another machine, don't count. **reboot** means its new build is in place and a restart finishes it. When it's up to date there's only the dot. After a change in the repo it takes ten seconds or so a machine to work out, and its card says **Checking it** until then.

**Not now** keeps the build; the machine shows *Built · not switched yet* until you come back to it, from here or from the terminal.

In the changes, **green** is a newer version or a new package and **red** an older one or one taken out. A machine's dot is green while it's online and red when it isn't.

**Mod+R** opens and closes this panel.

Everything runs as a job of its own, so closing this panel (or noctalia) stops nothing: the bar shows how far it's got, and a notification says when it needs you. The terminal app (`system-rebuild`) is the same thing with keys, and shares the history.
]]

local function pageHelp()
  return {
    U.pageHead("help", U.ACCENT, "How this works", "The same jobs as system-rebuild in the terminal"),
    U.card({ ui.markdown({ text = HELP }) }),
    U.buttons({
      U.btn("Open the terminal app", "terminal-2", function()
        noctalia.runInTerminal(CFG.tui)
        panel.close()
      end),
    }),
  }
end

-- ── putting it together ─────────────────────────────────────────────────────
local function content()
  if not status then
    return {
      ui.column({ gap = 14, align = "center", padding = 60 }, kids(
        statusError and ui.glyph({ name = "alert-triangle", size = 32, color = U.BAD }) or spinner(),
        U.title(statusError and "system-rebuild didn't answer" or "Looking at every machine", 16),
        statusError and U.small(statusError, nil, { lines = 6 })
      )),
    }
  end
  local out
  local h = M.host(status, page)
  if h and h.mode == "stick" then
    out = pageApollo(h)
  elseif h then
    out = pageMachine(h)
  elseif page == "control" then
    out = pageControl()
  elseif page == "maint" then
    out = pageMaint()
  elseif page == "history" then
    out = pageHistory()
  elseif page == "help" then
    out = pageHelp()
  else
    page = "overview"
    out = pageOverview()
  end
  if toast and F.now() - toast.t < 5 then
    table.insert(out, 2, U.callout(toast.bad and "alert-triangle" or "info-circle", toast.bad and U.BAD or U.ACCENT, toast.text, nil))
  elseif toast then
    toast = nil
  end
  if statusError then
    table.insert(out, U.callout("alert-triangle", U.BAD, "The last look failed", statusError))
  end
  table.insert(out, ui.box({ height = 8 }))
  return out
end

render = function()
  if not isOpen then
    return
  end
  -- An answer we wrote is done with once the job has moved on.
  if answered ~= "" and not (job and job.ask and job.ask.answer == answered) then
    answered = ""
  end
  -- settle: every prop a node leaves out is written as noctalia's default, or a
  -- reused node would keep the old value (lib/ui.luau explains).
  panel.render(U.settle(ui.column({ gap = 0, flexGrow = 1 }, {
    header(),
    ui.separator({ color = U.a(U.LINE, 0.6) }),
    ui.row({ gap = 0, flexGrow = 1 }, {
      sidebar(),
      ui.separator({ orientation = "vertical", color = U.a(U.LINE, 0.6) }),
      ui.scroll({ key = "page-" .. page, flexGrow = 1, padding = 22, gap = 16 }, content()),
    }),
  })))
end

-- ── the lifecycle ───────────────────────────────────────────────────────────
noctalia.state.watch("status", function(v)
  status = v
  render()
end)

noctalia.state.watch("job", function(v)
  local before = job
  job = v
  -- A job that's just started for a machine: show that machine.
  if v and v.running and (not before or before.id ~= v.id) then
    local jh = M.jobHost(v)
    if jh ~= "" and M.host(status, jh) then
      page = jh
    end
  end
  render()
end)

noctalia.state.watch("status_error", function(v)
  statusError = v
  render()
end)

noctalia.state.watch("refreshing", function(v)
  refreshing = v == true
  render()
end)

function onOpen(context)
  isOpen = true
  if context and context ~= "" then
    page = context -- `noctalia msg panel-open rock/rebuild:panel Asgard` opens on Asgard
  end
  noctalia.state.set("panel_open", true)
  noctalia.setUpdateInterval(400)
  render()
end

function onClose()
  isOpen = false
  hovered = nil
  confirm = nil
  answerText = ""
  noctalia.state.set("panel_open", false)
end

function update()
  if not isOpen then
    return
  end
  -- Step the spinners and the clocks while something runs.
  if refreshing or reviewBusy[page] or gensBusy[page] or (job and job.running) or (toast ~= nil) then
    tick += 1
    render()
  end
end
