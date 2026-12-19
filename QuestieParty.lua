-- QuestTogetherApart: party members' quests from Questie (option "Show Questie users' quests", on by default).
-- Questie tells its party about its quests on its own addon-message prefix "questie": a full quest log on request,
-- then each quest's progress and each quest dropped. We read those messages (our own decoder of its format; no
-- Questie code is used) and show the quests in the party quest log. Memory only: nothing is saved, and a member's
-- quests go when they leave the group.
--
-- What Questie sends (Questie 12.21, QuestieComms message version 5): for each quest that has objectives in
-- Questie's database, its ID and per objective an ID (NPC, item, object), a type letter and the counts. No titles,
-- no objective text, no completed quests, and quests without objectives are not sent.
--
-- Asking: Questie asks the party for their logs when it joins a group and on login or /reload in a group; the
-- answers are whispered to whoever asked. With Questie loaded here, it does the asking and we only listen (we see
-- its answers too). Without it, we send the same request at the same moments.
--
-- The format: AceComm parts (a first byte of 1 / 2 / 3 = first / middle / last part, 4 = escaped single message),
-- then a byte stream where byte 0 is sent as 238 and 237 / 238 as 237 followed by 1 / 2. The stream holds one
-- table { [1] = packet }; each value starts with a type byte (above 31: a number, the byte minus 32). Strings
-- longer than 4 bytes that already appeared in the message may be sent again as their 32-bit hash.

local _, A = ...
local U = A.U

local PREFIX, MESSAGE_VERSION = "questie", 5
local UPDATE, REMOVE, ASK, LOG = 1, 2, 11, 12

A.questie = {} -- party member -> { quests[id] = { objectives[] = { id, type, current, required } }, at }

---------------------------------------------------------------------------
-- Reading the format
---------------------------------------------------------------------------

local function Hash(text)
  local h = 5381
  for i = 1, #text do h = (31 * h + text:byte(i)) % 4294967296 end
  return h
end

