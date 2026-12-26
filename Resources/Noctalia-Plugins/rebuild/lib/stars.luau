--!nonstrict
-- The constellations, one a machine, and the light that goes through them from
-- star to star: quick while a machine builds, slow on its own page.
--
-- noctalia has no canvas, but it draws an SVG, so a figure is a picture. They are
-- all drawn by stars/draw.py as the panel is built (none is in the repo), and
-- figures.luau, written with them, says how they fit together. The light is a set
-- of pictures laid over the figure, one for each half beat of its way, each as
-- bright as the light is near, and a dot that runs ahead of it along the lines.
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
-- Every star has its beat, and a figure of few stars takes longer over each hop.
-- quick or slow: how much longer again, and the ms before the next one sets off.
local PACE = { quick = { 1, 350 }, slow = { 2.5, 2200 } }
local EDGE = 0.35 -- how many beats ahead of itself the light starts to show
local AHEAD = 0.4 -- how bright it still is where a build hasn't got to yet
local lights = {}
local clock = 0

local function beat(f): number
  return 90 + 1100 / f.beats
end

-- The time in beats, resting a moment on each star.
local function hop(t: number): number
  local n = math.floor(t)
  local u = math.clamp((t - n - 0.08) / 0.84, 0, 1)
  return n + u * u * (3 - 2 * u)
end

-- How bright a thing is, d beats after the light got to it.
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

-- Puts a light's dots where it is on each line at beat t, as bright as v, the rest away.
local function run(l, dots, t: number, v: number)
  local n = 0
  for _, q in ipairs(l.f.hops) do -- { from beat, to beat, from x, y, to x, y }
    if q[1] > t then
      break
    elseif t < q[2] then
      local u = (t - q[1]) / (q[2] - q[1])
      local d = dots[n + 1]
      if not d then
        break
      end
      n += 1
      d.p.translateX = l.x + (q[3] + (q[5] - q[3]) * u) * l.s - d.from
      show(d.p, l.y + (q[4] + (q[6] - q[4]) * u) * l.s, v)
    end
  end
  for i = n + 1, #dots do
    show(dots[i].p, 0, 0)
  end
end

