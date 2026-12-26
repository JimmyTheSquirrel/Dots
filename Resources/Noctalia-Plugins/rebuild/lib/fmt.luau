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

-- "just now", "12 min ago", "3 hours ago", "yesterday", "4 days ago", "3 weeks ago"
function M.ago(t: number?): string
  if not t or t <= 0 then
    return ""
  end
  local d = M.now() - t
  local function n(secs, word)
    local v = math.max(1, math.floor(d / secs))
    return `{v} {word}{v == 1 and "" or "s"} ago`
  end
  if d < 45 then
    return "just now"
  elseif d < 3600 then
    return `{math.max(1, math.floor(d / 60 + 0.5))} min ago`
  elseif d < 86400 then
    return n(3600, "hour")
  elseif d < 2 * 86400 then
    return "yesterday"
  elseif d < 14 * 86400 then
    return n(86400, "day")
  elseif d < 120 * 86400 then
    return n(7 * 86400, "week")
  end
  return n(30 * 86400, "month")
end

-- How long something is up, or takes, in one unit: "40 sec", "4 min", "2 hours", "6 days".
function M.about(secs: number?): string
  if not secs or secs <= 0 then
    return ""
  end
  local function n(v, word)
    return `{v} {word}{v == 1 and "" or "s"}`
  end
  if secs < 60 then
    return `{math.max(1, math.floor(secs + 0.5))} sec`
  elseif secs < 3570 then
    return `{math.floor(secs / 60 + 0.5)} min`
  elseif secs < 86400 then
    return n(math.floor(secs / 3600 + 0.5), "hour")
  end
  return n(math.floor(secs / 86400), "day")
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

-- Free space: "212 GB", "1.4 TB", "8.6 GB".
function M.space(n: number?): string
  if not n or n <= 0 then
    return ""
  end
  if n >= 1e12 then
    return string.format("%.1f TB", n / 1e12)
  end
  return string.format(n >= 1e10 and "%.0f GB" or "%.1f GB", n / 1e9)
end

-- "11 of 32 GB". What a machine reports is a little under what is fitted, so
-- the total goes up to the next even number of GB.
function M.mem(used: number?, all: number?): string
  if not all or all <= 0 then
    return ""
  end
  local gib = 1073741824
  return `{math.floor((used or 0) / gib + 0.5)} of {math.ceil(all / gib / 2) * 2} GB`
end

-- dix's own sizes, "21.41 GiB" or "-180 MiB", as bytes.
function M.dix(s: string?): number?
  local v, unit = string.match(s or "", "([%-%+]?[%d%.]+)%s*([KMGT]?)i?B")
  local k = v and tonumber(v)
  if not k then
    return nil
  end
  return k * ({ [""] = 1, K = 1024, M = 1024 ^ 2, G = 1024 ^ 3, T = 1024 ^ 4 })[unit]
end

-- 3912 → "3,912"
function M.num(n: number): string
  local s, k = tostring(math.floor(n + 0.5)), 0
  repeat
    s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
  until k == 0
  return s
end

-- plural(3, "change") → "3 changes"; plural(1, "commit") → "1 commit"
function M.plural(n: number, word: string, many: string?): string
  if n == 1 then
    return `1 {word}`
  end
  return `{M.num(n)} {many or (word .. "s")}`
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
