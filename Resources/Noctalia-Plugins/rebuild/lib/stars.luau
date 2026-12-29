--!nonstrict
-- The constellations, one a machine, and the lines that travel through them: out of one
-- star and on to the next, from left to right, again and again. Quick while something is
-- being done to a machine, slow on its own page. The stars stay as they are.
--
-- noctalia has no canvas, but it draws an SVG, so a figure that keeps still is a picture.
-- They are all drawn by stars/draw.py as the panel is built (none is in the repo), and
-- figures.luau, written with them, says how they fit together. One whose lines travel is
-- a picture of its stars over a box for every line, because a box can be turned, and
-- stretched to as much of the line as is there.
--
-- They sit in a "stage", a row whose children are all moved by translateX/Y, which only
-- changes where a thing is painted. The page is built once, when something changes.
-- Between those, S.frame() only writes how long and how bright the lines are, in the tree
-- that's already there, and the panel hands that same tree over again.

local D = require("./figures.luau")

local S = {}

-- ── a stage: things put at x, y ─────────────────────────────────────────────
-- A row lays its children side by side, so each is moved back by what the ones
-- before it took. (A wrapper each would do it too, at twice the pieces.) Its own
-- row, `tall` high, because a row squeezes a picture that is higher than it is.
local function stage(w: number, h: number, tall: number?, key: string?)
  local used, out = 0, {}
  return function(x: number, y: number, node)
    local p, from = node.props, used
    p.translateX, p.translateY = x - from, y
    used += p.width
    table.insert(out, node)
    return p, from
  end, function()
    return ui.row({ key = key, width = w, height = h, gap = 0, align = "start" }, {
      ui.row({ width = w, height = math.max(h, tall or 0), gap = 0, align = "start" }, out) })
  end
end

local function whole(v: number): number
  return math.floor(v + 0.5)
end

-- ── the lines ───────────────────────────────────────────────────────────────
-- One loop, from 0 to 1: the first line sets off at 0 and the last has arrived at `across`.
-- Each is there till `stays` after it set off and has faded `fades` later, so they go the
-- way they came, from the left, with the next ones right behind them. Quick ones never
-- rest: the next round begins as the last one ends. Slow ones do, with every line there.
local PACE = {
  quick = { ms = 3600, across = 0.66, stays = 0.74, fades = 0.17 },
  slow = { ms = 10000, across = 0.5, stays = 0.78, fades = 0.17 },
}
local going = {}
local clock = 0

-- A box for every line. at: x, y (where the figure starts), s (its size), thick, color,
-- strong (how bright), pace
local function boxes(put, lines, at)
  local out, pace = {}, at.pace
  for i, q in ipairs(lines) do
    local dx, dy = (q[3] - q[1]) * at.s, (q[4] - q[2]) * at.s
    local long = math.sqrt(dx * dx + dy * dy)
    local over = at.thick * 0.35 / long -- a little over each end, or the bends come apart
    local x, y = at.x + q[1] * at.s - dx * over, at.y + q[2] * at.s - dy * over
    dx, dy, long = dx * (1 + 2 * over), dy * (1 + 2 * over), long * (1 + 2 * over)
    local p, from = put(x + (dx - long) / 2, y + (dy - at.thick) / 2, ui.box({
      width = long, height = at.thick, fill = at.color, opacity = at.strong, rotation = math.deg(math.atan2(dy, dx)) }))
    out[i] = { p = p, x = x - from, y = y - at.thick / 2, dx = dx, dy = dy, long = long, at = q[5] * pace.across,
      takes = (q[6] - q[5]) * pace.across }
  end
  return { lines = out, strong = at.strong, pace = pace }
end

