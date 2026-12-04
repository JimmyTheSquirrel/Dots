--!nonstrict
-- The panel's building blocks. Every colour is a palette role, so the panel
-- follows the theme skwd/matugen sets, except good/warn: the palette has no
-- green or amber, and a diff without them reads wrong.

local F = require("./fmt.luau")
local kids = F.kids

local U = {}

U.MUTED = "on_surface_variant"
U.TEXT = "on_surface"
U.ACCENT = "primary"
U.BAD = "error"
U.LINE = "outline_variant"
U.MONO = "monospace"

function U.good(): string
  return noctalia.isDarkMode() and "#8ec07c" or "#3b7a46"
end

function U.warn(): string
  return noctalia.isDarkMode() and "#f2c46d" or "#94650d"
end

-- ── settling a tree before it's drawn ───────────────────────────────────────
-- noctalia keeps a prop that a later render leaves out (its reconciler's
-- "retain-absent-props" rule, src/scripting/ui/ui_tree_reconciler.cpp). So a
-- sidebar row whose fill goes from a highlight to nil KEEPS the highlight, and
-- an unkeyed row that shifts into a slot where a card used to be inherits the
-- card's fill, border and padding. Before every render, each node that leaves
-- one of those props out gets noctalia's own default for it written out — what
-- a fresh node starts with — so a reused node can't carry an old look.
-- (Labels and glyphs reset their own colour, size and weight, so they're left
-- alone. The test harness checks no retained prop is ever dropped.)
U.CLEAR = "#00000000"
local DEFAULTS = {
  row = { fill = U.CLEAR, radius = 0, gap = 0, align = "stretch", justify = "start", minWidth = 0, minHeight = 0 },
  scroll = { fill = U.CLEAR, radius = 0, gap = 0, align = "stretch", justify = "start" },
  box = { fill = U.CLEAR, radius = 0 },
  button = { variant = "default", enabled = true, selected = false },
  -- lib/render/scene/text_node.h: no line limit, no width limit, start-aligned
  label = { maxLines = 0, maxWidth = 0, textAlign = "start" },
}
DEFAULTS.column = DEFAULTS.row
local HAS_FRAME = { row = true, column = true, scroll = true, box = true }
-- On every node: opacity (the spinner steps it) and flexGrow, whose default is
-- the control's own: 1 for a spacer, 0 for the rest. `visible` isn't used here,
-- and is left alone: a glyph hides itself when its name doesn't resolve.
local GROW = { spacer = 1 }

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
    if HAS_FRAME[node.type] and p.border == nil then
      p.border, p.borderWidth = U.CLEAR, 0
    end
    if (node.type == "row" or node.type == "column" or node.type == "scroll")
      and p.padding == nil and p.paddingH == nil and p.paddingV == nil then
      p.padding = 0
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

-- ── text ────────────────────────────────────────────────────────────────────
function U.text(text, o)
  o = o or {}
  local label = ui.label({
    text = tostring(text or ""),
    fontSize = o.size or 13,
    color = o.color or U.TEXT,
    fontWeight = o.weight,
    maxLines = o.lines,
    maxWidth = o.maxWidth,
    fontFamily = o.mono and U.MONO or nil,
    flexGrow = o.width and 1 or o.grow,
    textAlign = o.align,
  })
  if o.width then
    -- A label's own `width` doesn't hold: noctalia measures a label at its
    -- text's width whatever it says, so "columns" of them came out ragged (the
    -- versions in the review, the keys on every card). A row's width does hold,
    -- and the label grows into it, wrapping or eliding there.
    return ui.row({ width = o.width, align = "center" }, { label })
  end
  return label
end

function U.small(text, color, o)
  o = o or {}
  o.size = o.size or 12
  o.color = color or U.MUTED
  return U.text(text, o)
end

function U.title(text, size)
  return U.text(text, { size = size or 15, weight = "bold" })
end

