-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: Party Quest Log toolbar additions.
-- "Friends" loads and unloads sync friends' saved progress, "Zone" picks the
-- quests' zone (moved out of the Filters menu), and "Settings" opens quick
-- settings with the window scale. The Reset button is hidden ("RESET filters"
-- is in the Filters menu) and Refresh is a small arrow icon. Built on
-- QuestTogether's own window, menus and slider; upstream code is only wrapped.
-- Everything goes through the addon instance that owns the window.
local QT = _G.QuestTogetherApart
local L = QT.Translate

-- The zone part of the active-filters line, always shown first.
local function ZoneLabel(addon, filters)
	local session = addon.partyQuestCompareSession
	local context = session and session.questAreaContext or {}
	local area, label = filters.area, nil
	if area == "all" then
		label = L("All areas")
	elseif area == "unknown" then
		label = L("Unknown area")
	elseif area == "current" then
		label = L("Current area") .. (context.name and ": " .. context.name or "")
	else
		local id = tonumber(tostring(area):match("^map:(%d+)$"))
		label = id and context.areas and context.areas[id] or (L("Quest area") .. ": " .. tostring(id or area))
	end
	if area ~= "all" and area ~= "unknown" and addon:GetOption("apartIncludeUnknownZone") == true then
		label = label .. " (+ unknown)"
	end
	return label
end

local function Button(addon, frame, width, text, onClick, title, tooltip)
	local button = addon:CreateOwnedWindowFrame("Button", nil, frame, "UIPanelButtonTemplate")
	button:SetSize(width, 24)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	button:HookScript("OnEnter", function() addon:ShowSettingsTooltip(button, title, tooltip) end)
	button:HookScript("OnLeave", function() addon:HideSettingsTooltip(button) end)
	button:HookScript("OnHide", function() addon:HideSettingsTooltip(button) end)
	return button
end

