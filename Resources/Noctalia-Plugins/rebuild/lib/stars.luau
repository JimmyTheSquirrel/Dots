--!nonstrict
-- The constellations, one a machine, and the light that goes through them from
-- left to right, star after star, again and again: quick while something is being
-- done to a machine, slow on its own page.
--
-- noctalia has no canvas, but it draws an SVG, so a figure is a picture. They are
-- all drawn by stars/draw.py as the panel is built (none is in the repo), and
-- figures.luau, written with them, says how they fit together. The light is a set
-- of pictures laid over the figure, each with the stars or the bits of line that
-- have their turn together, as bright as the light is near, and a dot that runs
-- along the lines from one star to the next.
--
-- They sit in a "stage", a row whose children are all moved by translateX/Y,
-- which only changes where a thing is painted. The page is built once, when
-- something changes. Between those, S.frame() only writes new opacities and places
-- into the pieces of the light, in the tree that's already there, and the panel
-- hands that same tree over again.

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

-- ── the light ───────────────────────────────────────────────────────────────
-- It crosses every figure in the same time, so all that move do it together. The
-- ms for that, and before the next one sets off: none while something is being
-- done, one light straight after the other.
local PACE = { quick = { 2000, 0 }, slow = { 5200, 1800 } }
local DIM = 0.55 -- the figure itself under a quick light, so the light is what shows
local STAR, LINE = 0.14, 0.06 -- how long each stays lit, as a part of the way across
local EDGE = 1 / D.steps -- how far ahead of itself the light starts to show
local lights = {}
local clock = 0

-- How bright a thing is, this long after the light got to it.
local function bright(d: number, tail: number): number
  if d <= 0 then
    return math.max(0, 1 + d / EDGE)
  end
  local v = math.exp(-((d / tail) ^ 1.3))
  return v < 0.02 and 0 or v
end

-- A piece at y, as bright as v. A dark one is put outside the window: noctalia
-- would draw it all the same, and most of them are dark at any one time.
local function show(p, y: number, v: number)
  p.opacity, p.translateY = v, v > 0 and y or -9999
end

-- Puts a light's dots where it is on each line, the rest away.
local function run(l, t: number)
  local n = 0
  for _, q in ipairs(l.hops) do -- { from when, to when, from x, y, to x, y }
    if q[1] > t then
      break
    elseif t < q[2] then
      local d = l.dots[n + 1]
      if not d then
        break
      end
      n += 1
      local u = (t - q[1]) / (q[2] - q[1])
      d.p.translateX = l.x + (q[3] + (q[5] - q[3]) * u) * l.s - d.from
      show(d.p, l.y + (q[4] + (q[6] - q[4]) * u) * l.s, 1)
    end
  end
  for i = n + 1, #l.dots do
    show(l.dots[i].p, 0, 0)
  end
end

local function shine(l): boolean
  local t = clock % l.every / l.pass - EDGE
  local before = t + l.every / l.pass -- the last one, still fading
  local any = false
  for _, q in ipairs(l.parts) do
    local v = q.most * math.max(bright(t - q.at, q.tail), bright(before - q.at, q.tail))
    show(q.p, l.top, v)
    any = any or v > 0
  end
  run(l, t)
  if any or not l.dark then
    l.dark = not any
    return true
  end
  return false
end

function S.reset()
  lights = {}
end

function S.moving(): boolean
  return #lights > 0
end

-- How often to draw, in ms: a quick light needs it smooth, a slow one less often.
function S.every(): number
  for _, l in ipairs(lights) do
    if l.quick then
      return 13
    end
  end
  return 20
end

