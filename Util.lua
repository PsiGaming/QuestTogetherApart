-- QuestTogetherApart: small helpers shared by the other files (text escaping, splitting, hashing, quest ID lists,
-- character names, safe calls).

local _, A = ...
local U = {}
A.U = U

-- fn(...)'s results, or nothing if fn is missing or fails. Every result is kept, also after a nil.
local function Pack(...) return { n = select("#", ...), ... } end
function U.Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local result = Pack(pcall(fn, ...))
  if result[1] then return unpack(result, 2, result.n) end
  A:Debug("error", { where = "call", message = tostring(result[2]) })
end

-- Registers a chat message filter. ChatFrame_AddMessageEventFilter only exists on Forever while a setting for deprecated
-- functions is on.
function U.AddChatFilter(event, filter)
  local util = rawget(_G, "ChatFrameUtil")
  local add = util and util.AddMessageEventFilter or rawget(_G, "ChatFrame_AddMessageEventFilter")
  if add then add(event, filter) end
end

-- Text inside messages: the separators (and "|", which the chat system treats specially) are percent-escaped.
function U.Esc(text)
  return (tostring(text or ""):gsub("[%%%^~`;,|\r\n]", function(c) return string.format("%%%02X", c:byte()) end))
end
function U.Unesc(text)
  return (tostring(text or ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

-- "a^b^^c" -> { "a", "b", "", "c" }; "" -> {}.
function U.Split(text, separator)
  local parts = {}
  if text == nil or text == "" then return parts end
  for part in (text .. separator):gmatch("(.-)%" .. separator) do parts[#parts + 1] = part end
  return parts
end

-- A 32-bit hash as 8 hex digits (djb2).
function U.Hash(text)
  local h = 5381
  for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

-- Quest ID lists: ascending, each the base-36 difference from the one before, joined by ".".
function U.EncodeIDs(ids)
  local sorted = {}
  for i, id in ipairs(ids) do sorted[i] = id end
  table.sort(sorted)
  local out, previous = {}, 0
  for _, id in ipairs(sorted) do
    local delta, digits = id - previous, ""
    repeat
      local d = delta % 36
      digits = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(d + 1, d + 1) .. digits
      delta = math.floor(delta / 36)
    until delta == 0
    out[#out + 1] = digits
    previous = id
  end
  return table.concat(out, "."), #sorted
end
function U.DecodeIDs(text)
  local ids, previous = {}, 0
  for _, digits in ipairs(U.Split(text, ".")) do
    local delta = tonumber(digits, 36)
    if delta then
      previous = previous + delta
      ids[#ids + 1] = previous
    end
  end
  return ids
end
function U.IDSet(text)
  local set = {}
  for _, id in ipairs(U.DecodeIDs(text)) do set[id] = true end
  return set
end

-- Character names as Forever shows them: "First Last". Whisper senders can carry a "-Realm" suffix elsewhere; it
-- is dropped, and spaces are kept.
function U.Name(name)
  if type(name) ~= "string" or name == "" then return nil end
  name = name:gsub("%-[^%s]*$", "")
  return name ~= "" and name or nil
end
function U.MyName()
  return U.Name(GetUnitName("player", true))
end

-- The unit of a group member, by name (as U.Name gives it), or nil.
function U.GroupUnit(name)
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = (raid and "raid" or "party") .. i
    if U.Name(GetUnitName(unit, true)) == name then return unit end
  end
end

-- A character's class ("PRIEST"): from their snapshot, else from the game while they're you or in your group.
function U.ClassOf(name, snapshot)
  if snapshot and snapshot.class then return snapshot.class end
  local unit = name and (name == U.MyName() and "player" or U.GroupUnit(name))
  return unit and select(2, UnitClass(unit)) or nil
end

-- `text` (by default the character's first name) in the colour of `class`.
function U.ClassName(name, class, text)
  text = text or ((name or "?"):match("^(%S+)") or name or "?")
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if not c then return text end
  return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text)
end

function U.Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

-- "3 minutes ago" etc.
function U.Ago(at)
  if not at then return "never" end
  local seconds = math.max(0, time() - at)
  if seconds < 90 then return "just now" end
  if seconds < 5400 then return math.floor(seconds / 60 + 0.5) .. " minutes ago" end
  if seconds < 129600 then return math.floor(seconds / 3600 + 0.5) .. " hours ago" end
  return math.floor(seconds / 86400 + 0.5) .. " days ago"
end

-- How long ago `at` was, compact: "now", "2 mins", "3 hours", "2 days"; `short`: "2m", "3h", "2d".
function U.Age(at, short)
  if not at then return "never" end
  local seconds = math.max(0, time() - at)
  if seconds < 90 then return "now" end
  local n, unit, abbr
  if seconds < 5400 then n, unit, abbr = math.floor(seconds / 60 + 0.5), "min", "m"
  elseif seconds < 129600 then n, unit, abbr = math.floor(seconds / 3600 + 0.5), "hour", "h"
  else n, unit, abbr = math.floor(seconds / 86400 + 0.5), "day", "d" end
  if short then return n .. abbr end
  return n .. " " .. unit .. (n == 1 and "" or "s")
end
