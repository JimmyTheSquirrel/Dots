--!nonstrict
-- The constellations, one a machine, and the light that runs through them from
-- left to right: quick while a machine builds, slow on its own page.
--
-- noctalia has no canvas, so a figure is a handful of pieces: a thin ui.box
-- turned to the angle of each line, a round one for each star, and small
-- pictures for what has to be soft, which a box can't be: a star's glow
-- (stars/glow-*.svg) and the light on a line (stars/beam-*.svg). They sit in
-- a "stage", a row of the figure's size whose children are all moved by
-- translateX/Y, which only changes where a thing is painted.
--
-- The page is built once, when something changes. Between those, S.frame()
-- only writes new opacities into the pieces the light touches, in the tree
-- that's already there, and the panel hands that same tree over again.

local S = {}

-- x and y as parts of the figure's width, and each star's size when the figure
-- is 226 px wide. h is its height, likewise. Sisyphus's is the boot splash's
-- and the boot menu's (Modules/Boot/_constellation.nix): move a star there and
-- move it here. The others are made for this panel.
S.FIG = {
  Sisyphus = {
    h = 0.3608,
    stars = { { 0, 0.3608, 4.4 }, { 0.1856, 0.1134, 6 }, { 0.3918, 0.2268, 4.8 }, { 0.5361, 0, 6.8 },
      { 0.7526, 0.0825, 4.4 }, { 0.8454, 0.3093, 5.6 }, { 1, 0.2268, 4 } },
    lines = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 6 }, { 6, 7 }, { 3, 6 } },
  },
  Elektra = {
    h = 0.5223,
    stars = { { 0, 0.4157, 3.76 }, { 0.3853, 0.3644, 4.49 }, { 0.6513, 0.5223, 3.27 }, { 0.9838, 0.3557, 6.6 },
      { 1, 0.1777, 2.9 }, { 0.9067, 0, 3.12 }, { 0.765, 0.1009, 3.52 } },
    lines = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 6 }, { 6, 7 }, { 7, 2 } },
  },
  Asgard = {
    h = 0.4801,
    stars = { { 0, 0.4801, 5.44 }, { 0.2045, 0.295, 5.08 }, { 0.3801, 0.2818, 5.53 }, { 0.594, 0.2475, 4.05 },
      { 0.7257, 0.3719, 4.91 }, { 1, 0.2059, 4.98 }, { 0.9264, 0, 5.48 } },
    lines = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 6 }, { 6, 7 }, { 7, 4 } },
  },
  Apollo = {
    h = 1.5592,
    stars = { { 1, 0.1935, 7.17 }, { 0.6753, 0, 2.9 }, { 0.6605, 0.4648, 3.12 }, { 0.4195, 1.4152, 3.86 },
      { 0, 1.5592, 4.11 }, { 0.2259, 0.6198, 3.12 } },
    lines = { { 2, 1 }, { 1, 3 }, { 3, 2 }, { 3, 4 }, { 4, 5 }, { 5, 6 }, { 6, 3 } },
  },
}

-- White stars on dark, dark ones on a light theme; amber for "needs something".
local function ink()
  if noctalia.isDarkMode() then
    return { star = "#f1f6fa", line = "#cfe6f3", lit = "#e8f3fa", hot = "#ffffff", dim = "#76858f", beam = "ice",
      needStar = "#ffdf9c", needLine = "#f2c46d", needHot = "#fff0cc", needBeam = "amber" }
  end
  return { star = "#24313b", line = "#3d5160", lit = "#24313b", hot = "#0b1118", dim = "#94a1ab", beam = "ink",
    needStar = "#8a5a08", needLine = "#a8741a", needHot = "#5e3c03", needBeam = "umber" }
end

local function alpha(color: string, a: number): string
  return string.sub(color, 1, 7) .. string.format("%02x", math.floor(math.clamp(a, 0, 1) * 255 + 0.5))
end

-- ── a stage: things put at x, y ─────────────────────────────────────────────
-- A row lays its children side by side, so each is moved back by what the ones
-- before it took. (A wrapper each would do it too, at twice the pieces.)
local function stage(w: number, h: number, key: string?)
  local used, out = 0, {}
  return function(x: number, y: number, width: number, node)
    node.props.translateX, node.props.translateY = x - used, y
    used += width
    table.insert(out, node)
    return node.props
  end, function()
    return ui.row({ key = key, width = w, height = h, gap = 0, align = "start" }, out)
  end
