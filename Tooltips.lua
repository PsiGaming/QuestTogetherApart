-- QuestTogetherApart: quest tooltips. Hovering one of your quests in the world map's quest list, Blizzard's quest
-- tracker or Questie's tracker shows a small tooltip of ours right below the game's (or Questie's) own: for each
-- party member and paired friend, whether they're on the quest and how far, from QuestTogetherApart's data, which
-- has no range limit (the game's own party progress only knows members in range). Holding Shift adds the quest's
-- chain (with QuestieDB): which part this is, and how far each of them is in it, ahead of or behind you.
-- Who is listed:
--   party members with data, from the best source (A:PartySource). Members the game lists itself (in range and on
--     the quest) are left out, unless the option (General page) says to list everyone.
--   paired friends who aren't in the party (each can be left out, Friends page): their characters with the quest in
--     their log, else only their most recent character.
-- A tooltip of our own rather than lines added to theirs: Questie redraws its tracker tooltip twice a second, and
-- Shift needs a redraw; ours redraws by itself and leaves Blizzard's and Questie's alone. It hides when the mouse
-- leaves what it belongs to.
-- Hooks: Blizzard's EventRegistry callbacks "QuestMapLogTitleButton.OnEnter" (the map's quest list) and
-- "OnQuestBlockHeader.OnEnter" (the tracker), fired after their own tooltip is set up; Questie's
-- TrackerQuestTooltip.Show (a Questie internal, looked up through QuestieLoader: fails silently when it changes).

local _, A = ...
local U = A.U

local GREY, GREEN = "|cff999999", "|cff66dd66"
local tip, hover, watch = nil, nil, 0

local function Short(name) return (name or "?"):match("^(%S+)") or name end

local function Colored(name, class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if not c then return name end
  return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

local function Title(id)
  local facts = A:QuestFacts(id)
  return A:QuestTitle(id) or (facts and facts.name) or ("Quest " .. id)
end

-- A snapshot's quest log and completed quests as sets (completed: nil when not known).
local function Sets(snapshot)
  local log = {}
  for _, q in ipairs(snapshot.quests or {}) do log[q.id] = q end
  return log, snapshot.completed and U.IDSet(snapshot.completed) or nil
end

---------------------------------------------------------------------------
-- Who and what
---------------------------------------------------------------------------

local function People(id)
  local list, inGroup = {}, {}
  local me = U.MyName()
  local own = A.db.mine[me]
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = (raid and "raid" or "party") .. i
    local name = U.Name(GetUnitName(unit, true))
    if name and name ~= me then
      inGroup[name] = true
      local snapshot, note = A:PartySource(name, own)
      local gameLists = A.db.tooltips.gameListed ~= "all" and U.Try(C_QuestLog.IsUnitOnQuest, unit, id) == true
      if snapshot and not gameLists then list[#list + 1] = { name = name, snapshot = snapshot, note = note } end
    end
  end
  local friends = {}
  for _, person in pairs(A.db.people) do
    local grouped = false
    for name in pairs(person.known or {}) do if inGroup[name] then grouped = true end end
    if not person.hideInTips and not grouped then
      local names = {}
      for name in pairs(person.characters) do names[#names + 1] = name end
      table.sort(names)
      local added, latest = false, nil
      for _, name in ipairs(names) do
        local s = person.characters[name]
        local has = false
        for _, q in ipairs(s.quests or {}) do if q.id == id then has = true end end
        if has then
          friends[#friends + 1] = { name = name, snapshot = s, note = "saved " .. U.Ago(s.syncedAt) }
          added = true
        end
        if not latest or (s.syncedAt or 0) > (person.characters[latest].syncedAt or 0) then latest = name end
      end
      if person.current and person.characters[person.current] then latest = person.current end
      if not added and latest then
        local s = person.characters[latest]
        friends[#friends + 1] = { name = latest, snapshot = s, note = "saved " .. U.Ago(s.syncedAt) }
      end
    end
  end
  table.sort(friends, function(a, b) return a.name < b.name end)
  for _, f in ipairs(friends) do list[#list + 1] = f end
  return list
end

local function Progress(lines, p, id)
  local log, done = Sets(p.snapshot)
  local q = log[id]
  local name = Colored(Short(p.name), p.snapshot.class)
  local note = p.note and ("  " .. GREY .. p.note .. "|r") or ""
  if q and q.complete then
    lines[#lines + 1] = name .. ": " .. GREEN .. "ready to hand in|r" .. note
  elseif q then
    lines[#lines + 1] = name .. ": on it" .. note
    for _, o in ipairs(q.objectives or {}) do
      lines[#lines + 1] = "    " .. (o.finished and GREEN or "") .. tostring(o.text) .. (o.finished and "|r" or "")
    end
  elseif done and done[id] then
    lines[#lines + 1] = name .. ": " .. GREEN .. "done|r" .. note
  elseif done then
    lines[#lines + 1] = name .. ": not on it" .. note
  else
    lines[#lines + 1] = name .. ": not in their quest log" .. note
  end
end

local function Chain(lines, id, people)
  if not A:QuestieDB() then
    lines[#lines + 1] = GREY .. "Quest chains need QuestieDB (it comes with Questie).|r"
    return
  end
  local chain = A:QuestChain(id)
  if chain == nil then lines[#lines + 1] = GREY .. "QuestieDB doesn't know this quest.|r"; return end
  if not chain then lines[#lines + 1] = "Not part of a quest chain."; return end
  lines[#lines + 1] = string.format("Chain: part %d of %d, starting with %s", chain.index[id], #chain.parts,
    Title(chain.parts[1]))
  local own = A.db.mine[U.MyName()]
  local myLog, myDone = Sets(own or {})
  myLog[id] = myLog[id] or true
  local _, _, mine = A:ChainReach(chain, myDone, myLog)
  for _, p in ipairs(people) do
    local log, done = Sets(p.snapshot)
    local at, have, count = A:ChainReach(chain, done, log)
    local text
    if at == 0 then
      text = done and "hasn't started it" or "no part in their quest log (completed quests not known)"
    else
      local where = have and ("on part " .. at) or (at == #chain.parts and "finished it")
        or ("done up to part " .. at)
      local diff = count - mine
      local quests = math.abs(diff) == 1 and " quest" or " quests"
      text = where .. ", " .. (diff > 0 and (diff .. quests .. " ahead of you")
        or diff < 0 and (-diff .. quests .. " behind you") or "level with you")
    end
    lines[#lines + 1] = Colored(Short(p.name), p.snapshot.class) .. ": " .. text
  end
end

---------------------------------------------------------------------------
-- The tooltip
---------------------------------------------------------------------------

local SafeDraw
local function Draw()
  if not hover then return end
  local owner = hover.owner
  if not owner:IsVisible() or not owner:IsMouseOver() then
    hover = nil
    if tip then tip:Hide() end
    return
  end
  local people = People(hover.id)
  local lines = {}
  for _, p in ipairs(people) do Progress(lines, p, hover.id) end
  if IsShiftKeyDown() then
    if #lines > 0 then lines[#lines + 1] = " " end
    Chain(lines, hover.id, people)
  elseif #lines > 0 and A:QuestieDB() then
    lines[#lines + 1] = GREY .. "Shift: quest chain|r"
  end
  if #lines == 0 then
    if tip then tip:Hide() end
    return
  end
  if not tip then
    tip = CreateFrame("GameTooltip", "QuestTogetherApartQuestTooltip", UIParent, "GameTooltipTemplate")
    tip:SetScript("OnUpdate", function(_, elapsed)
      watch = watch + elapsed
      if watch < 0.1 then return end
      watch = 0
      -- Gone when the mouse leaves; placed again when the tooltip it hangs below goes away.
      if not hover or not hover.owner:IsVisible() or not hover.owner:IsMouseOver() then
        hover = nil
        tip:Hide()
      elseif hover.below and not hover.below:IsShown() then
        SafeDraw()
      end
    end)
  end
  local main = hover.main
  local below = main and main:IsShown() and main or nil
  tip:SetOwner(owner, "ANCHOR_NONE")
  tip:AddLine("QuestTogetherApart", 1, 1, 1)
  for _, line in ipairs(lines) do tip:AddLine(line, 0.85, 0.85, 0.85) end
  tip:ClearAllPoints()
  if below then
    tip:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, 0)
  else
    tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -4, 0)
  end
  tip:Show()
  -- No room below the other tooltip: above it instead.
  if below and (below:GetBottom() or 0) < (tip:GetHeight() or 0) then
    tip:ClearAllPoints()
    tip:SetPoint("BOTTOMLEFT", below, "TOPLEFT", 0, 0)
  end
  hover.below = below
end

-- Errors go to the debug data only, and end the hover (no error every tenth of a second).
SafeDraw = function()
  local ok, err = pcall(Draw)
  if not ok then
    hover = nil
    if tip then tip:Hide() end
    A:Debug("error", { where = "tooltip", message = tostring(err) })
  end
end

-- `owner`: the hovered quest line; `main`: the tooltip shown for it by Blizzard or Questie, if any.
local function Hover(owner, id, main)
  if not A.db or A.off or type(id) ~= "number" or not owner then return end
  hover = { owner = owner, id = id, main = main }
  watch = 0
  SafeDraw()
end

A:On("MODIFIER_STATE_CHANGED", function()
  if hover then SafeDraw() end
end)

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

local questieHooked = false
local function HookQuestie()
  if questieHooked then return end
  local loader = rawget(_G, "QuestieLoader")
  local modules = type(loader) == "table" and rawget(loader, "_modules")
  local module = type(modules) == "table" and modules.TrackerQuestTooltip
  if type(module) ~= "table" or type(module.Show) ~= "function" then return end
  questieHooked = true
  hooksecurefunc(module, "Show", function(line)
    local quest = type(line) == "table" and line.Quest
    local id = type(quest) == "table" and quest.Id
    if type(id) ~= "number" or (line.mode ~= "quest" and line.mode ~= "objective") then return end
    Hover(line, id, rawget(_G, "QuestieTrackerQuestTooltip"))
  end)
  A:Debug("tooltip", { questieTracker = "hooked" })
end

A:On("PLAYER_LOGIN", function()
  if A.off or not A.db then return end
  local registry = rawget(_G, "EventRegistry")
  if type(registry) == "table" and type(registry.RegisterCallback) == "function" then
    registry:RegisterCallback("QuestMapLogTitleButton.OnEnter", function(_, button, id) Hover(button, id, GameTooltip) end, A)
    registry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(_, block, id)
      Hover(block, id, GameTooltip:IsShown() and GameTooltip:GetOwner() == block and GameTooltip or nil)
    end, A)
  end
  HookQuestie()
  for _, delay in ipairs({ 5, 15, 30, 60 }) do C_Timer.After(delay, HookQuestie) end
end)