-- Keep a node at its natural width inside a column (columns stretch their children).
function U.hug(node, right)
  return ui.row({ align = "center", gap = 8 }, kids(node, ui.spacer({ flexGrow = 1 }), right))
end

-- ── shapes ──────────────────────────────────────────────────────────────────
function U.tile(glyph: string, tint: string?, size: number?)
  tint = tint or U.ACCENT
  size = size or 34
  return ui.row({
    width = size,
    height = size,
    radius = math.floor(size * 0.3),
    fill = U.a(tint, 0.16),
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = glyph, size = math.floor(size * 0.5), color = tint }) })
end

function U.dot(color, size)
  size = size or 8
  return ui.box({ width = size, height = size, radius = size / 2, fill = color })
end

function U.pill(text: string, color: string?, glyph: string?)
  color = color or U.MUTED
  return ui.row({ fill = U.a(color, 0.14), radius = 99, paddingH = 10, paddingV = 4, gap = 6, align = "center" }, {
    glyph and ui.glyph({ name = glyph, size = 12, color = color }) or U.dot(color, 7),
    U.text(text, { size = 12, color = color, weight = "medium" }),
  })
end

-- A small count badge for the sidebar.
function U.badge(text: string, color: string?)
  color = color or U.ACCENT
  return ui.row({ fill = U.a(color, 0.18), radius = 99, paddingH = 7, paddingV = 1, align = "center" }, {
    U.text(text, { size = 11, color = color, weight = "bold" }),
  })
end

function U.card(children, o)
  o = o or {}
  return ui.column({
    key = o.key,
    fill = o.fill or "surface_container",
    radius = 14,
    border = o.border or U.a(U.LINE, 0.6),
    borderWidth = 1,
    padding = o.padding or 16,
    gap = o.gap or 12,
    flexGrow = o.grow,
    width = o.width,
    onClick = o.onClick,
    onHover = o.onHover,
  }, children)
end

-- tile · title over a subtitle · something on the right
function U.cardHead(glyph, tint, title, sub, right)
  return ui.row({ gap = 12, align = "center" }, kids(
    U.tile(glyph, tint, 34),
    ui.column({ gap = 2, flexGrow = 1 }, kids(U.title(title, 14), sub and sub ~= "" and U.small(sub))),
    right
  ))
end

-- A page's header: a bigger tile, the page title, a line under it.
function U.pageHead(glyph, tint, title, sub, right)
  return ui.row({ gap = 14, align = "center" }, kids(
    U.tile(glyph, tint, 44),
    ui.column({ gap = 3, flexGrow = 1 }, kids(U.text(title, { size = 21, weight = "bold" }), sub and U.small(sub, nil, { size = 13 }))),
    right
  ))
end

function U.sectionTitle(title, sub)
  return ui.row({ gap = 10, align = "center" }, kids(
    U.text(title, { size = 14, weight = "bold" }),
    sub and U.small(sub),
    ui.spacer({ flexGrow = 1 })
  ))
end

-- ── buttons: always with a border, the main one filled ──────────────────────
-- variant: "primary" (filled) · "outline" · "destructive" · "ghost"
function U.btn(text: string?, glyph: string?, onClick, o)
  o = o or {}
  return ui.button({
    key = o.key,
    text = text,
    glyph = glyph,
    variant = o.variant or "outline",
    controlSize = o.size or "md",
    enabled = o.enabled ~= false,
    tooltip = o.tooltip,
    onClick = onClick,
    flexGrow = o.grow,
    width = o.width,
  })
end

function U.primary(text, glyph, onClick, o)
  o = o or {}
  o.variant = "primary"
  return U.btn(text, glyph, onClick, o)
end

-- A row of buttons on the right, with something (a note) on the left.
-- noctalia's rows never shrink a child: one that doesn't grow is measured at
-- its natural width, however long, and runs off the card. Only a growing child
-- is handed a width to wrap in (lib/ui/controls/flex.cpp). So the note grows
-- into what the buttons leave, and wraps there.
function U.buttons(list, left)
  local row = {}
  if left then
    left.props.flexGrow = 1
    table.insert(row, left)
  else
    table.insert(row, ui.spacer({ flexGrow = 1 }))
  end
  F.extend(row, list)
  return ui.row({ gap = 10, align = "center" }, row)
