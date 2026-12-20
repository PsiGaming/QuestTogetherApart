-- QuestTogetherApart: quest chains, from QuestieDB (an optional extra: without it nothing here answers). Quests
-- belong to one chain when QuestieDB joins them by prerequisites, next quest or unlocked quests (lead-ins aren't
-- parts); a chain's parts are ordered so that each comes after what it needs, then by level. Used by the Catch up
-- view (CatchUp.lua), the quest tooltips (Tooltips.lua) and /qta query (Query.lua).

local _, A = ...

local MAX = 40

-- The quests directly related to the quest of `facts` as parts of a chain (not lead-ins).
function A:ChainRelated(facts)
  local out = {}
  for _, list in ipairs({ facts.preSingle, facts.preGroup, facts.children }) do
    for _, r in ipairs(list) do out[#out + 1] = r end
  end
  if facts.next then out[#out + 1] = facts.next end
  return out
end

-- Every quest joined to `ids` (at most MAX), as a set and a count.
function A:ChainAround(ids)
  local seen, queue, count = {}, {}, 0
  for _, id in ipairs(ids) do queue[#queue + 1] = id end
  while #queue > 0 and count < MAX do
    local id = table.remove(queue, 1)
    if not seen[id] then
      seen[id] = true
      count = count + 1
      local facts = self:QuestFacts(id)
      for _, r in ipairs(facts and self:ChainRelated(facts) or {}) do if not seen[r] then queue[#queue + 1] = r end end
    end
  end
  return seen, count
end

-- `members` in the order they're done: prerequisites first (within the group), then by Level(id).
function A:ChainOrder(members, Level)
  local inGroup, needs, out = {}, {}, {}
  for _, id in ipairs(members) do inGroup[id] = true end
  for _, id in ipairs(members) do
    needs[id] = 0
    local facts = self:QuestFacts(id)
    if facts then
      for _, list in ipairs({ facts.preSingle, facts.preGroup }) do
        for _, p in ipairs(list) do if inGroup[p] then needs[id] = needs[id] + 1 end end
      end
    end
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
      local facts = self:QuestFacts(id)
      if not placed[id] and facts then
        for _, list in ipairs({ facts.preSingle, facts.preGroup }) do
          for _, p in ipairs(list) do if p == best then needs[id] = math.max(0, needs[id] - 1) end end
        end
      end
    end
  end
  return out
end

-- The chain of quest `id`: { parts = IDs in order, index = { [id] = position } }; false for a quest on its own;
-- nil without QuestieDB or for a quest it doesn't know.
local chains = {}
function A:QuestChain(id)
  if not self:QuestFacts(id) then return nil end
  if chains[id] ~= nil then return chains[id] end
  local set = self:ChainAround({ id })
  local members = {}
  for q in pairs(set) do members[#members + 1] = q end
  local chain = false
  if #members > 1 then
    local function Level(q)
      local facts = self:QuestFacts(q)
      return self:QuestLevel(q) or (facts and facts.level ~= 0 and facts.level) or 0
    end
    chain = { parts = self:ChainOrder(members, Level), index = {} }
    for n, q in ipairs(chain.parts) do chain.index[q] = n end
  end
  for q in pairs(set) do chains[q] = chain end
  return chain
end

-- How far someone is in `chain`: the furthest part they have in their log or have completed. `done` and `log` are
-- sets of quest IDs (`done` nil when their completed quests aren't known). Returns the part's position (0: none),
-- whether it's in their log, and the number of parts they've completed up to it.
function A:ChainReach(chain, done, log)
  local at, have = 0, false
  for n, q in ipairs(chain.parts) do
    if log and log[q] then at, have = n, true
    elseif done and done[q] then at, have = n, false end
  end
  return at, have, have and at - 1 or at
end
