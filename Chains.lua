-- QuestTogetherApart: quest chains, from our own quest table (Quests.lua, A:QuestData(): the QuestTogetherApart_Quests
-- companion). Per quest it gives what it needs first (all of, or any one of), lead-ins (not chain parts), the classes
-- and faction it's for, groups of quests that are one step for different classes or factions ("versions"), and
-- named chains with stages. A quest missing from our table is joined by what QuestieDB says about it, when
-- installed (A:QuestieFacts). A chain is always walked for someone (`who` = { class = "DRUID", faction = "A" | "H"
-- }, either may be unknown): only through the versions they can take, so a Druid's Tier 0.5 chain doesn't pull in
-- the other classes' steps. Parts are ordered so that each comes after what it needs, then by level.
-- Used by the quest tooltips (Tooltips.lua), the party quest log and Catch up (PartyLog.lua, CatchUp.lua) and
-- /qta query (Query.lua).

local _, A = ...
local U = A.U

local MAX = 40
local EMPTY = {}
local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128,
  WARLOCK = 256, DRUID = 1024 }
local FACTION_RACES = { A = 1 + 4 + 8 + 64, H = 2 + 16 + 32 + 128 }

local function Data() return A:QuestData() end

-- Is our quest table there (chains need it)?
function A:ChainsAvailable() return Data() ~= nil end

-- A quest missing from our table: QuestieDB's prerequisites and the quests it unlocks, as our table has them.
local function Fallback(q)
  local d = Data()
  if d and d.known[q] then return nil end
  return A:QuestieFacts(q)
