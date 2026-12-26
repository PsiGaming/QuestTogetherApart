-- QuestTogetherApart: other players. Two things:
--   Profiles   which of the three quest addons a character runs (qta = QuestTogetherApart, qt = QuestTogether,
--              questie = Questie; each { version, at }), from their messages. Saved (db.playerAddons) for paired
--              friends' characters and kept characters; for everyone else this session only.
--   Keep list  characters who don't run QuestTogetherApart (QuestTogether / Questie users): what their addon
--              shares while you're grouped is saved, so their quests stay visible after they leave
--              (db.kept[name] = { addedAt, source, savedAt, class, level, quests }). One character at a time,
--              added by hand. QuestTogetherApart users are paired instead (Sync.lua), never kept.

local _, A = ...
local U = A.U

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------

local session = {}

local function IsFriendCharacter(name)
  for _, person in pairs(A.db.people) do
    if person.known[name] then return true end
  end
  return false
end

-- Is `name` a character of a paired friend?
function A:IsPaired(name) return IsFriendCharacter(name) end

function A:Profile(name)
  return self.db.playerAddons[name] or session[name]
end

function A:SeeAddon(name, addon, version)
  if not name or not self.db then return end
  local p = self:Profile(name)
  local e = p and p[addon]
  if e and time() - e.at < 60 and (not version or version == e.version) then return end
  if not p then p = {}; session[name] = p end
  p[addon] = { version = version or (e and e.version), at = time() }
  if not self.db.playerAddons[name] and (self.db.kept[name] or IsFriendCharacter(name)) then
    self.db.playerAddons[name], session[name] = p, nil
  end
end

-- "QuestTogetherApart 0.1-test.03, Questie 12.21.0", or nil when nothing was seen.
local ADDON_NAMES = { { "qta", "QuestTogetherApart" }, { "qt", "QuestTogether" }, { "questie", "Questie" } }
function A:AddonsText(name)
  local p, out = self:Profile(name), {}
  for _, a in ipairs(ADDON_NAMES) do
    local e = p and p[a[1]]
    if e then out[#out + 1] = a[2] .. (e.version and (" " .. e.version) or "") end
  end
  return #out > 0 and table.concat(out, ", ") or nil
end

function A:RunsQTA(name)
  local p = self:Profile(name)
  return (p and p.qta ~= nil) or self.party[name] ~= nil or IsFriendCharacter(name)
end

---------------------------------------------------------------------------
-- Keep list
---------------------------------------------------------------------------

function A:KeepCharacter(name, on)
  name = U.Name(name)
  if not name and UnitIsPlayer("target") then name = U.Name(GetUnitName("target", true)) end
  if not name then self:Print("type a character's full name (\"First Last\"), or target them."); return end
  if not on then
    self.db.kept[name] = nil
    self.db.loaded[name] = nil
    self:Print("no longer keeping " .. name .. "'s quests.")
  elseif name == U.MyName() or self.db.mine[name] or self.db.characters[name] then
    self:Print(name .. " is one of your characters.")
    return
  elseif self:RunsQTA(name) then
    self:Print(name .. " runs QuestTogetherApart: pair with them instead (Friends page).")
    return
  else
    self.db.kept[name] = self.db.kept[name] or { addedAt = time() }
    if session[name] then self.db.playerAddons[name], session[name] = session[name], nil end
    self:Print("keeping " .. name .. "'s quests from QuestTogether or Questie while you're grouped.")
  end
  self:FriendsChanged()
  self:FriendDataChanged()
end

-- Saves what `source` ("questie") shares about a kept character: their quests table as the source keeps it.
function A:SaveKept(name, source, quests, unit)
  local k = self.db.kept[name]
  if not k or self:RunsQTA(name) then return end
  k.source, k.savedAt, k.quests = source, time(), quests
  if unit then k.class, k.level = select(2, UnitClass(unit)), UnitLevel(unit) end
end