-- Puts every line where it is `now`, in ms. True when any of them looks different.
local function run(l, now: number): boolean
  local any, pace = false, l.pace
  local u = now / pace.ms % 1
  for _, q in ipairs(l.lines) do
    local on = (u - q.at) % 1
    local much, gone = math.min(1, on / q.takes), math.clamp((on - pace.stays) / pace.fades, 0, 1)
    local how = much < 1 and much or 2 - gone -- 0 to 1 on its way, 2 there, back to 1 as it fades
    if how ~= q.how then
      any, q.how = true, how
      local p = q.p
      p.scaleX = math.max(much, 0.001)
      p.translateX, p.translateY = q.x + (q.dx * much - q.long) / 2, q.y + q.dy * much / 2
      p.opacity = l.strong * (1 - gone * gone * (3 - 2 * gone))
    end
  end
  return any
end

function S.reset()
  going = {}
end

function S.moving(): boolean
  return #going > 0
end

-- How often to draw, in ms: quick lines need it smooth, slow ones less often.
function S.every(): number
  for _, l in ipairs(going) do
    if l.pace == PACE.quick then
      return 13
    end
  end
  return 20
end

-- ms more on the clock. True when anything on the page looks different for it.
function S.frame(ms: number): boolean
  clock += ms
  local any = false
  for _, l in ipairs(going) do
    any = run(l, clock) or any
  end
  return any
end

-- ── a figure ────────────────────────────────────────────────────────────────
-- o: w, h (its room), px, py (kept clear at the edges), ax (0 left … 1 right),
--    look  fine · need (amber) · away (hollow)
--    pulse nil · "quick" · "slow"
function S.fig(name: string, o)
  name = D.figures[name] and name or "Sisyphus"
  local f = D.figures[name]
  local w, h, px, py = o.w, o.h, o.px or 14, o.py or 14
  local s = math.min(w - 2 * px, (h - 2 * py) / f.h)
  local W, H = whole(f.w * s), whole(f.tall * s)
  local x = whole(px + (w - 2 * px - s) * (o.ax or 0.5) - f.pad * s)
  local y = whole(py + (h - 2 * py - s * f.h) / 2 - f.pad * s)
  local look = (o.look or "fine") .. (noctalia.isDarkMode() and "" or "-day")
  local moves = o.pulse and o.look ~= "away"
  local put, done = stage(w, h, H, o.key)
  if moves then
    local color, strong = table.unpack(D.looks[look])
    local l = boxes(put, f.lines, { x = x + f.pad * s, y = y + f.pad * s, s = s,
      thick = D.line * (s * f.h / D.height) ^ 0.7, color = color, strong = strong, pace = PACE[o.pulse] })
    table.insert(going, l)
    run(l, clock)
  end
  put(x, y, ui.image({ path = `stars/{name}-{look}{moves and "-stars" or ""}.svg`, width = W, height = H }))
  return done()
end

-- Sisyphus's own, small and all one colour: the logo, and the bar's icon.
-- o: w, h, color, clock (ms, for the lines while something is being done). They travel
-- over faint ones here, or at this size there'd be too little left to tell what it is.
function S.icon(o)
  local I = D.icon
  local s = math.min(o.w, o.h) / I.size
  local put, done = stage(o.w, o.h)
  local at = { x = (o.w - I.size * s) / 2, y = (o.h - I.size * s) / 2, s = s, thick = I.thick * s, color = o.color,
    strong = o.clock and 0.3 or 0.8, pace = PACE.quick }
  boxes(put, I.lines, at)
  if o.clock then
    at.strong = 0.8
    run(boxes(put, I.lines, at), o.clock)
  end
  for _, d in ipairs(I.dots) do -- x, y, how big
    local r = d[3] * s
    put(at.x + d[1] * s - r, at.y + d[2] * s - r, ui.box({ width = r * 2, height = r * 2, radius = r, fill = o.color }))
  end
  return done()
end

-- The sky for a page: what draw.py made for it, or the plain one.
function S.sky(name: string): string
  return `stars/sky-{D.skies[name] and name or "page"}.svg`
end

return S
