--!nonstrict
-- The panel's building blocks: type, buttons, cards, lists.
--
-- Surfaces are thin films of the theme's own light colour over noctalia's glass
-- (shell.panel.transparency_mode, set in Modules/Desktop/noctalia.nix), so the
-- blurred wallpaper comes through everywhere and the panel follows whatever
-- palette skwd makes from it. Green, amber and red are fixed: a pywal palette
-- has no green or amber, and they mean something here.

local F = require("./fmt.luau")
local kids = F.kids

local U = {}

U.TEXT = "on_surface"
U.MUTED = "on_surface_variant"
U.DIM = "on_surface_variant/0.74"
U.LINE = "on_surface/0.11"
U.FILM = "on_surface/0.045"
U.FONT = "42dot Sans" -- noctalia.nix installs both, and it's the shell's own font
U.HEAD = "Anurati"
U.MONO = "monospace"

function U.good(): string
  return noctalia.isDarkMode() and "#8ec07c" or "#3b7a46"
end

function U.warn(): string
  return noctalia.isDarkMode() and "#f2c46d" or "#94650d"
end

function U.bad(): string
  return noctalia.isDarkMode() and "#f08da1" or "#b3364d"
end

-- ── settling a tree before it's drawn ───────────────────────────────────────
-- noctalia reuses a node for whatever takes its place in the next tree, and keeps
-- every prop that tree leaves out. Since 5.6 fills, borders and gaps go back by
-- themselves; what's here doesn't: how see-through a thing is, how it grows, where
-- it's moved to (the figures' pieces, lib/stars.luau), a label's limits, a
-- button's look. So each node that leaves one out gets noctalia's own default for
-- it written in. `visible` isn't used here and is left alone: a glyph hides
-- itself when its name doesn't resolve.
local DEFAULTS = {
  box = { translateX = 0, translateY = 0, rotation = 0, scaleX = 1 },
  image = { translateX = 0, translateY = 0, rotation = 0 },
  button = { variant = "default", enabled = true, selected = false },
  -- lib/render/scene/text_node.h: no line limit, no width limit, start-aligned
  label = { maxLines = 0, maxWidth = 0, textAlign = "start" },
}
local GROW = { spacer = 1 } -- the rest: 0

function U.settle(node)
  if type(node) ~= "table" then
    return node
  end
  local p = node.props
  if p then
    if p.opacity == nil then
      p.opacity = 1
    end
    if p.flexGrow == nil then
      p.flexGrow = GROW[node.type] or 0
    end
    local d = DEFAULTS[node.type]
    if d then
      for k, v in pairs(d) do
        if p[k] == nil then
          p[k] = v
        end
      end
    end
  end
  for _, c in ipairs(node.children or {}) do
    U.settle(c)
  end
  return node
end

-- A colour at some alpha: "primary" → "primary/0.16", "#8ec07c" → "#8ec07c29".
function U.a(color: string, alpha: number): string
  if string.sub(color, 1, 1) == "#" then
    return string.sub(color, 1, 7) .. string.format("%02x", math.floor(math.clamp(alpha, 0, 1) * 255 + 0.5))
  end
  local base = string.match(color, "^([^/]+)") or color
  return `{base}/{alpha}`
end

-- ── what the pointer is over ────────────────────────────────────────────────
-- noctalia has no hover look for a row, so the panel keeps the key of the one
-- under the pointer and draws again when it changes. panel.luau sets redraw.
U.redraw = nil
local over = nil

function U.over(key: string): boolean
  return over == key
end

function U.unhover()
  over = nil
end

local function hover(key: string)
  return function(state)
    if state == "true" then
      over = key
    elseif over == key then
      over = nil
    else
      return
    end
    if U.redraw then
      U.redraw()
    end
  end
end
U.hover = hover

