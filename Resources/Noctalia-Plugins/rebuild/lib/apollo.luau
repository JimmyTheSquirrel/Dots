--!nonstrict
-- Apollo's page: the USB stick that's plugged in here, the PC that's booted from one,
-- and putting Apollo on a drive. It's a machine's page like the others (panel.luau draws
-- its name, its figure and the list down its side); this is what's in it.
--
-- The PC and how well it answers come from the service's "link" and "pc" state, new once
-- a second while this page is open. Putting Apollo on a drive is a job like a build: it
-- goes on with the panel shut, and the page picks it up wherever it is.
--
-- `P` is what it borrows from panel.luau: the way to run things, and the bits of a page
-- the other machines have too.

local F = require("./fmt.luau")
local M = require("./model.luau")
local U = require("./ui.luau")
local CFG = require("../config.luau")
local kids = F.kids

local A = {}

local TONE = { good = U.good, warn = U.warn, bad = U.bad, dim = function() return U.DIM end }

-- ── small things ────────────────────────────────────────────────────────────
local function ms(v: number?): string
  return not v and "" or v < 10 and string.format("%.1f ms", v) or `{math.floor(v + 0.5)} ms`
end

local function via(path: string?): string
  local relay = string.match(path or "", "^relay (.+)$")
  return path == "direct" and "Direct" or relay and `Through a relay, {relay}` or ""
end

local function port(speed: number?): string
  if not speed or speed <= 0 then
    return ""
  end
  return speed >= 5000 and "USB 3" or "USB 2, a slow port"
end

local function network(pc): string
  if pc.net == "wifi" then
    return `Wi-Fi{pc.ssid ~= "" and ` {pc.ssid}` or ""}{pc.signal and `, {pc.signal}% signal` or ""}`
  elseif pc.net == "wired" then
    return pc.speed and (pc.speed >= 1000 and `Cable, {pc.speed / 1000} Gbit` or `Cable, {pc.speed} Mbit`) or "Cable"
  end
  return ""
end

-- Words and values in two columns. Short ones only: noctalia measures a value that
-- wraps in here as one line, and what's under it is drawn over it.
local function two(rows)
  local left, right, n = {}, {}, 0
  for _, r in ipairs(rows) do
    if r[2] and r[2] ~= "" then
      n += 1
      table.insert(n % 2 == 1 and left or right, r)
    end
  end
  return ui.row({ gap = 24, align = "start" }, {
    ui.column({ width = 292 }, { U.facts(left, { key = 86 }) }), ui.column({ width = 292 }, { U.facts(right, { key = 92 }) }) })
end

local function plugged(h)
  return F.find(h.drives, function(d)
    return d.apollo
  end)
end

-- The PC, from the page's own watch when that has it, else from the last look.
local function thePc(h, P)
  local link = P.link()
  local on = h.online
  if link then
    on = link.online
  end
  return on and (P.pc() or h.pc) or nil, on, link
end

-- ── the strip under its name ────────────────────────────────────────────────
function A.facts(h, P)
  local pc, on, link = thePc(h, P)
  if on then
    return kids(
      { "Booted on", pc and pc.name or "a PC" },
      pc and { "Up", F.about(pc.uptime) },
      link and { "Connection", link.word, (TONE[link.tone] or TONE.dim)() },
      link and { "Answers in", ms(link.avg) },
      { "Address", link and link.ip or h.ip }
    )
  end
  local j = P.jobIs(h) and P.job()
  if j and j.running and j.verb == "stick" and j.drive then -- what was on it is on its way out
    return { { "Drive", j.drive.name }, { "Size", F.space(j.drive.size) }, { "Port", port(j.drive.speed) }, { "Plugged in at", j.drive.dev } }
  end
  local d, w = plugged(h), h.written
  if d then
    local ours = w and w.drive == d.id
    local behind = ours and w.waiting and #w.waiting
    return {
      { "Plugged in", d.name },
      { "Size", F.space(d.size) },
      { "Version on it", ours and F.short(w.rev) or "" },
      { "Written", ours and F.ago(w.t) or "" },
      { "Since then", behind and (behind == 0 and "nothing new" or F.plural(behind, "commit")) or "" },
    }
  end
  return kids(
    { "Apollo", "not plugged in, not booted" },
    w and { "Last written", F.ago(w.t) },
    w and { "Version on it", F.short(w.rev) }
  )
