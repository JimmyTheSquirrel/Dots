--!nonstrict
-- The bar button: Sisyphus's own constellation. Plain while everything is quiet,
-- amber with a word or two when something wants doing (a machine to rebuild, a
-- build to read, a password). While something is being done its lines travel from star
-- to star, left to right, again and again, and beside it is which machine and how far.
-- Never a bare number: the count of commits it used to show said nothing about
-- what it counted. Click opens the panel, right-click looks at every machine again.

local F = require("./lib/fmt.luau")
local M = require("./lib/model.luau")
local U = require("./lib/ui.luau")
local S = require("./lib/stars.luau")

local PANEL = "rock/rebuild:panel"
local DONE_FOR = 300 -- seconds a finished job's green stays in the bar
local STEP = 50 -- ms between two frames while they do; the bar has no frame tick of its own

local status = noctalia.state.get("status")
local job = noctalia.state.get("job")
local clock, pace = 0, 0

-- A job that isn't a build, after its machine's name, or by itself when it has none.
local DOING = { activate = "switching", gc = "cleaning up", reboot = "rebooting", bootgen = "setting next boot" }
local ALONE = { update = "Updating inputs", sync = "Git sync", check = "Checking", books = "Syncing books", reset = "Resetting" }

-- What it says and how it looks: words, colour, tooltip, and whether its lines are
-- `moving`.
local function now()
  local kind, host, text = M.headline(status, job)
  if kind == "done" and F.now() - (job.finT or 0) > DONE_FOR then
    kind, host, text = M.headline(status, nil) -- it has had its time: what else is there?
  end
  local who = host ~= "" and host or nil
  if kind == "ask" then
    return { words = job.ask and job.ask.kind == "password" and "Password" or "Answer", color = U.warn(), tip = text }
  elseif kind == "build" then
    return { words = `{host} {F.pct(M.progress(job))}`, tip = text, moving = true }
  elseif kind == "activate" or kind == "running" then
    local verb = job.verb or ""
    if verb == "stick" then
      local p = job.progress or {}
      return { words = p.frac and (p.kind ~= "stick" or p.phase == "copy") and `Apollo {F.pct(p.frac)}` or "Apollo", tip = text, moving = true }
    end
    return { words = ALONE[verb] or who and `{who} {DOING[verb] or "working"}`, tip = text, moving = true }
  elseif kind == "review" or kind == "kept" then
    return { words = who and `{who} built`, color = U.warn(), tip = text }
  elseif kind == "failed" then
    return { words = who and `{who} failed` or "Failed", color = U.bad(), tip = text }
  elseif kind == "done" then
    return { color = U.good(), tip = text }
  elseif kind == "rebuild" then
    local n = #M.needing(status, "rebuild")
    return { words = n == 1 and `Rebuild {host}` or `{n} to rebuild`, color = U.warn(), tip = text }
  elseif kind == "reboot" then
    return { words = who and `Reboot {who}`, color = U.warn(), tip = text }
  end
  local err = noctalia.state.get("status_error")
  return { tip = err and `system-rebuild: {err}` or (status and text or "system-rebuild") }
end

local function render()
  local n = now()
  local color = n.color or "on_surface" -- the colour the widget is set to
  local icon = S.icon({ w = 24, h = 24, color = color, clock = n.moving and clock or nil })
  local box = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(U.settle(box({ gap = 7, align = "center" }, F.kids(icon,
    n.words and ui.label({ text = n.words, color = color, maxLines = 1 })))))
  barWidget.setTooltip(n.tip)
  local want = n.moving and STEP or 1000
  if want ~= pace then
    pace = want
    noctalia.setUpdateInterval(want)
  end
end

noctalia.state.watch("status", function(v)
  status = v
  render()
end)

noctalia.state.watch("job", function(v)
  job = v
  render()
end)

function onClick()
  noctalia.togglePanel(PANEL)
end

function onRightClick()
  noctalia.state.set("cmd", { op = "refresh", seq = `bar-{noctalia.nowMs()}` })
end

function update()
  clock += pace
  render()
end

render()