end

-- A line with a lock (or other) glyph in front: the "nothing changes until…" notes.
-- The text grows, so it wraps wherever the line is given a width.
function U.note(glyph, text, color)
  return ui.row({ gap = 7, align = "center" }, {
    ui.glyph({ name = glyph, size = 14, color = color or U.MUTED }),
    U.small(text, color, { lines = 5, grow = 1 }),
  })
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

-- ── numbers ─────────────────────────────────────────────────────────────────
function U.stat(label, value, sub, subColor, extra)
  return ui.column({
    fill = "surface_container_low",
    radius = 12,
    border = U.a(U.LINE, 0.5),
    borderWidth = 1,
    padding = 12,
    gap = 3,
    flexGrow = 1,
  }, kids(
    U.small(label, nil, { size = 11 }),
    U.text(value, { size = 17, weight = "bold", lines = 2 }),
    sub and sub ~= "" and U.small(sub, subColor, { lines = 3 }),
    extra
  ))
end

function U.stats(list)
  return ui.row({ gap = 10 }, list)
end

-- key → value rows
function U.kv(rows, keyWidth)
  local out = {}
  for _, r in ipairs(rows) do
    if r[2] and r[2] ~= "" then
      table.insert(out, ui.row({ gap = 12, align = "start" }, {
        U.small(r[1], nil, { width = keyWidth or 96 }),
        U.text(r[2], { size = 13, grow = 1, lines = 4, mono = r[3] }),
      }))
    end
  end
  return ui.column({ gap = 6 }, out)
end

function U.bar(frac, color, height)
  return ui.progress({
    progress = math.clamp(frac or 0, 0, 1),
    fill = color or U.ACCENT,
    track = U.a(U.LINE, 0.45),
    radius = 3,
    height = height or 6,
  })
end

-- An info / warning box: glyph · title over text · an optional button.
function U.callout(glyph, color, title, text, right)
  return ui.row({
    fill = U.a(color, 0.08),
    border = U.a(color, 0.38),
    borderWidth = 1,
    radius = 12,
    padding = 12,
    gap = 12,
    align = "center",
  }, kids(
    ui.glyph({ name = glyph, size = 18, color = color }),
    ui.column({ gap = 2, flexGrow = 1 }, kids(U.text(title, { size = 13, weight = "bold" }), text and text ~= "" and U.small(text, nil, { lines = 3 }))),
    right
  ))
end

