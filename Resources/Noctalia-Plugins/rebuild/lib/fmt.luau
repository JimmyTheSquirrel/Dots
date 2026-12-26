--!nonstrict
-- Words and numbers: times, sizes, plurals. No ui.*, so the service can use it too.

local M = {}

function M.now(): number
  return noctalia.nowMs() / 1000
end

-- "42s", "4m 12s", "1h 05m"
function M.dur(secs: number?): string
  if secs == nil or secs ~= secs or secs < 0 then
    return ""
  end
  local s = math.floor(secs + 0.5)
  if s < 60 then
    return `{s}s`
  end
  if s < 3600 then
    return string.format("%dm %02ds", s // 60, s % 60)
  end
  return string.format("%dh %02dm", s // 3600, (s % 3600) // 60)
end

-- "0:42", "4:12", "1:05:09" — a running clock
function M.clock(secs: number?): string
  local s = math.max(0, math.floor((secs or 0) + 0.5))
  if s < 3600 then
    return string.format("%d:%02d", s // 60, s % 60)
  end
  return string.format("%d:%02d:%02d", s // 3600, (s % 3600) // 60, s % 60)
end

-- "just now", "12m ago", "3h ago", "yesterday", "4d ago", "3w ago"
function M.ago(t: number?): string
  if not t or t <= 0 then
    return ""
  end
  local d = M.now() - t
  if d < 45 then
    return "just now"
  end
  if d < 3600 then
    return `{math.max(1, math.floor(d / 60 + 0.5))}m ago`
  end
  if d < 86400 then
    return `{math.floor(d / 3600 + 0.5)}h ago`
  end
  if d < 2 * 86400 then
    return "yesterday"
  end
  if d < 14 * 86400 then
    return `{math.floor(d / 86400)}d ago`
  end
  if d < 120 * 86400 then
    return `{math.floor(d / (7 * 86400))}w ago`
  end
  return `{math.floor(d / (30 * 86400))}mo ago`
end

-- "3h 12m" of uptime
function M.uptime(secs: number?): string
  if not secs or secs <= 0 then
    return ""
  end
  local d = math.floor(secs / 86400)
  local h = math.floor((secs % 86400) / 3600)
  local m = math.floor((secs % 3600) / 60)
  if d > 0 then
    return `{d}d {h}h`
  end
  if h > 0 then
    return `{h}h {m}m`
  end
  return `{m}m`
end

-- Decimal units, rounded exactly as the terminal app's fmt_bytes (nixmon.py)
-- does, so a live line the app wrote and a row the panel wrote never disagree:
-- 512 B, 12.3 kB, 45.2 MB, 1.23 GB.
function M.bytes(n: number?): string
  if not n or n <= 0 then
    return "0 B"
  end
  for _, u in ipairs({ { 1e9, "GB" }, { 1e6, "MB" }, { 1e3, "kB" } }) do
    if n >= u[1] * 0.9995 then
      local v = n / u[1]
      if v >= 99.95 then
        return string.format("%.0f %s", v, u[2])
      end
      return string.format((u[2] == "GB" and v < 9.995) and "%.2f %s" or "%.1f %s", v, u[2])
    end
  end
  return `{math.floor(n)} B`
end

-- plural(3, "change") → "3 changes"; plural(1, "commit") → "1 commit"
function M.plural(n: number, word: string, many: string?): string
  if n == 1 then
    return `1 {word}`
  end
  return `{n} {many or (word .. "s")}`
end

-- names({ "Sisyphus", "Elektra", "Asgard" }) → "Sisyphus, Elektra and Asgard"
function M.names(list: { string }): string
  if #list < 2 then
    return list[1] or ""
  end
  return `{table.concat(list, ", ", 1, #list - 1)} and {list[#list]}`
end

function M.pct(frac: number?): string
  return `{math.floor(math.clamp(frac or 0, 0, 1) * 100 + 0.5)}%`
end

function M.short(rev: string?): string
  return string.sub(rev or "", 1, 7)
end

-- The last n lines that say something. A program that dies (a Python
-- traceback, nix's own errors) says what went wrong at the END, so this keeps
-- that, where cutting at a length kept the "Traceback (most recent call last)"
-- and lost the error.
function M.last(s: string?, n: number): string
  local out = {}
  for line in string.gmatch(s or "", "[^\n]+") do
    if string.find(line, "%S") then
      table.insert(out, line)
      if #out > n then
        table.remove(out, 1)
      end
    end
  end
  return table.concat(out, "\n")
end

function M.title(s: string?): string
  s = s or ""
  return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

-- Split a block of text into its lines.
function M.lines(text: string?): { string }
  local out = {}
  for line in string.gmatch(text or "", "[^\n]+") do
    table.insert(out, line)
  end
  return out
end

-- A list with the falsy entries dropped: ui children arrays are read up to the
-- first nil, so `cond and node` must never leave a hole in one.
function M.kids(...): { any }
  local out = {}
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v then
      table.insert(out, v)
    end
  end
  return out
end

-- Append every entry of b to a (in place), and return a.
function M.extend(a: { any }, b: { any }?): { any }
  for _, v in ipairs(b or {}) do
    table.insert(a, v)
  end
  return a
end

function M.find(list: { any }?, pred: (any) -> boolean): any
  for _, v in ipairs(list or {}) do
    if pred(v) then
      return v
    end
  end
  return nil
end

-- Quote for /bin/sh.
function M.sh(s: string): string
  return "'" .. string.gsub(s, "'", "'\\''") .. "'"
end

return M
