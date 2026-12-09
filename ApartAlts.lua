-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: your own characters ("alts") as loadable columns.
-- Each character saves its quest progress into the addon's account-wide data
-- (shortly after login, every five minutes and at logout), in the same form
-- as a friend's synced snapshot. Nothing is sent anywhere. Deleted characters
-- are not tracked again until "Track this character" is used on them.
local QT = _G.QuestTogetherApart
local SAVE_INTERVAL = 300

local function Print(text)
	print("|cff33ff99QuestTogether Apart|r: " .. text)
end

local function Store()
	local s = QT:GetApartSyncStore()
	if not s then return nil end
	s.mine = type(s.mine) == "table" and s.mine or {}
	s.ignoredAlts = type(s.ignoredAlts) == "table" and s.ignoredAlts or {}
	return s
end

local function CurrentName()
	return QT:NormalizeMemberName(QT:GetPlayerFullName() or "")
end

function QT:IsApartAltTracking()
	return self:GetOption("apartTrackAlts") == true
end

-- Saves this character's snapshot unless tracking is off, the character was
-- deleted from tracking, or its quest log can't be read right now.
function QT:SaveApartOwnSnapshot()
	local s, name = Store(), CurrentName()
	if not s or not name or not self.isInitialized or not self:IsApartAltTracking() or s.ignoredAlts[name] then
		return false
	end
	local snapshot = self:ReadApartOwnSnapshot()
	if not snapshot then return false end
	s.mine[name] = snapshot
	return true
end

-- Your saved characters other than the one you are playing, sorted by name.
function QT:GetApartAlts()
	local s, current, names = Store(), CurrentName(), {}
	if not s or not self:IsApartAltTracking() then return names end
	for name in pairs(s.mine) do
		if name ~= current then names[#names + 1] = name end
	end
	table.sort(names)
	return names
end

function QT:GetApartAltSnapshot(name)
	local s = Store()
	return s and self:IsApartAltTracking() and name ~= CurrentName() and s.mine[name] or nil
end

-- A saved character by full name, or by first name when that is unique.
function QT:FindApartAlt(query)
	query = (query or ""):lower()
	local match, count = nil, 0
	for _, name in ipairs(self:GetApartAlts()) do
		local lower = name:lower()
		if lower == query then return name end
		if lower:match("^(%S+)") == query then match, count = name, count + 1 end
	end
	return count == 1 and match or nil
end

function QT:DeleteApartAlt(name)
	local s = Store()
	if not s or not name then return end
	s.mine[name], s.ignoredAlts[name] = nil, true
	self:UnloadApartFriend(name, true)
	Print(name .. " is no longer tracked, and its saved progress is deleted.")
end

function QT:IsApartCurrentCharacterTracked()
	local s, name = Store(), CurrentName()
	return s and name and not s.ignoredAlts[name] or false
end

function QT:TrackApartCurrentCharacter()
	local s, name = Store(), CurrentName()
	if not s or not name then return end
	s.ignoredAlts[name] = nil
	self:SaveApartOwnSnapshot()
	Print(name .. " is tracked again.")
end

local lastSave = 0
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event, isLogin, isReload)
	if event == "PLAYER_LOGOUT" then
		QT:SaveApartOwnSnapshot()
	elseif (isLogin or isReload) and C_Timer and C_Timer.NewTicker then
		C_Timer.After(25, function() if QT:SaveApartOwnSnapshot() then lastSave = GetTime() end end)
		C_Timer.NewTicker(60, function()
			if GetTime() - lastSave >= SAVE_INTERVAL and QT:SaveApartOwnSnapshot() then lastSave = GetTime() end
		end)
	end
end)
