-- QuestTogetherApart: what we know about a quest. From our own table in the QuestTogetherApart_Quests companion
-- (loaded on demand, the first time a quest fact is needed; built by tools/build-quests.py from AllTheThings' and
-- QuestieDB's Forever data, merged and checked against players' turned-in quests): names, levels, where a quest
-- starts, what it needs first, class/faction/race, profession quests, copies, and names of quest givers and of
-- what objectives ask for. QuestieDB (QuestieDB.lua), when installed (on its own or with Questie), fills in quests
-- missing from our table, whole quests only: for a quest we know, our table is the only source.
-- Chains, versions and labels are in Chains.lua, from the same table (A:QuestData()).

local _, A = ...
local U = A.U

local COMPANION = "QuestTogetherApart_Quests"
local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128,
  WARLOCK = 256, DRUID = 1024 }
local FACTION_RACES = { A = 1 + 4 + 8 + 64, H = 2 + 16 + 32 + 128 }
local EMPTY = {}

---------------------------------------------------------------------------
-- The table
---------------------------------------------------------------------------

local function Lines(text) return U.Split((text or "") .. "", "\n") end

local data -- decoded table; false when the companion can't be loaded
function A:QuestData()
  if data ~= nil then return data or nil end
  data = false
  if type(rawget(_G, "QuestTogetherApartQuestsData")) ~= "table" and C_AddOns and C_AddOns.LoadAddOn then
    U.Try(C_AddOns.LoadAddOn, COMPANION)
  end
  local raw = rawget(_G, "QuestTogetherApartQuestsData")
  if type(raw) ~= "table" then
    self:Debug("quests", { loaded = false })
    return nil
  end
  local d = { source = raw.source, known = {}, name = {}, level = {}, req = {}, start = {}, entity = { n = {}, o = {},
    i = {} }, pre = raw.pre or {}, any = raw.any or {}, alt = raw.alt or {}, crumb = raw.crumb or {},
    crumbFor = raw.crumbFor or {}, races = raw.races or {}, labels = raw.labels or {}, prof = U.IDSet(raw.prof),
    class = {}, faction = {}, next = {}, same = {}, copy = {}, finish = {}, together = U.IDSet(raw.together or ""),
    escort = U.IDSet(raw.escort or ""), fight = U.IDSet(raw.fight or "") }
  -- Per quest, in the order of `known`.
  local order = U.DecodeIDs(raw.known)
  local names, refs, ends = Lines(raw.name), U.Split(raw.start or "", "."), U.Split(raw.finish or "", ".")
  local places = {}
  for n, text in ipairs(U.Split(raw.places or "", ";")) do
    local f = U.Split(text .. ",,,,,", ",")
    places[n] = { kind = f[1], id = tonumber(f[2]), map = tonumber(f[3]), x = tonumber(f[4]), y = tonumber(f[5]),
      area = tonumber(f[6]) }
  end
  for n, q in ipairs(order) do
    d.known[q] = true
    if names[n] and names[n] ~= "" then d.name[q] = names[n] end
    local level = (raw.level or ""):byte(n)
    if level and level > 32 then d.level[q] = level - 32 end
    local req = (raw.req or ""):byte(n)
    if req and req > 32 then d.req[q] = req - 32 end
    local place = refs[n] and refs[n] ~= "" and places[tonumber(refs[n], 36)]
    if place then d.start[q] = place end
    local last = ends[n] and ends[n] ~= "" and places[tonumber(ends[n], 36)]
    if last then d.finish[q] = last end
  end
  for kind, key in pairs({ n = "npc", o = "object", i = "item" }) do
    local e = raw[key] or EMPTY
    local ids, list = U.DecodeIDs(e.ids), Lines(e.names)
    for n, id in ipairs(ids) do d.entity[kind][id] = list[n] end
  end
  for class, list in pairs(raw.class or {}) do
    for id in pairs(U.IDSet(list)) do
      d.class[id] = d.class[id] or {}
      d.class[id][class] = true
    end
  end
  for faction, list in pairs(raw.faction or {}) do
    for id in pairs(U.IDSet(list)) do d.faction[id] = faction end
  end
  for _, relation in ipairs({ d.pre, d.any }) do
    for q, ps in pairs(relation) do
      for _, p in ipairs(ps) do
        d.next[p] = d.next[p] or {}
        table.insert(d.next[p], q)
      end
    end
  end
  for _, group in ipairs(raw.same or EMPTY) do
    for _, q in ipairs(group) do d.same[q] = group end
  end
  for _, group in ipairs(raw.copies or EMPTY) do
    for _, q in ipairs(group) do d.copy[q] = group[1] end
  end
  data = d
  self:Debug("quests", { loaded = true, source = raw.source })
  return d
end

-- Is our quest table there (the companion installed and loadable)?
function A:QuestDataAvailable() return self:QuestData() ~= nil end

-- Do we know quest facts at all (our table, or QuestieDB)?
function A:QuestFactsAvailable() return self:QuestDataAvailable() or self:QuestieDB() ~= nil end

