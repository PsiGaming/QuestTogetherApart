-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: the party tracker on Questie's quest tracker.
-- Questie's tracker hides Blizzard's, which QuestTogether reads for its hover
-- panel, its snapping and the party focus rings. These adapters read Questie's
-- tracker lines instead. Questie is only read, never changed; when its tracker
-- is off, or its internals change, QuestTogether's own behaviour applies.
local QT = _G.QuestTogetherApart
local LINE_COUNT = 250 -- Questie's tracker line pool: frames "linePool1".."linePool250"

local function Call(object, method, ...)
	local fn = type(object) == "table" and object[method]
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, object, ...)
	if ok then return value end
end

local function QuestieTracker()
	local frame = rawget(_G, "Questie_BaseFrame")
	return Call(frame, "IsVisible") == true and frame or nil
end

local function LineQuestID(line)
	local quest = type(line) == "table" and rawget(line, "Quest")
	local id = type(quest) == "table" and quest.Id
	return type(id) == "number" and id > 0 and id or nil
end

local function ForEachQuestTitleLine(callback)
	local loader = rawget(_G, "QuestieLoader")
	local modules = type(loader) == "table" and rawget(loader, "_modules")
	local pool = type(modules) == "table" and modules.TrackerLinePool
	if type(pool) == "table" and type(pool.ForEachQuestTitleLine) == "function" then
		pcall(pool.ForEachQuestTitleLine, callback)
	end
end

-- 1. Hover panel: a hovered Questie quest or objective line counts as a hovered
-- tracker quest. The line frame is the anchor the panel is placed beside.
local function HoveredQuestieLine()
	if not QuestieTracker() or type(GetMouseFoci) ~= "function" then return end
	for _, focus in ipairs(GetMouseFoci() or {}) do
		local name = Call(focus, "GetName")
		local mode = type(focus) == "table" and rawget(focus, "mode")
		if type(name) == "string" and name:match("^linePool%d+$") and (mode == "quest" or mode == "objective") then
			local id = LineQuestID(focus)
			if id then return id, focus end
		end
	end
end

local GetHoveredTrackerQuestID = QT.GetHoveredTrackerQuestID
function QT:GetHoveredTrackerQuestID()
	if not self:IsWorkBlocked("foreign_frame_mutation") then
		local id, line = HoveredQuestieLine()
		if id then return id, line, false end
	end
	return GetHoveredTrackerQuestID(self)
end

-- Questie's lines fire no Blizzard tracker events, so redraw on their own hover.
local hooked = {}
local function RequestFocusRedraw()
	if not QT.isEnabled or QT.isLoggingOut then return end
	QT:ScheduleRuntimeWork("quest_focus_presentation", "quest_focus_render", function()
		if QT.isEnabled and not QT.isLoggingOut then QT:UpdateQuestFocusWindow() end
	end, { mode = "nextFrame", coalesce = true, reason = "questie tracker hover" })
end
local function HookQuestieLines()
	local done = true
	for i = 1, LINE_COUNT do
		local line = rawget(_G, "linePool" .. i)
		if type(line) == "table" and type(line.HookScript) == "function" then
			if not hooked[line] then
				hooked[line] = true
				line:HookScript("OnEnter", RequestFocusRedraw)
				line:HookScript("OnLeave", RequestFocusRedraw)
			end
		else
			done = false
		end
	end
	return done
end
-- Questie creates its lines during its own startup; look again for two minutes.
if C_Timer and C_Timer.NewTicker then
	local ticker
	ticker = C_Timer.NewTicker(5, function()
		if HookQuestieLines() and ticker then ticker:Cancel() end
	end, 24)
end

-- 2. Snapping: snap the party tracker to Questie's tracker while it is shown.
local GetQuestTrackerAnchorFrame = QT.GetQuestTrackerAnchorFrame
function QT:GetQuestTrackerAnchorFrame()
	return QuestieTracker() or GetQuestTrackerAnchorFrame(self)
end

-- 3. Party focus rings: QuestTogether places them beside a tracker module's
-- quest header. This adapter answers the same questions from Questie's lines.
local adapter = {}
function adapter:IsVisible()
	return QuestieTracker() ~= nil
end
function adapter:GetExistingBlock(questID)
	local found
	ForEachQuestTitleLine(function(line)
		if not found and LineQuestID(line) == questID and Call(line, "IsVisible") == true then found = line end
	end)
	if not found then return nil end
	-- The leftmost visible Questie button on the title row, so rings sit clear of it.
	local edgeButton, edgeLeft
	for _, key in ipairs({ "expandQuest", "questFocus", "playButton" }) do
		local button = rawget(found, key)
		local left = Call(button, "IsVisible") == true and Call(button, "GetLeft")
		if left and (not edgeLeft or left < edgeLeft) then edgeButton, edgeLeft = button, left end
	end
	return {
		used = true, id = questID, parentModule = adapter,
		HeaderText = rawget(found, "label"), poiButton = edgeButton,
		IsVisible = function() return Call(found, "IsVisible") end,
		IsShown = function() return Call(found, "IsShown") end,
		GetFrameLevel = function() return Call(found, "GetFrameLevel") end,
		GetFrameStrata = function() return Call(found, "GetFrameStrata") end,
	}
end

local GetPartyQuestFocusTrackerModules = QT.GetPartyQuestFocusTrackerModules
function QT:GetPartyQuestFocusTrackerModules()
	local modules = GetPartyQuestFocusTrackerModules(self)
	if QuestieTracker() then modules[#modules + 1] = adapter end
	return modules
end