-- ms more on the clock. True when anything on the page looks different for it.
function S.frame(ms: number): boolean
  clock += ms
  local any = false
  for _, l in ipairs(lights) do
    any = shine(l) or any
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
  local look, dark = o.look or "fine", noctalia.isDarkMode()
  local put, done = stage(w, h, H, o.key)
  local function lay(what: string, v: number)
    local p = put(x, y, ui.image({ path = `stars/{name}-{what}.svg`, width = W, height = H }))
    show(p, y, v)
    return p
  end

  lay(look .. (dark and "" or "-day"), o.pulse == "quick" and DIM or 1)
  if o.pulse and look ~= "away" then
    local need = look == "need"
    local color = dark and (need and "amber" or "ice") or need and "umber" or "ink"
    local parts, dots = {}, {}
    for i = 0, D.steps do
      table.insert(parts, { p = lay(`{color}-line-{i}`, 0), at = i / D.steps, tail = LINE, most = 0.8 })
    end
    for i, at in ipairs(f.turns) do
      table.insert(parts, { p = lay(`{color}-{i}`, 0), at = at, tail = STAR, most = 1 })
    end
    -- turned, though it's round: noctalia keeps a straight picture on whole pixels
    local size = whole(2 * f.spark * s)
    for i = 1, f.lights do
      local p, from = put(0, 0, ui.image({ path = `stars/spark-{color}.svg`, width = size, height = size, rotation = 45, opacity = 0 }))
      dots[i] = { p = p, from = from }
    end
    local pass, rest = table.unpack(PACE[o.pulse])
    local light = { hops = f.hops, s = s, x = x + f.pad * s - size / 2, y = y + f.pad * s - size / 2, top = y,
      parts = parts, dots = dots, pass = pass, every = pass + rest, quick = o.pulse == "quick" }
    table.insert(lights, light)
    shine(light)
  end
  return done()
end

-- Sisyphus's own, small and all one colour: the logo, and the bar's icon.
-- o: w, h, color, clock (ms, for the light while something is being done)
function S.icon(o)
  local s = math.min(o.w / 34, o.h / 16) -- draw.py's ICON is 34 by 16
  local x0, y0 = (o.w - 34 * s) / 2, (o.h - 16 * s) / 2
  local put, done = stage(o.w, o.h)
  local t = o.clock and o.clock / PACE.quick[1] % 1
  local function lit(x: number, on: number): number
    local at = x / 34
    return t and on * math.max(DIM, bright(t - at, STAR), bright(t + 1 - at, STAR), bright(t - 1 - at, STAR)) or on
  end
  local wide = 1.1 * s
  for _, line in ipairs(D.icon.lines) do
    for i = 2, #line do
      local a, b = line[i - 1], line[i]
      local dx, dy = (b[1] - a[1]) * s, (b[2] - a[2]) * s
      local len = math.sqrt(dx * dx + dy * dy)
      put(x0 + (a[1] + b[1]) / 2 * s - len / 2, y0 + (a[2] + b[2]) / 2 * s - wide / 2, ui.box({
        width = len, height = wide, fill = o.color, rotation = math.deg(math.atan2(dy, dx)), opacity = lit((a[1] + b[1]) / 2, 0.8),
      }))
    end
  end
  for _, r in ipairs(D.icon.rings) do -- x, y, wide, high
    put(x0 + r[1] * s, y0 + r[2] * s, ui.box({
      width = r[3] * s, height = r[4] * s, radius = math.min(r[3], r[4]) * s / 2, border = o.color, borderWidth = wide, rotation = 0,
      opacity = lit(r[1] + r[3] / 2, 0.8),
    }))
  end
  for _, d in ipairs(D.icon.dots) do -- x, y, how big
    local r = d[3] * s
    put(x0 + d[1] * s - r, y0 + d[2] * s - r, ui.box({
      width = r * 2, height = r * 2, radius = r, fill = o.color, rotation = 0, opacity = lit(d[1], 1),
    }))
  end
  return done()
end

-- The sky for a page: what draw.py made for it, or the plain one.
function S.sky(name: string): string
  return `stars/sky-{D.skies[name] and name or "page"}.svg`
end

return S