end
local function Before(d, q)
  local f = Fallback(q)
  if f then
    local out = {}
    for _, p in ipairs(f.preGroup) do out[#out + 1] = p end
    for _, p in ipairs(f.preSingle) do out[#out + 1] = p end
    return out
  end
  local out = {}
  for _, p in ipairs(d.pre[q] or EMPTY) do out[#out + 1] = p end
  for _, p in ipairs(d.any[q] or EMPTY) do out[#out + 1] = p end
  return out
end
local function After(d, q)
  local f = Fallback(q)
  if f then
    local out = {}
    if f.next then out[1] = f.next end
    for _, c in ipairs(f.children) do out[#out + 1] = c end
    return out
  end
  return d.next[q] or EMPTY
end

---------------------------------------------------------------------------
-- Who can take what
---------------------------------------------------------------------------

-- You: your class and faction.
function A:Me()
  local _, class = UnitClass("player")
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  return { class = class, faction = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil }
end

-- The faction of a saved character: the one most of the faction quests they've turned in or have are for; yours when
-- they have none. Without one, their chains would hold both factions' versions of each step.
local factions = setmetatable({}, { __mode = "k" }) -- snapshot -> "A" | "H"
local function FactionFrom(snapshot)
  local d = Data()
  if not d or not snapshot then return nil end
  if not factions[snapshot] then
    local count = { A = 0, H = 0 }
    local function Count(id)
      local faction = d.faction[id]
      if faction then count[faction] = count[faction] + 1 end
    end
    for id in pairs(snapshot.completed and U.IDSet(snapshot.completed) or EMPTY) do Count(id) end
    for _, q in ipairs(snapshot.quests or EMPTY) do Count(q.id) end
    factions[snapshot] = count.A > count.H and "A" or count.H > count.A and "H" or A:Me().faction
  end
  return factions[snapshot]
end

-- Someone's class and faction: from the game while they're you or in your group, else from their snapshot.
function A:WhoOf(name, snapshot)
  if name == U.MyName() then return self:Me() end
  local unit = U.GroupUnit(name)
  local faction = unit and UnitFactionGroup and UnitFactionGroup(unit)
  return { class = U.ClassOf(name, snapshot),
    faction = faction == "Alliance" and "A" or faction == "Horde" and "H" or FactionFrom(snapshot) }
end

-- Can `who` take quest `q`? false and "class" / "faction" when not. Unknown quests, classes or factions: yes.
function A:QuestOpenTo(q, who)
  local d = Data()
  if not d or not who then return true end
  local f = Fallback(q)
  if f then
    local bit = who.class and CLASS_BITS[who.class]
    if f.classes ~= 0 and bit and math.floor(f.classes / bit) % 2 ~= 1 then return false, "class" end
    local races = who.faction and FACTION_RACES[who.faction]
    local low = f.races % 4294967296
    if low ~= 0 and races then
      -- Open when a race of their faction is among the quest's races.
      local open, raceBit = false, 1
      while raceBit <= 128 do
        if math.floor(low / raceBit) % 2 == 1 and math.floor(races / raceBit) % 2 == 1 then open = true end
        raceBit = raceBit * 2
      end
      if not open then return false, "faction" end
    end
    return true
  end
  local classes = d.class[q]
  if classes and who.class and not classes[who.class] then return false, "class" end
  local faction = d.faction[q]
  if faction and who.faction and faction ~= who.faction then return false, "faction" end
  return true
end

-- The versions of quest `q`: the quests that are the same step for other classes or factions (q included).
function A:QuestVersions(q)
  local d = Data()
  return d and d.same[q] or { q }
end

-- `who`'s version of quest `q`: the version in their log or turned in (log, done: sets), else the one they can take.
-- nil and "class" / "faction" when no version is open to them.
function A:VersionFor(q, who, log, done)
  local versions = self:QuestVersions(q)
  for _, v in ipairs(versions) do
    if (log and log[v]) or (done and done[v]) then return v end
  end
  if self:QuestOpenTo(q, who) then return q end
  for _, v in ipairs(versions) do
    if self:QuestOpenTo(v, who) then return v end
  end
  return nil, select(2, self:QuestOpenTo(q, who))
end

-- The class of a quest that's for one class only ("DRUID"), else nil.
function A:QuestClass(q)
  local d = Data()
  local classes = d and d.class[q]
  if not classes then return nil end
  local only
  for class in pairs(classes) do
    if only then return nil end
    only = class
  end
  return only
end

-- Class and faction of someone who can take quest `q`, as close to you as it allows.
function A:TakerOf(q)
  local d, who = Data(), self:Me()
  if not d then return who end
  local classes = d.class[q]
  if classes and not classes[who.class] then
    local names = {}
    for class in pairs(classes) do names[#names + 1] = class end
    table.sort(names)
    who.class = names[1]
  end
  who.faction = d.faction[q] or who.faction
  return who
end

---------------------------------------------------------------------------
-- Chains
---------------------------------------------------------------------------

-- The quests joined to `q` as chain parts for `who` (prerequisites, any-one-of, the quests it unlocks; lead-ins and
-- quests not open to them aren't parts).
function A:ChainLinks(q, who)
  local d = Data()
  if not d or d.crumb[q] then return EMPTY end
  local out = {}
  for _, list in ipairs({ Before(d, q), After(d, q) }) do
    for _, r in ipairs(list) do
      if not d.crumb[r] and self:QuestOpenTo(r, who) then out[#out + 1] = r end
    end
  end
  return out
end

-- Every quest joined to `ids` for `who` (at most MAX), as a set and a count.
function A:ChainAround(ids, who)
  local seen, queue, count = {}, {}, 0
  for _, id in ipairs(ids) do queue[#queue + 1] = id end
  while #queue > 0 and count < MAX do
    local id = table.remove(queue, 1)
    if not seen[id] then
      seen[id] = true
      count = count + 1
      for _, r in ipairs(self:ChainLinks(id, who)) do if not seen[r] then queue[#queue + 1] = r end end
    end
  end
  return seen, count
end

-- `members` in the order they're done: prerequisites first (within the group), then by Level(id).
function A:ChainOrder(members, Level)
  local d = Data() or { pre = EMPTY, any = EMPTY, known = EMPTY }
  local inGroup, needs, out, before = {}, {}, {}, {}
  for _, id in ipairs(members) do
    inGroup[id] = true
    before[id] = Before(d, id)
  end
  for _, id in ipairs(members) do
    needs[id] = 0
    for _, p in ipairs(before[id]) do if inGroup[p] then needs[id] = needs[id] + 1 end end
  end
  local placed = {}
  while #out < #members do
    -- The part with the fewest prerequisites still to place (a loop in the data can't block it), then by level.
    local best
    for _, id in ipairs(members) do
      if not placed[id] and (not best or needs[id] < needs[best] or (needs[id] == needs[best]
        and (Level(id) < Level(best) or (Level(id) == Level(best) and id < best)))) then
        best = id
      end
    end
    placed[best] = true
    out[#out + 1] = best
    for _, id in ipairs(members) do
      if not placed[id] then
        for _, p in ipairs(before[id]) do if p == best then needs[id] = math.max(0, needs[id] - 1) end end
      end
    end
  end
  return out
end

local function Level(q)
  local facts = A:QuestFacts(q)
  return A:QuestLevel(q) or (facts and facts.level ~= 0 and facts.level) or 0
end

local function Key(who) return (who and who.class or "") .. ":" .. (who and who.faction or "") end

-- A named chain for `who`: the quests leading to their version of its last quest, in order.
local labelled = {}
local function LabelChain(label, who)
  local key = label.last .. "|" .. Key(who)
  if labelled[key] ~= nil then return labelled[key] end
  local last = A:VersionFor(label.last, who)
  local chain = false
  if last then
    local d = Data()
    local set, members, queue = {}, {}, { last }
    while #queue > 0 and #members < MAX do
      local q = table.remove(queue, 1)
      if not set[q] then
        set[q] = true
        members[#members + 1] = q
        for _, p in ipairs(Before(d, q)) do
          if not d.crumb[p] and A:QuestOpenTo(p, who) then queue[#queue + 1] = p end
        end
      end
    end
    if #members > 1 then
      chain = { parts = A:ChainOrder(members, Level), index = {}, label = label.name, stages = {} }
      for n, q in ipairs(chain.parts) do chain.index[q] = n end
      local from = 1
      for _, s in ipairs(label.stages or EMPTY) do
        local stageLast = A:VersionFor(s.last, who)
        local to = stageLast and chain.index[stageLast]
        if to and to >= from then
          chain.stages[#chain.stages + 1] = { name = s.name, from = from, to = to }
          from = to + 1
        end
      end
    end
  end
  labelled[key] = chain
  return chain
end

-- The chain of quest `id` for `who` (default: you): { parts = IDs in order, index = { [id] = position }, label =
-- its name or nil, stages = { { name, from, to } } }; false for a quest on its own; nil without our table.
local chains = {}
function A:QuestChain(id, who)
  local d = Data()
  if not d or not id then return nil end
  who = who or self:Me()
  local key = id .. "|" .. Key(who)
  if chains[key] ~= nil then return chains[key] end
  local chain = false
  for _, label in ipairs(d.labels) do
    local c = LabelChain(label, who)
    if c and c.index[id] then chain = c; break end
  end
  if not chain then
    local set = self:ChainAround({ id }, who)
    local members = {}
    for q in pairs(set) do members[#members + 1] = q end
    if #members > 1 then
      chain = { parts = self:ChainOrder(members, Level), index = {}, stages = {} }
      for n, q in ipairs(chain.parts) do chain.index[q] = n end
    end
  end
  chains[key] = chain
  return chain
end

-- How far someone is in `chain`: the furthest part they have in their log or have turned in. `done` and `log` are
-- sets of quest IDs (`done` nil when their turned-in quests aren't known). Returns the part's position (0: none),
-- whether it's in their log, and the number of parts they've turned in up to it.
function A:ChainReach(chain, done, log)
  local at, have = 0, false
  for n, q in ipairs(chain.parts) do
    if log and log[q] then at, have = n, true
    elseif done and done[q] then at, have = n, false end
  end
  return at, have, have and at - 1 or at
end
