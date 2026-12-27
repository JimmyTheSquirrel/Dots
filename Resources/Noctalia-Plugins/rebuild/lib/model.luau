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

-- The machine a job is about ("" for the repo's own jobs). Books come from
-- Asgard, and the streaming servers are this desktop's.
function M.jobHost(job, status): string
  if not job then
    return ""
  end
  if M.DEPLOY[job.verb] or job.verb == "bootgen" or job.verb == "reboot" then
    return (job.args and job.args[1]) or job.host or ""
  end
  local here = status and M.here(status)
  if job.verb == "stick" then
    return "Apollo"
  elseif job.verb == "gc" then
    return (job.args and job.args[1]) or here and here.name or ""
  elseif job.verb == "books" then
    return "Asgard"
  elseif job.verb == "stream" then
    return here and here.name or ""
  end
  return ""
end

-- Which part of that machine's page a job shows in.
function M.jobTab(job): string
  local tabs = { gc = "gc", books = "books", stream = "desktop", reboot = "boot", bootgen = "versions" }
  return tabs[job and job.verb or ""] or "job"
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

-- What putting Apollo on a drive is doing (stick.py's steps), as said on its card.
function M.stickStep(name: string?): string
  local words = { look = "Checking the drive", ready = "Getting ready to write", erase = "Erasing the drive", open = "Opening the drive", copy = "Copying",
    start = "Setting up its boot menu", finish = "Finishing the writing" }
  return words[name or ""] or "Starting"
end

-- Which part of a machine's page to open: for the stick, the PC booted from it if there is one.
function M.firstTab(status, job, name: string): string
  local h = M.host(status, name)
  return h and h.mode == "stick" and h.online and M.jobHost(job, status) ~= name and "pc" or "job"
end

-- Stopped by hand, which is not the same as going wrong: no red, and nothing in the bar.
function M.stopped(job): boolean
  return job ~= nil and job.fin ~= nil and job.fin.stopped == true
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

-- What a build changes, in words: packages that moved, came or went, and what was
-- built again at the same version. The second is most of what this repo does (a
-- unit, a start script, a generated file), and the package count alone called
-- that "0 changes" (2026-12-05). deploy.py's rebuilt() lists them. Nil when the two
-- couldn't be compared: the machine is asleep, or what it runs isn't on this disk.
function M.changed(review): string?
  if review and review.readable == false then
    return nil
  end
  local packages, again = 0, review and (review.config_n or #(review.config or {})) or 0
  for kind, n in pairs((review and review.counts) or {}) do
    if kind == "C" then
      again += n
    else
      packages += n
    end
  end
  local words = {}
  if packages > 0 then
    table.insert(words, F.plural(packages, "package"))
  end
  if again > 0 then
    table.insert(words, `{F.num(again)} rebuilt`)
  end
  return #words > 0 and table.concat(words, ", ") or "nothing"
end

-- ── a machine in a few words, the same ones wherever it shows ───────────────
-- Online or not: the word, and good · warn · bad · off for its dot.
function M.net(h): (string, string)
  if h.mode == "stick" then
    if h.online then
      return "Booted", "good"
    end
    local here = h.stick and h.stick ~= ""
    return here and "Plugged in" or "Not plugged in", here and "good" or "bad"
  end
  if h.state == "here" or h.state == "online" then
    return "Online", "good"
  elseif h.state == "unreachable" then
    return "Online, no SSH", "warn"
  elseif h.state == "offline" or h.state == "missing" then
    return "Offline", "bad"
  end
  return "Not looked at yet", "off"
end

-- What it's doing, or needs: the words, and live · warn · bad · good · plain · dim
-- for how they're set. "" when there's nothing to say.
function M.doing(status, job, h): (string, string)
  if job and M.jobHost(job, status) == h.name then
    local ph, boot = M.phase(job), M.action(job) == "boot"
    if ph == "ask" then
      return job.ask.kind == "password" and "Needs your password" or "Needs an answer", "warn"
    elseif job.verb == "stick" then
      local p = job.progress or {}
      if ph == "running" and p.kind == "stick" then
        return p.phase == "copy" and p.frac and `Copying {F.pct(p.frac)}` or M.stickStep(p.phase), "live"
      elseif ph == "running" then
        return `Building {F.pct(p.frac)}`, "live"
      elseif ph == "finished" then
        return "Ready to unplug", "good"
      end
      return M.stopped(job) and "Stopped" or "It wasn't written", M.stopped(job) and "plain" or "bad"
    elseif ph == "build" then
      return `Building {F.pct(M.progress(job))}`, "live"
    elseif ph == "activate" then
      return boot and "Setting next boot" or "Switching", "live"
    elseif ph == "running" then
      local words = { gc = "Cleaning up", books = "Syncing books", reboot = "Rebooting", bootgen = "Setting next boot",
        stream = "Switching streaming" }
      return words[job.verb] or "Working", "live"
    elseif ph == "review" then
      return "Built, not switched", "warn"
    elseif ph == "buildfail" then
      if M.stopped(job) then
        return "Build stopped", "plain"
      end
      return "The build failed", "bad"
    elseif ph == "actfail" then
      return "The switch failed", "bad"
    elseif ph == "done" then
      return boot and "Reboot to finish" or "Switched", boot and "warn" or "good"
    end
  end
  if h.mode == "stick" then
    return h.online and h.pc and `On the {h.pc.name}` or "", "dim"
  end
  if M.kept(h) then
    return "Built, not switched", "warn"
  end
  if h.state == "offline" or h.state == "unreachable" then
    return h.seen and `Seen {F.ago(h.seen)}` or "", "dim"
  end
  local needs = M.needs(h)
  if needs == "rebuild" then
    return "Needs a rebuild", "warn"
  elseif (h.failed or 0) > 0 then
    return `{F.plural(h.failed, "service")} failed`, "bad"
  elseif needs == "reboot" then
    return "Reboot to finish", "warn"
  elseif needs == "checking" then
    return "Checking", "dim"
  elseif needs == "unsure" then
    return "Couldn't check", "warn"
  elseif needs == "fine" then
    return "Up to date", "plain"
  end
  return "", "dim"
end

-- How its constellation is drawn: the look, and how fast its lines travel while something
-- is being done to it (nil: they don't). Amber words, amber stars.
function M.figure(status, job, h): (string, string?)
  local ph = job and M.jobHost(job, status) == h.name and M.phase(job) or nil
  if ph == "build" or ph == "activate" or ph == "running" then
    return "fine", "quick"
  end
  local off = h.state == "offline" or h.state == "unknown" or h.state == "missing"
  if h.mode == "stick" then
    off = not h.online and (h.stick or "") == ""
  end
  if off then
    return "away", nil
  end
  local _, tone = M.doing(status, job, h)
  return (tone == "warn" or tone == "bad") and "need" or "fine", nil
end

-- The whole picture in one line, for the bar and the overview's hero.
-- Returns kind, host, text: kind is one of ask · build · activate · running ·
-- review · failed · done · kept · rebuild · reboot · unsure · checking · idle.
-- For a rebuild or a reboot, host is the first machine that needs it.
function M.headline(status, job)
  local ph = M.phase(job)
  local jh = M.jobHost(job, status)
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
    local what = M.changed(job.review)
    return "review", jh, `{jh} is built{what and ": " .. what or ""}`
  end
  -- A job's own titles start lower case ("3 inputs updated"): a headline doesn't.
  local function cap(s)
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
  end
  if (ph == "buildfail" or ph == "actfail" or ph == "failed") and not M.stopped(job) then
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
