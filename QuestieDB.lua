-- QuestTogetherApart: what QuestieDB knows about a quest, when QuestieDB is installed (it comes with Questie). An
-- optional extra: nothing depends on it, and without it the catch-up view simply has fewer filters. Used through
-- QuestieDB's public API (GetLibQuestieDB, contract 6; its docs/api.md): Quest.GetAll and Enum.classKeys /
-- Enum.raceMaskById. The deprecated LibQuestieDB global is never read.
--
-- Forever's quest categories (zoneOrSort as a negative number; wago.tools QuestSort, wowf 1.60.1): the class ones
-- and the professions (Camping, Forever's own, counted with them).

local _, A = ...

local CLASS_SORT = { [61] = "WARLOCK", [81] = "WARRIOR", [82] = "SHAMAN", [141] = "PALADIN", [161] = "MAGE",
  [162] = "ROGUE", [261] = "HUNTER", [262] = "PRIEST", [263] = "DRUID" }
local PROFESSION_SORT = { [24] = true, [101] = true, [121] = true, [181] = true, [182] = true, [201] = true,
  [264] = true, [304] = true, [324] = true, [666] = true }
local FIELDS = { "name", "questLevel", "requiredClasses", "requiredRaces", "requiredSkill", "zoneOrSort", "objectives",
  "requiredLevel", "preQuestSingle", "preQuestGroup", "nextQuestInChain", "childQuests", "exclusiveTo",
  "breadcrumbForQuestId", "breadcrumbs", "startedBy" }

local lib -- nil: not looked for yet; false: not there

function A:QuestieDB()
  if lib == nil then
    lib = false
    if type(GetLibQuestieDB) == "function" then
      local ok, found = pcall(GetLibQuestieDB, 6, "QuestTogetherApart")
      if ok and type(found) == "table" and type(found.Quest) == "table" and type(found.Quest.GetAll) == "function" then
        lib = found
      end
    end
  end
  return lib or nil
end

-- Is bit `flag` (a power of two) set in `mask`? Masks can pass 32 bits, so plain arithmetic, no bit library.
local function Has(mask, flag)
  return math.floor(mask / flag) % 2 == 1
end

-- A stable text for a value (objectives: nested tables of IDs), to compare two quests' objectives.
local function Key(value)
  if type(value) ~= "table" then return tostring(value) end
  local keys = {}
  for k in pairs(value) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Key(value[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

local function IDs(value)
  local out = {}
  if type(value) == "table" then
    for _, id in ipairs(value) do if tonumber(id) and id > 0 then out[#out + 1] = id end end
  end
  return out
end

local cache = {}
-- What QuestieDB says about a quest, or nil (no QuestieDB, or a quest it lacks):
--   name, level, requiredLevel, classes, races, profession, classSort, objectives (a comparable text), zone (an
--   area ID, or nil for category quests), preSingle (any one of these first), preGroup (all of these first), next,
--   children (unlocked by it), exclusive (only one of them can be done), breadcrumbFor (leads to that quest),
--   breadcrumbs, startedBy ({ npcs, objects, items })
function A:QuestFacts(id)
  local db = self:QuestieDB()
  if not db or not id then return nil end
  if cache[id] ~= nil then return cache[id] or nil end
  local ok, v = pcall(db.Quest.GetAll, id, FIELDS)
  if not ok or type(v) ~= "table" then cache[id] = false; return nil end
  local f = {}
  for i, key in ipairs(FIELDS) do f[key] = v[i] end
  local sort = tonumber(f.zoneOrSort) or 0
  local starters = type(f.startedBy) == "table" and f.startedBy or {}
  local facts = { name = f.name, level = tonumber(f.questLevel) or 0, requiredLevel = tonumber(f.requiredLevel) or 0,
    classes = tonumber(f.requiredClasses) or 0, races = tonumber(f.requiredRaces) or 0,
    profession = type(f.requiredSkill) == "table" or (sort < 0 and PROFESSION_SORT[-sort] == true),
    classSort = sort < 0 and CLASS_SORT[-sort] or nil, objectives = Key(f.objectives),
    zone = sort > 0 and sort or nil, preSingle = IDs(f.preQuestSingle), preGroup = IDs(f.preQuestGroup),
    next = tonumber(f.nextQuestInChain) ~= 0 and tonumber(f.nextQuestInChain) or nil, children = IDs(f.childQuests),
    exclusive = IDs(f.exclusiveTo), breadcrumbs = IDs(f.breadcrumbs),
    breadcrumbFor = tonumber(f.breadcrumbForQuestId) ~= 0 and tonumber(f.breadcrumbForQuestId) or nil,
    startedBy = { npcs = IDs(starters[1]), objects = IDs(starters[2]), items = IDs(starters[3]) } }
  cache[id] = facts
  return facts
end

local zoneNames = {}
function A:ZoneName(areaID)
  if not areaID then return nil end
  if zoneNames[areaID] == nil then
    local name = C_Map and C_Map.GetAreaInfo and self.U.Try(C_Map.GetAreaInfo, areaID)
    zoneNames[areaID] = type(name) == "string" and name ~= "" and name or false
  end
  return zoneNames[areaID] or nil
end

-- Where a quest starts: { zone = name or nil, giver = name or nil }.
function A:QuestStart(id)
  local facts, db = self:QuestFacts(id), self:QuestieDB()
  if not facts then return nil end
  local start = { zone = self:ZoneName(facts.zone) }
  local s = facts.startedBy
  local function Read(entity, ids, field)
    if not ids[1] or type(db[entity]) ~= "table" or type(db[entity][field]) ~= "function" then return nil end
    local ok, value = pcall(db[entity][field], ids[1])
    return ok and value or nil
  end
  start.giver = Read("Npc", s.npcs, "name") or Read("Object", s.objects, "name") or Read("Item", s.items, "name")
  if not start.zone then
    local area = tonumber(Read("Npc", s.npcs, "zoneID")) or tonumber(Read("Object", s.objects, "zoneID"))
    start.zone = area and area > 0 and self:ZoneName(area) or nil
  end
  return start
end

-- Is the quest for another class than `classFile` (e.g. "PRIEST")?
function A:IsOtherClassQuest(facts, classFile)
  if not facts or not classFile then return false end
  if facts.classSort and facts.classSort ~= classFile then return true end
  local keys = self:QuestieDB().Enum and self:QuestieDB().Enum.classKeys
  local flag = keys and keys[classFile]
  return facts.classes ~= 0 and type(flag) == "number" and flag > 0 and not Has(facts.classes, flag)
end

-- Is the quest for other races than `raceID` (the third return of UnitRace)?
function A:IsOtherRaceQuest(facts, raceID)
  if not facts or not raceID or facts.races == 0 then return false end
  local masks = self:QuestieDB().Enum and self:QuestieDB().Enum.raceMaskById
  local flag = masks and masks[raceID]
  return type(flag) == "number" and flag > 0 and not Has(facts.races, flag)
end