local function ShowZoneMenu(addon, owner)
	local session = addon.partyQuestCompareSession
	if not session or addon:IsWorkBlocked("foreign_frame_mutation") then return end
	addon:CreatePartyQuestFilterMenu(owner, function(_, root)
		local create = root.CreateRadio or root.CreateCheckbox
		local function Choice(value, label)
			create(root, label, function() return addon:GetPartyQuestCompareFilters().area == value end, function()
				if addon.partyQuestCompareSession == session then addon:SetPartyQuestCompareFilter("area", value) end
			end)
		end
		local context = session.questAreaContext or {}
		Choice("current", L("Current area") .. (context.name and ": " .. context.name or ""))
		Choice("all", L("All areas"))
		Choice("unknown", L("Unknown area"))
		local zones = {}
		for id, name in pairs(context.areas or {}) do zones[#zones + 1] = { "map:" .. id, name } end
		table.sort(zones, function(a, b) return a[2] == b[2] and a[1] < b[1] or a[2] < b[2] end)
		if #zones > 0 then root:CreateDivider() end
		for _, zone in ipairs(zones) do Choice(zone[1], zone[2]) end
		root:CreateDivider()
		root:CreateCheckbox("Include unknown zones", function()
			return addon:GetOption("apartIncludeUnknownZone") == true
		end, function()
			addon:SetOption("apartIncludeUnknownZone", addon:GetOption("apartIncludeUnknownZone") ~= true)
			addon:QueuePartyQuestCompareRender()
		end)
	end)
end

local function ShowFriendsMenu(addon, owner)
	if addon:IsWorkBlocked("foreign_frame_mutation") then return end
	addon:CreatePartyQuestFilterMenu(owner, function(_, root)
		root:CreateTitle("Show a friend's saved progress")
		local s = addon:GetApartSyncStore()
		local people = {}
		for _, person in pairs(s and s.people or {}) do people[#people + 1] = person end
		table.sort(people, function(a, b) return a.name < b.name end)
		local any = false
		for _, person in ipairs(people) do
			local names = {}
			for name in pairs(person.characters or {}) do names[#names + 1] = name end
			table.sort(names)
			for _, name in ipairs(names) do
				any = true
				local c = person.characters[name]
				root:CreateCheckbox(name .. " · synced " .. addon:ApartAgo(c.syncedAt), function()
					return addon:IsApartFriendLoaded(name)
				end, function()
					if addon:IsApartFriendLoaded(name) then addon:UnloadApartFriend(name, true) else addon:LoadApartFriend(name) end
				end)
			end
		end
		if not any then root:CreateTitle("No synced friends yet.") end
		if addon:IsApartAltTracking() then
			root:CreateDivider()
			root:CreateTitle("My characters")
			local alts = addon:GetApartAlts()
			for _, name in ipairs(alts) do
				local c = addon:GetApartAltSnapshot(name)
				root:CreateCheckbox(name .. " · saved " .. addon:ApartAgo(c and c.syncedAt), function()
					return addon:IsApartFriendLoaded(name)
				end, function()
					if addon:IsApartFriendLoaded(name) then addon:UnloadApartFriend(name, true) else addon:LoadApartFriend(name) end
				end)
			end
			if #alts == 0 then root:CreateTitle("None saved yet: log in on another character once.") end
		end
		root:CreateDivider()
		root:CreateButton("Unload all", function() addon:UnloadApartFriend(nil, true) end)
		root:CreateButton("Send sync request to my target", function() addon:RequestApartFriend("") end)
		root:CreateButton("Manage sync friends...", function() addon:OpenApartOptions() end)
	end)
end

local function Checkbox(addon, panel, y, label, option)
	local check = addon:CreateOwnedWindowFrame("CheckButton", nil, panel, "MinimalCheckboxTemplate")
	check:SetPoint("TOPLEFT", 16, y)
	local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("LEFT", check, "RIGHT", 6, 0)
	text:SetText(label)
	check:SetScript("OnClick", function(self)
		addon:SetOption(option, self:GetChecked() == true)
		addon:QueuePartyQuestCompareRender()
	end)
	check.option = option
	return check
end

local function QuickSettings(addon, frame)
	local panel = addon:CreateOwnedWindowFrame("Frame", nil, frame)
	panel:SetSize(400, 196)
	panel:SetPoint("TOPRIGHT", frame.apartSettings, "BOTTOMRIGHT", 0, -4)
	panel:SetFrameLevel(frame:GetFrameLevel() + 60)
	panel:EnableMouse(true)
	local background = panel:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0.05, 0.05, 0.06, 0.97)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -12)
	title:SetText("Quick settings")
	panel.scale = addon:CreateQuestFocusSlider(panel, L("Window scale"), 20, -64, 60, 150, 5,
		function() return addon:GetOption("windowScale") or 100 end,
		function(value) addon:SetOption("windowScale", math.floor(value / 5 + 0.5) * 5) end, true,
		L("Increase text and control size together. The scale is capped when needed to keep the entire window on screen."))
	panel.checks = {
		Checkbox(addon, panel, -96, L("Group by chain"), "compareGroupByChain"),
		Checkbox(addon, panel, -124, L("Hide future quest names"), "compareHideFutureQuestNames"),
	}
	local all = Button(addon, panel, 160, "All settings...", function() panel:Hide(); addon:OpenOptionsWindow() end,
		"All settings", "Open every QuestTogether Apart setting.")
	all:SetPoint("BOTTOMRIGHT", -12, 12)
	panel:SetScript("OnShow", function()
		if panel.scale.RefreshValue then panel.scale:RefreshValue() end
		for _, check in ipairs(panel.checks) do check:SetChecked(addon:GetOption(check.option) == true) end
	end)
	panel:Hide()
	return panel
end

-- The Refresh button becomes Blizzard's small circular refresh arrow (as in the
-- group finder); a click runs the original button's own handler.
local function RefreshIcon(addon, frame)
	local button = addon:CreateOwnedWindowFrame("Button", nil, frame)
	button:SetSize(24, 24)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	button:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", -1, -1) end)
	button:SetScript("OnMouseUp", function() icon:SetPoint("CENTER") end)
	button:SetScript("OnClick", function()
		local click = frame.refresh:GetScript("OnClick")
		if click then click(frame.refresh) end
	end)
	button:HookScript("OnEnter", function()
		addon:ShowSettingsTooltip(button, L("Refresh"), "Ask everyone in the window for their quests again.")
	end)
	button:HookScript("OnLeave", function() addon:HideSettingsTooltip(button) end)
	button:HookScript("OnHide", function() addon:HideSettingsTooltip(button) end)
	return button
end

