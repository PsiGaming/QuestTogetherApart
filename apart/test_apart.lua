-- SPDX-License-Identifier: GPL-3.0-only
-- Offline checks for QuestTogether Apart's own changes, in upstream's offline
-- WoW environment. Run from the repository root: lua apart/test_apart.lua
local root = arg[1] or "."
local f = assert(io.open(root .. "/scripts/test.lua"))
local source = f:read("*a"); f:close()
assert((loadstring or load)(assert(source:match("^(.-)local clientChecks ="))))()

local metadata = {}
for line in io.lines(root .. "/QuestTogetherApart.toc") do
	local key, value = line:match("^## ([^:]+):%s*(.-)%s*$")
	if key then metadata[key] = value end
end
C_AddOns = C_AddOns or {}
C_AddOns.GetAddOnMetadata = function(name, field)
	return name == "QuestTogetherApart" and metadata[field] or nil
end
GetAddOnMetadata = C_AddOns.GetAddOnMetadata
debugprofilestop = debugprofilestop or function() return os.clock() * 1000 end
time = time or os.time

QuestTogetherApart, QuestTogetherApartDB = nil, nil
local namespace = {}
for line in io.lines(root .. "/QuestTogetherApart.toc") do
	local path = line:match("^%s*(.-)%s*$")
	if path:match("%.lua$") then assert(loadfile(root .. "/" .. path))("QuestTogetherApart", namespace) end
end
local QT = assert(QuestTogetherApart)

local passed, failed = 0, 0
local function Test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name .. ": " .. tostring(err)) end
end
local function Equal(a, b, what)
	if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

QT:InitializeDatabase()
QT:EnsureRuntimeStateStore()
QT.isInitialized = true

Test("new profiles start from the Apart defaults", function()
	local expected = {
		sharingAudience = "party", showProgressFor = "party_only", showStartupTips = false,
		showAutomaticReleaseNotes = false, showUpdateNotifications = false, automaticGamepadLauncher = false,
		announceQuestPartners = false, announceToNonQTParty = false, hidePartyChatReminder = true,
		showQTChat = false, showChatLogs = false, showChatBubbles = false, ownChatBubbleMode = "hidden",
		emoteOnQuestCompletion = false, emoteOnNearbyPlayerQuestCompletion = false, emoteOnLevelUp = false,
		emoteOnNearbyPlayerLevelUp = false, autoThankBuffs = false, nameplatePlayerIconEnabled = false,
		playerTooltipIdentifierMode = "hidden", audioChatEnabled = false, shareDeveloperDiagnostics = false,
		compareHideFutureQuestNames = false, compareGroupByChain = false, apartCollectDevData = false,
	}
	for key, value in pairs(expected) do
		Equal(QT.DEFAULTS.profile[key], value, "default " .. key)
		Equal(QT:GetOption(key), value, "profile " .. key)
	end
end)

Test("a new character joins the Universal profile", function()
	Equal(QT:GetCurrentProfileKey(), "Universal", "active profile")
	Equal(QT.db.profileKeys[QT:GetCurrentCharacterKey()], "Universal", "assignment")
end)

Test("a new install skips the welcome window and shares with the party only", function()
	Equal(QT.db.global.welcomeSetupComplete, true, "welcome complete")
	Equal(QT:IsWelcomeSetupPending(), false, "welcome pending")
	Equal(QT:IsPublicSharingAllowed(), false, "public sharing")
end)

Test("other clients see only the upstream base version", function()
	Equal(metadata.Version:match("%-apart%.%d+$") ~= nil, true, ".toc version has the apart suffix")
	Equal(QT:GetApartVersion(), metadata.Version, "full version")
	Equal(QT:GetAddonVersion(), (metadata.Version:gsub("%-apart%.%d+$", "")), "wire version")
end)

Test("help and tips name our slash commands", function()
	Equal(QT.Translate("/qt options - Open the QuestTogether options window"),
		"/qta options - Open the QuestTogether options window", "help line")
	Equal(QT.Translate("/qtd - Shortcut for /qt dump"), "/qtad - Shortcut for /qta dump", "dump shortcut")
	Equal(QT.Translate("Type /qt"), "Type /qta", "command at the end")
	Equal(QT.Translate("/qta pql"), "/qta pql", "already ours")
end)

Test("the quest area is a zone, current zone by default", function()
	Equal(QT.DEFAULTS.profile.compareQuestArea, "current", "default")
	Equal(QT:GetOption("compareQuestArea"), "current", "profile")
	Equal(QT.Translate("Quest area"), "Zone", "button and title")
	Equal(QT.Translate("Current area"), "Current zone", "current")
	Equal(QT.Translate("All areas"), "All zones", "all")
	Equal(QT.Translate("Unknown area"), "Unknown zone", "unknown")
end)

Test("the window scale goes down to 60%", function()
	QT:SetOption("windowScale", 60)
	Equal(QT:GetOption("windowScale"), 60, "saved")
	Equal(QT:GetWindowScale(), 0.6, "applied")
	QT:SetOption("windowScale", 55)
	Equal(QT:GetOption("windowScale") ~= 55, true, "below 60% refused")
	QT:SetOption("windowScale", 100)
	-- The window layout itself must allow 60% (a big window on a small screen fits lower still).
	Equal(QT:FitWindowGeometry(700, 500, 1920, 1080, 0.6), 0.6, "layout at 60%")
	Equal(QT:FitWindowGeometry(700, 500, 1920, 1080, 0.7), 0.7, "layout at 70%")
end)

