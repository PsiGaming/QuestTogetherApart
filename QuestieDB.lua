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
local FIELDS = { "name", "questLevel", "requiredClasses", "requiredRaces", "requiredSkill", "zoneOrSort", "objectives" }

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

local cache = {}
-- { name, level, classes, races, profession, classSort, objectives } or nil (no QuestieDB, or a quest it lacks).
function A:QuestFacts(id)
  local db = self:QuestieDB()
  if not db then return nil end
  if cache[id] ~= nil then return cache[id] or nil end
  local ok, v = pcall(db.Quest.GetAll, id, FIELDS)
  if not ok or type(v) ~= "table" then cache[id] = false; return nil end
  local sort = tonumber(v[6]) or 0
  local facts = { name = v[1], level = tonumber(v[2]) or 0, classes = tonumber(v[3]) or 0, races = tonumber(v[4]) or 0,
    profession = type(v[5]) == "table" or (sort < 0 and PROFESSION_SORT[-sort] == true),
    classSort = sort < 0 and CLASS_SORT[-sort] or nil, objectives = Key(v[7]) }
  cache[id] = facts
  return facts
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