end

-- ── the light ───────────────────────────────────────────────────────────────
local PACE = { quick = { 1900, 300 }, slow = { 5600, 2400 } } -- ms to cross, ms of rest
local lights = {} -- one per figure that has a light: { x0, s, run, rest, pieces, dark }
local clock = 0

-- How bright a point at x is when the light's front is at X: a short edge in
-- front, a long tail behind.
local function near(X: number, x: number, s: number): number
  local d = X - x
  local v = d < 0 and math.exp(-((d / (s * 0.07)) ^ 2)) or math.exp(-((d / (s * 0.21)) ^ 1.6))
  return v < 0.02 and 0 or v
end

local function shine(l): boolean
  local t = clock % (l.run + l.rest)
  if t >= l.run then
    if l.dark then
      return false
    end
    for _, p in ipairs(l.pieces) do
      p[1].opacity = 0
    end
    l.dark = true
    return true
  end
  l.dark = false
  local X = l.x0 - l.s * 0.07 + l.s * 1.49 * t / l.run
  for _, p in ipairs(l.pieces) do
    p[1].opacity = near(X, p[2], l.s)
  end
  return true
end

function S.reset()
  lights = {}
end

function S.moving(): boolean
  return #lights > 0
end

-- How often to draw, in ms: a quick light needs it smooth, a slow one half that.
function S.every(): number
  for _, l in ipairs(lights) do
    if l.run < 3000 then
      return 13
    end
  end
  return 30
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
  local f = S.FIG[name] or S.FIG.Sisyphus
  local w, h, px, py = o.w, o.h, o.px or 14, o.py or 14
  local s = math.min(w - 2 * px, (h - 2 * py) / f.h)
  local x0 = px + (w - 2 * px - s) * (o.ax or 0.5)
  local y0 = py + (h - 2 * py - s * f.h) / 2
  local k = 1.1 * (s / 226) ^ (s < 226 and 0.8 or 0.35)
  local lw = s < 60 and 1.1 or s < 160 and 1.35 or s < 330 and 1.6 or 1.9
  local c, look = ink(), o.look or "fine"
  local put, done = stage(w, h, o.key)

  local P = {}
  for i, p in ipairs(f.stars) do
    P[i] = { x0 + p[1] * s, y0 + p[2] * s, p[3] * k }
  end
  local function line(ax, ay, bx, by, thick, fill, o2)
    local dx, dy = bx - ax, by - ay
    local len = math.max(0.5, math.sqrt(dx * dx + dy * dy))
    return put((ax + bx) / 2 - len / 2, (ay + by) / 2 - thick / 2, len, ui.box({
      width = len, height = thick, fill = fill, rotation = math.deg(math.atan2(dy, dx)), opacity = o2 or 1,
    }))
  end
  local function dot(x, y, r, fill, o2, edge)
    return put(x - r, y - r, r * 2, ui.box({
      width = r * 2, height = r * 2, radius = r, fill = fill, rotation = 0, opacity = o2 or 1,
      border = edge, borderWidth = edge and 1.4 or nil,
    }))
  end
  -- Light round a star. Few sizes, so they share a handful of pictures.
  local need, build = look == "need", look == "build"
  local soft = need and "stars/glow-amber.svg" or "stars/glow-ice.svg"
  local dark = noctalia.isDarkMode()
  local function glow(x, y, R, o2)
    R = math.max(2, math.ceil(R / 4)) * 4
    return put(x - R, y - R, R * 2, ui.image({ path = soft, width = R * 2, height = R * 2, opacity = dark and o2 or 0 }))
  end

  local X = x0 + s * (o.pct or 0)
  local base = need and alpha(c.needLine, 0.38) or alpha(c.line, look == "away" and 0.2 or build and 0.24 or 0.48)
  for _, l in ipairs(f.lines) do
    local a, b = P[l[1]], P[l[2]]
    if a[1] > b[1] then
      a, b = b, a
    end
    line(a[1], a[2], b[1], b[2], lw, base)
    if build and a[1] < X then
      local t = math.min(1, (X - a[1]) / (b[1] - a[1]))
      local tx, ty = a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t
      line(a[1], a[2], tx, ty, lw + 0.3, alpha(c.lit, 0.88))
      if t < 1 then -- where it has got to on this line
        glow(tx, ty, math.max(10, 26 * k), 1)
        dot(tx, ty, math.max(1.4, 2.4 * k), c.hot)
      end
    end
  end

  -- The light on the lines: soft pieces laid three deep, each as bright as the
  -- light is near it, so they run into one another with no seam. Under the stars.
  local pieces, hot = {}, need and c.needHot or c.hot
  local pulse = o.pulse and look ~= "away"
  if pulse then
    local beam, step = `stars/beam-{need and c.needBeam or c.beam}.svg`, math.clamp(s * 0.03, 7, 16)
    for _, l in ipairs(f.lines) do
      local a, b = P[l[1]], P[l[2]]
      local dx, dy = b[1] - a[1], b[2] - a[2]
      local len = math.sqrt(dx * dx + dy * dy)
      local n = math.max(2, math.floor(len / step + 0.5))
      local long, thick, turn = 3 * len / n, 2.2 * (lw + 0.8), math.deg(math.atan2(dy, dx))
      for i = 1, n - 1 do
        local x, y = a[1] + dx * i / n, a[2] + dy * i / n
        table.insert(pieces, { put(x - long / 2, y - thick / 2, long, ui.image({
          path = beam, fit = "stretch", width = long, height = thick, rotation = turn, opacity = 0,
        })), x })
      end
    end
  end

  for _, p in ipairs(P) do
    if look == "away" then
      dot(p[1], p[2], p[3] * 0.9, "surface", 1, alpha(c.dim, 0.85))
    elseif build and p[1] > X then
      dot(p[1], p[2], p[3], c.dim)
    else
      glow(p[1], p[2], p[3] * 6.5, 0.85)
      dot(p[1], p[2], p[3], need and c.needStar or build and c.hot or c.star)
    end
  end

  if pulse then
    for _, p in ipairs(P) do
      table.insert(pieces, { glow(p[1], p[2], p[3] * 10, 0), p[1] })
      table.insert(pieces, { dot(p[1], p[2], p[3] * 1.06, hot, 0), p[1] })
    end
    local pace = PACE[o.pulse]
    local light = { x0 = x0, s = s, run = pace[1], rest = pace[2], pieces = pieces }
    table.insert(lights, light)
    shine(light)
  end
  return done()