local function shine(l): boolean
  local t = clock % l.every / l.beat - EDGE
  local before = hop(t + l.every / l.beat) -- the last one, still fading
  t = l.f.hop and hop(t) or t
  local any = false
  for _, q in ipairs(l.steps) do
    local v = q.on * math.max(bright(t - q.at, l.tail), bright(before - q.at, l.tail))
    show(q.p, l.top, v)
    any = any or v > 0
  end
  run(l, l.dots, t, t < l.upto and 1 or AHEAD)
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
--    look  fine · need (amber) · build (joined up as far as pct) · away (hollow)
--    pct   0–1, for build
--    pulse nil · "quick" · "slow"
function S.fig(name: string, o)
  local f = D.figures[name] or D.figures.Sisyphus
  local w, h, px, py = o.w, o.h, o.px or 14, o.py or 14
  local s = math.min(w - 2 * px, (h - 2 * py) / f.h)
  local cut = f.cuts[1]
  for _, c in ipairs(f.cuts) do
    if math.abs(c.s - s) < math.abs(cut.s - s) then
      cut = c
    end
  end
  local W, H = whole(cut.w * s), whole(cut.h * s)
  local x = whole(px + (w - 2 * px - s) * (o.ax or 0.5) - cut.pad * s)
  local y = whole(py + (h - 2 * py - s * f.h) / 2 - cut.pad * s)
  local look, dark = o.look or "fine", noctalia.isDarkMode()
  local day, build = dark and "" or "-day", look == "build"
  local put, done = stage(w, h, H, o.key)
  local function lay(what: string, v: number)
    local p = put(x, y, ui.image({ path = `stars/{cut.tag}-{what}.svg`, width = W, height = H }))
    show(p, y, v)
    return p
  end

  lay((build and "wait" or look) .. day, 1)
  local last, steps = f.beats * f.per, {}
  local far = (build and o.pct or 1) * last -- how many steps a build has got
  local upto = math.ceil(far) / f.per
  if build then -- what's joined up, and the next step coming up bit by bit
    local n = math.floor(far)
    lay(`lit{day}-{n}`, 1)
    lay(`new{day}-{math.min(n + 1, last)}`, far - n)
    lay(`lit{day}-{math.min(n + 1, last)}`, 0) -- not shown yet: loaded for when its turn comes
  end
  for i = 0, last do
    steps[i + 1] = { at = i / f.per, on = math.clamp(far - i + 1, AHEAD, 1) }
  end

  if o.pulse and look ~= "away" then
    local need = look == "need"
    local color = dark and (need and "amber" or "ice") or need and "umber" or "ink"
    for _, q in ipairs(steps) do
      q.p = lay(`{color}-{q.at * f.per}`, 0)
    end
    -- turned, though it's round: noctalia keeps a straight picture on whole pixels
    local size = whole(2 * cut.spark * s)
    local function some(n: number)
      local out = {}
      for i = 1, n do
        local p, from = put(0, 0, ui.image({ path = `stars/spark-{color}.svg`, width = size, height = size, rotation = 45, opacity = 0 }))
        out[i] = { p = p, from = from }
      end
      return out
    end
    local ms = beat(f) * PACE[o.pulse][1]
    local light = { f = f, s = s, x = x + cut.pad * s - size / 2, y = y + cut.pad * s - size / 2, top = y, upto = upto, steps = steps,
      dots = some(f.lights), tail = 0.175 * f.beats, beat = ms, every = (f.beats + EDGE) * ms + PACE[o.pulse][2],
      quick = o.pulse == "quick" }
    if build then -- and one that stays where it has got to
      run(light, some(f.lights), upto, 1)
    end
    table.insert(lights, light)
    shine(light)
  end
  return done()
end

-- The plain one, all one colour: the logo, and the bar's icon.
-- o: w, h, color, pct (nil: not building), clock (ms, for the light while it works)
function S.icon(name: string, o)
  local f, w, h = D.figures[name], o.w, o.h
  local put, done = stage(w, h)
  local s = math.min(w - 4, (h - 4.4) / f.h)
  local x0, y0 = (w - s) / 2, (h - s * f.h) / 2
  local t = o.clock and hop(o.clock / beat(f) % (f.beats + 2) - EDGE)
  local function lit(at: number, on: number, off: number): number
    local v = o.pct and at > o.pct * f.beats and off or on
    return t and math.max(0.7 * v, bright(t - at, 1.1)) or v
  end
  local P = {}
  for i, p in ipairs(f.stars) do
    P[i] = { x0 + p[1] * s, y0 + p[2] * s, (1.05 + p[3] * 0.1) * math.max(1, w / 34), p[4] }
  end
  for _, l in ipairs(f.lines) do
    local a, b = P[l[1]], P[l[2]]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local len = math.sqrt(dx * dx + dy * dy)
    put((a[1] + b[1] - len) / 2, (a[2] + b[2]) / 2 - 0.55, ui.box({
      width = len, height = 1.1, fill = o.color, rotation = math.deg(math.atan2(dy, dx)), opacity = lit((a[4] + b[4]) / 2, 0.66, 0.3),
    }))
  end
  for _, p in ipairs(P) do
    put(p[1] - p[3], p[2] - p[3], ui.box({
      width = p[3] * 2, height = p[3] * 2, radius = p[3], fill = o.color, rotation = 0, opacity = lit(p[4], 1, 0.4),
    }))
  end
  return done()
end

-- The sky for a page: what draw.py made for it, or the plain one.
function S.sky(name: string): string
  return `stars/sky-{D.skies[name] and name or "page"}.svg`
end

return S
