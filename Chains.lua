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

local MAX = 80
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
-- Turning in one version can mark the others as turned in too, so the ones they can take come first.
-- nil and "class" / "faction" when no version is open to them.
function A:VersionFor(q, who, log, done)
  local versions = self:QuestVersions(q)
  local other
  for _, v in ipairs(versions) do
    if (log and log[v]) or (done and done[v]) then
      if self:QuestOpenTo(v, who) then return v end
      other = other or v
    end
  end
  if other then return other end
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

-- A chain is one line of quests: everything needed before its last quest. It never holds two branches that only share
-- a beginning: where a quest opens several others that don't come together again, the chain ends and A:ChainSplits says
-- what it opens. Quests of which any one is enough are one part (chain.either).

-- The quests `q` opens for `who`, lead-ins left out.
local function Opens(q, who)
  local d, out = Data(), {}
  for _, r in ipairs(After(d, q)) do
    if not d.crumb[r] and A:QuestOpenTo(r, who) then out[#out + 1] = r end
  end
  return out
end

-- Everything that comes after `q` for `who`, as a set.
local function Later(q, who)
  local seen, queue, count = {}, { q }, 0
  while #queue > 0 and count < 200 do
    for _, r in ipairs(Opens(table.remove(queue, 1), who)) do
      if not seen[r] then seen[r] = true; count = count + 1; queue[#queue + 1] = r end
    end
  end
  return seen
end

-- What's needed before `last` for `who`, `last` included: a list, and for a part with alternatives its others
-- ({ [part] = { quests } }). `via`: a quest to prefer among alternatives (the one asked about).
local function Needed(last, who, via)
  local d = Data()
  local later = via and Later(via, who) or EMPTY
  local set, out, either, queue = {}, {}, {}, { last }
  while #queue > 0 and #out < MAX do
    local q = table.remove(queue, 1)
    if not set[q] then
      set[q] = true
      out[#out + 1] = q
      local f = Fallback(q)
      for _, p in ipairs(f and f.preGroup or d.pre[q] or EMPTY) do
        if not d.crumb[p] and A:QuestOpenTo(p, who) then queue[#queue + 1] = p end
      end
      local open, pick = {}, nil
      for _, p in ipairs(f and f.preSingle or d.any[q] or EMPTY) do
        if not d.crumb[p] and A:QuestOpenTo(p, who) then
          open[#open + 1] = p
          if p == via or later[p] or set[p] then pick = p end
        end
      end
      pick = pick or open[1]
      if pick then
        queue[#queue + 1] = pick
        for _, p in ipairs(open) do
          if p ~= pick then
            either[pick] = either[pick] or {}
            table.insert(either[pick], p)
          end
        end
      end
    end
  end
  return out, either
end

-- Is `r`, opened by `q`, a side quest: nothing comes after it and it needs nothing but `q`?
local function IsSide(r, q, who)
  if #Opens(r, who) > 0 then return false end
  for _, p in ipairs(Before(Data(), r)) do if p ~= q and not Data().crumb[p] and A:QuestOpenTo(p, who) then return false end end
  return true
end

-- The last quest of the line `q` is in: on while there's one way to go, or while two or more ways come
-- together again, or while all others are single side quests.
local function LastOf(q, who)
  local passed = {}
  while not passed[q] do
    passed[q] = true
    local opens = Opens(q, who)
    if #opens == 0 then return q end
    if #opens == 1 then
      q = opens[1]
    else
      -- How many of the ways lead to each quest further on.
      local ways = {}
      for _, r in ipairs(opens) do
        local later = Later(r, who)
        later[r] = true
        for x in pairs(later) do ways[x] = (ways[x] or 0) + 1 end
      end
      -- Where most of them (two at least) meet; of those the first. A way that leads nowhere else is a side chain.
      local best, most, size
      for x, n in pairs(ways) do
        if n > 1 and (not most or n >= most) then
          local before = #Needed(x, who)
          if not most or n > most or before < size or (before == size and x < best) then
            best, most, size = x, n, before
          end
        end
      end
      -- Else on along the only way that isn't a single side quest.
      if not best then
        for _, r in ipairs(opens) do
          if not IsSide(r, q, who) then
            if best then return q end
            best = r
          end
        end
      end
      if not best then return q end
      q = best
    end
  end
  return q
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

-- Where ways run side by side: between two quests that come before or after everything else, the quests that don't need
-- each other form paths. Puts each path's quests together in `chain.parts` and fills chain.paths: { [position] = { n =
-- which path, of = how many, from, to (its positions), first, last (of all its neighbours too) } }.
local function FindPaths(chain)
  local d, parts, place = Data(), chain.parts, {}
  for n, q in ipairs(parts) do
    place[q] = n
    for _, o in ipairs(chain.either[q] or EMPTY) do place[o] = place[o] or n end
  end
  -- before[n]: the positions of everything n needs. related[n]: how many others are before or after it.
  local before, related, direct = {}, {}, {}
  for n, q in ipairs(parts) do
    before[n], direct[n], related[n] = {}, {}, 0
    for _, p in ipairs(Before(d, q)) do
      local m = place[p]
      if m and m < n then
        direct[n][m], before[n][m] = true, true
        for x in pairs(before[m]) do before[n][x] = true end
      end
    end
  end
  for n in ipairs(parts) do
    for m in pairs(before[n]) do related[n], related[m] = related[n] + 1, related[m] + 1 end
  end
  local out, n = {}, 1
  while n <= #parts do
    if related[n] == #parts - 1 then
      out[#out + 1] = parts[n]
      n = n + 1
    else
      local first = n
      while n <= #parts and related[n] < #parts - 1 do n = n + 1 end
      local last = n - 1
      -- The quests in between, joined by what they need.
      local group = {}
      for m = first, last do group[m] = m end
      for m = first, last do
        for x in pairs(direct[m]) do
          if x >= first and group[x] ~= group[m] then
            local old, new = math.max(group[x], group[m]), math.min(group[x], group[m])
            for y = first, last do if group[y] == old then group[y] = new end end
          end
        end
      end
      local paths = {}
      for g = first, last do
        local path = {}
        for m = first, last do if group[m] == g then path[#path + 1] = parts[m] end end
        if #path > 0 then paths[#paths + 1] = path end
      end
      for k, path in ipairs(paths) do
        local from = #out + 1
        for _, q in ipairs(path) do
          out[#out + 1] = q
          if #paths > 1 then
            chain.paths[#out] = { n = k, of = #paths, from = from, to = from + #path - 1, first = first, last = last }
          end
        end
      end
    end
  end
  chain.parts = out
end

local function Build(last, who, via)
  local members, either = Needed(last, who, via)
  local chain = { parts = A:ChainOrder(members, Level), index = {}, either = either, stages = {}, paths = {}, last = last }
  FindPaths(chain)
  for n, q in ipairs(chain.parts) do chain.index[q] = n end
  for q, others in pairs(either) do
    for _, o in ipairs(others) do chain.index[o] = chain.index[o] or chain.index[q] end
  end
  return chain
end

-- A named chain for `who`: the quests leading to their version of its last quest, in order.
local labelled = {}
local function LabelChain(label, who)
  local key = label.last .. "|" .. Key(who)
  if labelled[key] ~= nil then return labelled[key] end
  local last = A:VersionFor(label.last, who)
  local chain = last and Build(last, who) or false
  if chain and #chain.parts < 2 then chain = false end
  if chain then
    chain.label = label.name
    local from = 1
    for _, s in ipairs(label.stages or EMPTY) do
      local stageLast = A:VersionFor(s.last, who)
      local to = stageLast and chain.index[stageLast]
      if to and to >= from then
        chain.stages[#chain.stages + 1] = { name = s.name, part = s.part or tostring(#chain.stages + 1), from = from, to = to }
        from = to + 1
      end
    end
  end
  labelled[key] = chain
  return chain
end

-- The chain of quest `id` for `who` (default: you): { parts = IDs in order, index = { [id] = position }, either = {
-- [part] = quests that do as well }, paths = where ways run side by side (FindPaths), last = its last quest, label = its name or nil, stages = { { name, part, from, to } } (shown as
-- "Part <part>: <name>", and the chain's parts as steps) };
-- false for a quest on its own; nil without our table.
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
  -- A lead-in belongs to no chain.
  if not chain and not d.crumb[id] then
    chain = Build(LastOf(id, who), who, id)
    if #chain.parts < 2 and #Opens(id, who) == 0 then chain = false end
  end
  chains[key] = chain
  return chain
end

-- Where a lead-in leads, for `who`.
local function LeadsTo(crumb, who)
  local d = Data()
  local target = d.crumbFor[crumb]
  if target and A:QuestOpenTo(target, who) then return target end
  return Opens(crumb, who)[1]
end

-- The optional quests around `id`, which are no parts of a chain: for a lead-in the quest it leads to, and what comes
-- before it; for another quest the lead-ins to it that come after something: { { lead = lead-in, to, after = quest
-- before the lead-in or nil } }.
function A:LeadIns(id, who)
  local d, out = Data(), {}
  who = who or self:Me()
  local function Add(crumb, to)
    local after
    for _, p in ipairs(Before(d, crumb)) do
      if not d.crumb[p] and self:QuestOpenTo(p, who) then after = after or p end
    end
    if to and (after or crumb == id) then out[#out + 1] = { lead = crumb, to = to, after = after } end
  end
  if d.crumb[id] then
    Add(id, LeadsTo(id, who))
  else
    for _, p in ipairs(Before(d, id)) do if d.crumb[p] and self:QuestOpenTo(p, who) then Add(p, id) end end
  end
  return out
end

-- What quest `id` and the chain's last quest open outside the chain: { { id, count = quests from there on, via = the
-- lead-in it goes through or nil } }.
function A:ChainSplits(chain, id, who)
  local out, seen = {}, {}
  who = who or self:Me()
  for _, q in ipairs({ id, chain.last }) do
    for _, r in ipairs(Opens(q, who)) do
      if not chain.index[r] and not seen[r] then
        seen[r] = true
        out[#out + 1] = { id = r, count = U.Count(Later(r, who)) + 1 }
      end
    end
    for _, r in ipairs(After(Data(), q)) do
      local to = Data().crumb[r] and self:QuestOpenTo(r, who) and LeadsTo(r, who)
      if to and not chain.index[to] and not seen[to] then
        seen[to] = true
        out[#out + 1] = { id = to, count = U.Count(Later(to, who)) + 1, via = r }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.id < b.id
  end)
  return out
end

-- Is part `n` of `chain` in `set` (it, or a quest that does as well)? Returns that quest.
function A:ChainPart(chain, n, set)
  local q = chain.parts[n]
  if not set then return nil end
  if set[q] then return q end
  for _, o in ipairs(chain.either[q] or EMPTY) do if set[o] then return o end end
end

-- How far someone is in `chain`: the furthest part they have in their log or have turned in. `done` and `log` are
-- sets of quest IDs (`done` nil when their turned-in quests aren't known). Returns the part's position (0: none),
-- whether it's in their log, the number of parts they've turned in, and whether one before it is missing (a chain can
-- need two quests that don't need each other).
function A:ChainReach(chain, done, log)
  local at, have, count = 0, false, 0
  for n = 1, #chain.parts do
    if self:ChainPart(chain, n, done) then at, have, count = n, false, count + 1
    elseif self:ChainPart(chain, n, log) then at, have = n, true end
  end
  local gap = done ~= nil and count < (have and at - 1 or at)
  if not done then count = have and at - 1 or at end
  return at, have, count, gap
end

-- The paths someone is on now ({ [n] = true }, and where these paths start), where ways run side by side: with the quests
-- in their log, else the furthest they've turned in. nil when they aren't on any.
local function PathsOn(chain, done, log)
  local on, first
  for n in pairs(chain.paths) do
    if A:ChainPart(chain, n, log) then on = on or {}; on[chain.paths[n].n], first = true, chain.paths[n].first end
  end
  if not on then
    local path = chain.paths[A:ChainReach(chain, done, log)]
    if path then on, first = { [path.n] = true }, path.first end
  end
  return on, first
end

-- Are they on another of several ways than you, so that neither is ahead? Returns which path they're on. Each with their
-- own version of the chain, turned-in quests and log.
function A:OnOtherPath(theirs, done, log, mine, myDone, myLog)
  local on, first = PathsOn(theirs, done, log)
  local me, myFirst = PathsOn(mine, myDone, myLog)
  if not on or not me or first ~= myFirst then return nil end
  local path
  for n in pairs(on) do
    if me[n] then return nil end
    path = math.min(path or n, n)
  end
  return path
end