-- ── text ────────────────────────────────────────────────────────────────────
function U.text(text, o)
  o = o or {}
  local label = ui.label({
    key = o.key,
    text = tostring(text or ""),
    fontSize = o.size or 15,
    color = o.color or U.TEXT,
    fontWeight = o.weight or "medium",
    maxLines = o.lines,
    maxWidth = o.maxWidth,
    fontFamily = o.font or (o.mono and U.MONO) or U.FONT,
    flexGrow = o.width and 1 or o.grow,
    textAlign = o.align,
  })
  if o.width then
    -- A label's own `width` doesn't hold: noctalia measures a label at its
    -- text's width whatever it says, so "columns" of them came out ragged. A
    -- row's width does hold, and the label grows into it, wrapping there.
    return ui.row({ width = o.width, align = "center" }, { label })
  end
  return label
end

function U.small(text, color, o)
  o = o or {}
  o.size = o.size or 13
  o.color = color or U.DIM
  return U.text(text, o)
end

function U.bold(text, o)
  o = o or {}
  o.weight = "semibold"
  return U.text(text, o)
end

-- A machine's name: Anurati, spaced out. It has capitals only.
function U.name(name: string, size: number, color: string?)
  local letters = {}
  for c in string.gmatch(string.upper(name), ".") do
    table.insert(letters, c)
  end
  return U.text(table.concat(letters, " "), { size = size, font = U.HEAD, weight = "normal", color = color })
end

function U.glyph(name: string, size: number?, color: string?)
  return ui.glyph({ name = name, size = size or 17, color = color or U.DIM })
end

function U.dot(color, size)
  size = size or 8
  return ui.box({ width = size, height = size, radius = size / 2, fill = color })
end

-- Something is happening here: a white point with a glow, as in the figures.
function U.live(color)
  return ui.row({ width = 16, align = "center", justify = "center" }, {
    ui.box({ width = 8, height = 8, radius = 4, fill = color or U.TEXT }),
  })
end

function U.grow()
  return ui.spacer({ flexGrow = 1 })
end

function U.rule()
  return ui.box({ height = 1, fill = U.LINE })
end

-- ── buttons: a pill with a border, the main one filled ──────────────────────
-- Rows rather than ui.button, which can't take this shape or these colours.
-- They're still tabbed to, and Enter or Space presses them.
-- o: main · bad (red words) · size "sm" · off · key · wide
function U.btn(text: string?, glyph: string?, onClick, o)
  o = o or {}
  local sm = o.size == "sm"
  local key = o.key or `b-{text or glyph}`
  local on = not o.off and U.over(key)
  local ink = o.main and "surface" or o.bad and U.bad() or U.TEXT
  local fill
  if o.main then
    fill = o.off and "on_surface/0.22" or on and "on_surface" or "on_surface/0.92"
  else
    fill = on and "on_surface/0.12" or "on_surface/0.04"
  end
  return ui.row({
    key = key,
    height = sm and 34 or 40,
    radius = sm and 17 or 20,
    paddingH = text and (sm and 14 or 18) or 0,
    width = not text and (sm and 34 or 40) or nil,
    gap = 9,
    align = "center",
    justify = "center",
    fill = fill,
    border = not o.main and (on and "on_surface/0.42" or o.off and "on_surface/0.1" or "on_surface/0.24") or nil,
    borderWidth = not o.main and 1 or nil,
    tooltip = o.tooltip,
    flexGrow = o.wide and 1 or nil,
    onClick = not o.off and onClick or nil,
    onHover = not o.off and hover(key) or nil,
  }, kids(
    glyph and ui.glyph({ name = glyph, size = sm and 15 or 17, color = o.off and U.a(ink, 0.45) or ink }),
    text and U.text(text, { size = sm and 14 or 15, color = o.off and U.a(ink, 0.45) or ink, weight = o.main and "semibold" or "medium" })
  ))
end

-- A bare glyph to press: close, look again.
function U.tap(glyph: string, onClick, o)
  o = o or {}
  local key = o.key or `t-{glyph}`
  local on = U.over(key)
  return ui.row({
    key = key,
    width = o.box or 36,
    height = o.box or 36,
    radius = (o.box or 36) / 2,
    align = "center",
    justify = "center",
    fill = on and "on_surface/0.12" or nil,
    tooltip = o.tooltip,
    onClick = onClick,
    onHover = hover(key),
  }, { ui.glyph({ name = glyph, size = o.size or 18, color = on and U.TEXT or U.MUTED }) })
