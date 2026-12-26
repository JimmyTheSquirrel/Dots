--!nonstrict
-- The bar button. A hammer while everything is quiet; otherwise what's going on,
-- in a glyph and a word or two: the machine that needs a rebuild, a build's
-- percentage, a lock when a job wants a password, an eye when a build waits to be
-- read. Never a bare number: the count of commits it used to show said nothing
-- about what it counted. Click opens the window, right-click looks at every
-- machine again.

local F = require("./lib/fmt.luau")
local M = require("./lib/model.luau")

local PANEL = "rock/rebuild:panel"
local DONE_FOR = 300 -- seconds a finished job's tick stays in the bar

local status = noctalia.state.get("status")
local job = noctalia.state.get("job")
local tick = 0

local function good()
  return noctalia.isDarkMode() and "#8ec07c" or "#3b7a46"
end

local function warn()
  return noctalia.isDarkMode() and "#f2c46d" or "#94650d"
end

local function show(glyph, text, color, tip)
  barWidget.setGlyph(glyph)
  barWidget.setText(text or "")
  -- "on_surface" in the default mode means: the colour the widget is configured with
  barWidget.setGlyphColor(color or "on_surface")
  barWidget.setColor(color or "on_surface")
  barWidget.setTooltip(tip)
end

local function render()
  local kind, host, text = M.headline(status, job)
  if kind == "done" and F.now() - (job.finT or 0) > DONE_FOR then
    kind, host, text = M.headline(status, nil) -- its tick has had its time: what else is there?
  end
  if kind == "ask" then
    show("lock", job.ask and job.ask.kind == "password" and "Password" or "Answer", warn(), `{text}: click to answer`)
  elseif kind == "build" then
    show(tick % 2 == 0 and "hammer" or "tool", `{host} {F.pct(M.progress(job))}`, "primary",
      `{text}. Nothing on {host} changes until you've read the changes.`)
  elseif kind == "activate" or kind == "running" then
    show(tick % 2 == 0 and "loader-2" or "loader", host ~= "" and host or nil, "primary", text)
  elseif kind == "review" then
    show("eye", host, warn(), `{text}: click to read them`)
  elseif kind == "failed" then
    show("alert-triangle", host ~= "" and host or nil, "error", text)
  elseif kind == "done" then
    show("circle-check", nil, good(), text)
  elseif kind == "kept" then
    show("eye", nil, warn(), text)
  elseif kind == "rebuild" then
    local n = #M.needing(status, "rebuild")
    show("hammer", n == 1 and host or `{n} machines`, warn(), text)
  else
    local err = noctalia.state.get("status_error")
    show("hammer", nil, nil, err and `system-rebuild: {err}` or (status and text or "system-rebuild"))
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
  -- A slow pulse while something runs; otherwise only the "done" tick expiring.
  tick += 1
  render()
end

noctalia.setUpdateInterval(1000)
render()
