-- QuestTogetherApart: the Catch up view's plan (with QuestieDB; without it the view stays a plain list). From the
-- quests the friend has done and you haven't (already filtered, PartyLog.lua), it makes:
--   ready   what you can pick up now: your level is high enough and you've done what it needs first
--   locked  what needs another quest first (the first missing one is named)
--   later   what's above your level for now
-- Quests that belong together (QuestieDB's prerequisites, next quest, unlocked quests) form one chain entry,
-- its parts in the order they're done; the chain goes where its first part you haven't done goes. Quests you can
-- no longer take are dropped: the other side of a choice you made (exclusiveTo), and lead-ins (breadcrumbs) to a
-- quest you've done or have.

local _, A = ...

local MAX_CHAIN = 40

-- The quests directly related to `id` as parts of a chain (not lead-ins).
local function Related(facts)
  local out = {}
  for _, list in ipairs({ facts.preSingle, facts.preGroup, facts.children }) do
    for _, r in ipairs(list) do out[#out + 1] = r end
  end
  if facts.next then out[#out + 1] = facts.next end
  return out
end

-- `who` (a party log member: done set, log set, snapshot) and the candidate quest IDs.
function A:CatchUpPlan(who, to, ids)
  local whoDone, whoLog = who.done or {}, who.log or {}
  local level = who.snapshot and who.snapshot.level or 0
  local function Done(id) return whoDone[id] == true end
  local plan = { ready = {}, locked = {}, later = {}, dropped = {} }

  -- Drop what can't be taken any more.
  local set, list = {}, {}
  for _, id in ipairs(ids) do
    local facts = self:QuestFacts(id)
    local why
    if facts then
      for _, x in ipairs(facts.exclusive) do if Done(x) or whoLog[x] then why = "other choice taken" end end
      if facts.breadcrumbFor and (Done(facts.breadcrumbFor) or whoLog[facts.breadcrumbFor]) then
        why = "lead-in to a quest you did"
      end
    end
    if why then
      plan.dropped[why] = (plan.dropped[why] or 0) + 1
    else
      set[id] = true
      list[#list + 1] = id
    end
  end

  -- Chains: quests in the list joined by their relations (union-find).
  local parent = {}
  local function Find(x)
    while parent[x] and parent[x] ~= x do x = parent[x] end
    return x
  end
  for _, id in ipairs(list) do parent[id] = id end
  for _, id in ipairs(list) do
    local facts = self:QuestFacts(id)
    for _, r in ipairs(facts and Related(facts) or {}) do
      if set[r] then
        local a, b = Find(id), Find(r)
        if a ~= b then parent[b] = a end
      end
    end
  end
  local groups, order = {}, {}
  for _, id in ipairs(list) do
    local root = Find(id)
    if not groups[root] then groups[root] = {}; order[#order + 1] = root end
    table.insert(groups[root], id)
  end

  local function Level(id)
    local facts = self:QuestFacts(id)
    return self:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or 0
  end
  -- A quest's state for `who`: "ready", "locked" (with the missing quests) or "later".
  local function State(id)
    local facts = self:QuestFacts(id)
    if not facts then return "ready" end
    if facts.requiredLevel > 0 and facts.requiredLevel > level then return "later" end
    local missing = {}
    for _, p in ipairs(facts.preGroup) do if not Done(p) then missing[#missing + 1] = p end end
    if #facts.preSingle > 0 then
      local any = false
      for _, p in ipairs(facts.preSingle) do if Done(p) then any = true end end
      if not any then
        -- Name the alternative the friend did, if any.
        local pick = facts.preSingle[1]
        for _, p in ipairs(facts.preSingle) do if to.done and to.done[p] then pick = p; break end end
        missing[#missing + 1] = pick
      end
    end
    if #missing > 0 then return "locked", missing end
    return "ready"
  end

  -- The order of a chain's parts: prerequisites first (within the group), then by level.
  local function Ordered(members)
    local inGroup, needs, out = {}, {}, {}
    for _, id in ipairs(members) do inGroup[id] = true end
    for _, id in ipairs(members) do
      needs[id] = 0
      local facts = self:QuestFacts(id)
      if facts then
        for _, list2 in ipairs({ facts.preSingle, facts.preGroup }) do
          for _, p in ipairs(list2) do if inGroup[p] then needs[id] = needs[id] + 1 end end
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
          for _, list2 in ipairs({ facts.preSingle, facts.preGroup }) do
            for _, p in ipairs(list2) do if p == best then needs[id] = math.max(0, needs[id] - 1) end end
          end
        end
      end
    end
    return out
  end

  -- The whole chain from QuestieDB (also parts outside the list), for the progress counts.
  local function WholeChain(members)
    local seen, queue, count = {}, {}, 0
    for _, id in ipairs(members) do queue[#queue + 1] = id end
    while #queue > 0 and count < MAX_CHAIN do
      local id = table.remove(queue, 1)
      if not seen[id] then
        seen[id] = true
        count = count + 1
        local facts = self:QuestFacts(id)
        for _, r in ipairs(facts and Related(facts) or {}) do if not seen[r] then queue[#queue + 1] = r end end
      end
    end
    local total, toDone, whoDoneCount = 0, 0, 0
    for id in pairs(seen) do
      total = total + 1
      if to.done and to.done[id] then toDone = toDone + 1 end
      if Done(id) then whoDoneCount = whoDoneCount + 1 end
    end
    return total, toDone, whoDoneCount
  end

  for _, root in ipairs(order) do
    local members = groups[root]
    local entry
    if #members == 1 then
      local id = members[1]
      local state, missing = State(id)
      entry = { kind = "quest", id = id, state = state, missing = missing, level = Level(id) }
    else
      local parts = Ordered(members)
      local first = parts[1]
      local state, missing = State(first)
      local total, toDone, whoDoneCount = WholeChain(members)
      entry = { kind = "chain", id = first, parts = parts, state = state, missing = missing, level = Level(first),
        total = total, toDone = toDone, whoDone = whoDoneCount, partState = {} }
      for _, id in ipairs(parts) do entry.partState[id] = State(id) end
    end
    table.insert(plan[entry.state], entry)
  end
  for _, bucket in ipairs({ plan.ready, plan.locked, plan.later }) do
    table.sort(bucket, function(a, b)
      if a.level ~= b.level then return a.level < b.level end
      return a.id < b.id
    end)
  end
  return plan
end