end

function U.switch(on: boolean, onClick, o)
  o = o or {}
  local key = o.key or "switch"
  local hot = not o.off and U.over(key)
  return ui.row({
    key = key,
    width = 42,
    height = 24,
    radius = 12,
    paddingH = 3,
    align = "center",
    justify = on and "end" or "start",
    fill = on and U.a("on_surface", o.off and 0.4 or hot and 1 or 0.9) or (hot and "on_surface/0.26" or "on_surface/0.16"),
    onClick = not o.off and onClick or nil,
    onHover = not o.off and hover(key) or nil,
  }, { ui.box({ width = 18, height = 18, radius = 9, fill = on and "surface" or U.DIM }) })
end

-- A row of pills, one picked. items: { value, words, color? }
function U.pick(id: string, items, picked: string, onPick, o)
  o = o or {}
  local out = {}
  for _, it in ipairs(items) do
    local key, sel = `{id}-{it[1]}`, picked == it[1]
    local on = not o.off and U.over(key)
    local fill = sel and (o.solid and "on_surface/0.92" or "on_surface/0.15") or on and "on_surface/0.08" or nil
    table.insert(out, ui.row({
      key = key,
      height = o.solid and 34 or 30,
      radius = 17,
      paddingH = 13,
      align = "center",
      justify = "center",
      flexGrow = o.fill and 1 or nil,
      fill = fill,
      border = sel and "on_surface/0.4" or "on_surface/0.18",
      borderWidth = 1,
      onClick = not o.off and function()
        onPick(it[1])
      end or nil,
      onHover = not o.off and hover(key) or nil,
    }, {
      U.text(it[2], { size = 14, weight = sel and "semibold" or "medium",
        color = sel and o.solid and "surface" or it[3] or (sel and U.TEXT or U.MUTED) }),
    }))
  end
  return ui.row({ gap = 8, align = "center" }, out)
end

-- ── cards ───────────────────────────────────────────────────────────────────
function U.card(children, o)
  o = o or {}
  return ui.column({
    key = o.key,
    fill = o.fill or U.FILM,
    radius = 14,
    border = o.border or U.LINE,
    borderWidth = 1,
    paddingH = o.padH or 18,
    paddingV = o.padV or 15,
    gap = o.gap or 10,
    flexGrow = o.grow,
    width = o.width,
    onClick = o.onClick,
    onHover = o.onHover,
  }, children)
end

-- A card's heading, with something on the right of it.
function U.head(text: string, glyph: string?, right)
  return ui.row({ gap = 9, align = "center" }, kids(
    glyph and U.glyph(glyph, 18),
    U.bold(text, { grow = 1, lines = 3 }),
    right
  ))
end

-- What goes under a line inside a card.
function U.sub(text: string)
  return ui.column({ gap = 10 }, { U.rule(), U.bold(text) })
end

-- The strip of facts under a machine's name: a small word over each value.
function U.strip(facts, o)
  o = o or {}
  local out = {}
  for _, f in ipairs(facts) do
    if f[2] and f[2] ~= "" then
      table.insert(out, ui.column({ gap = 1 }, {
        U.small(f[1]),
        U.bold(f[2], { size = 15.5, color = f[3] }),
      }))
    end
  end
  return ui.row({
    fill = U.FILM, radius = 14, border = U.LINE, borderWidth = 1, paddingH = 18, paddingV = 11,
    justify = o.start and "start" or "space_between", gap = o.start and 80 or 12,
  }, out)
end