-- Why Next boot is safer this time (deploy.py's live_risks): a warning box,
-- each reason's headline over its sentence. Everything wraps, nothing elides.
function U.risks(list)
  local items = { U.text("Next boot is safer this time", { size = 13, weight = "bold" }) }
  for i, r in ipairs(list or {}) do
    table.insert(items, ui.column({ key = `risk{i}`, gap = 1 }, {
      U.text(r.what, { size = 12, weight = "bold", color = U.warn(), lines = 3 }),
      U.small(r.why, nil, { lines = 5 }),
    }))
  end
  return ui.row({
    key = "risks",
    fill = U.a(U.warn(), 0.08),
    border = U.a(U.warn(), 0.38),
    borderWidth = 1,
    radius = 12,
    padding = 12,
    gap = 12,
    align = "start",
  }, {
    ui.glyph({ name = "alert-triangle", size = 18, color = U.warn() }),
    ui.column({ gap = 8, flexGrow = 1 }, items),
  })
end

-- A few lines of a log, in mono.
function U.log(lines, n)
  local out = {}
  n = n or 8
  for i = math.max(1, #lines - n + 1), #lines do
    table.insert(out, U.text(lines[i], { size = 11, mono = true, color = U.MUTED, lines = 2 }))
  end
  if #out == 0 then
    table.insert(out, U.small("nothing yet", nil, { mono = true }))
  end
  return ui.column({ fill = "surface_container_low", border = U.a(U.LINE, 0.4), borderWidth = 1, radius = 10, padding = 12, gap = 2 }, out)
end

-- ── the three steps: Build · Review the changes · Switch ─────────────────────
-- cur: 0 build · 1 review · 2 switch · 3 all done · -1 not started
function U.steps(cur: number, caps: { string }, verb: string?)
  local names = { "Build", "Review the changes", verb == "boot" and "At next boot" or "Switch" }
  local out = {}
  for i = 1, 3 do
    local idx = i - 1
    local done, on = idx < cur, idx == cur
    local color = done and U.good() or on and U.ACCENT or U.MUTED
    local mark = ui.row({
      width = 26,
      height = 26,
      radius = 13,
      fill = done and U.a(U.good(), 0.18) or on and U.a(U.ACCENT, 0.18) or "surface_container_high",
      border = on and U.ACCENT or nil,
      borderWidth = on and 1 or nil,
      align = "center",
      justify = "center",
    }, {
      done and ui.glyph({ name = "check", size = 14, color = color })
        or U.text(tostring(i), { size = 12, weight = "bold", color = color }),
    })
    -- Top-aligned, so a caption that wraps grows downwards and the three titles
    -- stay level; centred, a two-line caption lifted its own title above the
    -- others. The spacer puts the title's middle on the mark's.
    table.insert(out, ui.row({ gap = 10, align = "start", flexGrow = 1 }, kids(
      mark,
      ui.column({ gap = 1, flexGrow = 1 }, kids(
        ui.box({ height = 4 }),
        ui.row({ gap = 5, align = "center" }, kids(
          U.text(names[i], { size = 13, weight = (done or on) and "bold" or "normal", color = (done or on) and U.TEXT or U.MUTED }),
          i == 3 and not done and ui.glyph({ name = "lock", size = 12, color = U.MUTED })
        )),
        caps[i] and caps[i] ~= "" and U.small(caps[i], nil, { size = 11, lines = 2 })
      ))
    )))
    if i < 3 then
      -- level with the marks' middles, however tall the captions make the row
      table.insert(out, ui.row({ height = 26, align = "center" }, {
        ui.box({ width = 28, height = 2, radius = 1, fill = done and U.a(U.good(), 0.6) or U.a(U.LINE, 0.8) }),
      }))
    end
  end
  return ui.row({ gap = 10, align = "start" }, out)
end

-- ── the package diff ────────────────────────────────────────────────────────
U.KIND = {
  U = { mark = "↑", word = "upgraded" },
  D = { mark = "↓", word = "downgraded" },
  A = { mark = "+", word = "added" },
  R = { mark = "−", word = "removed" },
  C = { mark = "~", word = "changed" },
}

-- Green for what goes up or arrives, red for what goes down or away; a rebuild
-- of the same version is neither.
function U.kindColor(k)
  if k == "U" or k == "A" then
    return U.good()
  elseif k == "D" or k == "R" then
    return U.BAD
  end
  return U.MUTED
end

-- A filter chip: a coloured mark, a word, a count. The chosen one is filled in
-- its colour. A clickable row rather than a button, because a button can't
-- take a colour of its own.
function U.chip(o)
  local c = o.color or U.ACCENT
  local sel = o.selected
  return ui.row({
    key = o.key,
    gap = 6,
    align = "center",
    paddingH = 12,
    paddingV = 5,
    radius = 99,
    fill = sel and U.a(c, 0.18) or (o.hover and "surface_container_high" or "surface_container_low"),
    border = sel and U.a(c, 0.75) or U.a(U.LINE, 0.9),
    borderWidth = 1,
    onClick = o.onClick,
    onHover = o.onHover,
  }, kids(
    o.mark and U.text(o.mark, { size = 13, weight = "bold", color = c }),
    U.text(o.word, { size = 12, weight = sel and "bold" or "medium", color = sel and U.TEXT or U.MUTED }),
    U.text(tostring(o.count or 0), { size = 12, weight = "bold", color = c })
  ))
end

-- "↑9  +1  −1  ~1"
function U.counts(counts)
  local out = {}
  for _, k in ipairs({ "U", "D", "A", "R", "C" }) do
    local n = counts and counts[k]
    if n and n > 0 then
      table.insert(out, U.text(`{U.KIND[k].mark}{n}`, { size = 12, weight = "bold", color = U.kindColor(k) }))
    end
  end
  return ui.row({ gap = 8, align = "center" }, out)
end

local MAXROWS = 200

function U.diff(rows, filter)
  local out = {
    ui.row({ gap = 10, paddingH = 10, paddingV = 4 }, {
      ui.box({ width = 16, height = 1 }),
      U.small("Package", nil, { size = 11, grow = 1 }),
      U.small("Running now", nil, { size = 11, width = 150, align = "end" }),
      ui.box({ width = 14, height = 1 }),
      U.small("In the build", nil, { size = 11, width = 150 }),
      U.small("", nil, { size = 11, width = 120 }),
    }),
  }
  local shown, total = 0, 0
  for i, r in ipairs(rows or {}) do
    if filter == "all" or r.kind == filter then
      total += 1
      if shown < MAXROWS then
        shown += 1
        local c = U.kindColor(r.kind)
        -- the build's side wears the colour: green where it moves up or arrives, red down or gone
        local old = r.old ~= "" and r.old or (r.kind == "A" and "—" or "")
        local new = r.new ~= "" and r.new ~= "<none>" and r.new
          or (r.kind == "C" and "rebuilt" or r.kind == "R" and "removed" or r.kind == "A" and "added" or "")
        table.insert(out, ui.row({
          key = `d{i}`,
          gap = 10,
          paddingH = 10,
          paddingV = 5,
          radius = 8,
          fill = shown % 2 == 0 and "surface_container_low" or nil,
          align = "center",
        }, {
          U.text(U.KIND[r.kind] and U.KIND[r.kind].mark or "·", { size = 13, weight = "bold", color = c, width = 16 }),
          U.text(r.name, { size = 13, grow = 1, lines = 2 }),
          U.text(old, { size = 12, mono = true, color = U.MUTED, width = 150, lines = 2, align = "end" }),
          U.text((r.kind == "U" or r.kind == "D") and "→" or "", { size = 12, color = c, width = 14 }),
          U.text(new, { size = 12, mono = true, weight = r.kind ~= "C" and "bold" or nil, color = r.kind == "C" and U.TEXT or c,
            width = 150, lines = 2 }),
          U.small(r.note or "", r.note and r.note ~= "" and U.warn() or nil, { size = 11, width = 120, lines = 2 }),
        }))
      end
    end
  end
  if total > shown then
    table.insert(out, U.small(`Plus {total - shown} more. The terminal app (or dix) lists them all.`, nil, { size = 12 }))
  end
  if total == 0 then
    table.insert(out, U.small("Nothing of that kind.", nil, { size = 12 }))
  end
  return ui.column({ gap = 0 }, out)
end

-- [hash] subject, for "commits waiting" lists
function U.commits(list, max)
  local out = {}
  max = max or 6
  for i, c in ipairs(list or {}) do
    if i > max then
      table.insert(out, U.small(`Plus {#list - max} more`))
      break
    end
    table.insert(out, ui.row({ gap = 10, align = "center" }, {
      ui.row({ fill = "surface_container_high", radius = 6, paddingH = 7, paddingV = 2 }, {
        U.text(F.short(c[1]), { size = 11, mono = true, color = U.ACCENT }),
      }),
      U.text(c[2] or "", { size = 13, grow = 1, lines = 2 }),
    }))
  end
  return ui.column({ gap = 6 }, out)
end

return U
