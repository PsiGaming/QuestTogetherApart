-- QuestTogetherApart: quest tooltips. Hovering one of your quests in the world map's quest list, Blizzard's quest
-- tracker or Questie's tracker shows a small tooltip of ours right above the game's (or Questie's) own: for each
-- party member and paired friend, whether they're on the quest and how far, from QuestTogetherApart's data, which
-- has no range limit (the game's own party progress only knows members in range). Holding Shift adds the quest's
-- chain (with QuestieDB): every part in order, numbered, this one highlighted, and how far each of them is in it,
-- ahead of or behind you. The party
-- quest log's quest rows show the same tooltip for its columns (A:ShowQuestTip).
-- Who is listed:
--   party members with data, from the best source (A:PartySource). Members the game lists itself (in range and on
--     the quest) are left out, unless the option (General page) says to list everyone.
--   paired friends who aren't in the party, chosen per character of yours (Friends page, db.tipPicks): their
--     online character first; else the character you picked; else (automatic) their characters with the quest in
--     their log. "Don't show" leaves them out.
-- A tooltip of our own rather than lines added to theirs: Questie redraws its tracker tooltip twice a second, and
-- Shift needs a redraw; ours redraws by itself and leaves Blizzard's and Questie's alone. Above, so the mouse
-- pointer doesn't cover it (below only when there's no room). It hides when the mouse leaves what it belongs to.
-- Hooks: Blizzard's EventRegistry callbacks "QuestMapLogTitleButton.OnEnter" (the map's quest list) and
-- "OnQuestBlockHeader.OnEnter" (the tracker), fired after their own tooltip is set up; Questie's
-- TrackerQuestTooltip.Show (a Questie internal, looked up through QuestieLoader: fails silently when it changes).

local _, A = ...
local U = A.U

local GREY, GREEN, HERE = "|cff999999", "|cff66dd66", "|cffffd100" -- HERE: the game's gold, for the hovered part
local tip, hover, watch = nil, nil, 0

local function Name(p) return U.ClassName(p.name, U.ClassOf(p.name, p.snapshot)) end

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

local function HasQuest(snapshot, id)
  for _, q in ipairs(snapshot.quests or {}) do if q.id == id then return true end end
  return false
end

---------------------------------------------------------------------------
-- Who and what
---------------------------------------------------------------------------

