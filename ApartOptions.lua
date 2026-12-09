-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: the "Together Apart" settings page, under QuestTogether
-- Apart in the game's AddOns settings. Send a sync request to your target, and
-- see, load, unload, forget or remove sync friends and their characters.
local QT = _G.QuestTogetherApart
local PAGE_NAME = "Together Apart"
local ROW_HEIGHT, WIDTH = 26, 600
local frame, content, category
local rows = {}

local function Button(parent, text, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

local function Row(index)
	local row = rows[index]
	if row then return row end
	row = CreateFrame("Frame", nil, content)
	row:SetSize(WIDTH, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetPoint("LEFT", 0, 0)
	row.text:SetWidth(WIDTH - 200)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.second = Button(row, "", 80, function() if row.onSecond then row.onSecond() end end)
	row.second:SetPoint("RIGHT", 0, 0)
	row.first = Button(row, "", 100, function() if row.onFirst then row.onFirst() end end)
	row.first:SetPoint("RIGHT", row.second, "LEFT", -6, 0)
	rows[index] = row
	return row
end

local function ClassName(class)
	return LOCALIZED_CLASS_NAMES_MALE and class and LOCALIZED_CLASS_NAMES_MALE[class] or class or ""
end

function QT:RefreshApartOptions()
	if not frame or not frame:IsVisible() then return end
	local s = self:GetApartSyncStore()
	local people = {}
	for _, person in pairs(s and s.people or {}) do people[#people + 1] = person end
	table.sort(people, function(a, b) return a.name < b.name end)
	local index = 0
	local function Next() index = index + 1; local row = Row(index); row:Show(); return row end
	local function Header(text)
		local row = Next()
		row.text:SetText("|cff33ff99" .. text .. "|r")
		row.first:Hide(); row.second:Hide()
	end
	if frame.trackAlts then frame.trackAlts:SetChecked(self:IsApartAltTracking()) end
	Header("My characters")
	if not self:IsApartAltTracking() then
		local row = Next()
		row.text:SetText("    Tracking is off.")
		row.first:Hide(); row.second:Hide()
	else
		local current = self:NormalizeMemberName(self:GetPlayerFullName() or "")
		local mine = s and s.mine or {}
		local row = Next()
		if self:IsApartCurrentCharacterTracked() then
			local c = current and mine[current]
			row.text:SetText("    " .. tostring(current) .. " (this character) · " .. (c and "saved " .. self:ApartAgo(c.syncedAt)
				or "saved shortly after login"))
			row.first:Hide()
			row.second:Show(); row.second:SetText("Delete")
			row.onSecond = function() QT:DeleteApartAlt(current); QT:RefreshApartOptions() end
		else
			row.text:SetText("    " .. tostring(current) .. " (this character) · not tracked")
			row.first:Show(); row.first:SetText("Track")
			row.onFirst = function() QT:TrackApartCurrentCharacter(); QT:RefreshApartOptions() end
			row.second:Hide()
		end
		for _, name in ipairs(self:GetApartAlts()) do
			local c = mine[name]
			local alt = Next()
			alt.text:SetText(string.format("    %s · level %s %s · %d done, %d in log · saved %s", name,
				tostring(c.level or "?"), ClassName(c.class), c.completedCount or 0, #(c.quests or {}), self:ApartAgo(c.syncedAt)))
			alt.first:Show(); alt.first:SetText(self:IsApartFriendLoaded(name) and "Unload" or "Load")
			alt.onFirst = function()
				if QT:IsApartFriendLoaded(name) then QT:UnloadApartFriend(name) else QT:LoadApartFriend(name) end
				QT:RefreshApartOptions()
			end
			alt.second:Show(); alt.second:SetText("Delete")
			alt.onSecond = function() QT:DeleteApartAlt(name); QT:RefreshApartOptions() end
		end
	end
	Header("Sync friends")
	if #people == 0 then
		local row = Next()
		row.text:SetText("No sync friends yet. Target a player and use the button above, or type /qta friend request <character name>.")
		row.first:Hide(); row.second:Hide()
	end
	for _, person in ipairs(people) do
		local row = Next()
		row.text:SetText("|cffffd100" .. person.name .. "|r")
		row.first:Hide()
		row.second:Show(); row.second:SetText("Remove")
		row.onSecond = function() QT:RemoveApartFriend(person.name); QT:RefreshApartOptions() end
		local names = {}
		for name in pairs(person.known or {}) do names[#names + 1] = name end
		for name in pairs(person.characters or {}) do if not (person.known or {})[name] then names[#names + 1] = name end end
		table.sort(names)
		for _, name in ipairs(names) do
			local c = person.characters[name]
			local character = Next()
			if c then
				character.text:SetText(string.format("    %s · level %s %s · %d done, %d in log · synced %s", name,
					tostring(c.level or "?"), ClassName(c.class), c.completedCount or 0, #(c.quests or {}), self:ApartAgo(c.syncedAt)))
				local loaded = self:IsApartFriendLoaded(name)
				character.first:Show(); character.first:SetText(loaded and "Unload" or "Load")
				character.onFirst = function()
					if QT:IsApartFriendLoaded(name) then QT:UnloadApartFriend(name) else QT:LoadApartFriend(name) end
					QT:RefreshApartOptions()
				end
			else
				character.text:SetText("    " .. name .. " · not synced yet")
				character.first:Hide()
			end
			character.second:Show(); character.second:SetText("Forget")
			character.onSecond = function() QT:ForgetApartCharacter(name); QT:RefreshApartOptions() end
		end
	end
	for i = index + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, index * ROW_HEIGHT))
end

local function Build()
	frame = CreateFrame("Frame")
	frame.name = PAGE_NAME
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(PAGE_NAME)
	local description = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	description:SetPoint("TOPLEFT", 16, -44)
	description:SetWidth(WIDTH)
	description:SetJustifyH("LEFT")
	description:SetText("Your own characters and the friends you sync quest progress with. Load one to see its saved "
		.. "progress as a column in the Party Quest Log, also while it is offline. Friends need QuestTogether Apart too, "
		.. "and a request must be accepted before anything is shared.")
	local request = Button(frame, "Send sync request to my target", 240, function() QT:RequestApartFriend("") end)
	request:SetPoint("TOPLEFT", 16, -84)
	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("LEFT", request, "RIGHT", 12, 0)
	hint:SetText("or type /qta friend request <character name>")
	frame.trackAlts = CreateFrame("CheckButton", nil, frame, "MinimalCheckboxTemplate")
	frame.trackAlts:SetPoint("TOPLEFT", 16, -114)
	local trackLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	trackLabel:SetPoint("LEFT", frame.trackAlts, "RIGHT", 6, 0)
	trackLabel:SetText("Track my characters (save each character's quest progress to compare them)")
	frame.trackAlts:SetScript("OnClick", function(self)
		QT:SetOption("apartTrackAlts", self:GetChecked() == true)
		if QT:IsApartAltTracking() then QT:SaveApartOwnSnapshot() end
		QT:RefreshApartOptions()
	end)
	local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 16, -150)
	scroll:SetPoint("BOTTOMRIGHT", -36, 16)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(WIDTH, 1)
	scroll:SetScrollChild(content)
	local elapsed = 0
	frame:SetScript("OnShow", function() elapsed = 0; QT:RefreshApartOptions() end)
	frame:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed >= 2 then elapsed = 0; QT:RefreshApartOptions() end
	end)
end

local InitializeOptionsWindow = QT.InitializeOptionsWindow
function QT:InitializeOptionsWindow(...)
	local result = InitializeOptionsWindow(self, ...)
	local register = Settings and Settings.RegisterCanvasLayoutSubcategory
	if not frame and self.optionsCategory and type(register) == "function" then
		Build()
		local ok, registered = pcall(register, self.optionsCategory, frame, PAGE_NAME, PAGE_NAME)
		if not ok or not registered then ok, registered = pcall(register, self.optionsCategory, frame, PAGE_NAME) end
		if ok and registered then
			category = registered
			if Settings.RegisterAddOnCategory then pcall(Settings.RegisterAddOnCategory, category) end
		end
	end
	return result
end

function QT:OpenApartOptions()
	if not category then self:InitializeOptionsWindow() end
	if not (category and Settings and type(Settings.OpenToCategory) == "function") then return false end
	local ok, id = pcall(category.GetID, category)
	return ok and pcall(Settings.OpenToCategory, id)
end