end

-- The plain one, all one colour: the logo, and the bar's icon.
-- o: w, h, color, pct (nil: not building), clock (ms, for the light while it builds)
function S.icon(name: string, o)
  local f, w, h = S.FIG[name], o.w, o.h
  local put, done = stage(w, h)
  local s = math.min(w - 4, (h - 4.4) / f.h)
  local x0, y0 = (w - s) / 2, (h - s * f.h) / 2
  local P = {}
  for i, p in ipairs(f.stars) do
    P[i] = { x0 + p[1] * s, y0 + p[2] * s, (1.05 + p[3] * 0.1) * math.max(1, w / 34) }
  end
  local front = o.clock and (x0 - 3 + (s + 18) * ((o.clock % 2200) / 1900)) or nil
  local function lit(x: number, on: number, off: number): number
    local v = on
    if o.pct then
      v = x <= x0 + s * o.pct and on or off
    end
    if front then
      local d = front - x
      v = math.max(v, math.exp(-((d / (d < 0 and 2.5 or 6)) ^ 2)))
    end
    return v
  end
  for _, l in ipairs(f.lines) do
    local a, b = P[l[1]], P[l[2]]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local len, mx = math.sqrt(dx * dx + dy * dy), (a[1] + b[1]) / 2
    put(mx - len / 2, (a[2] + b[2]) / 2 - 0.55, len, ui.box({
      width = len, height = 1.1, fill = o.color, rotation = math.deg(math.atan2(dy, dx)), opacity = lit(mx, 0.66, 0.3),
    }))
  end
  for _, p in ipairs(P) do
    put(p[1] - p[3], p[2] - p[3], p[3] * 2, ui.box({
      width = p[3] * 2, height = p[3] * 2, radius = p[3], fill = o.color, rotation = 0, opacity = lit(p[1], 1, 0.4),
    }))
  end
  return done()
end

return S
