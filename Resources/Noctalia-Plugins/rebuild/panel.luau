--!nonstrict
-- The panel. Its menu is the machines: Home says what every one of them is
-- doing, and each has a page with all there is to know about it and everything
-- that can be done to it. Repo, History and Help sit under them.
--
-- Everything it shows comes from the service's "status" and "job" state (see
-- service.luau); everything it does goes back as a "cmd", except three things it
-- does itself because they are its own business: reading a kept build's review
-- again, listing the older versions, and writing an answer (a password goes
-- straight from the field into the job's answer file).
--
-- No sentences that explain what a button does: rock found them in the way. A
-- number always says what it counts. The words are in Help.

local F = require("./lib/fmt.luau")
local M = require("./lib/model.luau")
local U = require("./lib/ui.luau")
local S = require("./lib/stars.luau")
local A = require("./lib/apollo.luau")
local CFG = require("./config.luau")
local kids = F.kids

-- ── what it knows ───────────────────────────────────────────────────────────
local status = noctalia.state.get("status")
local job = noctalia.state.get("job")
local statusError = noctalia.state.get("status_error")
local refreshing = noctalia.state.get("refreshing") == true
local link, pc = noctalia.state.get("link"), noctalia.state.get("pc") -- the PC booted from the stick
local watching = false -- Apollo's page is up, and the service has been told

local isOpen = false
local page = "home" -- home · a machine's name · repo · history · help
local tab = "job" -- which part of a machine's page
local filter, from = "all", 0 -- the review: which kind of change, and how many are above the first one shown
local reviews = {} -- host → a kept build's review
local reviewBusy, reviewTried = {}, {}
local gens, gensBusy, gensAt = {}, {}, {} -- host → its older versions
local toast = nil -- { text, t, bad }
local confirm = nil -- { title, text, yes, glyph, run, low }: low puts it in place of the last thing on the page
local answerText = ""
local answered = "" -- the answer file just written, until the job moves on
local seeded = ""
local controlBusy = false
local seq = 0
local sky = "page" -- the stars under the page, which keep clear of the figures on it: whoever draws those says which

local render, fetch -- below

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

local function go(p, t)
  page, tab = p, t or M.firstTab(status, job, p)
  filter, from, confirm = "all", 0, nil
  U.unhover()
  fetch()
  render()
end

local function busy(): boolean
  return job ~= nil and job.running == true
end

local function hereName(): string
  local h = M.here(status)
  return h and h.name or ""
end

local function jobIs(h): boolean
  return job ~= nil and M.jobHost(job, status) == h.name
end

-- Where a job is shown: its machine's page, or the repo's.
local function goJob(j)
  local host = M.jobHost(j, status)
  if host ~= "" and M.host(status, host) then
    go(host, M.jobTab(j))
  else
    go("repo")
  end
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
  quick({ "review", name }, function(evs)
    reviewBusy[name] = nil
    local rv = evs.review
    if rv and not rv.same then
      reviews[name] = rv
    elseif rv then
      say(`{name} already runs that build, so it's gone.`)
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
  quick({ "generations", name }, function(evs)
    gensBusy[name] = nil
    gens[name] = evs.generations and evs.generations.generations or {}
    render()
  end)
end

-- The review of a build that's kept, if it has been read and is still that build's.
local function reviewOf(h)
  local rv = reviews[h.name]
  if rv and h.kept and rv.kept and rv.kept.t ~= h.kept.t then
    return nil
  end
  return rv
end

-- What the open page still has to read: a kept build's changes, once, and the
-- older versions, again whenever there's a new one.
fetch = function()
  local h = M.host(status, page)
  if not h or h.mode == "stick" then
    return
  end
  if not M.kept(h) and not (job and job.review) then
    reviews[h.name] = nil
  end
  if (tab == "job" or tab == "new") and M.kept(h) and not reviewOf(h) and reviewTried[h.name] ~= h.kept.t
    and not (jobIs(h) and (job.running or job.review)) then
    reviewTried[h.name] = h.kept.t
    fetchReview(h.name)
  elseif tab == "versions" and (h.state == "here" or h.state == "online") then
    local stamp = `{h.generation}-{h.gens}`
    if gensAt[h.name] ~= stamp then
      gensAt[h.name] = stamp
      fetchGens(h.name)
    end
  end
end

-- A kept build's changes, dropped as something is done with it. Forgotten as read
-- too, so if that fails and the build is still there, they're read again.
local function drop(name)
  reviews[name], reviewTried[name] = nil, nil
end

local function discard(name)
  reviews[name] = nil
  quick({ "discard", name }, function()
    say(`{name}'s build is forgotten`)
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

-- ── words ───────────────────────────────────────────────────────────────────
local INK = {
  live = function() return U.TEXT end,
  plain = function() return U.TEXT end,
  dim = function() return U.DIM end,
  off = function() return U.DIM end,
  good = U.good,
  warn = U.warn,
  bad = U.bad,
}

-- The jobs write for a terminal: "freed 13.2 GiB on Asgard", "pull · push".
local function plain(s: string?): string
  s = string.gsub(s or "", "([%d%.]+) ([KMGT])iB", function(n, u)
    return F.bytes((F.dix(`{n} {u}iB`)))
  end)
  s = string.gsub(s, "%s+[—·]%s+", ", ")
  s = string.gsub(s, "eneration", "ersion")
  s = string.gsub(s, "([Gg])ersion", function(g) return g == "G" and "Version" or "version" end)
  return s
end

local function cleanName(n: string?): string
  n = string.gsub(n or "", "^/nix/store/", "")
  if #(string.match(n, "^[0-9a-df-np-sv-z]+") or "") == 32 then
    n = string.sub(n, 34)
  end
  n = string.gsub(n, "%.drv$", "")
  n = string.gsub(n, "%-(%d)", " %1", 1)
  return n
end

-- done, not done, glyph: each kind of job in the history.
local PAST = {
  switch = { "switched", "failed to switch", "refresh" },
  boot = { "set for next boot", "wasn't set for next boot", "power" },
  build = { "built", "failed to build", "hammer" },
  gc = { "cleaned up", "clean-up didn't finish", "trash" },
  books = { "books synced", "books didn't sync", "book" },
  update = { "inputs updated", "inputs didn't update", "download" },
  sync = { "git synced", "git didn't sync", "git-merge" },
  check = { "every machine checked", "a machine doesn't check out", "list-check" },
  stick = { "written to a drive", "wasn't written", "usb" },
  reset = { "reset to GitHub", "wasn't reset to GitHub", "arrow-back-up" },
  clone = { "repo cloned", "repo wasn't cloned", "git-branch" },
}

local function pastRow(r, who: boolean?)
  local k = PAST[r.kind] or { r.kind, `{r.kind} failed`, "point" }
  local stopped = string.lower(r.result or "") == "stopped"
  local words = stopped and `{r.kind == "build" and "build" or r.kind} stopped` or k[r.ok and 1 or 2]
  local sub = {}
  if (r.changed or 0) > 0 then
    table.insert(sub, r.kind == "update" and `{F.plural(r.changed, "input")} moved` or F.plural(r.changed, "package"))
  elseif r.result == "identical" or string.find(r.result or "", "already", 1, true) then
    table.insert(sub, "nothing new")
  end
  local freed = string.match(r.result or "", "freed ([%d%.]+ %a+)")
  if freed then
    table.insert(sub, `freed {F.bytes(F.dix(freed))}`)
  end
  if (r.took or 0) >= 1 then
    table.insert(sub, `took {F.about(r.took)}`)
  end
  local bad = not r.ok and not stopped
  return ui.row({ gap = 12, align = "start", paddingV = 2 }, {
    ui.row({ width = 18, height = 20, align = "center", justify = "center" }, { U.glyph(k[3], 16, bad and U.bad() or nil) }),
    ui.column({ gap = 1, flexGrow = 1 }, kids(
      U.text(who and r.host ~= "" and `{r.host} {words}` or F.title(words), { color = bad and U.bad() or nil, lines = 2 }),
      #sub > 0 and U.small(table.concat(sub, ", "), nil, { lines = 2 })
    )),
    U.text(F.ago(r.t), { size = 14, color = U.DIM }),
  })
end

local function past(host: string?, max: number)
  local out = {}
  for _, r in ipairs(status.history or {}) do
    if (not host or r.host == host) and r.result ~= "Nothing done" then
      table.insert(out, pastRow(r, not host))
      if #out >= max then
        break
      end
    end
  end
  return out
end

-- The last time a kind of job went well on a machine: "yesterday, freed 14.2 GB".
local function lastOf(host: string, kind: string): string
  local r = F.find(status.history, function(x)
    return x.host == host and x.kind == kind and x.ok
  end)
  if not r then
    return ""
  end
  local freed = string.match(r.result or "", "freed ([%d%.]+ %a+)")
  return F.ago(r.t) .. (freed and `, {F.bytes(F.dix(freed))} freed` or "")
end

local function net(h, size: number?)
  local word, kind = M.net(h)
  return ui.row({ gap = 8, align = "center" }, { U.dot(INK[kind](), 8), U.text(word, { size = size or 14, color = U.MUTED }) })
end

local function doing(h)
  local word, kind = M.doing(status, job, h)
  return word, INK[kind]()
end

-- What a running job is doing this second: its own words while it has some (a
-- flake update's input, a download), else its step, else the last thing it printed.
local function jobNow(j): string
  local p = j.progress or {}
  if p.now and p.now ~= "" then
    return plain(p.now)
  end
  local step = F.find(j.steps, function(s)
    return s.state == "running"
  end)
  if step and j.verb == "stick" then
    return step.name == "build" and "Building" or M.stickStep(step.name)
  elseif step then
    return F.title(step.name) .. ((step.what and step.what ~= "") and `, {plain(step.what)}` or "")
  end
  local lines = j.lines or {}
  return lines[#lines] or "Starting"
end

local function so(p, usual: number?): string
  return `{F.clock(p.elapsed or 0)} so far` .. (usual and `, usually {F.about(usual)}` or "")
end

-- ── the frame: the machines down the left, the page beside them ─────────────
-- The panel is 1240 x 820 and noctalia keeps 14 clear round the edge, so what's
-- drawn starts at 14, 14. The sky, the darker side and the line beside it reach
-- the edges by being moved out over that.
local PAD, SIDE, MAIN = 14, 316, 868

local function press(key: string, sel: boolean, props, children)
  local on = U.over(key)
  props.key = key
  props.fill = sel and "on_surface/0.1" or on and "on_surface/0.06" or props.fill
  props.onHover = U.hover(key)
  return ui.row(props, children)
end

local function machineCard(h)
  local look, pulse = M.figure(status, job, h)
  local word, ink = doing(h)
  local sel = page == h.name
  return press("m-" .. h.name, sel, {
    height = 122,
    radius = 14,
    align = "center",
    fill = "on_surface/0.02",
    border = sel and "on_surface/0.6" or "on_surface/0.1",
    borderWidth = 1,
    onClick = function()
      go(h.name)
    end,
  }, {
    S.fig(h.name, { key = "fig", w = 122, h = 104, look = look, pulse = pulse }),
    ui.column({ gap = 4, flexGrow = 1 }, kids(
      U.name(h.name, 15),
      net(h),
      word ~= "" and U.bold(word, { color = ink, lines = 2 })
    )),
  })
end

local TITLE = { gc = "Cleaning up", sync = "Syncing with GitHub", update = "Updating inputs", check = "Checking every machine",
  books = "Syncing books", reset = "Resetting to GitHub", reboot = "Rebooting", bootgen = "Setting the next boot" }

-- The repo, and when all this was last looked at. While a job runs that isn't any
-- machine's, that instead, or the buttons it dims look broken. (Home and the repo's
-- page have it in the middle.)
local function sideFoot()
  if busy() and page ~= "home" and page ~= "repo" and not M.host(status, M.jobHost(job, status)) then
    local ask = job.ask
    return press("n-job", false, { gap = 10, align = "center", paddingH = 8, height = 44, radius = 10, onClick = function()
      go("repo")
    end }, {
      U.live(ask and U.warn() or nil),
      ui.column({ gap = 0, flexGrow = 1 }, {
        U.text(ask and (ask.kind == "password" and "Needs your password" or "Needs an answer") or TITLE[job.verb] or "Working",
          { size = 14, color = ask and U.warn() or nil, lines = 2 }),
        U.small(so(job.progress or {})),
      }),
      U.glyph("chevron-right", 17),
    })
  end
  local repo = status.repo or {}
  local dirty = repo.dirty or 0
  local where = `{repo.branch or "main"}, {F.short(repo.head)}`
  if (repo.ahead or 0) > 0 then
    where ..= `, {repo.ahead} to push`
  end
  if (repo.behind or 0) > 0 then
    where ..= `, {repo.behind} to pull`
  end
  return ui.row({ gap = 10, align = "center", paddingH = 8 }, {
    U.glyph("git-commit", 17),
    ui.column({ gap = 0, flexGrow = 1 }, {
      U.text(dirty == 0 and "Repo clean" or `{F.plural(dirty, "file")} not committed`,
        { size = 14, color = dirty > 0 and U.warn() or nil, lines = 2 }),
      U.small(where, nil, { lines = 3 }),
    }),
    -- on two lines like the ones beside it, or those would have no room for theirs
    ui.column({ gap = 0, align = "end" }, refreshing and { U.small("Looking") } or { U.small("Looked"), U.small(F.ago(status.t)) }),
    U.tap("refresh", function()
      send("refresh")
    end, { tooltip = "Look again", box = 32, size = 17 }),
  })
end

local function sidebar()
  local out = {
    ui.row({ gap = 13, align = "center", paddingH = 10, height = 38 }, {
      S.icon({ w = 32, h = 32, color = U.TEXT }),
      U.name("Rebuild", 17),
    }),
    press("n-home", page == "home", {
      height = 40, radius = 10, paddingH = 13, gap = 12, align = "center",
      onClick = function()
        go("home")
      end,
    }, { U.glyph("home", 19, page == "home" and U.TEXT or nil), U.text("Home") }),
  }
  for _, h in ipairs(M.hosts(status)) do
    table.insert(out, machineCard(h))
  end
  table.insert(out, U.grow())
  table.insert(out, sideFoot())
  local small = {}
  for _, it in ipairs({ { "repo", "git-branch", "Repo" }, { "history", "history", "History" }, { "help", "help", "Help" } }) do
    local sel = page == it[1]
    table.insert(small, press("n-" .. it[1], sel, {
      flexGrow = 1, height = 56, radius = 12, align = "center", justify = "center",
      onClick = function()
        go(it[1])
      end,
    }, {
      ui.column({ gap = 4, align = "center" }, { U.glyph(it[2], 20, sel and U.TEXT or nil), U.small(it[3], sel and U.TEXT or U.MUTED) }),
    }))
  end
  table.insert(out, ui.row({ gap = 6 }, small))
  return ui.column({ key = "side", width = SIDE - 2 * PAD, gap = 8 }, out)
end

-- ── the question: a password, a yes or no, a choice, a line of text ─────────
local function askCard()
  local ask = job.ask
  local sending = answered == ask.answer
  local here = hereName()
  -- Whose sudo it is: the ask names it for a switch; for anything else (a clean-up
  -- over ssh) it's the machine the job is about, else this one.
  local where = (ask.host and ask.host ~= "") and ask.host or M.jobHost(job, status)
  if where == "" then
    where = (job.host and job.host ~= "") and job.host or here
  end
  local host = M.host(status, where)
  local user = ask.user or (host and host.user) or nil
  local body, foot = {}, {}
  local function cancel()
    answer(ask, nil, true)
  end
  local function field(o)
    o.focus, o.controlSize, o.enabled = true, "lg", not sending
    o.onChange = function(v)
      answerText = v
      if ask.kind == "word" then
        render() -- its button waits for the word
      end
    end
    o.onSubmit = function(v)
      if ask.kind ~= "word" or v == ask.word then
        answer(ask, v)
      end
    end
    return ui.input(o)
  end
  if ask.kind == "word" then
    local ok = answerText == ask.word
    local function yes()
      if answerText == ask.word then
        answer(ask, answerText)
      end
    end
    local box = field({ key = `word-{job.id}-{ask.n}`, placeholder = ask.word })
    return A.word(ask, sending, box, U.row({
      U.btn("Cancel", nil, cancel, { off = sending }),
      U.btn(sending and "Starting" or "Erase it", "eraser", yes, { main = true, off = sending or not ok, key = "b-answer" }),
    }))
  end
  if ask.kind == "password" then
    local boot = M.action(job) == "boot"
    table.insert(body, U.head(where == here and "Your password" or `{user or "The"}{user and "'s" or ""} password on {where}`, "lock"))
    if job.verb == "activate" and job.kept then
      table.insert(body, U.facts({
        { "Build", `{F.short(job.kept.rev)} {job.kept.subject or ""}` },
        { "Starts", boot and "at the next boot" or "straight away" },
      }))
    end
    if ask.retry then
      table.insert(body, U.say("alert-triangle", U.bad(), "That wasn't it. sudo gives three goes."))
    end
    table.insert(body, field({ key = `pw-{job.id}-{ask.n}`, password = true, placeholder = "Password" }))
    table.insert(foot, U.btn("Cancel", nil, cancel, { off = sending }))
    table.insert(foot, U.btn(sending and "Checking" or job.verb ~= "activate" and "OK" or boot and "Switch at next boot" or "Switch now",
      "lock", function()
        answer(ask, answerText)
      end, { main = true, off = sending, key = "b-answer" }))
  elseif ask.kind == "yesno" then
    local long = string.find(ask.prompt or "", "yes/no", 1, true) ~= nil
    table.insert(body, U.text(ask.prompt or "", { size = 13, mono = true, lines = 8 }))
    table.insert(foot, U.btn("No", nil, function()
      answer(ask, long and "no" or "n")
    end, { off = sending }))
    table.insert(foot, U.btn("Yes", nil, function()
      answer(ask, long and "yes" or "y")
    end, { main = true, off = sending }))
  elseif ask.kind == "choice" then
    local gc = job.verb == "gc"
    table.insert(body, U.head(gc and `Delete {where}'s old versions?` or plain(ask.prompt or "Go ahead?"), ask.danger and "alert-triangle" or nil))
    local detail = gc and "The newest stays, and the one it started from. The rest can't be brought back." or plain(ask.detail)
    if detail ~= "" then
      table.insert(body, U.text(detail, { color = U.MUTED, lines = 8 }))
    end
    -- The way out first, the way on last, as everywhere else here.
    local after = {}
    for _, c in ipairs(ask.choices or {}) do
      local safe = c[1] == "no" or c[1] == "cancel" or c[1] == "skip"
      local label = gc and (safe and "Cancel" or "Delete them") or plain(c[2] or c[1])
      table.insert(safe and foot or after, U.btn(label, nil, function()
        answer(ask, c[1])
      end, { key = `b-c-{c[1]}`, main = not safe, off = sending }))
    end
    F.extend(foot, after)
  else
    if seeded ~= ask.answer then
      seeded = ask.answer
      answerText = ask.default or ""
    end
    table.insert(body, U.head(plain(ask.prompt or "A line of text")))
    table.insert(body, field({ key = `txt-{job.id}-{ask.n}`, value = ask.default or "" }))
    table.insert(foot, U.btn("Cancel", nil, cancel, { off = sending }))
    table.insert(foot, U.btn("OK", nil, function()
      answer(ask, answerText)
    end, { main = true, off = sending }))
  end
  table.insert(body, U.row(foot))
  return U.card(body, { key = "ask", gap = 15, border = "on_surface/0.4" })
end

-- "Are you sure?", before something that can't be taken back.
local function confirmCard()
  local c = confirm
  return U.card(kids(
    U.head(c.title, c.glyph),
    c.text and U.text(c.text, { color = U.MUTED, lines = 5 }),
    U.row({
      U.btn("Cancel", nil, function()
        confirm = nil
        render()
      end),
      U.btn(c.yes, c.glyph, function()
        confirm = nil
        c.run()
        render()
      end, { main = true, key = "b-confirm" }),
    })
  ), { key = "confirm", gap = 14, border = U.a(U.warn(), 0.5) })
end

-- ── a card that takes the height that's left, and scrolls inside ────────────
-- noctalia's scroll view keeps 4 clear at its sides and 8 above and below, so the
-- card gives up that much, and what's over and under the list is moved in to match.
local function pane(id: string, head, body, foot)
  return U.card(kids(
    head and ui.column({ paddingH = 4 }, { head }),
    ui.scroll({ key = `sc-{page}-{tab}-{id}`, flexGrow = 1, gap = 6 }, body),
    foot and ui.column({ paddingH = 4 }, { foot })
  ), { grow = 1, key = "pane-" .. id, gap = 5, padH = 14 })
end

-- ── any other job: a clean-up, a sync, a reboot, new inputs ─────────────────
local function flakeRow(r)
  local moved, fetching, failed = r.state == "moved", r.state == "fetching", r.state == "failed"
  local c = moved and U.good() or failed and U.bad() or U.DIM
  -- a moved input's new date only comes with the lock file, at the very end
  local what = moved and `{r.old ~= "" and r.old or "?"} → {r.new ~= "" and r.new or `new commit {r.rev}`}`
    or fetching and `new commit {r.rev}, {F.bytes(r.bytes)}{(r.rate or 0) > 1024 and `, {F.bytes(r.rate)} a second` or ""}`
    or failed and "didn't update"
    or "asking GitHub"
  return ui.row({ gap = 12, align = "center" }, {
    (fetching or r.state == "asking") and U.live() or U.glyph(moved and "arrow-up" or "x", 16, c),
    U.text(r.name, { width = 170, lines = 2 }),
    U.text(what, { size = 14, color = c, grow = 1, lines = 2 }),
  })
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

local function stepRows(steps)
  local out = {}
  for _, s in ipairs(steps or {}) do
    local ok, bad, on = s.state == "done", s.state == "failed", s.state == "running"
    table.insert(out, ui.row({ gap = 11, align = "center" }, kids(
      on and U.live() or U.glyph(ok and "check" or bad and "x" or "point", 16, ok and U.good() or bad and U.bad() or nil),
      U.text(F.title(s.name == "boot" and "set the next boot" or s.name), { width = 130, color = not (ok or bad or on) and U.DIM or nil }),
      s.what and s.what ~= "" and U.text(plain(s.what), { size = 14, color = U.DIM, grow = 1, lines = 2 })
    )))
  end
  return out
end

local function noteRows(list)
  local out = {}
  for i, n in ipairs(list or {}) do
    local after = list[i + 1]
    if n.kind == "section" then
      -- one with nothing under it yet is only a heading for what's shown live
      if after and after.kind ~= "section" then
        table.insert(out, U.small(plain(n.text)))
      end
      continue
    end
    -- "↑ nixpkgs   7dcdd87 → 4ca9964   2d ago → 5h ago": what a flake update moved
    local up, name, revs, ages = string.match(n.text, "^(↑) (%S+)%s%s+(.-)%s%s+(.+)$")
    if not up then
      up, name, revs, ages = string.match(n.text, "^(↓) (%S+)%s%s+(.-)%s%s+(.+)$")
    end
    if name then
      local c = up == "↑" and U.good() or U.bad()
      table.insert(out, ui.row({ gap = 12, align = "center" }, {
        U.glyph(up == "↑" and "arrow-up" or "arrow-down", 16, c),
        U.text(name, { width = 170, lines = 2 }),
        U.text(ages, { size = 14, color = c, width = 170 }),
        U.text(revs, { size = 14, color = U.DIM, grow = 1 }),
      }))
      continue
    end
    local ok, bad = n.kind == "ok", n.kind == "bad"
    table.insert(out, ui.row({ gap = 11, align = "center" }, {
      n.kind == "spin" and U.live() or U.glyph(ok and "check" or bad and "x" or n.kind == "warn" and "alert-triangle" or "point", 16,
        ok and U.good() or bad and U.bad() or n.kind == "warn" and U.warn() or nil),
      U.text(plain(n.text), { size = 14, grow = 1, lines = 4 }),
    }))
  end
  return out
end

local function dismiss()
  send("dismiss")
end

local function stopBtn(j, o)
  o = o or {}
  o.off = j.stopping or j.pending
  o.key = "b-stop"
  return U.btn(j.stopping and "Stopping" or "Stop", "player-stop", function()
    send("stop")
  end, o)
end

local function jobCard(j)
  local fin, p = j.fin or {}, j.progress or {}
  local host = M.jobHost(j, status)
  local body, foot = {}, {}
  local head
  if j.running then
    local title = TITLE[j.verb] and TITLE[j.verb] .. ((j.verb == "gc" or j.verb == "reboot") and ` {host}` or "") or plain(j.title)
    head = ui.row({ gap = 12, align = "center" }, kids(
      U.live(),
      U.bold(title ~= "" and title or "Starting", { grow = 1, lines = 2 }),
      p.elapsed and U.text(F.clock(p.elapsed), { color = U.DIM }),
      stopBtn(j, { size = "sm" })
    ))
  else
    head = U.head(plain(F.title(fin.title or (fin.ok and "Done" or "That didn't work"))),
      fin.ok and "circle-check" or fin.stopped and "player-stop" or "alert-triangle",
      U.btn("Done", nil, dismiss, { size = "sm" }))
  end
  F.extend(body, stepRows(j.steps))
  if j.running and p.kind == "maint" then
    local fl = p.flake
    if fl then
      table.insert(body, U.text(`{fl.done} of {F.plural(fl.total, "input")} checked` .. ((fl.moved or 0) > 0 and `, {fl.moved} moved` or ""),
        { size = 14, color = U.DIM }))
      for _, r in ipairs(fl.rows or {}) do
        table.insert(body, flakeRow(r))
      end
    else
      local now = p.now and p.now ~= "" and p.now or #(j.lines or {}) == 0 and p.last or nil
      if now and now ~= "" then
        table.insert(body, U.text(plain(now), { size = 14, lines = 3 }))
      end
      if (p.quiet or 0) >= 10 then
        table.insert(body, U.text(`Nothing new for {F.dur(p.quiet)}, still going`, { size = 14, color = U.DIM }))
      end
    end
  end
  F.extend(body, noteRows(j.notes))
  if j.card and not j.running then
    local rows = {}
    for _, t in ipairs(j.card.tiles or {}) do
      local more = t[3] and t[3] ~= "" and plain(t[3]) or nil
      local join = more and (string.sub(more, 1, 3) == "of " and " " or ", ") or ""
      table.insert(rows, { F.title(t[1]), plain(t[2]) .. join .. (more or "") })
    end
    for _, r in ipairs(j.card.rows or {}) do
      if r[1] == "host" then
        continue -- it's the page it's on
      elseif r[1] ~= "" then
        table.insert(rows, { string.find(r[1], ".", 1, true) and r[1] or F.title(r[1]), plain(r[2]) })
      elseif r[2] ~= "" then
        table.insert(body, U.text(plain(r[2]), { size = 14, color = U.DIM, lines = 4 }))
      end
    end
    table.insert(body, U.facts(rows, { key = 110 }))
  end
  local lines = j.lines or {}
  if #lines > 0 and (j.running or not fin.ok) then
    table.insert(body, U.log(lines, j.running and 9 or 14))
  elseif j.kind == "gc" and leftOver(lines) > 0 then
    table.insert(body, U.log(lines, leftOver(lines)))
  end
  if fin.tail and #fin.tail > 0 then
    table.insert(body, U.log(fin.tail, 14))
  end
  if not j.running and fin.next and string.sub(fin.next, 1, 6) == "build:" then
    local h = string.sub(fin.next, 7)
    table.insert(foot, U.btn(`Build & review {h}`, "hammer", function()
      dismiss()
      page, tab = h, "job"
      run("build", h)
    end, { main = true }))
  elseif not j.running and fin.next and fin.next ~= "" and fin.next ~= "done" and fin.next ~= "build" then
    table.insert(body, U.text(F.title(plain(fin.next)), { size = 14, color = U.DIM, lines = 3 }))
  end
  return pane("work", head, body, #foot > 0 and U.row(foot) or nil)
end

-- What nix says while it evaluates (mostly the file it's at), less two sentences only nix would say.
local function reading(detail: string?): string?
  if not detail or detail == "" then
    return nil
  elseif string.find(detail, "^querying info") then
    return "working out what's missing"
  elseif string.find(detail, "^fetching git input") then
    return "reading the repo"
  end
  return plain(detail)
end

-- ── a machine: building it ──────────────────────────────────────────────────
local function stages(j)
  local p = j.progress or {}
  local phase = p.phase or "evaluating"
  local eval, working = phase == "evaluating", phase == "building"
  local compare = F.find(j.steps, function(s)
    return s.name == "review"
  end)
  local fetched, toFetch = (p.fetch or {})[1] or 0, (p.fetch or {})[2] or 0
  local built, toBuild = (p.builds or {})[1] or 0, (p.builds or {})[2] or 0
  local bytes = p.bytes or {}
  local h = M.host(status, j.host)
  local function row(state, name, text)
    return ui.row({ gap = 11, align = "center" }, {
      state == "done" and U.glyph("check", 16, U.good()) or state == "on" and U.live() or U.live(U.a(U.DIM, 0.35)),
      U.text(name, { width = 86, color = state == "idle" and U.DIM or nil }),
      U.text(text or "", { size = 14, color = U.DIM, grow = 1, lines = 2 }),
    })
  end
  local how = (bytes[2] or 0) > 0 and `, {F.bytes(bytes[1])} of {F.bytes(bytes[2])}` or ""
  return ui.column({ gap = 5 }, {
    row(eval and "on" or "done", "Evaluate", eval and reading(p.detail) or `{h and h.user or "rock"}-{j.host}`),
    row(eval and "idle" or fetched >= toFetch and "done" or "on", "Fetch",
      toFetch > 0 and (fetched >= toFetch and `{toFetch} from the cache{(bytes[2] or 0) > 0 and `, {F.bytes(bytes[2])}` or ""}`
        or `{fetched} of {toFetch} from the cache{how}`) or working and "nothing to fetch" or ""),
    row(eval and "idle" or (phase == "done" or not working) and "done" or "on", "Build",
      toBuild > 0 and `{built} of {F.plural(toBuild, "package")}` or working and "nothing to build" or ""),
    j.verb ~= "stick" and row(compare and (compare.state == "done" and "done" or "on") or "idle", "Compare", "") or nil,
  })
end

local function runningRows(p, max: number)
  local out, wide = {}, 0
  for i, b in ipairs(p.running or {}) do
    wide = i > max and wide or math.max(wide, #F.clock(b.secs))
  end
  for i, b in ipairs(p.running or {}) do
    if i > max then
      break
    end
    table.insert(out, ui.row({ gap = 11, align = "center" }, kids(
      U.live(),
      U.text(cleanName(b.name), { grow = 1, lines = 2 }),
      b.phase and b.phase ~= "" and U.text(b.phase, { size = 14, color = U.DIM }),
      U.text(F.clock(b.secs), { color = U.MUTED, width = 8.6 * wide, align = "end" })
    )))
  end
  return out
end

local function building(_h)
  local j = job
  local p = j.progress or {}
  local tail = #(p.tail or {}) > 0 and p.tail or j.lines or {}
  local rows = runningRows(p, 4)
  return { pane("build", ui.row({ gap = 16, align = "center" }, {
    U.text(F.pct(M.progress(j)), { size = 42, weight = "semibold" }),
    U.text(so(p, j.usual), { color = U.DIM, grow = 1 }),
    stopBtn(j, { main = true }),
  }), kids(
    stages(j),
    #rows > 0 and ui.column({ gap = 5, paddingV = 4 }, { U.rule(), ui.column({ gap = 5 }, rows) }),
    #tail > 0 and U.sub("Log"),
    #tail > 0 and U.log(tail, 8)
  )) }
end

-- ── a machine: what the build changes, and switching to it ──────────────────
local WORD = { U = "newer", D = "older", A = "new", R = "gone", C = "rebuilt" }

local function changeRows(rv)
  local rows, n = {}, { U = 0, D = 0, A = 0, R = 0, C = 0 }
  for _, r in ipairs(rv.rows or {}) do
    n[r.kind] = (n[r.kind] or 0) + 1
    local new = r.new ~= "" and r.new ~= "<none>" and r.new or nil
    table.insert(rows, { kind = r.kind, name = r.name, note = r.note, color = U.kindColor(r.kind),
      old = r.kind == "A" and "" or r.old,
      new = r.kind == "R" and "gone" or r.kind == "C" and "rebuilt" or new or "new" })
  end
  for _, name in ipairs(rv.config or {}) do
    n.C += 1
    table.insert(rows, { kind = "C", name = cleanName(name), color = U.kindColor("C"), old = "", new = "rebuilt" })
  end
  -- After an input update that's thousands, and only the first few hundred come by name.
  local unnamed = math.max(0, (rv.config_n or 0) - #(rv.config or {}))
  n.C += unnamed
  return rows, n, unnamed
end

-- A long list goes a page at a time: every step of the travelling lines lays the
-- whole panel out again, and a hundred rows already show in it.
local PAGE = 50
local function pager(count: number, total: number)
  if total <= PAGE then
    return nil
  end
  local function to(n)
    return function()
      from = n
      render()
    end
  end
  return U.row({
    U.text(`{F.num(from + 1)} to {F.num(math.min(from + PAGE, count))} of {F.num(total)}`, { color = U.MUTED, grow = 1 }),
    U.btn("Back", "chevron-left", to(math.max(0, from - PAGE)), { size = "sm", off = from == 0 }),
    U.btn("More", "chevron-right", to(from + PAGE), { size = "sm", off = from + PAGE >= count }),
  })
end

local function reviewCards(h, rv, fresh: boolean)
  local k = rv.kept or {}
  local out = {}
  local function act(verb)
    return function()
      drop(h.name)
      if fresh then
        dismiss()
      end
      run("activate", h.name, verb)
    end
  end
  -- An update a live switch could leave half done (the kernel, a graphics driver,
  -- glibc, the desktop itself): said first, and the next boot is the main button.
  local risky = rv.risks and #rv.risks > 0
  if risky then
    local what = {}
    for _, r in ipairs(rv.risks) do
      table.insert(what, r.what)
    end
    table.insert(out, U.say("power", U.warn(), "Next boot is safer", table.concat(what, ", ")))
  end
  if (k.dirty or 0) > 0 then
    table.insert(out, U.say("pencil", U.warn(), `Has {F.plural(k.dirty, "file")} that {k.dirty == 1 and "wasn't" or "weren't"} committed`))
  end
  local rows, n, unnamed = changeRows(rv)
  local picks, of = { { "all", `All {F.num(#rows + unnamed)}` } }, {}
  for _, kind in ipairs({ "U", "D", "A", "R", "C" }) do
    if n[kind] > 0 then
      table.insert(picks, { kind, `{F.num(n[kind])} {WORD[kind]}`, U.kindColor(kind) })
    end
  end
  for _, r in ipairs(rows) do
    if filter == "all" or r.kind == filter then
      table.insert(of, r)
    end
  end
  local shown = table.move(of, from + 1, math.min(#of, from + PAGE), 1, {})
  local total = #of + ((filter == "all" or filter == "C") and unnamed or 0)
  local note = not rv.readable and (rv.note ~= "" and plain(rv.note) or "The two systems couldn't be compared")
  table.insert(out, pane(`changes-{filter}-{from}`, #rows > 0 and U.pick("chip", picks, filter, function(v)
    filter, from = v, 0
    render()
  end) or nil, kids(
    note and U.text(note, { color = U.MUTED, lines = 4 }),
    #shown > 0 and U.changes(shown),
    total > #of and from + PAGE >= #of and U.small(`and {F.num(total - #of)} more rebuilt`)
  ), pager(#of, total)))
  table.insert(out, U.row({
    risky and U.btn("Switch at next boot", "power", act("boot"), { main = true }) or U.btn("Switch now", "lock", act("switch"), { main = true }),
    risky and U.btn("Switch now", "lock", act("switch"), { off = busy() }) or U.btn("Switch at next boot", "power", act("boot"), { off = busy() }),
    U.btn("Build again", "refresh", function()
      drop(h.name)
      if fresh then
        dismiss()
      end
      run("build", h.name)
    end, { off = busy() }),
    U.btn("Forget it", "trash", function()
      confirm = { title = `Forget {h.name}'s build?`, yes = "Forget it", glyph = "trash", low = true, run = function()
        if fresh then
          dismiss()
        end
        discard(h.name)
      end }
      render()
    end),
  }))
  return out
end

local function buildFacts(h, rv)
  local k = rv.kept or {}
  local size, diff = F.dix(rv.size_new), F.dix(rv.size_diff)
  local less = diff and math.abs(diff) >= 1e5 and `, {F.bytes(math.abs(diff))} {diff < 0 and "less" or "more"}` or ""
  return {
    { "Changes", M.changed(rv) or "not known" },
    { "Version", rv.generation and `{rv.generation + 1}, after {rv.generation}` or "" },
    { "Built in", F.clock(k.took) },
    { "Made", `{k.built or 0} built, {k.fetched or 0} fetched` },
    { "Size", size and F.bytes(size) .. less or "" },
    { "From", `{F.short(k.rev)}` },
  }
end

local function commitList(list, none: string)
  return list and #list > 0 and { U.commits(list) } or { U.text(list and none or "It wasn't switched from here, so there's no list",
    { color = U.MUTED, lines = 3 }) }
end

local function same(h)
  local k = job.review and job.review.kept or {}
  return { U.card({
    U.head(`{h.name} already runs this`, "circle-check"),
    U.facts({ { "Built in", F.clock(k.took) }, { "Made", `{k.built or 0} built, {k.fetched or 0} fetched` } }),
    U.row({ U.btn("Done", nil, dismiss, { main = true }) }),
  }) }
end

local function switching(_h)
  local j = job
  local body = stepRows(j.steps)
  if #(j.lines or {}) > 0 then
    table.insert(body, U.sub("Log"))
    table.insert(body, U.log(j.lines, 14))
  end
  return { pane("switch", ui.row({ gap = 12, align = "center" }, {
    U.live(),
    U.bold(M.action(j) == "boot" and "Setting the next boot" or "Switching", { grow = 1 }),
    U.text(F.clock(F.now() - (j.t or F.now())), { color = U.DIM }),
  }), body) }
end

local function units(label: string, list, color: string)
  if not list or #list == 0 then
    return nil
  end
  local chips, widths = {}, {}
  for i, u in ipairs(list) do
    if i > 24 then
      table.insert(chips, U.small(`and {#list - 24} more`))
      table.insert(widths, 80)
      break
    end
    table.insert(chips, ui.row({ fill = U.a(color, 0.11), radius = 7, paddingH = 8, paddingV = 2 }, {
      U.text(u, { size = 12, mono = true, color = color, weight = "normal" }),
    }))
    table.insert(widths, #u * 7.4 + 16)
  end
  return ui.column({ gap = 7, paddingV = 4 }, { U.small(`{F.plural(#list, "service")} {label}`), U.flow(chips, widths, 600) })
end

local function rebootAsk(h)
  return function()
    confirm = { title = `Reboot {h.name} now?`, text = "Everything on it stops, and comes back up.", yes = "Reboot", glyph = "power", low = true,
      run = function()
        if not busy() and job then
          dismiss()
        end
        run("reboot", h.name)
      end }
    render()
  end
end

local function done(h)
  local fin = job.fin or {}
  local act, k = fin.activation or {}, fin.kept or {}
  local boot = M.action(job) == "boot"
  local took = job.finT and job.t and (job.finT - job.t) or nil
  return { pane("done", U.head(boot and `{h.name} starts the new version at the next boot` or `{h.name} runs the new version`, "circle-check"), kids(
    U.facts({
      { "Version", act.gen_after and `{act.gen_after}{act.gen_before and `, after {act.gen_before}` or ""}` or "" },
      { boot and "Set in" or "Switched in", took and F.clock(took) or "" },
      { "Built in", k.took and F.clock(k.took) or "" },
      { "Copied", (act.copied or 0) > 0 and `{act.copied} packages to {h.name}` or "" },
    }, { key = 110 }),
    (boot or act.kernel_stale) and U.say("power", U.warn(), boot and "Reboot to finish" or "The new kernel starts at the next boot", nil,
      U.btn(`Reboot {h.name}`, "power", rebootAsk(h), { size = "sm" })),
    units("failed", act.failed, U.bad()),
    not boot and units("restarted", act.restarted, U.MUTED),
    not boot and units("started", act.started, U.good()),
    not boot and units("stopped", act.stopped, U.MUTED)
  ), U.row({ U.btn("Done", nil, dismiss, { main = true }) })) }
end

-- The package a build stopped on, when it was one (and not, say, a typo in the repo).
local function broke(fin): string?
  return (fin.broke or "") ~= "" and `{cleanName(fin.broke)} didn't build` or nil
end

local function failed(h)
  local fin = job.fin or {}
  local act = fin.activation or {}
  local build = job.verb == "build"
  local body = {}
  for _, e in ipairs(fin.errors or {}) do
    -- "builder failed with exit code 1" says no more than the title, and its log is right under it
    if not (broke(fin) and #(fin.tail or {}) > 0 and string.find(e, "exit code %d")) then
      table.insert(body, U.text(e, { size = 13, mono = true, lines = 14, color = U.bad(), weight = "normal" }))
    end
  end
  if act.retry and act.retry ~= "" then
    table.insert(body, U.text(plain(act.retry), { color = U.MUTED, lines = 5 }))
  end
  local bad = units("failed", act.failed, U.bad())
  if bad then
    table.insert(body, bad)
  end
  local tail = #(fin.tail or {}) > 0 and fin.tail or job.lines or {}
  if #tail > 0 then
    table.insert(body, U.log(tail, 14))
  end
  if fin.next and fin.next ~= "" then
    table.insert(body, U.text(F.title(plain(fin.next)), { size = 14, color = U.DIM, lines = 3 }))
  end
  return { pane("failed", U.head(broke(fin) or plain(F.title(fin.title or (build and "The build failed" or "The switch failed"))), fin.stopped and "player-stop" or "alert-triangle"), body,
    U.row(kids(
      build and U.btn("Build again", "hammer", function()
        dismiss()
        run("build", h.name)
      end, { main = true }),
      not build and M.kept(h) and U.btn("Read the changes", "eye", function()
        dismiss()
        reviewTried[h.name] = nil
        go(h.name)
      end, { main = true }),
      U.btn("Close", nil, function()
        dismiss()
        fetch()
      end)
    ))) }
end

-- ── a machine: nothing built, nothing running ───────────────────────────────
local function buildBtn(h, o)
  o = o or {}
  o.main, o.off = o.main ~= false, busy()
  return U.btn("Build & review", "hammer", function()
    run("build", h.name)
  end, o)
end

local function rebuild(h)
  local needs, n = M.needs(h), M.commits(h)
  local dep = h.deployed or {}
  local dirty = status.repo and status.repo.dirty or 0
  local body = {}
  local new = needs == "rebuild" and n > 0
  if h.state == "offline" or h.state == "unreachable" then
    table.insert(body, U.say("moon", U.MUTED, h.state == "offline" and "It's offline. You can still build it here." or "SSH doesn't answer. You can still build it here."))
  end
  if needs == "unsure" then
    table.insert(body, U.say("help", U.warn(), "Couldn't check whether it needs a rebuild", plain(h.why)))
  elseif needs == "reboot" then
    table.insert(body, U.say("power", U.warn(), h.next_boot and "The new version starts at the next boot" or "The new kernel starts at the next boot"))
  end
  if new then
    table.insert(body, U.commits(h.waiting))
  end
  if needs == "rebuild" and dirty > 0 then
    table.insert(body, U.text(`{F.plural(dirty, "file")} not committed yet`, { color = U.warn() }))
  end
  if not new then
    local since = n == 0 and "nothing new" or F.plural(n, "commit") .. (needs == "unsure" and "" or n == 1 and ", it doesn't change it" or ", none change it")
    if not h.waiting then
      since = "it wasn't switched from here, so there's no list"
    end
    table.insert(body, U.facts({
      { "Waiting", needs == "rebuild" and dirty > 0 and "" or needs == "checking" and "checking now" or since },
      { "Last switched", dep.t and `{F.ago(dep.t)}, {F.short(dep.rev)}` or h.gen_time and F.ago(h.gen_time) or "" },
      { "A build takes", h.usual and `about {F.about(h.usual)}` or "" },
    }, { wide = true }))
  end
  local last = past(h.name, 3)
  if #last > 0 then
    table.insert(body, U.sub("Last done"))
    F.extend(body, last)
  end
  return { pane("rebuild", U.bold(new and "New since its last switch" or "Rebuild"), body, ui.row({ gap = 15, align = "center" }, kids(
    buildBtn(h),
    h.usual and U.text(`Usually {F.about(h.usual)}`, { color = U.DIM })
  ))) }
end

local function versions(h)
  local list = gens[h.name]
  local body = {}
  if not list or #list == 0 then
    local away = h.state == "offline" or h.state == "unreachable"
    table.insert(body, U.text(away and `{h.name} has to be online to list them` or gensBusy[h.name] and "Looking" or "None listed", { color = U.DIM }))
  end
  for i, g in ipairs(list or {}) do
    if i > 1 then
      table.insert(body, U.rule())
    end
    table.insert(body, ui.row({ key = `g{g.number}`, gap = 14, align = "center", height = 44 }, {
      U.bold(tostring(g.number), { width = 46, size = 16 }),
      ui.column({ gap = 0, flexGrow = 1 }, kids(
        U.text(g.t and noctalia.formatTime("%a %d %b, %H:%M", math.floor(g.t)) or ""),
        g.kernel and g.kernel ~= "" and U.small(`kernel {g.kernel}`)
      )),
      g.current and U.bold("Running", { color = U.good() }) or U.btn("Boot into", nil, function()
        confirm = { title = `Start {h.name} from version {g.number} next time?`, yes = "Set it", glyph = "power", run = function()
          run("bootgen", h.name, tostring(g.number))
        end }
        render()
      end, { key = `b-g{g.number}`, size = "sm", off = busy() }),
    }))
  end
  return pane("versions", U.bold("Older versions"), body)
end

local function gcCard(h)
  local old = math.max(0, (h.gens or 1) - 1)
  return U.card({
    U.bold("Clean up"),
    U.facts({
      { "Old versions", h.gens and (old == 0 and "none" or `{old} to delete`) or "" },
      { "Last cleaned", lastOf(h.name, "gc") },
      { "Disk", h.disk and `{F.space(h.disk)} free` or "" },
    }, { wide = true }),
    U.row({ U.btn(`Clean up {h.name}`, "trash", function()
      run("gc", h.name)
    end, { main = true, off = busy() or not h.looked }) }),
  }, { gap = 14 })
end

local function rebootCard(h)
  return U.card({
    U.bold("Reboot"),
    U.facts({
      { "Up", F.about(h.uptime) },
      { "Kernel", h.kernel },
      { "Waiting for it", h.next_boot and "a new version" or h.kernel_stale and "a new kernel" or "nothing" },
    }, { wide = true }),
    U.row({ U.btn(`Reboot {h.name}`, "power", rebootAsk(h), { main = true, off = busy() or not h.looked }) }),
  }, { gap = 14 })
end

local function booksCard()
  return U.card({
    U.bold("Books"),
    U.facts({ { "Last synced", lastOf("Asgard", "books") }, { "Goes to", "~/Server/Books, on this machine" } }, { wide = true }),
    U.row({ U.btn("Sync books", "book", function()
      run("books")
    end, { main = true, off = busy() }) }),
  }, { gap = 14 })
end

-- ── this desktop's own switches ─────────────────────────────────────────────
local function toggle(label: string, on: boolean, click, off: boolean?)
  return ui.row({ gap = 12, align = "center", height = 30 }, {
    U.text(label, { grow = 1, color = off and U.DIM or nil }),
    U.switch(on, click, { key = "sw-" .. label, off = off }),
  })
end

local function desktop()
  local ctl = status.control or {}
  local out = {}
  if ctl.rain then
    local r = ctl.rain
    local dry = r.raining ~= true
    local presets = {}
    for _, p in ipairs({ "drizzle", "rain", "downpour", "storm" }) do
      table.insert(presets, { p, F.title(p) })
    end
    local function set(what)
      return function()
        rain({ "set", what, r[what] and "off" or "on" })
      end
    end
    table.insert(out, U.card({
      U.head("Rain on the glass", "cloud-rain", U.switch(not dry, function()
        rain({ "toggle" })
      end, { key = "sw-rain", off = controlBusy })),
      U.pick("rain", presets, dry and "" or r.preset or "", function(p)
        rain({ "preset", p })
      end, { solid = true, fill = true, off = controlBusy }),
      toggle("Drift", r.drift == true, set("drift"), dry or controlBusy),
      toggle("Lightning", r.lightning == true, set("lightning"), dry or controlBusy),
      U.row({ U.btn("Flash", "bolt", function()
        rain({ "flash" })
      end, { size = "sm", off = dry or controlBusy }) }),
    }))
  end
  local two = {}
  if ctl.stream then
    local s = ctl.stream
    local rows = { U.head("Streaming", "broadcast") }
    for _, it in ipairs({ { "wolf", "Wolf" }, { "sunshine", "Sunshine" } }) do
      if s[it[1]] then
        local on = s.on == it[1] or s.on == "both"
        table.insert(rows, toggle(it[2], on, function()
          run("stream", it[1], on and "off" or "on")
        end, busy()))
      end
    end
    table.insert(two, U.card(rows, { grow = 1 }))
  end
  if ctl.wallpaper then
    table.insert(two, U.card({ U.head("Wallpaper", "photo"), U.row({ U.btn("Open the picker", "photo", function()
      noctalia.runAsync({ "skwd-wall-v2" })
      panel.close()
    end) }) }, { grow = 1 }))
  end
  if #two > 0 then
    table.insert(out, ui.row({ gap = 14 }, two))
  end
  return out
end

-- What Apollo's page (lib/apollo.luau) borrows from here.
local borrow = {
  job = function() return job end,
  link = function() return link end,
  pc = function() return pc end,
  close = function() panel.close() end,
  run = run, busy = busy, jobIs = jobIs, dismiss = dismiss, stopBtn = stopBtn, askCard = askCard, building = building,
  broke = broke, pane = pane,
}

-- ── a machine's page ────────────────────────────────────────────────────────
local function facts(h)
  if h.mode == "stick" then
    return A.facts(h, borrow)
  end
  local dep = h.deployed or {}
  if not h.looked then
    return { { "Seen", F.ago(h.seen) }, { "Last switched", F.ago(dep.t) }, { "To", dep.rev and dep.rev ~= "" and F.short(dep.rev) or "" } }
  end
  local bad = (h.failed or 0) > 0
  return {
    { "Version", tostring(h.generation or "") },
    { "Switched", F.ago(h.gen_time) },
    { "NixOS", h.os },
    { "Kernel", h.kernel, h.kernel_stale and U.warn() or nil },
    { "Up", F.about(h.uptime) },
    { "Services", bad and `{h.failed} failed` or "all running", bad and U.bad() or nil },
    { "Disk", h.disk and h.disk > 0 and `{F.space(h.disk)} free` or "" },
    { "Memory", F.mem(h.mem, h.mem_all) },
  }
end

local function banner(h, height: number)
  local look, pulse = M.figure(status, job, h)
  local word, ink = doing(h)
  sky = "machine-" .. h.name
  return ui.row({ key = "banner-" .. h.name, height = height, align = "center" }, {
    ui.column({ gap = 9, width = 308 }, kids(
      U.name(h.name, 36),
      ui.row({ gap = 13 }, kids(
        U.text(h.role or "", { size = 14, color = U.MUTED }),
        h.target and h.target ~= "" and U.text(h.target, { size = 14, color = U.DIM })
          or h.here and U.text(`{h.user}@{string.lower(h.name)}`, { size = 14, color = U.DIM })
      )),
      ui.row({ gap = 14, align = "center" }, kids(net(h, 15), word ~= "" and U.bold(word, { size = 16, color = ink })))
    )),
    S.fig(h.name, { key = "fig-" .. h.name, w = 560, h = height, px = 40, py = 22, ax = 0.62, look = look, pulse = pulse or "slow" }),
  })
end

-- Is a finished build what its page is about? Not while a job runs on it, or while
-- the page says how one went wrong (an older build can be waiting behind that).
local function toRead(h): boolean
  local ph = jobIs(h) and M.phase(job) or nil
  return ph == "review" or (M.kept(h) and not (ph and job.running) and ph ~= "buildfail" and ph ~= "actfail")
end

-- What can be done to a machine, down the side of its page.
local function tabs(h)
  if h.mode == "stick" then
    return A.tabs(h)
  end
  local mine = jobIs(h) and M.phase(job) or nil
  local first = { "job", "hammer", "Rebuild" }
  local built = toRead(h)
  if mine == "build" then
    first[3] = "Building"
  elseif built then
    first = { "job", "eye", "What changes" }
  elseif mine == "activate" or (mine == "ask" and job.verb == "activate") then
    first[3] = "Switching"
  end
  local list = { first }
  if built then
    table.insert(list, { "new", "git-commit", "In this build" })
  end
  table.insert(list, { "versions", "stack-2", "Older versions" })
  if h.state ~= "here" and h.target and h.target ~= "" then
    table.insert(list, { "ssh", "terminal-2", "SSH" })
  end
  table.insert(list, { "gc", "trash", "Clean up" })
  table.insert(list, { "boot", "power", "Reboot" })
  if h.name == "Asgard" then
    table.insert(list, { "books", "book", "Books" })
  end
  local ctl = status.control
  if h.here and ctl and (ctl.rain or ctl.wallpaper or ctl.stream) then
    table.insert(list, { "desktop", "adjustments", "Desktop" })
  end
  table.insert(list, { "past", "history", "History" })
  return list
end

local function details(h)
  if h.mode == "stick" and tab ~= "past" then
    return A.details(tab, h, borrow)
  end
  if jobIs(h) and job.ask and M.jobTab(job) == tab then
    return { askCard() }
  end
  local mine = jobIs(h)
  if tab == "job" then
    local ph = mine and (job.verb == "build" or job.verb == "activate") and M.phase(job) or nil
    if ph == "build" then
      return building(h)
    elseif ph == "review" and job.review then
      return reviewCards(h, job.review, true)
    elseif ph == "same" then
      return same(h)
    elseif ph == "activate" then
      return switching(h)
    elseif ph == "done" then
      return done(h)
    elseif ph == "buildfail" or ph == "actfail" then
      return failed(h)
    end
    if M.kept(h) then
      local rv = reviewOf(h)
      if rv then
        return reviewCards(h, rv, false)
      end
      return { U.card({
        ui.row({ gap = 12, align = "center" }, kids(reviewBusy[h.name] and U.live(),
          U.bold(reviewBusy[h.name] and "Reading the changes" or "The changes couldn't be read", { grow = 1 }))),
        U.row({ U.btn("Read them again", "eye", function()
          reviewTried[h.name] = nil
          fetch()
          render()
        end, { off = reviewBusy[h.name] }), buildBtn(h, { main = false }) }),
      }, { gap = 14 }) }
    end
    return rebuild(h)
  elseif mine and M.jobTab(job) == tab and not (tab == "versions" and not job.running and job.fin and job.fin.ok) then
    local out = { jobCard(job) }
    if tab == "desktop" and not job.running then
      F.extend(out, desktop())
    end
    return out
  elseif tab == "new" then
    local rv = jobIs(h) and job.review or reviewOf(h)
    return { pane("new", U.bold("In this build"), commitList(rv and rv.commits, "The same commits it runs now")) }
  elseif tab == "versions" then
    return { versions(h) }
  elseif tab == "gc" then
    return { gcCard(h) }
  elseif tab == "boot" then
    return { rebootCard(h) }
  elseif tab == "books" then
    return { booksCard() }
  elseif tab == "desktop" then
    return desktop()
  end
  local rows = past(h.name, 40)
  return { pane("past", U.bold("History"), #rows > 0 and rows or { U.text("Nothing yet", { color = U.DIM }) }) }
end

local function pageMachine(h)
  local list = tabs(h)
  if not F.find(list, function(t) return t[1] == tab end) then
    tab = "job"
  end
  local rows = {}
  for _, t in ipairs(list) do
    local sel, ssh = tab == t[1], t[1] == "ssh"
    table.insert(rows, press("t-" .. t[1], sel, {
      height = 42, radius = 10, paddingH = 14, gap = 12, align = "center",
      onClick = function()
        if ssh then
          noctalia.runInTerminal(h.mode == "stick" and "apollo-connect" or `ssh {F.sh(h.target)}`)
        else
          go(h.name, t[1])
        end
      end,
    }, kids(
      U.glyph(t[2], 18, sel and U.TEXT or nil),
      U.text(t[3], { grow = 1, color = sel and U.TEXT or U.MUTED }),
      ssh and U.glyph("arrow-up-right", 15)
    )))
  end
  local rv = toRead(h) and (jobIs(h) and M.phase(job) == "review" and job.review or reviewOf(h)) or nil
  local right = details(h)
  if confirm and confirm.low then
    right[#right] = confirmCard()
  elseif confirm then
    table.insert(right, 1, confirmCard())
  end
  return {
    banner(h, 194),
    U.strip(rv and buildFacts(h, rv) or facts(h)),
    ui.row({ key = "body-" .. h.name, gap = 16, flexGrow = 1 }, {
      ui.column({ key = "list", gap = 2, width = 206 }, rows),
      ui.column({ key = "right-" .. tab, gap = 12, flexGrow = 1 }, right),
    }),
  }
end

-- ── Home: what each of them is doing ────────────────────────────────────────
local BIG = 262

-- One machine across the whole width: its figure, and what's going on beside it.
local function big(h, words)
  local look, pulse = M.figure(status, job, h)
  sky = "home-" .. h.name
  return ui.row({ key = "big-" .. h.name, height = BIG, align = "center" }, {
    S.fig(h.name, { key = "fig-" .. h.name, w = 512, h = BIG, px = 40, py = 34, look = look, pulse = pulse or "slow" }),
    ui.column({ gap = 7, width = 340 }, words),
  })
end

local function openBtn(h, label: string, glyph: string?, t: string?, main: boolean?)
  return U.btn(label, glyph, function()
    go(h.name, t)
  end, { main = main ~= false, key = `b-open-{h.name}` })
end

-- The job that's on, or just ended and not put away yet, said large.
local function bigJob(h)
  local ph, p, fin = M.phase(job), job.progress or {}, job.fin or {}
  local word, ink = doing(h)
  local words = { U.text(ph == "build" and "Building" or word, { size = 14, color = ph == "build" and U.MUTED or ink }), U.name(h.name, 27) }
  if ph == "build" then
    F.extend(words, { U.text(F.pct(M.progress(job)), { size = 42, weight = "semibold" }), U.text(so(p, job.usual), { size = 14, color = U.DIM }) })
    local rows = runningRows(p, 2)
    if #rows == 0 then
      local phase = p.phase or "evaluating"
      local n, of = (p.fetch or {})[1] or 0, (p.fetch or {})[2] or 0
      local what = phase == "evaluating" and "Evaluating" or n < of and `Fetching {n} of {of}` or phase == "done" and "Comparing" or "Building"
      table.insert(rows, ui.row({ gap = 11, align = "center" }, { U.live(), U.text(what) }))
    end
    table.insert(words, ui.column({ gap = 5, paddingV = 3 }, rows))
    table.insert(words, U.row({ stopBtn(job, { main = true }), openBtn(h, "Open", nil, "job", false) }))
    return big(h, words)
  end
  local t = M.jobTab(job)
  if ph == "ask" then
    table.insert(words, U.row({ openBtn(h, job.ask.kind == "password" and "Type it in" or "Answer it", "lock", t) }))
  elseif ph == "activate" or ph == "running" then
    table.insert(words, ui.row({ gap = 11, align = "center", paddingV = 6 }, { U.live(), U.text(jobNow(job), { grow = 1, lines = 3 }) }))
    table.insert(words, U.row({ openBtn(h, "Open", nil, t, false) }))
  elseif ph == "review" then
    table.insert(words, U.text(F.title(M.changed(job.review) or plain((job.review or {}).note or "")), { lines = 3 }))
    if job.review and #(job.review.risks or {}) > 0 then
      table.insert(words, U.text("Next boot is safer", { color = U.warn() }))
    end
    table.insert(words, ui.box({ height = 4 }))
    table.insert(words, U.row({ openBtn(h, "Read the changes", "eye") }))
  else
    local why = ph == "buildfail" and string.match((fin.errors or {})[1] or "", "[^\n]+")
    table.insert(words, U.text(ph == "buildfail" and broke(fin) or plain(F.title(why or fin.stopped and fin.next or fin.title or "")), { lines = 4 }))
    table.insert(words, ui.box({ height = 4 }))
    local bad = not fin.ok
    table.insert(words, U.row({ openBtn(h, bad and "See what happened" or "See what it did", nil, t, bad),
      U.btn("Done", nil, dismiss, { main = not bad }) }))
  end
  return big(h, words)
end

-- The one thing to do about a machine, as a button.
local function todo(h, o)
  local needs = M.needs(h)
  if M.kept(h) then
    return openBtn(h, "Read the changes", "eye")
  elseif needs == "rebuild" then
    return buildBtn(h, { key = "b-build-" .. h.name })
  elseif needs == "reboot" then
    return openBtn(h, "Reboot", "power", "boot")
  elseif needs == "unsure" then
    return U.btn("Look again", "refresh", function()
      send("refresh")
    end, { key = "b-look-" .. h.name })
  end
  return o and o.any and openBtn(h, "Open", nil, "job", false) or nil
end

-- Nothing on: the machines that need something, or all of them when none does.
local function quiet()
  local list = {}
  for _, h in ipairs(M.machines(status)) do
    local needs = M.needs(h)
    if M.kept(h) or needs == "rebuild" or needs == "reboot" or needs == "unsure" or (h.failed or 0) > 0 then
      table.insert(list, h)
    end
  end
  local all = #list == 0
  if all then
    list = M.machines(status)
  end
  if #list == 1 then
    local h = list[1]
    local word, ink = doing(h)
    local n = M.needs(h) == "rebuild" and M.commits(h) or 0
    return big(h, kids(
      U.name(h.name, 27),
      U.bold(word, { size = 18, color = ink }),
      n > 0 and U.text(F.plural(n, "new commit"), { color = U.DIM }),
      ui.box({ height = 6 }),
      U.row({ todo(h, { any = true }) })
    ))
  end
  local w, cells = MAIN / #list, {}
  sky = "home"
  for _, h in ipairs(list) do
    sky ..= "-" .. h.name
    local look, pulse = M.figure(status, job, h)
    local word, ink = doing(h)
    local button = not all and todo(h, { any = true }) or nil
    local words = ui.column({ gap = 5, flexGrow = #list < 3 and 1 or nil, align = #list < 3 and "start" or "center" }, {
      U.name(h.name, #list < 3 and 22 or 19), U.bold(word, { size = 16, color = ink }) })
    table.insert(cells, ui.column({ key = "cell-" .. h.name, width = w, gap = #list < 3 and 8 or 12, align = #list < 3 and "stretch" or "center" }, kids(
      S.fig(h.name, { key = "fig", w = #list < 3 and w - 20 or w, h = #list < 3 and 176 or all and 172 or 134, px = 34, py = 24, look = look,
        pulse = pulse or "slow" }),
      #list < 3 and ui.row({ gap = 12, align = "center", paddingH = 24 }, kids(words, button)) or words,
      #list >= 3 and button
    )))
  end
  return ui.row({ key = "quiet", height = BIG, align = "center" }, cells)
end

local COLS = { { "Machine", 76 }, { "", 112 }, { "Doing", 150 }, { "Version", 60 }, { "Switched", 96 }, { "Kernel", 68 }, { "Up", 70 },
  { "Services", 92 }, { "Disk", 102 } }

local function overview()
  local head = {}
  for _, c in ipairs(COLS) do
    table.insert(head, U.small(c[1], nil, { width = c[2] }))
  end
  local out = { ui.row({ height = 34, paddingH = 14, gap = 2, align = "center" }, head) }
  for _, h in ipairs(M.hosts(status)) do
    local word, ink = doing(h)
    local bad = (h.failed or 0) > 0
    local cells = {
      U.text(h.name, { width = COLS[1][2] }),
      ui.row({ width = COLS[2][2], align = "center" }, { net(h) }),
      U.bold(word, { size = 14.5, color = ink, width = COLS[3][2] }),
    }
    local rest = h.looked and { tostring(h.generation or ""), F.ago(h.gen_time), h.kernel or "", F.about(h.uptime),
      bad and `{h.failed} failed` or "all running", h.disk and h.disk > 0 and `{F.space(h.disk)} free` or "" } or {}
    for i, v in ipairs(rest) do
      table.insert(cells, U.text(v, { size = 14.5, width = COLS[i + 3][2],
        color = i == 5 and bad and U.bad() or i == 3 and h.kernel_stale and U.warn() or U.MUTED }))
    end
    table.insert(out, U.rule())
    table.insert(out, press("r-" .. h.name, false, {
      height = 38, paddingH = 14, gap = 2, align = "center",
      onClick = function()
        go(h.name)
      end,
    }, cells))
  end
  return U.card(out, { key = "all", padH = 0, padV = 0, gap = 0 })
end

local function repoFacts()
  local repo = status.repo or {}
  local ahead, behind = repo.ahead or 0, repo.behind or 0
  local hub = {}
  if ahead > 0 then
    table.insert(hub, `{ahead} to push`)
  end
  if behind > 0 then
    table.insert(hub, `{behind} to pull`)
  end
  local dirty = repo.dirty or 0
  return {
    { "Changes", dirty == 0 and "all committed" or `{F.plural(dirty, "file")} not committed`, dirty > 0 and U.warn() or nil },
    { "GitHub", #hub == 0 and "up to date" or table.concat(hub, ", "), #hub > 0 and U.warn() or nil },
    { "Last commit", F.short(repo.head) .. (repo.t and repo.t > 0 and `, {F.ago(repo.t)}` or "") },
    { "Inputs", repo.locked and repo.locked > 0 and `updated {F.ago(repo.locked)}` or "" },
  }
end

local function repoBtn(label: string, glyph: string, verb: string, o)
  o = o or {}
  o.off = busy()
  return U.btn(label, glyph, function()
    run(verb)
  end, o)
end

local function pageHome()
  local jh = job and M.host(status, M.jobHost(job, status)) or nil
  local lower = {}
  if job and not jh then -- the repo's own jobs have no machine to show
    table.insert(lower, U.say(job.running and "loader-2" or job.fin and job.fin.ok and "circle-check" or "alert-triangle",
      job.ask and U.warn() or not job.running and (job.fin and job.fin.ok and U.good() or U.bad()) or U.TEXT,
      job.ask and "Needs an answer" or job.running and (TITLE[job.verb] or "Working") or plain(F.title(job.fin and job.fin.title or "Done")),
      job.running and jobNow(job) or nil, U.btn("Open", nil, function()
        go("repo")
      end, { size = "sm" })))
  end
  local out = { jh and bigJob(jh) or quiet() }
  local strip = #lower > 0
  F.extend(out, lower)
  table.insert(out, overview())
  table.insert(out, ui.row({ gap = 14, flexGrow = 1 }, {
    U.card({ U.head("Last done", "history"), ui.column({ gap = 5 }, past(nil, strip and 4 or 5)) }, { width = 486 }),
    U.card({ U.head("Repo", "git-branch"), U.facts(repoFacts()), U.grow(), U.row({
      repoBtn("Git sync", "git-merge", "sync", { size = "sm" }), repoBtn("Update inputs", "download", "update", { size = "sm" }) }) },
      { grow = 1 }),
  }))
  return out
end

-- ── Repo · History · Help ───────────────────────────────────────────────────
local function title(text: string)
  return ui.row({ height = 44, align = "center" }, { U.text(text, { size = 24, weight = "semibold" }) })
end

local function pageRepo()
  local repo = status.repo or {}
  local out = { title("Repo"), U.strip(F.extend({ { "Branch", repo.branch or "main" } }, repoFacts())) }
  if confirm then
    table.insert(out, confirmCard())
  end
  if job and M.jobHost(job, status) == "" then
    table.insert(out, job.ask and askCard() or jobCard(job))
    return out
  end
  table.insert(out, U.row({
    repoBtn("Git sync", "git-merge", "sync", { main = true }),
    repoBtn("Update inputs", "download", "update"),
    repoBtn("Check every machine", "list-check", "check"),
    repoBtn("Reset to GitHub", "arrow-back-up", "reset", { bad = true }),
  }))
  if repo.subject and repo.subject ~= "" then
    table.insert(out, U.card({ U.bold("Last commit"), U.commits({ { repo.head, repo.subject } }) }, { gap = 6 }))
  end
  local locks = status.locks or {}
  if #locks > 0 then
    -- three columns, down then across
    local per, cols = math.ceil(#locks / 3), {}
    for c = 0, 2 do
      local rows = {}
      for i = c * per + 1, math.min(#locks, (c + 1) * per) do
        table.insert(rows, ui.row({ gap = 8, height = 26, align = "center" }, {
          U.text(locks[i].name, { size = 14, grow = 1 }), U.text(F.ago(locks[i].t), { size = 14, color = U.DIM }) }))
      end
      table.insert(cols, ui.column({ gap = 0, width = 254 }, rows))
    end
    table.insert(out, U.card({ U.bold("Inputs"), ui.row({ gap = 35 }, cols) }))
  end
  return out
end

local function pageHistory()
  local rows = past(nil, 60)
  return { title("History"), pane("all", nil, #rows > 0 and rows or { U.text("Nothing yet", { color = U.DIM }) }) }
end

local function pageHelp()
  return {
    title("Help"),
    pane("help", nil, { U.facts({
      { "Mod+R", "Opens and closes this panel" },
      { "Build & review", "Builds it here and keeps it. No password, nothing switched" },
      { "Switch now", "Runs the new version straight away" },
      { "Switch at next boot", "Runs it after a restart" },
      { "Next boot is safer", "A new kernel, graphics driver or desktop is in it, and switching now would leave half of the old one running" },
      { "Boot into", "Goes back to an older version at the next restart" },
      { "Clean up", "Deletes old versions, keeps the newest and the one it started from" },
      { "Needs a rebuild", "Building it now would change it" },
      { "Reboot to finish", "The new version is in place and starts with a restart" },
      { "White stars", "Nothing to do. Amber needs something, hollow is off, and fast lines mean it's working" },
      { "Green and red dots", "Online, and not" },
      { "Green and red changes", "Newer or new, and older or gone" },
      { "Put Apollo on it", "Builds it first, then asks for your password, and for a word before it erases anything" },
      { "A password", "Goes straight to sudo, and is never kept" },
      { "Closing the panel", "Stops nothing. The bar shows how far it is" },
    }, { key = 190 }) }, U.row({ U.btn("Open the terminal app", "terminal-2", function()
      noctalia.runInTerminal(CFG.tui)
      panel.close()
    end) })),
  }
end

-- ── putting it together ─────────────────────────────────────────────────────
local function content()
  local h = M.host(status, page)
  if h then
    return pageMachine(h)
  elseif page == "repo" then
    return pageRepo()
  elseif page == "history" then
    return pageHistory()
  elseif page == "help" then
    return pageHelp()
  end
  page = "home"
  return pageHome()
end

local function waiting()
  sky = "waiting"
  return ui.column({ key = "waiting", flexGrow = 1, gap = 16, align = "center", justify = "center" }, kids(
    S.fig("Sisyphus", { key = "fig-wait", w = 520, h = 260, px = 40, py = 34, look = "fine", pulse = not statusError and "quick" or nil }),
    U.bold(statusError and "system-rebuild didn't answer" or "Looking at every machine", { size = 18 }),
    statusError and U.text(plain(statusError), { color = U.DIM, lines = 8, maxWidth = 700 }),
    statusError and U.btn("Look again", "refresh", function()
      send("refresh")
    end)
  ))
end

-- What lies under the page: the stars, the darker side, the line beside it.
local function under()
  local side = status ~= nil -- no machines to list yet, no side for them
  return ui.row({ key = "under", height = 1, gap = 0, align = "start" }, kids(
    side and ui.row({ key = "shade", width = SIDE, height = 820, clip = true, translateX = -PAD, translateY = -PAD }, {
      ui.box({ width = SIDE + 40, height = 820, radius = CFG.radius or 12, fill = "#00000030" }) }),
    side and ui.box({ key = "line", width = 1, height = 820, fill = U.LINE, translateX = -PAD, translateY = -PAD }),
    -- in a row of its own, or it's squeezed into this one's height
    ui.row({ key = "sky-" .. sky, width = 1240, height = 820, align = "start", translateX = side and -PAD - SIDE - 1 or -PAD, translateY = -PAD }, {
      ui.image({ path = S.sky(sky), width = 1240, height = 820 }) })
  ))
end

local tree, owed = nil, 0

-- The service watches the PC booted from the stick only while Apollo's page is up.
local function watch()
  local h = isOpen and M.host(status, page) or nil
  local on = h ~= nil and h.mode == "stick"
  if on ~= watching then
    watching = on
    noctalia.state.set("apollo_page", on)
  end
end

render = function()
  if not isOpen then
    return
  end
  -- An answer we wrote is done with once the job has moved on.
  if answered ~= "" and not (job and job.ask and job.ask.answer == answered) then
    answered = ""
  end
  S.reset()
  sky = "page"
  local middle
  if not status then
    middle = waiting()
  else
    local main = content()
    if toast and F.now() - toast.t < 5 then
      table.insert(main, U.say(toast.bad and "alert-triangle" or "info-circle", toast.bad and U.bad() or U.TEXT, toast.text))
    else
      toast = nil
    end
    if statusError then
      table.insert(main, U.say("alert-triangle", U.bad(), "The last look failed", plain(statusError)))
    end
    middle = ui.row({ key = "body", flexGrow = 1, gap = 0 }, {
      sidebar(),
      ui.box({ width = 42 }),
      ui.column({ key = "main-" .. page, width = MAIN, gap = 14, paddingV = 0 }, main),
    })
  end
  -- settle: every prop a node leaves out is written as noctalia's default, or a
  -- reused node would keep the old value (lib/ui.luau explains).
  tree = U.settle(ui.column({ gap = 0, flexGrow = 1 }, {
    under(),
    middle,
    ui.row({ key = "over", height = 1, align = "start", justify = "end" }, {
      ui.row({ key = "close", translateX = 2, translateY = -788 }, {
        U.tap("x", function()
          panel.close()
        end, { tooltip = "Close. Whatever runs keeps running." }),
      }),
    }),
  }))
  panel.render(tree)
  panel.setNeedsFrameTick(S.moving())
  watch()
end

-- The travelling lines: nothing else changes, in the tree that's already up.
function onFrameTick(ms)
  owed += tonumber(ms) or 16
  if not isOpen or not tree or owed < S.every() then
    return
  end
  local by = math.min(owed, 100)
  owed = 0
  if S.frame(by) then
    panel.render(tree)
  end
end

-- ── the lifecycle ───────────────────────────────────────────────────────────
U.redraw = function()
  render()
end

noctalia.state.watch("status", function(v)
  status = v
  fetch()
  render()
end)

noctalia.state.watch("job", function(v)
  local before = job
  job = v
  if v and v.review then
    reviews[M.jobHost(v, status)] = not v.review.same and v.review or nil
  end
  if v and status then
    local new = v.running and (not before or before.id ~= v.id and before.id ~= "pending")
    -- A job that has just started: show it. A build started from Home stays there, where it's drawn large.
    if new and not (page == "home" and v.verb == "build") then
      goJob(v)
      return
    end
    -- A question for the machine whose page is open: its box is on the job's own tab.
    if v.ask and not (before and before.ask) and page == M.jobHost(v, status) then
      tab = M.jobTab(v)
    end
  end
  render()
end)

noctalia.state.watch("link", function(v)
  link = v
  if watching then
    render()
  end
end)

noctalia.state.watch("pc", function(v)
  pc = v
end)

noctalia.state.watch("status_error", function(v)
  statusError = v
  render()
end)

noctalia.state.watch("refreshing", function(v)
  refreshing = v == true
  render()
end)

local closed = 0 -- when it was last shut

function onOpen(context)
  isOpen = true
  if context and context ~= "" then -- `noctalia msg panel-open rock/rebuild:panel Asgard` opens on Asgard
    local p, t = string.match(context, "^([^/]+)/?(.*)$")
    page = p or "home"
    tab = t ~= "" and t or M.firstTab(status, job, page)
  elseif job and job.ask and status then
    local host = M.jobHost(job, status)
    page, tab = host ~= "" and host or "repo", M.jobTab(job)
  elseif F.now() - closed > 60 then -- just shut: as it was left. Else from the top.
    page, tab = "home", "job"
  end
  noctalia.state.set("panel_open", true)
  panel.setWantsSecondTicks(true) -- update(), once a second: a panel ignores setUpdateInterval
  fetch()
  render()
end

function onClose()
  isOpen = false
  tree = nil
  confirm = nil
  answerText = ""
  U.unhover()
  closed = F.now()
  panel.setWantsSecondTicks(false)
  panel.setNeedsFrameTick(false)
  noctalia.state.set("panel_open", false)
  watch()
end

function update()
  -- Clocks move while something runs, and a passing word goes away.
  if isOpen and (busy() or toast ~= nil) then
    render()
  end
end
