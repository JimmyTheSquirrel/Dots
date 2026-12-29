--!nonstrict
-- The plugin's one long-lived part. It starts with noctalia, so a job keeps being
-- followed when the panel is closed (or was never opened), and it is the only
-- part that talks to system-rebuild-tui about jobs:
--
--   status  `system-rebuild-tui --json status` every minute while the panel is
--           open, every ten otherwise, after every job, and as soon as the
--           checkout moves (a pull, a commit) → state "status"
--   needs   `--json needs HOST…` for the machines that look couldn't say need a
--           rebuild or not, all at once → folded into "status"
--   jobs    `--json --detach VERB…` starts one in a session of its own; its
--           events go to a log file, which this follows with `tail -F --pid`
--           and folds into one table → state "job"
--   link    `--json link FILE` while Apollo's page is open: the PC booted from the
--           stick, once a second → states "link" and "pc"
--
-- The panel and the bar only read those two keys and write "cmd". A password
-- never comes through here: the panel writes it into the job's answer file
-- itself (see the JSON mode's header in Resources/Rebuild/rebuild/jsonmode.py).

local F = require("./lib/fmt.luau")
local CFG = require("./config.luau")

local RUN = (noctalia.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/system-rebuild"

local status = noctalia.state.get("status") -- survives a reload of this script
local job = noctalia.state.get("job")
-- A reload kills the stream that followed the job, so nothing is being
-- followed now, even when the state says a job runs (start-up re-follows it).
local following = nil
local notified = "" -- the ask a notification went out for ("<job id>:<n>")
local dirty, urgent = false, false
local lastPublish = 0
local refreshing, refreshAgain = false, false
local lastRefresh = 0
local asking = false -- some machines are being worked out ("does it need a rebuild?")
local asked = {} -- the ones asked about since the last look
-- The panel says whether it's open in shared state rather than a command, so a
-- reloaded service still knows (and doesn't notify over an open panel).
local panelOpen = noctalia.state.get("panel_open") == true
local ref, moved = nil, nil -- the commit the checkout is on, and one it has just moved to
local quiet = 0 -- ticks since the followed job's process went away without an "end"

local IDLE_MS, BUSY_MS = 2000, 250

-- ── publishing ──────────────────────────────────────────────────────────────
local function publish()
  dirty, urgent = false, false
  lastPublish = F.now()
  noctalia.state.set("job", job)
end

local function push(list, v, max)
  table.insert(list, v)
  while #list > max do
    table.remove(list, 1)
  end
end

local function hostOf(verb, args)
  if verb == "build" or verb == "review" or verb == "activate" or verb == "discard"
    or verb == "bootgen" or verb == "reboot" or verb == "generations" then
    return args[1] or ""
  end
  return ""
end

local function newJob(meta)
  local args = meta.args or {}
  return {
    id = meta.id,
    pid = meta.pid,
    log = meta.log,
    verb = meta.verb or "",
    args = args,
    t = meta.t or F.now(),
    host = hostOf(meta.verb, args),
    title = "",
    running = true,
    steps = {},
    lines = {},
    notes = {},
  }
end

-- ── a job's events, folded into one table ───────────────────────────────────
local function onEvent(d)
  local ev = d.ev
  d.ev = nil
  if ev == "start" then
    job.title = d.title or job.title
    job.kind = d.job
    if d.host and d.host ~= "" then
      job.host = d.host
    end
    job.sub = d.sub
    job.stages = d.stages
    job.here = d["local"]
    job.usual = d.usual
    job.drive = d.drive
    job.kept = d.kept
  elseif ev == "step" then
    local s = F.find(job.steps, function(x)
      return x.name == d.name
    end)
    if s then
      s.state = d.state
      if d.what and d.what ~= "" then
        s.what = d.what
      end
    else
      table.insert(job.steps, { name = d.name, state = d.state, what = d.what or "" })
    end
  elseif ev == "line" then
    push(job.lines, d.text or "", 80)
  elseif ev == "note" then
    push(job.notes, { kind = d.kind or "info", text = d.text or "" }, 60)
  elseif ev == "section" then
    push(job.notes, { kind = "section", text = d.title or "" }, 60)
  elseif ev == "spin" then
    push(job.notes, { kind = "spin", id = d.id, text = d.text or "" }, 60)
  elseif ev == "spun" then
    local s = F.find(job.notes, function(x)
      return x.kind == "spin" and x.id == d.id
    end)
    if s then
      s.kind = d.ok and "ok" or "bad"
      local label = (d.label and d.label ~= "") and d.label or s.text
      s.text = (d.extra and d.extra ~= "") and `{label} · {d.extra}` or label
    end
  elseif ev == "progress" then
    job.progress = d
  elseif ev == "ask" then
    job.ask = d
    job.askAt = F.now() -- update() notifies if it's still unanswered a second on
    urgent = true
  elseif ev == "asked" then
    if job.ask and job.ask.n == d.n then
      job.ask = nil
    end
    if d.timeout then
      push(job.notes, { kind = "warn", text = `Nobody answered for {F.about((d.patience or 15) * 60)}, so it stopped asking.` }, 60)
    end
    urgent = true
  elseif ev == "review" then
    job.review = d
  elseif ev == "card" then
    job.card = d
  elseif ev == "end" then
    job.fin = d
    job.running = false
    job.ask = nil
    job.finT = F.now()
    urgent = true
  end
  dirty = true
end

-- ── status ──────────────────────────────────────────────────────────────────
local follow -- below

-- Does a machine need a rebuild? The look only says what's known already, because
-- finding out takes Nix ten seconds or so a machine (deploy.py's check()). So
-- whatever it calls "checking" is asked for afterwards, all together and once a look:
-- the answer is kept until the repo changes, so most looks ask about nothing.
--
-- ⚠ A stream, because noctalia stops a runAsync after a minute whatever it's told,
-- and the first check after an input update downloads the new inputs. A stream
-- doesn't say when it's over, so the shell does, with a line of its own.
local function ask()
  if asking then
    return
  end
  local left, args = {}, ""
  for _, h in ipairs(status and status.hosts or {}) do
    if h.needs == "checking" and not asked[h.name] then
      left[h.name] = true
      args ..= " " .. F.sh(h.name)
    end
  end
  if args == "" then
    return
  end
  for name in pairs(left) do
    asked[name] = true
  end
  asking = true
  local said = "" -- the last thing it printed that wasn't an answer: why it died, if it did
  local function answer(name, needs, why)
    left[name] = nil
    local h = F.find(status and status.hosts, function(x)
      return x.name == name
    end)
    if h then
      h.needs, h.why = needs, why
      noctalia.state.set("status", status)
    end
  end
  local function over()
    asking = false
    for name in pairs(table.clone(left)) do
      answer(name, "unsure", said ~= "" and said or "It stopped without an answer.")
    end
    ask() -- a look since then may have found the checkout somewhere else
  end
  local cmd = `{F.sh(CFG.tui)} --json needs{args} 2>&1; echo; echo '\{"ev":"over"}'`
  local ok = noctalia.runStream(cmd, function(line)
    local d = noctalia.json.decode(line)
    if type(d) ~= "table" then
      if string.find(line, "%S") then
        said = line
      end
    elseif d.ev == "needs" then
      answer(d.host, d.needs, d.why)
    elseif d.ev == "over" then
      over()
    end
  end)
  if not ok then
    said = `couldn't run {CFG.tui}`
    over()
  end
end

local function refresh()
  if refreshing then
    refreshAgain = true
    return
  end
  refreshing = true
  noctalia.state.set("refreshing", true)
  local ok = noctalia.runAsync({ CFG.tui, "--json", "status" }, function(r)
    refreshing = false
    lastRefresh = F.now()
    local got
    for _, line in ipairs(F.lines(r.stdout)) do
      local d = noctalia.json.decode(line)
      if type(d) == "table" and d.ev == "status" then
        got = d
      end
    end
    if got then
      got.ev = nil
      status = got
      noctalia.state.set("status", status)
      noctalia.state.set("status_error", nil)
      asked = {}
      ask()
      if got.job and got.job.id ~= following and not (job and job.pending) then
        follow(got.job)
      end
    else
      local why = r.timedOut and "system-rebuild-tui took more than a minute to answer"
        or F.last(r.stderr ~= "" and r.stderr or `exit {r.exitCode}`, 4)
      noctalia.state.set("status_error", why)
    end
    noctalia.state.set("refreshing", false)
    if refreshAgain then
      refreshAgain = false
      refresh()
    end
  end, 60000)
  if not ok then
    refreshing = false
    noctalia.state.set("refreshing", false)
    noctalia.state.set("status_error", `couldn't run {CFG.tui}`)
  end
end

-- ── the PC booted from the stick ────────────────────────────────────────────
-- Watched only while Apollo's page is up. A stream can't be stopped from here, so
-- it goes on for as long as a file of ours is there, and says when it's over.
local WATCH = RUN .. "/apollo-page"
local wanted, linking = false, false

local function watchLink()
  local on = noctalia.state.get("apollo_page") == true
  if on ~= wanted then
    wanted = on
    if on then
      noctalia.mkdirAll(RUN)
      noctalia.writeFile(WATCH, "")
    else
      noctalia.removeFile(WATCH)
    end
  end
  if not on or linking then
    return
  end
  noctalia.state.set("link", nil) -- what it was a while ago says nothing about now
  noctalia.state.set("pc", nil)
  linking = noctalia.runStream(`{F.sh(CFG.tui)} --json link {F.sh(WATCH)} 2>/dev/null; echo; echo '\{"ev":"over"}'`, function(line)
    local d = noctalia.json.decode(line)
    if type(d) ~= "table" then
      return
    elseif d.ev == "link" then
      noctalia.state.set("link", d)
      if not d.online then
        noctalia.state.set("pc", nil)
      end
      local h = F.find(status and status.hosts, function(x)
        return x.mode == "stick"
      end)
      if h and h.online ~= d.online and not refreshing then
        h.online = d.online -- so this look is asked for once
        refresh()
      end
    elseif d.ev == "pc" then
      noctalia.state.set("pc", d.pc)
    elseif d.ev == "over" then
      linking = false -- update() starts it again if the page is still up
    end
  end) == true
end

-- True once a drive was plugged in or taken out, and has settled for a tick.
local disks, changed = nil, nil
local function disksMoved(): boolean
  local list = noctalia.listDir("/sys/block")
  if not list then
    return false
  end
  table.sort(list)
  local now = table.concat(list, " ") .. (noctalia.fileExists("/dev/disk/by-partlabel/disk-apollo-nix") and " apollo" or "")
  if not disks or now == disks then
    disks, changed = now, nil
    return false
  elseif now ~= changed then
    changed = now
    return false
  end
  disks, changed = now, nil
  return true
end

-- ── following a job ─────────────────────────────────────────────────────────
follow = function(meta)
  if not meta or not meta.id or not meta.log or not meta.pid then
    return
  end
  following = meta.id
  job = newJob(meta)
  quiet = 0
  local id = meta.id
  local cmd = `exec {F.sh(CFG.tail)} -n +1 -F --pid={math.floor(meta.pid)} {F.sh(meta.log)} 2>/dev/null`
  local ok = noctalia.runStream(cmd, function(line)
    if following ~= id or not job or job.id ~= id then
      return
    end
    local d = noctalia.json.decode(line)
    if type(d) == "table" and d.ev then
      onEvent(d)
    end
  end)
  if not ok then
    push(job.notes, { kind = "warn", text = "Couldn't follow its log; it's still running." }, 60)
  end
  noctalia.setUpdateInterval(BUSY_MS)
  publish()
end

local function errTail(): { string }
  if not job or not job.log then
    return {}
  end
  local path = string.gsub(job.log, "%.jsonl$", ".err")
  local text = noctalia.readFile(path)
  local lines = F.lines(text)
  local out = {}
  for i = math.max(1, #lines - 11), #lines do
    table.insert(out, lines[i])
  end
  return out
end

local function start(argv)
  if job and job.running then
    noctalia.notify("system-rebuild", "Something is already running; it's in the panel.")
    return
  end
  local args = { CFG.tui, "--json", "--detach" }
  for _, a in ipairs(argv or {}) do
    table.insert(args, tostring(a))
  end
  -- Shown until the detach answers, a moment later.
  job = newJob({ id = "pending", verb = argv[1], args = { table.unpack(argv, 2) } })
  job.pending = true
  following = nil
  publish()
  local ok = noctalia.runAsync(args, function(r)
    local d
    for _, line in ipairs(F.lines(r.stdout)) do
      local x = noctalia.json.decode(line)
      if type(x) == "table" and (x.ev == "detached" or x.ev == "busy") then
        d = x
      end
    end
    if d then
      if d.ev == "busy" then
        noctalia.notify("system-rebuild", "Another job was already running, so that's the one shown.")
      end
      if d.id ~= following then -- a status refresh may have picked it up first
        follow(d)
      end
      return
    end
    job.running = false
    job.pending = nil
    job.fin = { ok = false, title = "It didn't start", tail = F.lines(r.stderr) }
    publish()
  end, 20000)
  if not ok then
    job.running = false
    job.fin = { ok = false, title = `couldn't run {CFG.tui}` }
    publish()
  end
end

local function stop()
  if not job or not job.running then
    return
  end
  job.stopping = true
  publish()
  noctalia.runAsync({ CFG.tui, "--json", "stop" }, function(_r) end, 10000)
end

local function finished()
  -- a job just ended: say so if nobody's looking, and look again at everything
  if not panelOpen and job and job.fin then
    local f = job.fin
    local next = f.next and f.next ~= "" and f.next ~= "review" and f.next ~= "done" and f.next or nil
    if f.ok or f.stopped then
      noctalia.notify(F.title(f.title or "Done"), next)
    else
      noctalia.notifyError(F.title(f.title or "That didn't work"), next)
    end
  end
  noctalia.setUpdateInterval(IDLE_MS)
  refresh()
end

-- The commit the checkout is on, read straight from .git: two small files, so it
-- can be asked on every idle tick. nil when it can't be read, and then the regular
-- look is what notices. deploy.py's repo_ref() does the same: keep them in step.
local function repoRef(): string?
  local path = status and status.repo and status.repo.path
  if not path or path == "" then
    return nil
  end
  local function read(name)
    local text = noctalia.readFile(`{path}/.git/{name}`)
    return text and string.match(text, "^%s*(.-)%s*$")
  end
  local head = read("HEAD")
  local branch = head and string.match(head, "^ref: (.+)$")
  return branch and read(branch) or not branch and head or nil
end

-- True once the checkout has moved and stayed put for a tick (a rebase moves it
-- many times over).
local function repoMoved(): boolean
  local now = repoRef()
  if not now or now == ref then
    moved = nil
    return false
  end
  if not ref then
    ref = now
    return false
  end
  if now ~= moved then
    moved = now
    return false
  end
  ref, moved = now, nil
  return true
end

-- ── the loop ────────────────────────────────────────────────────────────────
local wasRunning = job ~= nil and job.running

function update()
  local now = F.now()
  if job and job.running and job.pid and not job.pending then
    if noctalia.fileExists(`/proc/{math.floor(job.pid)}`) then
      quiet = 0
    else
      quiet += 1
      -- tail notices the exit within a second; past that, there's no "end" coming
      if quiet > 12 then
        job.running = false
        job.ask = nil
        job.fin = { ok = false, title = "The job stopped without finishing", tail = errTail() }
        job.finT = now
        dirty, urgent = true, true
      end
    end
  end
  if dirty and (urgent or now - lastPublish >= 0.3) then
    publish()
  end
  -- A question nobody has seen: say so, once. Not straight away, because
  -- following a job from the start replays its old, long-answered questions.
  if job and job.ask and not panelOpen and now - (job.askAt or now) > 1 then
    local key = `{job.id}:{job.ask.n}`
    if key ~= notified then
      notified = key
      noctalia.notify(job.title ~= "" and F.title(job.title) or "system-rebuild",
        job.ask.kind == "password" and "Needs your password: open the panel to type it."
          or job.ask.kind == "word" and "Needs your word before it erases the drive."
          or (job.ask.prompt or "Needs an answer"))
    end
  end
  local running = job ~= nil and job.running
  if wasRunning and not running then
    finished()
  end
  wasRunning = running
  watchLink()
  if not refreshing and not running then
    local age = now - lastRefresh
    if repoMoved() or panelOpen and disksMoved() or (panelOpen and age > 60) or age > 600 then
      refresh()
    end
  end
end

noctalia.state.watch("cmd", function(c)
  if type(c) ~= "table" then
    return
  end
  if c.op == "refresh" then
    refresh()
  elseif c.op == "run" and type(c.argv) == "table" then
    start(c.argv)
  elseif c.op == "stop" then
    stop()
  elseif c.op == "dismiss" then
    if job and not job.running then
      job = nil
      following = nil
      publish()
    end
  end
end)

noctalia.state.watch("apollo_page", watchLink)

noctalia.state.watch("panel_open", function(v)
  panelOpen = v == true
  if panelOpen and not refreshing and F.now() - lastRefresh > 15 then
    refresh()
  end
end)

function onResume()
  refresh() -- the other machines may have moved on while this slept
end

-- ── start-up: pick up a job that runs already (noctalia restarted mid-build) ──
noctalia.setUpdateInterval(IDLE_MS)
noctalia.removeFile(WATCH)
do
  local raw = noctalia.readFile(RUN .. "/current.json")
  local meta = raw and noctalia.json.decode(raw)
  if type(meta) == "table" and meta.pid and noctalia.fileExists(`/proc/{math.floor(meta.pid)}`) then
    follow(meta) -- from the top of its log, so the table is rebuilt whole
  elseif job and job.running then
    -- the state survived a reload, but the job it describes has gone
    job.running = false
    job.fin = job.fin or { ok = false, title = "The job stopped without finishing" }
    publish()
  end
end
refresh()