-- Does our table have quest `q`?
function A:KnownQuest(q)
  local d = self:QuestData()
  return d ~= nil and d.known[q] == true
end

---------------------------------------------------------------------------
-- Facts
---------------------------------------------------------------------------

local function Mask(classes)
  local mask = 0
  for class in pairs(classes or EMPTY) do mask = mask + (CLASS_BITS[class] or 0) end
  return mask
end

local cache = {}
-- What we know about a quest, or nil: name, level, requiredLevel, classes (a class mask; 0: any), races (a race
-- mask; 0: any), profession, classSort (QuestieDB only), objectives (a text that's the same for copies), zone (an
-- area ID), preSingle (any one of these first), preGroup (all of these first), next, children (unlocked by it),
-- exclusive (only one of them can be done), breadcrumbFor (leads to that quest), breadcrumbs, startedBy ({ npcs,
-- objects, items }). Our table first; QuestieDB for quests it lacks.
function A:QuestFacts(id)
  if not id then return nil end
  if cache[id] ~= nil then return cache[id] or nil end
  local d = self:QuestData()
  if not (d and d.known[id]) then
    local facts = self:QuestieFacts(id)
    cache[id] = facts or false
    return facts
  end
  local start = d.start[id]
  local kinds = { n = "npcs", o = "objects", i = "items" }
  local startedBy = { npcs = {}, objects = {}, items = {} }
  if start and kinds[start.kind] and start.id then startedBy[kinds[start.kind]] = { start.id } end
  local races = d.races[id] or (d.faction[id] and FACTION_RACES[d.faction[id]]) or 0
  local facts = { name = d.name[id], level = d.level[id] or 0, requiredLevel = d.req[id] or 0,
    classes = Mask(d.class[id]), races = races, profession = d.prof[id] == true,
    objectives = tostring(d.copy[id] or id), zone = start and start.area,
    preSingle = d.any[id] or EMPTY, preGroup = d.pre[id] or EMPTY, children = d.next[id] or EMPTY,
    exclusive = d.alt[id] or EMPTY, breadcrumbFor = d.crumbFor[id], breadcrumbs = EMPTY, startedBy = startedBy }
  cache[id] = facts
  return facts
end

-- The name of a quest giver or objective target: kind "n" (creature), "o" (object) or "i" (item).
function A:EntityName(kind, id)
  local d = self:QuestData()
  local name = d and d.entity[kind] and d.entity[kind][id]
  if name then return name end
  return self:QuestieEntityName(kind, id)
end

local mapNames = {}
local function MapName(map)
  if not map then return nil end
  if mapNames[map] == nil then
    local info = C_Map and C_Map.GetMapInfo and U.Try(C_Map.GetMapInfo, map)
    mapNames[map] = type(info) == "table" and type(info.name) == "string" and info.name ~= "" and info.name or false
  end
  return mapNames[map] or nil
end

local function Place(s)
  return s and { zone = MapName(s.map) or A:ZoneName(s.area), giver = s.id and A:EntityName(s.kind, s.id),
    x = s.x, y = s.y } or nil
end

-- Where a quest starts: { zone = name or nil, giver = name or nil, x, y (0-100, when known) }.
function A:QuestStart(id)
  local d = self:QuestData()
  if not (d and d.known[id]) then return self:QuestieStart(id) end
  return Place(d.start[id])
end

-- Where a quest is turned in, the same way (our table only).
function A:QuestEnd(id)
  local d = self:QuestData()
  return d and Place(d.finish[id])
end

-- Does one player start this quest for the whole party (escorts, but also many "listen to X" quests)?
function A:StartsForGroup(id)
  local d = self:QuestData()
  return d ~= nil and d.together[id] == true
end

-- Is it an escort, protecting someone, or a staged fight? (All of these start for the whole party.)
function A:IsEscort(id)
  local d = self:QuestData()
  return d ~= nil and d.escort[id] == true
end

-- Is it one of the staged fights among them?
function A:IsFight(id)
  local d = self:QuestData()
  return d ~= nil and d.fight[id] == true
end

-- Is bit `flag` (a power of two) set in `mask`? Masks can pass 32 bits, so plain arithmetic, no bit library.
local function Has(mask, flag)
  return math.floor(mask / flag) % 2 == 1
end

-- Is the quest for another class than `classFile` (e.g. "PRIEST")?
function A:IsOtherClassQuest(facts, classFile)
  if not facts or not classFile then return false end
  if facts.classSort and facts.classSort ~= classFile then return true end
  local flag = CLASS_BITS[classFile]
  return facts.classes ~= 0 and flag ~= nil and not Has(facts.classes, flag)
end

-- Is the quest for other races than `raceID` (the third return of UnitRace: 1 Human, 2 Orc, 3 Dwarf, 4 Night Elf,
-- 5 Undead, 6 Tauren, 7 Gnome, 8 Troll; each race's bit is 2^(raceID - 1))?
function A:IsOtherRaceQuest(facts, raceID)
  if not facts or not raceID or facts.races == 0 then return false end
  return not Has(facts.races, 2 ^ (raceID - 1))
end