end

-- ── how well the PC answers ─────────────────────────────────────────────────
local TALL = 44

local function trace(link)
  local top = 30 -- so a good line's bars stay low, whatever its worst is
  for _, v in ipairs(link.trace) do
    top = math.max(top, v)
  end
  local bars = {}
  for i = 1, 60 do
    local v = link.trace[#link.trace - 60 + i]
    local lost = v == -1
    table.insert(bars, ui.box({
      width = 7, radius = 2,
      height = not v and 3 or lost and TALL or math.max(4, math.floor(TALL * math.sqrt(v / top))),
      fill = not v and "on_surface/0.1" or lost and U.a(U.bad(), 0.75) or v > 150 and U.a(U.warn(), 0.8) or "on_surface/0.6",
    }))
  end
  return ui.row({ key = "trace", height = TALL, align = "end", justify = "space_between" }, bars)
end

local function linkCard(link)
  local ink = (TONE[link.tone] or TONE.dim)()
  local how = via(link.path)
  return U.card({
    ui.row({ gap = 10, align = "center" }, kids(
      U.dot(ink, 9),
      U.bold(link.word, { color = ink, grow = 1 }),
      how ~= "" and U.text(how, { size = 14, color = U.DIM })
    )),
    trace(link),
    ui.row({ gap = 34 }, kids(
      U.small(`Now {link.now and ms(link.now) or "no answer"}`),
      link.avg and U.small(`Average {ms(link.avg)}`),
      link.worst and U.small(`Slowest {ms(link.worst)}`),
      U.small(link.lost == 0 and "None lost" or `{link.lost} of {link.of} lost`, link.lost > 0 and U.warn() or nil),
      U.grow(),
      U.small("Last minute")
    )),
  }, { gap = 12, key = "link" })
end

local function diskRows(pc)
  local out = {}
  for _, d in ipairs(pc.disks or {}) do
    if #out > 0 then
      table.insert(out, U.rule())
    end
    table.insert(out, ui.row({ gap = 12, align = "center", paddingV = 3 }, {
      U.text(d.dev, { size = 13, mono = true, color = U.DIM, width = 116 }),
      U.text(d.name ~= "" and d.name or "Disk", { grow = 1, lines = 2 }),
      U.text(F.space(d.size), { width = 72 }),
      U.text(F.title(d.open and `{d.holds}, open` or d.holds), { color = d.holds == "empty" and U.DIM or nil, width = 130, lines = 2 }),
    }))
  end
  if #out == 0 then
    table.insert(out, U.text("No disks found in it", { color = U.warn() }))
  end
  return out
end

local BOOT = {
  { "To boot it", "Secure Boot off, then pick the USB drive with F8, F11 or F12" },
  { "To get here", "It joins by itself on a cable or the house Wi-Fi" },
}

local function pcTab(h, P)
  local pc, on, link = thePc(h, P)
  if not on then
    return { U.card({ U.head("No PC is booted from it", "device-desktop"), U.facts(BOOT) }, { gap = 12 }) }
  end
  local out = kids(link and linkCard(link))
  if not pc then
    table.insert(out, U.card({ ui.row({ gap = 12, align = "center" }, { U.live(), U.text("Asking it what it is") }) }))
    return out
  end
  if not pc.secrets then
    table.insert(out, U.say("lock", U.warn(), "Its secrets didn't open", "No key on the stick fits them, so it isn't signed in to anything."))
  end
  if (pc.unsaved or 0) > 0 then
    table.insert(out, U.say("alert-triangle", U.warn(), `{F.plural(pc.unsaved, "changed file")} in its Dots`, "Gone when it shuts down, unless pushed."))
  end
  local body = {
    U.facts({ { "Processor", pc.cpu .. (pc.threads and `, {F.plural(pc.threads, "thread")}` or "") }, { "Graphics", pc.gpu }, { "Network", network(pc) } },
      { key = 86 }),
    two({
      { "Memory", F.mem(pc.mem, pc.mem_all) },
      { "Battery", pc.battery and `{pc.battery}%{pc.charging and ", plugged in" or ""}` or "" },
      { "Runs at", pc.temp and `{pc.temp}°C` or "" },
    }),
    U.sub("Its disks"),
  }
  F.extend(body, diskRows(pc))
  table.insert(out, P.pane("pc", U.head(pc.name, pc.laptop and "device-laptop" or "device-desktop"), body))
  return out
end

-- ── installing a machine onto it ────────────────────────────────────────────
local function installTab(h, P)
  local pc, on = thePc(h, P)
  local body = { U.head(on and `Onto the {pc and pc.name or "PC"}` or "Boot a PC from it first", "device-desktop") }
  if pc then
    F.extend(body, diskRows(pc))
  elseif not on then
    table.insert(body, U.facts(BOOT))
  end
  table.insert(body, U.row({
    U.btn("Open the installer", "terminal-2", function()
      noctalia.runInTerminal(CFG.tui)
      P.close()
    end, { main = on }),
    U.text("Wipes that machine's disks", { size = 14, color = U.warn() }),
  }, { gap = 14 }))
  return { U.card(body, { gap = 12 }) }
end

-- ── putting Apollo on a drive: where it is ──────────────────────────────────
-- Stages across the card, a line between them.
local function track(j)
  local wipe = j.args and j.args[1] == "wipe"
  local at = {}
  for _, s in ipairs(j.steps or {}) do
    at[s.name == "ready" and (wipe and "erase" or "open") or s.name] = s.state
  end
  local list = { { "build", "Build" }, { "look", "Check the drive" }, wipe and { "erase", "Erase it" } or { "open", "Open it" },
    { "copy", "Copy" }, { "start", "Boot menu" }, { "finish", "Finish writing" } }
  -- a step that was over before it could be seen (nothing to copy, say) is done once a later one has begun
  local last = 0
  for i, s in ipairs(list) do
    last = at[s[1]] and i or last
  end
  local cells = {}
  for i, s in ipairs(list) do
    local state = i < last and at[s[1]] ~= "failed" and "done" or at[s[1]]
    local on, bad = state == "running", state == "failed"
    local line = function(first, yes)
      return ui.box({ height = 2, flexGrow = 1, fill = first and "on_surface/0" or yes and "on_surface/0.6" or "on_surface/0.14" })
    end
    table.insert(cells, ui.column({ key = "s-" .. s[1], width = 100, gap = 6, align = "stretch" }, {
      ui.row({ gap = 5, height = 20, align = "center" }, {
        line(i == 1, i <= last),
        ui.row({ width = 18, align = "center", justify = "center" }, {
          state == "done" and U.glyph("check", 17, U.good()) or bad and U.glyph("x", 17, U.bad())
            or U.dot(on and U.TEXT or U.a(U.DIM, 0.35), on and 11 or 8),
        }),
        line(i == #list, i < last),
      }),
      ui.row({ justify = "center" }, { U.text(s[2], { size = 13, color = on and U.TEXT or bad and U.bad() or U.DIM, weight = on and "semibold" or nil }) }),
    }))
  end
  return U.card({ ui.row({ gap = 0 }, cells) }, { padH = 10, padV = 13, key = "track" })
end

local function driveName(j): string
  local d = j.drive or {}
  return d.name and `{d.name}, {F.space(d.size)}` or ""
end

local function writing(j, P)
  local p = j.progress or {}
  local phase, b = p.phase, p.bytes or {}
  local how = {}
  if phase == "copy" then
    if b[2] then
      table.insert(how, `{F.bytes(b[1])} of {F.bytes(b[2])}`)
    end
    if (p.rate or 0) > 1e5 then
      table.insert(how, `{F.bytes(p.rate)} a second`)
    end
    if p.left and p.left > 5 then
      table.insert(how, `about {F.about(p.left)} left`)
    end
  elseif phase == "finish" and (p.unwritten or 0) > 1e6 then
    table.insert(how, `{F.bytes(p.unwritten)} still to reach the drive`)
  end
  local word = M.stickStep(phase)
  local safe = phase == nil or phase == "" or phase == "look"
  return { track(j), P.pane("write", ui.row({ gap = 16, align = "center" }, kids(
    p.frac and U.text(F.pct(p.frac), { size = 42, weight = "semibold" }) or U.live(),
    ui.column({ gap = 1, flexGrow = 1 }, kids(
      U.bold(word, { size = 16 }),
      #how > 0 and U.text(table.concat(how, ", "), { size = 14, color = U.DIM, lines = 2 })
    )),
    safe and P.stopBtn(j) or U.text("Keep it plugged in", { color = U.warn() })
  )), kids(
    p.frac and ui.row({ height = 6, radius = 3, fill = "on_surface/0.12" }, {
      ui.box({ width = math.max(6, math.floor(590 * p.frac)), height = 6, radius = 3, fill = "on_surface/0.85" }) }),
    p.frac and ui.box({ height = 4 }),
    U.facts({ { "Drive", driveName(j) }, { "So far", p.elapsed and F.clock(F.now() - j.t) or "" }, { "Usually", j.usual and F.about(j.usual) or "" } }),
    #(j.lines or {}) > 0 and U.sub("Log"),
    #(j.lines or {}) > 0 and U.log(j.lines, 7)
  )) }
end

local function ended(j, P)
  local fin = j.fin or {}
  local again = U.btn("Try again", "refresh", function()
    P.dismiss()
    P.run("stick", table.unpack(j.args))
  end, { main = true })
  local close = function(o)
    return U.btn("Done", nil, P.dismiss, o)
  end
  if fin.ok then
    return { track(j), U.card({
      U.head("Apollo is on it, and you can unplug it", "circle-check", close({ size = "sm" })),
      U.facts({ { "Drive", driveName(j) }, { "Version", F.short(fin.rev) }, { "Copied", (fin.bytes or 0) > 0 and F.bytes(fin.bytes) or "nothing new" },
        { "Took", F.about(fin.took) }, BOOT[1] }),
    }, { gap = 14 }) }
  end
  local body = {}
  for _, e in ipairs(fin.errors or {}) do
    table.insert(body, U.text(e, { size = 13, mono = true, lines = 10, color = U.bad(), weight = "normal" }))
  end
  if fin.next and fin.next ~= "" then
    table.insert(body, U.text(F.title(fin.next), { lines = 3 }))
  end
  local tail = #(fin.tail or {}) > 0 and fin.tail or not fin.stopped and j.lines or {}
  if #tail > 0 then
    table.insert(body, U.log(tail, 12))
  end
  return kids(#(j.steps or {}) > 0 and track(j), P.pane("wrote",
    U.head(P.broke(fin) or F.title(fin.title or "It didn't finish"), fin.stopped and "player-stop" or "alert-triangle"), body, U.row({ again, close() })))
end

-- Its two parts, by the names they have in the file manager: a bar each, filled
-- as far as it's full. No bar while that isn't known.
local BAR = 590

local function parts(d, used: number?)
  local function one(name: string, size: number, full: number?, what: string)
    return ui.column({ gap = 6, key = "part-" .. name }, kids(
      ui.row({ gap = 10 }, { U.bold(name, { grow = 1 }),
        U.text(full and `{F.space(full)} used of {F.space(size)}` or `{F.space(size)}{what}`, { color = U.DIM }) }),
      full and ui.row({ height = 6, radius = 3, fill = "on_surface/0.12" }, {
        ui.box({ width = math.max(6, math.floor(BAR * math.min(1, full / size))), height = 6, radius = 3, fill = "on_surface/0.75" }) })
    ))
  end
  if d.apollo then
    local s = d.storage
    return kids(one("Apollo - System", d.system, used, ""),
      s and one("Apollo - Storage", s.size, s.used, " for your files")
        or U.facts({ { "Apollo - Storage", "none until it's wiped", U.warn() } }, { key = 150 }))
  elseif d.leaves and d.leaves > 0 and (d.needs or 0) == 0 then
    return { U.sub("With Apollo on it"), one("Apollo - System", d.takes, nil, ""), one("Apollo - Storage", d.leaves, nil, " for your files") }
  end
  return {}
end

-- ── the drives plugged in, and what can be done with them ───────────────────
local function driveCard(d, h, P, alone: boolean, twin: boolean)
  local w = h.written
  local ours = d.apollo and w and w.drive == d.id
  local small = (d.needs or 0) > 0
  local off = P.busy() or twin
  local function put(how: string)
    return function()
      P.run("stick", how, d.id)
    end
  end
  local holds = table.concat(d.holds or {}, ", ")
  local body = kids(
    U.head(d.name, "usb", U.text(d.dev, { size = 13, mono = true, color = U.DIM })),
    U.facts({
      { "Size", F.space(d.size) },
      { "On it", d.apollo and (ours and `Apollo {F.short(w.rev)}, written {F.ago(w.t)}` or "Apollo") or holds ~= "" and holds or "nothing that can be read" },
      { "Port", port(d.speed), (d.speed or 0) > 0 and d.speed < 5000 and U.warn() or nil },
      { "Usually takes", d.apollo and h.usual and F.about(h.usual) or "" },
    }, { key = 104 })
  )
  F.extend(body, parts(d, ours and w.used or nil))
  table.insert(body, U.row(kids(
    d.apollo and U.btn("Update Apollo", "download", put("update"), { main = true, off = off, key = "b-up-" .. d.dev }),
    U.btn(d.apollo and "Wipe and start again" or "Put Apollo on it", d.apollo and "eraser" or "download", put("wipe"),
      { main = not d.apollo and alone, off = off or small, key = "b-wipe-" .. d.dev }),
    small and U.text(`Too small, Apollo needs {F.space(d.needs)}`, { size = 14, color = U.warn() })
      or U.text(d.apollo and d.storage and "Wiping erases Storage too" or "Wipes it, after asking", { size = 14, color = U.warn() })
  ), { gap = 12 }))
  return U.card(body, { gap = 12, key = "drive-" .. d.dev })
end

local function stickTab(h, P)
  local j = P.job()
  if P.jobIs(h) and j.verb == "stick" then
    if j.ask then
      return { track(j), P.askCard() }
    elseif not j.running then
      return ended(j, P)
    elseif (j.progress or {}).kind == "stick" then
      return writing(j, P)
    end
    return F.extend({ track(j) }, P.building(h))
  end
  if not noctalia.commandExists("apollo-install") then
    return { U.card({ U.text("The Apollo commands are only on Sisyphus", { color = U.MUTED }) }) }
  end
  local list, out, sticks = h.drives or {}, {}, 0
  for _, d in ipairs(list) do
    sticks += d.apollo and 1 or 0
  end
  if #list == 0 then
    return { U.card({ U.head("No USB drive is plugged in", "usb"), U.text("One shows up here by itself", { color = U.DIM }) }) }
  end
  if sticks > 1 then
    table.insert(out, U.say("alert-triangle", U.warn(), "Two sticks have Apollo on them", "They can't be told apart while it writes. Unplug one."))
  end
  for _, d in ipairs(list) do
    table.insert(out, driveCard(d, h, P, #list == 1, sticks > 1))
  end
  local new = h.written and h.written.waiting or {}
  if #list == 1 and sticks == 1 and #new > 0 and h.written.drive == list[1].id then
    table.insert(out, P.pane("since", U.bold("New since it was written"), { U.commits(new) }))
  end
  return #list > 2 and { P.pane("drives", nil, out) } or out
end

-- ── the page ────────────────────────────────────────────────────────────────
function A.tabs(_h)
  return { { "job", "usb", "USB stick" }, { "pc", "device-desktop", "Connected PC" }, { "install", "download", "Install a machine" },
    { "ssh", "terminal-2", "Terminal on it" }, { "past", "history", "History" } }
end

function A.details(tab: string, h, P)
  if tab == "pc" then
    return pcTab(h, P)
  elseif tab == "install" then
    return installTab(h, P)
  end
  return stickTab(h, P)
end

-- The question before a drive is erased: what's on it, and the word to type.
function A.word(ask, sending: boolean, field, foot)
  local d = ask.drive or {}
  local rows = {}
  local n = #(ask.found or {})
  for i = n, math.max(1, n - 5), -1 do -- they come smallest first
    local f = ask.found[i]
    table.insert(rows, ui.row({ gap = 12 }, { U.text(f[1], { size = 14, color = U.DIM, width = 64, align = "end" }), U.text(f[2] or "", { size = 14, grow = 1 }) }))
  end
  if n > 6 then
    table.insert(rows, U.small(`and {n - 6} more`))
  end
  return U.card(kids(
    U.head(`Erase everything on the {d.name or "drive"}?`, "alert-triangle", U.text(`{F.space(d.size)}, {d.dev or ""}`, { size = 14, color = U.DIM })),
    n == 0 and U.text("Nothing on it can be read", { color = U.MUTED }) or ui.column({ gap = 3 }, rows),
    d.leaves and U.facts({ { "Apollo - System", F.space(d.takes) }, { "Apollo - Storage", `{F.space(d.leaves)} for your files` } }, { key = 150 }),
    U.text(`Type {ask.word} to go ahead`),
    field, foot
  ), { key = "ask", gap = 13, border = U.a(U.bad(), 0.6) })
end

return A