-- The stream's bytes, unescaped.
local function Bytes(message)
  local out, i, n = {}, 1, #message
  while i <= n do
    local b = message:byte(i)
    if b == 238 then b = 0
    elseif b == 237 then i = i + 1; b = message:byte(i) == 1 and 237 or 238 end
    out[#out + 1] = b
    i = i + 1
  end
  return out
end

-- Decodes a message into its packet; errors on a malformed one (the caller uses pcall).
local function Decode(message)
  local bytes, p, hashes = Bytes(message), 1, {}
  local function Byte()
    local b = bytes[p]
    if not b then error("message ends early") end
    p = p + 1
    return b
  end
  local function Unsigned(count)
    local v = 0
    for _ = 1, count do v = v * 256 + Byte() end
    return v
  end
  local function Str(length)
    local chars = {}
    for i = 1, length do chars[i] = string.char(Byte()) end
    return table.concat(chars)
  end
  local function Remember(v)
    if type(v) == "string" then
      local h = Hash(v)
      if hashes[h] == nil then hashes[h] = v end
    end
  end
  local Value
  local function Table(count)
    local t = {}
    for _ = 1, count do
      local k = Value(); Remember(k)
      local v = Value(); Remember(v)
      if k ~= nil then t[k] = v end
    end
    return t
  end
  local function Array(count)
    local t = {}
    for i = 1, count do t[i] = Value(); Remember(t[i]) end
    return t
  end
  local function Float()
    local bits = Unsigned(4)
    local sign = bits >= 2147483648 and -1 or 1
    local exponent = math.floor(bits / 8388608) % 256
    local mantissa = bits % 8388608
    if exponent == 0 and mantissa == 0 then return 0 end
    return sign * math.ldexp(1 + mantissa / 8388608, exponent - 127)
  end
  local readers = {
    [1] = function() return nil end, [18] = function() return nil end, [19] = function() return nil end,
    [2] = function() return Unsigned(4) end, [3] = function() return -Unsigned(4) end,
    [4] = function() return Unsigned(8) end, [5] = function() return -Unsigned(8) end,
    [6] = Float,
    [7] = function() return Str(Byte()) end, [8] = function() return Str(Unsigned(2)) end,
    [9] = function() return hashes[Unsigned(4)] end,
    [10] = function() return Table(Byte()) end, [11] = function() return Table(Unsigned(2)) end,
    [12] = function() return Byte() end, [13] = function() return -Byte() end,
    [14] = function() return Unsigned(2) end, [15] = function() return -Unsigned(2) end,
    [16] = function() return false end, [17] = function() return true end,
    [20] = function() return Array(Byte()) end, [21] = function() return Array(Unsigned(2)) end,
    [22] = function() return Array(Unsigned(4)) end,
  }
  Value = function()
    local kind = Byte()
    if kind > 31 then return kind - 32 end
    local reader = readers[kind]
    if not reader then error("unknown type " .. kind) end
    return reader()
  end
  local top = Table(1)
  return top[1]
end

-- AceComm parts, joined per sender and channel.
local parts = {}
local function Join(message, channel, sender)
  local key = sender .. "\t" .. channel
  local control = message:byte(1)
  if control == 1 then parts[key] = { message:sub(2) }; return nil end
  if control == 2 then
    if parts[key] then table.insert(parts[key], message:sub(2)) end
    return nil
  end
  if control == 3 then
    local list = parts[key]
    parts[key] = nil
    if not list then return nil end
    list[#list + 1] = message:sub(2)
    return table.concat(list)
  end
  if control == 4 then return message:sub(2) end
  if control and control <= 9 then return nil end
  return message
end

---------------------------------------------------------------------------
-- Their quests
---------------------------------------------------------------------------

-- A kept character continues from their saved quests (Players.lua) until a full log replaces them.
local function Member(name)
  local m = A.questie[name]
  if not m then
    local kept = A.db.kept[name]
    m = { quests = kept and kept.quests or {} }
    A.questie[name] = m
  end
  m.at = time()
  return m
end

-- The unit of a group member, by name (as U.Name gives it), or nil.
local function UnitOf(name)
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = (raid and "raid" or "party") .. i
    if U.Name(GetUnitName(unit, true)) == name then return unit end
  end
end

-- The flat list of a full quest log block: entry count, then per quest its ID, objective count and per objective
-- ID, type byte, current, required. Questie counts quests it then leaves out, so the list can end early.
local function ReadBlock(m, list)
  local p = 2
  local ids = {}
  for _ = 1, tonumber(list[1]) or 0 do
    local id, count = list[p], list[p + 1]
    if not id or not count then break end
    p = p + 2
    local objectives = {}
    for n = 1, count do
      if list[p + 1] == nil then break end
      objectives[n] = { id = list[p] ~= 0 and list[p] or nil, type = string.char(list[p + 1]), current = list[p + 2],
        required = list[p + 3] }
      p = p + 4
    end
    m.quests[id] = { objectives = objectives }
    ids[#ids + 1] = id
  end
  return ids
end

local function ReadUpdate(m, quest)
  if type(quest) ~= "table" or not tonumber(quest.id) then return {} end
  local objectives, indexes = {}, {}
  for index in pairs(type(quest.objectives) == "table" and quest.objectives or {}) do
    if tonumber(index) then indexes[#indexes + 1] = index end
  end
  table.sort(indexes)
  for _, index in ipairs(indexes) do
    local o = quest.objectives[index]
    objectives[#objectives + 1] = { id = o.id, type = o.typ, current = o.ful, required = o.req }
  end
  m.quests[quest.id] = { objectives = objectives }
  return { quest.id }
end

-- A full log comes in blocks 3 seconds apart: drawn once, 4 seconds after the last block.
local logTimer
local function Changed(full)
  if logTimer then logTimer:Cancel(); logTimer = nil end
  if not full then return A:FriendDataChanged() end
  logTimer = C_Timer.NewTimer(4, function() logTimer = nil; A:FriendDataChanged() end)
end

local seen = {} -- msgId -> messages logged in full this session (debug data)
local function Handle(packet, channel, sender, bytes)
  if type(packet) ~= "table" or math.floor(tonumber(packet.msgVer) or 0) ~= MESSAGE_VERSION then
    A:Debug("questie", { sender = sender, channel = channel, bytes = bytes,
      problem = "message version " .. tostring(type(packet) == "table" and packet.msgVer) })
    return
  end
  local id = packet.msgId
  local m = Member(sender)
  A:SeeAddon(sender, "questie", type(packet.ver) == "string" and packet.ver or nil)
  local changed = {}
  if id == LOG and type(packet[1]) == "table" then
    -- A full log's blocks come 3 seconds apart; the first block of a new one starts the list afresh (quests
    -- they finished or dropped while apart go).
    if not m.logAt or time() - m.logAt > 10 then m.quests = {} end
    m.logAt = time()
    changed = ReadBlock(m, packet[1])
  elseif id == UPDATE then changed = ReadUpdate(m, packet.quest)
  elseif id == REMOVE and tonumber(packet.id) then m.quests[packet.id] = nil end
  seen[id] = (seen[id] or 0) + 1
  A:Debug("questie", { sender = sender, channel = channel, msgId = id, version = packet.ver, bytes = bytes,
    quests = #changed, packet = seen[id] <= 5 and packet or nil })
  if #changed > 0 then A:RequestTitles(changed) end
  A:SaveKept(sender, "questie", m.quests, UnitOf(sender))
  Changed(id == LOG)
end

A:On("CHAT_MSG_ADDON", function(_, prefix, message, channel, sender)
  if prefix ~= PREFIX or not A.db or not A.db.questieCompat or type(message) ~= "string" then return end
  local name = U.Name(sender)
  if not name or name == U.MyName() or not UnitOf(name) then return end
  local text = Join(message, channel, sender)
  if not text then return end
  -- A message we can't read goes to the debug data only, never to chat.
  local ok, problem = pcall(function() Handle(Decode(text), channel, name, #text) end)
  if not ok then A:Debug("questie", { sender = name, channel = channel, bytes = #text, problem = tostring(problem) }) end
end)

---------------------------------------------------------------------------
-- Asking (only without Questie here)
---------------------------------------------------------------------------

-- Questie's request: { ver, msgVer, msgId } as its format writes it. The version is 0.0.0, so no Questie ever
-- tells its user that a newer Questie exists because of us.
local function Str(text) return "\7" .. string.char(#text) .. text end
local REQUEST = "!" .. "\10\3" .. Str("ver") .. Str("0.0.0") .. Str("msgVer") .. string.char(32 + MESSAGE_VERSION)
  .. Str("msgId") .. string.char(32 + ASK)

local lastAsked = 0
local function Ask()
  if not A.db or not A.db.questieCompat or C_AddOns.IsAddOnLoaded("Questie") then return end
  if (GetNumGroupMembers() or 0) == 0 or time() - lastAsked < 30 then return end
  lastAsked = time()
  C_ChatInfo.SendAddonMessage(PREFIX, REQUEST, IsInRaid() and "RAID" or "PARTY")
  A:Debug("questie", { asked = true })
end

A:On("PLAYER_LOGIN", function()
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  C_Timer.After(10, Ask)
end)
A:On("GROUP_JOINED", function() C_Timer.After(2, Ask) end)

A:On("GROUP_ROSTER_UPDATE", function()
  local changed = false
  for name in pairs(A.questie) do
    if not UnitOf(name) then A.questie[name] = nil; changed = true end
  end
  if changed then A:FriendDataChanged() end
end)

---------------------------------------------------------------------------
-- For the party quest log
---------------------------------------------------------------------------

-- An objective's text: from your own log when you have the quest, else the NPC, item or object's name from
-- QuestieDB, else "Objective n"; with their counts.
local ENTITY = { m = "Npc", i = "Item", o = "Object" }
local function ObjectiveText(n, o, mine)
  local base = mine and mine.objectives and mine.objectives[n] and mine.objectives[n].text
  base = base and base:gsub(":%s*%d+%s*/%s*%d+%s*$", "") or nil
  local db = A:QuestieDB()
  if not base and db and o.id and ENTITY[o.type] and type(db[ENTITY[o.type]]) == "table"
    and type(db[ENTITY[o.type]].name) == "function" then
    local ok, name = pcall(db[ENTITY[o.type]].name, o.id)
    if ok and type(name) == "string" and name ~= "" then base = name end
  end
  base = base or ("Objective " .. n)
  if o.required and o.required > 1 then return base .. ": " .. (o.current or 0) .. "/" .. o.required end
  return base
end

-- A character's quests from Questie as a snapshot (no completed quests): a party member's live data, else a kept
-- character's saved data (with savedAt); nil when there's neither. `own`: your own snapshot (objective texts and
-- zones of the quests you share).
function A:QuestieSnapshot(name, own)
  if not self.db.questieCompat then return nil end
  local m = self.questie[name]
  local kept = self.db.kept[name]
  if not m and kept and kept.source == "questie" and kept.quests then m = kept end
  if not m then return nil end
  local mine = {}
  for _, q in ipairs(own and own.quests or {}) do mine[q.id] = q end
  local quests = {}
  for id, q in pairs(m.quests) do
    local facts = self:QuestFacts(id)
    local objectives, complete = {}, #q.objectives > 0
    for n, o in ipairs(q.objectives) do
      local finished = o.required ~= nil and (o.current or 0) >= o.required
      complete = complete and finished
      objectives[n] = { text = ObjectiveText(n, o, mine[id]), finished = finished, current = o.current,
        required = o.required }
    end
    quests[#quests + 1] = { id = id, title = self:QuestTitle(id) or (facts and facts.name),
      level = self:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or nil,
      zone = mine[id] and mine[id].zone or (facts and self:ZoneName(facts.zone)), complete = complete,
      objectives = objectives }
  end
  table.sort(quests, function(a, b) return a.id < b.id end)
  local unit = UnitOf(name)
  return { class = unit and select(2, UnitClass(unit)) or (kept and kept.class),
    level = unit and UnitLevel(unit) or (kept and kept.level), quests = quests, source = "questie",
    savedAt = m == kept and kept.savedAt or nil }
end
