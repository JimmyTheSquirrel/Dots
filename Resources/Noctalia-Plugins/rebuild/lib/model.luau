--!nonstrict
-- What the shared state means: the service publishes `status` (system-rebuild-tui
-- --json status) and `job` (the job it follows, folded from its events); the
-- panel and the bar both read them through here, so they never disagree.

local F = require("./fmt.luau")

local M = {}

-- Verbs that belong to a machine's build → review → switch flow.
M.DEPLOY = { build = true, review = true, activate = true, discard = true }
M.MAINT = { gc = true, sync = true, update = true, check = true, books = true, reset = true }

function M.hosts(status): { any }
  return (status and status.hosts) or {}
end

function M.host(status, name: string?)
  if not name then
    return nil
  end
  for _, h in ipairs(M.hosts(status)) do
    if h.name == name then
      return h
    end
  end
  return nil
end

function M.machines(status): { any }
  local out = {}
  for _, h in ipairs(M.hosts(status)) do
    if h.mode ~= "stick" then
      table.insert(out, h)
    end
  end
  return out
end

function M.here(status)
  for _, h in ipairs(M.hosts(status)) do
    if h.here then
      return h
    end
  end
  return nil
end

-- The machine a job is about ("" for repo/store jobs).
function M.jobHost(job): string
  if not job then
    return ""
  end
  if M.DEPLOY[job.verb] or job.verb == "bootgen" or job.verb == "reboot" then
    return (job.args and job.args[1]) or job.host or ""
  end
  return ""
end

-- Where a job is: running · ask · review · same · buildfail · done · failed · finished
function M.phase(job): string?
  if not job then
    return nil
  end
  if job.ask then
    return "ask"
  end
  if job.running then
    if job.verb == "build" then
      return "build"
    end
    if job.verb == "activate" then
      return "activate"
    end
    return "running"
  end
  local fin = job.fin or {}
  if job.verb == "build" then
    if fin.ok and fin.next == "review" then
      return "review"
    end
    if fin.ok then
      return "same"
    end
    return "buildfail"
  end
  if job.verb == "activate" then
    return fin.ok and "done" or "actfail"
  end
  return fin.ok and "finished" or "failed"
end

-- "switch" or "boot", for an activate job.
function M.action(job): string
  return (job and job.args and job.args[2]) or "switch"
end

-- How many commits the repo has moved since a machine was last switched, whoever
-- they're for. Only ever shown spelled out ("3 commits since…"): as a bare number
-- beside a machine it read as something to do, and it mostly wasn't (2026-12-26).
function M.commits(h): number
  return (h and h.waiting and #h.waiting) or 0
end

-- What a machine needs: rebuild · reboot · fine · checking · unsure (h.why says
-- why), or nil when nobody could look at it. It's worked out, not counted: Nix says
-- which system a build would make right now, and that's compared with the one the
-- machine runs. deploy.py's Verdict has the words and decides, for the terminal app
-- as well as here.
function M.needs(h): string?
  return h and h.needs and h.needs ~= "" and h.needs or nil
end

-- The names of the machines that need WHAT.
function M.needing(status, what: string): { string }
  local out = {}
  for _, h in ipairs(M.machines(status)) do
    if M.needs(h) == what then
      table.insert(out, h.name)
    end
  end
  return out
end

-- A build kept on disk that differs from what the machine runs.
function M.kept(h): boolean
  return h ~= nil and h.kept ~= nil and not h.kept.same
end

function M.progress(job): number
  local p = job and job.progress
  if not p then
    return 0
  end
  return math.clamp(p.frac or 0, 0, 1)
end

-- How many packages a review touches.
function M.changes(review): number
  local n = 0
  for _, v in pairs((review and review.counts) or {}) do
    n += v
  end
  -- A config-only change moves no package version, so `counts` is empty while
  -- the switch still does plenty — and the step then read "0 changes to read"
  -- about a deploy that changed a server's memory, world and mod list
  -- (2026-12-05). deploy.py's rebuilt() is that other half.
  if n == 0 and review and review.config then
    n = #review.config
  end
  return n
end

-- The whole picture in one line, for the bar and the overview's hero.
-- Returns kind, host, text: kind is one of ask · build · activate · running ·
-- review · failed · done · kept · rebuild · reboot · unsure · checking · idle.
-- For a rebuild or a reboot, host is the first machine that needs it.
function M.headline(status, job)
  local ph = M.phase(job)
  local jh = M.jobHost(job)
  -- the jobs' own titles are lower case ("garbage collect"): a headline starts with a capital
  local title = job and job.title and job.title ~= "" and (string.upper(string.sub(job.title, 1, 1)) .. string.sub(job.title, 2)) or nil
  if ph == "ask" then
    return "ask", jh, title or "A job needs an answer"
  end
  if ph == "build" then
    return "build", jh, `Building {jh}`
  end
  if ph == "activate" then
    return "activate", jh, title or `Switching {jh}`
  end
  if ph == "running" then
    return "running", jh, title or "Working"
  end
  if ph == "review" then
    return "review", jh, `{jh} is built: {M.changes(job.review)} changes to review`
  end
  -- A job's own titles start lower case ("3 inputs updated"): a headline doesn't.
  local function cap(s)
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
  end
  if ph == "buildfail" or ph == "actfail" or ph == "failed" then
    return "failed", jh, cap((job.fin and job.fin.title) or "That didn't work")
  end
  if ph == "done" or ph == "finished" or ph == "same" then
    return "done", jh, cap((job.fin and job.fin.title) or "Done")
  end
  for _, h in ipairs(M.machines(status)) do
    if M.kept(h) then
      return "kept", h.name, `{h.name}'s build is waiting for you`
    end
  end
  for _, what in ipairs({ "rebuild", "reboot" }) do
    local names = M.needing(status, what)
    if #names > 0 then
      return what, names[1], `{F.names(names)} {#names == 1 and "needs" or "need"} a {what}`
    end
  end
  local unsure = M.needing(status, "unsure")
  if #unsure > 0 then
    return "unsure", unsure[1], `Couldn't tell whether {F.names(unsure)} {#unsure == 1 and "needs" or "need"} a rebuild`
  end
  if #M.needing(status, "checking") > 0 then
    return "checking", "", "Checking what needs a rebuild"
  end
  return "idle", "", "Everything is up to date"
end

return M