Test("the Apart theme is the default: QT Dark with the game's quest colours", function()
	local function Near(a, b, what) if math.abs(a - b) > 0.01 then error(what .. ": expected " .. b .. ", got " .. a, 2) end end
	Equal(QT:GetOption("apartTheme"), true, "default")
	Equal(QT:GetWindowThemeChoice(), "apart", "choice")
	Equal(QT:GetWindowThemeLabel("apart"), "Apart", "label")
	local theme = QT:GetScrollWindowTheme()
	Equal(theme.dark, true, "dark")
	Equal(theme.apart, true, "apart theme")
	-- Game colours: yellow, orange, red and grey unchanged; green lifted a little.
	local r, g, b = QT:GetWindowTextColor(1, 0.82, 0, nil, "questTitle")
	Near(r, 1, "yellow r"); Near(g, 0.82, "yellow g"); Near(b, 0, "yellow b")
	r, g, b = QT:GetWindowTextColor(1, 0.5, 0.25, nil, "questTitle")
	Near(r, 1, "orange r"); Near(g, 0.5, "orange g"); Near(b, 0.25, "orange b")
	r, g, b = QT:GetWindowTextColor(1, 0.1, 0.1, nil, "questTitle")
	Near(g, 0.1, "red g")
	r, g, b = QT:GetWindowTextColor(0.25, 0.75, 0.25, nil, "questTitle")
	Near(r, 0.42, "green r"); Near(g, 0.78, "green g"); Near(b, 0.42, "green b")
	-- "Missing" is a redder orange in Apart, unchanged in QT Dark.
	local missing = theme.status.Missing
	Near(missing[1], 1, "missing r"); Near(missing[2], 0.48, "missing g"); Near(missing[3], 0.36, "missing b")
	QT:SelectWindowTheme("qt_dark")
	Equal(QT:GetScrollWindowTheme().status.Missing[2] > 0.6, true, "QT Dark keeps its orange")
	QT:SelectWindowTheme("apart")
	-- Other text keeps QT's readability adjustment.
	r = QT:GetWindowTextColor(0.25, 0.75, 0.25, true)
	Equal(r > 0.5, true, "non-title text still lightened")
	-- Switching themes.
	QT:SelectWindowTheme("qt_light")
	Equal(QT:GetOption("apartTheme"), false, "apart off")
	Equal(QT:GetWindowThemeChoice(), "qt_light", "light chosen")
	Equal(QT:GetScrollWindowTheme().dark, false, "light theme")
	QT:SelectWindowTheme("apart")
	Equal(QT:GetWindowThemeChoice(), "apart", "back to apart")
	Equal(QT:GetOption("lightMode"), false, "light mode off")
end)

Test("developer data is only collected when switched on, and can be cleared", function()
	C_QuestLog = C_QuestLog or {}
	C_QuestLog.GetAllCompletedQuestIDs = function() return { 30, 10, 20 } end
	QT:HandleSlashCommand("devdata")
	Equal(QT.db.global.apartDevData, nil, "nothing saved while off")
	QT:SetOption("apartCollectDevData", true)
	QT:HandleSlashCommand("devdata")
	local snapshots = QT.db.global.apartDevData.snapshots
	local last = snapshots[#snapshots]
	Equal(last.questHistory.count, 3, "completed count")
	Equal(last.questHistory.min, 10, "lowest id")
	Equal(last.questHistory.max, 30, "highest id")
	QT:ClearApartDevData()
	Equal(QT.db.global.apartDevData, nil, "cleared")
	QT:SetOption("apartCollectDevData", false)
end)

Test("Questie's tracker stands in for Blizzard's when it is shown", function()
	local function Region(values)
		local region = {}
		for method, value in pairs(values) do region[method] = function() return value end end
		return region
	end
	local label = Region({ IsVisible = true, IsShown = true, GetLeft = 100, GetTop = 500, GetEffectiveScale = 1, GetHeight = 14 })
	local expand = Region({ IsVisible = true, GetLeft = 80 })
	local line = Region({ IsVisible = true, IsShown = true, GetFrameLevel = 5, GetFrameStrata = "LOW", GetName = "linePool1" })
	line.mode, line.Quest, line.label, line.expandQuest = "quest", { Id = 4242 }, label, expand
	Questie_BaseFrame = Region({ IsVisible = true })
	QuestieLoader = { _modules = { TrackerLinePool = { ForEachQuestTitleLine = function(callback) callback(line) end } } }
	GetMouseFoci = function() return { line } end

	Equal(QT:GetQuestTrackerAnchorFrame(), Questie_BaseFrame, "snap target")
	local id, block, native = QT:GetHoveredTrackerQuestID()
	Equal(id, 4242, "hovered quest")
	Equal(block, line, "hover anchor")
	Equal(native, false, "not a Blizzard block")
	local modules = QT:GetPartyQuestFocusTrackerModules()
	local adapter = modules[#modules]
	local header = adapter:GetExistingBlock(4242)
	Equal(header.id, 4242, "block id")
	Equal(header.parentModule, adapter, "block module")
	Equal(header.HeaderText, label, "header text")
	Equal(header.poiButton, expand, "ring edge button")
	Equal(adapter:GetExistingBlock(1), nil, "untracked quest")

	Questie_BaseFrame = Region({ IsVisible = false })
	Equal(QT:GetQuestTrackerAnchorFrame() ~= Questie_BaseFrame, true, "hidden Questie tracker is ignored")
	Equal(QT:GetPartyQuestFocusTrackerModules()[#modules], nil, "no adapter without Questie's tracker")
	Questie_BaseFrame, QuestieLoader, GetMouseFoci = nil, nil, nil
end)

print(string.format("Apart tests: %d passed, %d failed", passed, failed))
if failed > 0 then error("Apart tests failed", 0) end
