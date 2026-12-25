-- QuestTogetherApart: party quest focus. Your focus is the game's super-tracked quest (C_SuperTrack; Forever has
-- it, and Questie's tracker focus button sets it). Party members who run QuestTogetherApart tell each other their
-- focus (FOCUS, to the group, only when it changes and along with a full PARTY), and it shows:
--   on Questie's quest tracker  a class-coloured dot per party member left of the quest's title (option, on)
--   in the party quest log      a dot in their column of that quest
-- Automation (option, off): when the party leader focuses a quest you have, your focus follows.
-- Questie's tracker is read through its line pool (QuestieLoader's TrackerLinePool.ForEachQuestTitleLine, lines
-- with mode "quest" and Quest.Id) and redrawn after its own updates (hooksecurefunc on QuestieTracker.Update):
-- Questie internals, so everything here fails silently when they change. Questie is never changed.

local _, A = ...
local U = A.U

local DOT = "Interface\\AddOns\\QuestTogetherApart\\Media\\FocusDot"
A.FOCUS_DOT = "|T" .. DOT .. ":9:9|t " -- the dot inside a text (party quest log, quest tooltips)

-- The dot inside a text in `class`'s colour (the texture is white; the escape's last three numbers tint it).
function A:FocusDot(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if not c then return A.FOCUS_DOT end
  return string.format("|T%s:9:9:0:0:32:32:0:32:0:32:%d:%d:%d|t ", DOT, math.floor(c.r * 255 + 0.5),
    math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end
A.focus = {} -- party member -> the quest they focus (memory only)

local function MyFocus()
  local id = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and U.Try(C_SuperTrack.GetSuperTrackedQuestID)
  return type(id) == "number" and id > 0 and id or nil
end

-- Whose focus is this quest: names, you first.
function A:FocusedBy(questID)
  local names = {}
  if MyFocus() == questID then names[1] = U.MyName() end
  for name, id in pairs(self.focus) do
    if id == questID then names[#names + 1] = name end
  end
  return names
end
function A:FocusOf(name)
  if name == U.MyName() then return MyFocus() end
  return self.focus[name]
end

---------------------------------------------------------------------------
-- Questie's tracker
---------------------------------------------------------------------------

local holders = {} -- Questie line -> our frame with the dots
local pool, hooked

local function Questie()
  if pool then return pool end
  local loader = rawget(_G, "QuestieLoader")
  local modules = type(loader) == "table" and rawget(loader, "_modules")
  if type(modules) ~= "table" then return nil end
  local linePool, tracker = modules.TrackerLinePool, modules.QuestieTracker
  if type(linePool) ~= "table" or type(linePool.ForEachQuestTitleLine) ~= "function" then return nil end
  if not hooked and type(tracker) == "table" and type(tracker.Update) == "function" then
    hooked = true
    hooksecurefunc(tracker, "Update", function() A:RedrawFocusSoon() end)
  end
  pool = linePool
  return pool
end

local function Holder(line)
  local h = holders[line]
  if h then return h end
  h = CreateFrame("Frame", nil, line)
  h:SetSize(1, 10)
  h.dots = {}
  holders[line] = h
  return h
end

local function Dot(h, n)
  local dot = h.dots[n]
  if dot then return dot end
  dot = CreateFrame("Button", nil, h)
  dot:SetSize(9, 9)
  dot:SetPoint("RIGHT", h, "RIGHT", -(n - 1) * 10, 0)
  dot.texture = dot:CreateTexture(nil, "OVERLAY")
  dot.texture:SetAllPoints()
  dot.texture:SetTexture(DOT)
  dot:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.who or "", 1, 1, 1)
    GameTooltip:AddLine("focused on this quest", 0.85, 0.85, 0.85)
    GameTooltip:Show()
  end)
  dot:SetScript("OnLeave", function() GameTooltip:Hide() end)
  h.dots[n] = dot
  return dot
end

-- The leftmost visible button on Questie's title line, so the dots sit clear of it.
local function LeftEdge(line)
  local edge, left
  for _, key in ipairs({ "expandQuest", "questFocus", "playButton" }) do
    local b = rawget(line, key)
    local x = type(b) == "table" and b.IsVisible and b:IsVisible() and b:GetLeft()
    if x and (not left or x < left) then edge, left = b, x end
  end
  return edge or line
end

local function Redraw()
  for _, h in pairs(holders) do h:Hide() end
  if not A.db or not A.db.trackerFocus or not next(A.focus) then return end
  local p = Questie()
  if not p then return end
  pcall(p.ForEachQuestTitleLine, function(line)
    local quest = rawget(line, "Quest")
    local id = type(quest) == "table" and quest.Id
    if type(id) ~= "number" or not line:IsVisible() then return end
    local who = {}
    for name, focused in pairs(A.focus) do
      if focused == id then who[#who + 1] = name end
    end
    if #who == 0 then return end
    table.sort(who)
    local h = Holder(line)
    h:ClearAllPoints()
    h:SetPoint("RIGHT", LeftEdge(line), "LEFT", -2, 0)
    for n, name in ipairs(who) do
      local dot = Dot(h, n)
      local unit = U.GroupUnit(name)
      local class = unit and select(2, UnitClass(unit))
      local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
      dot.texture:SetVertexColor(c and c.r or 1, c and c.g or 0.82, c and c.b or 0)
      dot.who = name
      dot:Show()
    end
    for n = #who + 1, #h.dots do h.dots[n]:Hide() end
    h:Show()
  end)
end

local redrawQueued = false
function A:RedrawFocusSoon()
  if redrawQueued then return end
  redrawQueued = true
  C_Timer.After(0, function() redrawQueued = false; Redraw() end)
end

local function Changed()
  A:RedrawFocusSoon()
  A:FriendDataChanged()
end

---------------------------------------------------------------------------
-- Following the party leader
---------------------------------------------------------------------------

-- Each focus of the leader is followed once (when it arrives, or when they become leader): a focus you pick
-- yourself afterwards stays until the leader picks another.
local followed
local function FollowLeader()
  if not A.db or not A.db.automation.leaderFocus then return end
  for name, id in pairs(A.focus) do
    local unit = U.GroupUnit(name)
    if unit and UnitIsGroupLeader(unit) then
      local key = name .. ":" .. id
      if key ~= followed then
        followed = key
        if id ~= MyFocus() and U.Try(C_QuestLog.IsOnQuest, id) then
          A:OutOfCombat(function() U.Try(C_SuperTrack.SetSuperTrackedQuestID, id) end)
          A:Debug("focus", { followed = name, quest = id })
        end
      end
      return
    end
  end
end

---------------------------------------------------------------------------
-- Sending and receiving
---------------------------------------------------------------------------

local lastSent
function A:SendFocus(always)
  local id = MyFocus() or 0
  if not always and id == lastSent then return end
  lastSent = id
  self:SendGroup("FOCUS", tostring(id))
end
A.OnFullPartySent = function() A:SendFocus(true) end

-- Several FOCUS messages in a row are drawn once, 1 second after the last one.
local changeTimer
A.partyOps.FOCUS = function(sender, f)
  local id = tonumber(f[4]) or 0
  A.focus[sender] = id > 0 and id or nil
  A:Debug("focus", { from = sender, quest = id })
  FollowLeader()
  if changeTimer then changeTimer:Cancel() end
  changeTimer = C_Timer.NewTimer(1, function() changeTimer = nil; Changed() end)
end

-- `by`: what noticed the change ("event", "check", or "check, missed by the event"), for the debug data.
local lastSeen
local function MineChanged(by)
  -- The game's event can fire dozens of times a second with the focused quest unchanged (seen in game; why isn't
  -- known): only a change counts.
  local mine = MyFocus() or 0
  if mine == lastSeen then return end
  lastSeen = mine
  A:Debug("focus", { mine = mine, by = by })
  A:SendFocus()
  Changed()
end

A:On("PLAYER_LOGIN", function()
  if A.off or not A.db then return end
  -- The game's event when there is one; else a look every 2 seconds while in a group (a number compare, nothing
  -- sent unless it changed). With debug data on, the look also runs beside the event, to record any change the
  -- event misses (whether Forever's event is enough on its own).
  lastSent = MyFocus() or 0
  lastSeen = lastSent
  local event = A:On("SUPER_TRACKING_CHANGED", function() MineChanged("event") end)
  if not event or A.db.debug then
    C_Timer.NewTicker(2, function()
      if not event and not IsInGroup() then return end
      if (MyFocus() or 0) ~= lastSent then MineChanged(event and "check, missed by the event" or "check") end
    end)
  end
  A:Debug("focus", { superTrackingEvent = event, superTracking = C_SuperTrack ~= nil })
  -- Questie loads its tracker in stages: look for it a few times.
  for _, delay in ipairs({ 5, 15, 30, 60 }) do C_Timer.After(delay, function() Questie(); A:RedrawFocusSoon() end) end
end)

A:On("GROUP_ROSTER_UPDATE", function()
  local changed = false
  for name in pairs(A.focus) do
    if not U.GroupUnit(name) then A.focus[name] = nil; changed = true end
  end
  FollowLeader()
  if changed then Changed() end
end)