-- A paired friend's characters to list for quest `id` (none when left out), each { name, snapshot, note }.
local function FriendCharacters(person, pick, id)
  local names = {}
  for name in pairs(person.characters) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    if A:IsOnline(name) then return { { name = name, snapshot = person.characters[name], note = "online" } } end
  end
  local s = pick and person.characters[pick]
  if s then return { { name = pick, snapshot = s, note = "saved " .. U.Ago(s.syncedAt) } } end
  local out = {}
  for _, name in ipairs(names) do
    local c = person.characters[name]
    if HasQuest(c, id) then out[#out + 1] = { name = name, snapshot = c, note = "saved " .. U.Ago(c.syncedAt) } end
  end
  return out
end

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
  local picks = A.db.tipPicks[me] or {}
  local friends = {}
  for accountID, person in pairs(A.db.people) do
    local grouped = false
    for name in pairs(person.known or {}) do if inGroup[name] then grouped = true end end
    local pick = picks[accountID]
    if pick ~= "off" and not grouped then
      for _, c in ipairs(FriendCharacters(person, pick, id)) do friends[#friends + 1] = c end
    end
  end
  table.sort(friends, function(a, b) return a.name < b.name end)
  for _, f in ipairs(friends) do list[#list + 1] = f end
  return list
end

local function Progress(lines, p, id)
  local log, done = Sets(p.snapshot)
  local q = log[id]
  local name = Name(p)
  if A:FocusOf(p.name) == id then name = A.FOCUS_DOT .. name end
  local focused = A:FocusOf(p.name) == id and ("  " .. GREY .. "focused|r") or ""
  local note = focused .. (p.note and p.kind ~= "me" and ("  " .. GREY .. p.note .. "|r") or "")
  if q and q.complete then
    lines[#lines + 1] = name .. ": " .. GREEN .. "completed, ready to turn in|r" .. note
  elseif q then
    lines[#lines + 1] = name .. ": on it" .. note
    for _, o in ipairs(q.objectives or {}) do
      lines[#lines + 1] = "    " .. (o.finished and GREEN or "") .. tostring(o.text) .. (o.finished and "|r" or "")
    end
  elseif done and done[id] then
    lines[#lines + 1] = name .. ": " .. GREEN .. "turned in|r" .. note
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
  -- Every part in order, numbered; this quest highlighted.
  lines[#lines + 1] = string.format("Quest chain: part %d of %d", chain.index[id], #chain.parts)
  for n, q in ipairs(chain.parts) do
    lines[#lines + 1] = q == id and string.format("%s> %d. %s|r", HERE, n, Title(q))
      or string.format("    %d. %s", n, Title(q))
  end
  for _, p in ipairs(people) do
    if p.kind ~= "me" then lines[#lines + 1] = " "; break end
  end
  local own = A.db.mine[U.MyName()] or {}
  local myLog, myDone = Sets(own)
  local _, _, mine = A:ChainReach(chain, myDone, myLog)
  for _, p in ipairs(people) do
    if p.kind ~= "me" then
      local log, done = Sets(p.snapshot)
      local at, have, count = A:ChainReach(chain, done, log)
      local text
      if at == 0 then
        text = done and "hasn't started it" or "no part in their quest log (turned-in quests not known)"
      else
        local where = have and ("on part " .. at) or (at == #chain.parts and "turned in the whole chain")
          or ("turned in up to part " .. at)
        local diff = count - mine
        local quests = math.abs(diff) == 1 and " quest" or " quests"
        text = where .. ", " .. (diff > 0 and (diff .. quests .. " ahead of you")
          or diff < 0 and (-diff .. quests .. " behind you") or "level with you")
      end
      lines[#lines + 1] = Name(p) .. ": " .. text
    end
  end
end

---------------------------------------------------------------------------
-- The tooltip
---------------------------------------------------------------------------

-- The top of `frame` in UIParent's coordinates.
local function Top(frame)
  local top = frame:GetTop()
  if not top then return nil end
  return top * frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

local SafeDraw
local function Draw()
  if not hover then return end
  local owner = hover.owner
  if not owner:IsVisible() or not owner:IsMouseOver() then
    hover = nil
    if tip then tip:Hide() end
    return
  end
  local people = {}
  for _, p in ipairs(hover.people or People(hover.id)) do
    if p.snapshot then people[#people + 1] = p end
  end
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
      -- Gone when the mouse leaves; placed again when the tooltip it sits on goes away.
      if not hover or not hover.owner:IsVisible() or not hover.owner:IsMouseOver() then
        hover = nil
        tip:Hide()
      elseif hover.on and not hover.on:IsShown() then
        SafeDraw()
      end
    end)
  end
  local main = hover.main
  local on = main and main:IsShown() and main or nil
  local anchor = on or owner
  tip:SetOwner(owner, "ANCHOR_NONE")
  tip:AddLine(hover.title or "QuestTogetherApart", 1, 1, 1)
  for _, line in ipairs(lines) do tip:AddLine(line, 0.85, 0.85, 0.85) end
  tip:ClearAllPoints()
  tip:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, on and 0 or 2)
  tip:Show()
  -- No room above: below instead.
  local top, screen = Top(anchor), UIParent:GetTop()
  if top and screen and top + (tip:GetHeight() or 0) > screen then
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, on and 0 or -2)
  end
  hover.on = on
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

-- `owner`: the hovered line; `main`: the tooltip shown for it by Blizzard or Questie, if any; `people` (the party
-- quest log's columns) and `title` replace the default list and heading.
local function Hover(owner, id, main, people, title)
  if not A.db or A.off or type(id) ~= "number" or not owner then return end
  hover = { owner = owner, id = id, main = main, people = people, title = title }
  watch = 0
  SafeDraw()
end

-- The party quest log's quest rows: the same tooltip for its columns (members with kind, name, snapshot, note).
function A:ShowQuestTip(row, id, members, title) Hover(row, id, nil, members, title) end

A:On("MODIFIER_STATE_CHANGED", function()
  if hover then SafeDraw() end
end)

---------------------------------------------------------------------------
-- Friends page: the character of a friend to show, per character of yours
---------------------------------------------------------------------------

-- The button's label for a friend, for the character you're on.
function A:TipPickLabel(accountID)
  local pick = (self.db.tipPicks[U.MyName()] or {})[accountID]
  if pick == "off" then return "Tooltips: off" end
  return "Tooltips: " .. (pick and (pick:match("^(%S+)") or pick) or "auto")
end

-- The menu of choices for a friend; `owner` is the button.
function A:TipPickMenu(owner, accountID)
  local person = self.db.people[accountID]
  if not person then return end
  local me = U.MyName()
  local function Get() return (self.db.tipPicks[me] or {})[accountID] end
  local function Set(value)
    self.db.tipPicks[me] = self.db.tipPicks[me] or {}
    self.db.tipPicks[me][accountID] = value
    if next(self.db.tipPicks[me]) == nil then self.db.tipPicks[me] = nil end
    if self.ui then self.ui:Sync() end
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("In quest tooltips, while you're on " .. (me or "?"))
    root:CreateRadio("Automatic: their online character, else those with the quest", function() return Get() == nil end,
      function() Set(nil) end)
    local names = {}
    for name in pairs(person.characters) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local c = person.characters[name]
      root:CreateRadio(U.ClassName(name, c.class, name) .. " (" .. tostring(c.level or "?") .. ")",
        function() return Get() == name end, function() Set(name) end)
    end
    root:CreateRadio("Don't show", function() return Get() == "off" end, function() Set("off") end)
  end)
end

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