-- word → value rows. wide: a line under each, the value on the right.
function U.facts(rows, o)
  o = o or {}
  local out = {}
  for _, r in ipairs(rows) do
    if r[2] and r[2] ~= "" then
      if o.wide and #out > 0 then
        table.insert(out, U.rule())
      end
      table.insert(out, ui.row({ gap = 12, align = "start", paddingV = o.wide and 7 or 1 }, {
        U.text(r[1], { size = o.size or 15, color = U.DIM, width = not o.wide and (o.key or 96) or nil, grow = o.wide and 1 or nil }),
        U.text(r[2], { size = o.size or 15, color = r[3], grow = not o.wide and 1 or nil, lines = 4 }),
      }))
    end
  end
  return ui.column({ gap = o.wide and 0 or 3 }, out)
end

-- A line in a box, for something to know or that went wrong.
function U.say(glyph: string, color: string, title: string, text: string?, right)
  return ui.row({
    fill = U.a(color, 0.09), border = U.a(color, 0.38), borderWidth = 1, radius = 14, paddingH = 16, paddingV = 11,
    gap = 12, align = "center",
  }, kids(
    U.glyph(glyph, 18, color),
    ui.column({ gap = 2, flexGrow = 1 }, kids(
      U.bold(title, { color = color, lines = 4 }),
      text and text ~= "" and U.text(text, { size = 14, lines = 5 })
    )),
    right
  ))
end

function U.row(children, o)
  o = o or {}
  return ui.row({ gap = o.gap or 10, align = o.align or "center", key = o.key }, children)
end

-- Lay chips out in rows, since a plugin's rows can't wrap: each item comes with
-- a guess at its width, and a row is closed before it would pass `budget`.
function U.flow(items, widths, budget, gap)
  gap = gap or 6
  local rows, row, used = {}, {}, 0
  for i, item in ipairs(items) do
    local w = widths[i] or 0
    if #row > 0 and used + gap + w > budget then
      table.insert(rows, ui.row({ gap = gap }, row))
      row, used = {}, 0
    end
    used += (#row > 0 and gap or 0) + w
    table.insert(row, item)
  end
  if #row > 0 then
    table.insert(rows, ui.row({ gap = gap }, row))
  end
  return ui.column({ gap = gap }, rows)
end

-- The last n lines a program printed.
function U.log(lines, n)
  local out = {}
  n = n or 8
  for i = math.max(1, #lines - n + 1), #lines do
    table.insert(out, U.text(lines[i], { key = `l{i}`, size = 12, mono = true, color = U.DIM, lines = 1, weight = "normal" }))
  end
  return ui.column({ gap = 3 }, out)
end

-- [commit] what it says
function U.commits(list, max)
  local out = {}
  max = max or 60
  for i, c in ipairs(list or {}) do
    if i > max then
      table.insert(out, U.small(`and {#list - max} more`))
      break
    end
    table.insert(out, ui.row({ key = `c{i}`, gap = 13, align = "center", paddingV = 4 }, {
      U.text(F.short(c[1]), { size = 12.5, mono = true, color = U.DIM, weight = "normal" }),
      U.text(c[2] or "", { grow = 1, lines = 2 }),
    }))
  end
  return ui.column({ gap = 1 }, out)
end

-- ── what a build changes ────────────────────────────────────────────────────
-- Green for what goes up or arrives, red for what goes down or away; a rebuild
-- of the same version is neither.
function U.kindColor(k)
  if k == "U" or k == "A" then
    return U.good()
  elseif k == "D" or k == "R" then
    return U.bad()
  end
  return U.MUTED
end

function U.changes(rows)
  local out = {}
  for i, r in ipairs(rows) do
    if i > 1 then
      table.insert(out, U.rule())
    end
    table.insert(out, ui.row({ key = `d{i}`, gap = 12, paddingV = 6, align = "center" }, kids(
      U.text(r.name, { grow = 1, lines = 2 }),
      r.note and r.note ~= "" and U.small(r.note, U.warn(), { width = 130, lines = 2 }),
      U.text(r.old, { color = U.DIM, width = 150, lines = 2 }),
      U.text(r.new, { color = r.color, width = 150, lines = 2 })
    )))
  end
  return ui.column({ gap = 0 }, out)
end

return U