-- Right to left: refresh arrow, Filters, Zone, Friends (Reset is in the Filters menu).
local function Place(frame)
	local w = frame:GetWidth()
	frame.reset:Hide()
	frame.refresh:Hide()
	for _, control in ipairs({ { frame.apartRefresh, 56 }, { frame.filter, 188 }, { frame.apartZone, 276 },
		{ frame.apartFriends, 374 } }) do
		control[1]:ClearAllPoints()
		control[1]:SetPoint("TOPLEFT", w - control[2], -74)
	end
	frame.search:SetWidth(math.max(100, math.min(300, w - 374 - 96)))
end

local function Extend(addon, frame)
	frame.apartFriends = Button(addon, frame, 90, "Friends", function(button) ShowFriendsMenu(addon, button) end,
		"Friends", "Show a sync friend's or one of your own characters' saved quest progress as a column, also while they are offline, or remove it again.")
	frame.apartZone = Button(addon, frame, 80, L("Quest area"), function(button) ShowZoneMenu(addon, button) end,
		L("Quest area"),
		"Show quests of your current zone, all zones, or one zone. Zones use known quest-zone data or Blizzard's next destination.")
	frame.apartSettings = Button(addon, frame, 90, "Settings", function()
		-- Built on first use: it holds the game's slider control.
		frame.apartQuickSettings = frame.apartQuickSettings or QuickSettings(addon, frame)
		if frame.apartQuickSettings:IsShown() then frame.apartQuickSettings:Hide() else frame.apartQuickSettings:Show() end
	end, "Quick settings", "Window scale and quest list options.")
	frame.apartSettings:SetPoint("TOPRIGHT", -34, -12)
	frame.apartRefresh = RefreshIcon(addon, frame)
	local Layout = frame.Layout
	frame.Layout = function(self, ...)
		local result = Layout(self, ...)
		Place(self)
		return result
	end
	frame:Layout()
end

local CreatePartyQuestCompareWindow = QT.CreatePartyQuestCompareWindow
function QT:CreatePartyQuestCompareWindow(...)
	local result = CreatePartyQuestCompareWindow(self, ...)
	local frame = rawget(self, "partyQuestCompareWindow")
	if frame and not frame.apartZone and frame.filter and frame.search and frame.Layout then Extend(self, frame) end
	return result
end

-- The zone is no longer one of the Filters: leave it out of their count. The
-- active-filters line starts with the zone, larger and white.
local RenderPartyQuestCompare = QT.RenderPartyQuestCompare
function QT:RenderPartyQuestCompare(...)
	local result = RenderPartyQuestCompare(self, ...)
	local frame = rawget(self, "partyQuestCompareWindow")
	if frame and frame.apartZone and rawget(self, "partyQuestCompareSession") then
		local filters = self:GetPartyQuestCompareFilters()
		local count, label = self:GetPartyQuestCompareFilterLabel()
		if filters.area ~= "all" then count = count - 1 end
		frame.filter:SetText(count > 0 and string.format(L("Filters (%d)"), count) or L("Filters"))
		local zone, parts = ZoneLabel(self, filters), {}
		local upstreamZone = filters.area ~= "all" and ZoneLabel(self, filters):gsub(" %(%+ unknown%)$", "") or nil
		for part in (label .. " · "):gmatch("(.-) · ") do
			if part ~= "" and part ~= upstreamZone then parts[#parts + 1] = part end
		end
		frame.activeFilters:SetFontObject("GameFontHighlightMedium")
		-- White on dark themes; the theme's heading colour on light (parchment) ones.
		local theme = self:GetScrollWindowTheme()
		if theme.dark then frame.activeFilters:SetTextColor(1, 1, 1)
		else frame.activeFilters:SetTextColor(unpack(theme.heading)) end
		frame.activeFilters:SetText(zone .. (#parts > 0 and " · " .. table.concat(parts, " · ") or ""))
	end
	return result
end

-- RESET filters resets everything; the zone goes back to the current zone.
local ResetPartyQuestCompareFilters = QT.ResetPartyQuestCompareFilters
function QT:ResetPartyQuestCompareFilters(...)
	local result = ResetPartyQuestCompareFilters(self, ...)
	self:SetOption("compareQuestArea", "current")
	self:QueuePartyQuestCompareRender()
	return result
end
