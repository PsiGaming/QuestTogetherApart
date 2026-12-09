-- SPDX-License-Identifier: GPL-3.0-only
-- Offline test of the friend sync: two complete addon instances, each in its own
-- environment with its own player and saved data, whispering through a relay.
-- Run from the repository root: lua apart/test_sync.lua   (Lua 5.1 or LuaJIT)
local root = arg[1] or "."
local f = assert(io.open(root .. "/scripts/test.lua"))
local source = f:read("*a"); f:close()
assert((loadstring or load)(assert(source:match("^(.-)local clientChecks ="))))()

local tocFiles = {}
for line in io.lines(root .. "/QuestTogetherApart.toc") do
	local path = line:match("^%s*(.-)%s*$")
	if path:match("%.lua$") then tocFiles[#tocFiles + 1] = path end
end

local wire, clients = {}, {}
local function Client(first, last, completed)
	local env = setmetatable({}, { __index = _G })
	env._G = env
	env.player = first .. " " .. last
	env.completed = completed
	env.clock = 1000
	env.groupedWith = nil
	env.RegionalUniqueNamesEnabled = function() return true end
	env.UnitFullName = function(unit)
		if unit == "player" then return first, last end
		if unit == "target" and env.target then return env.target[1], env.target[2] end
	end
	env.UnitIsPlayer = function(unit) return unit == "target" and env.target ~= nil end
	env.UnitName = function(unit) if unit == "player" then return first, last end end
	env.UnitClass = function() return "Priest", "PRIEST" end
	env.UnitLevel = function() return 40 end
	env.GetTime = function() return env.clock end
	env.time = function() return 1796000000 + env.clock end
	env.C_Timer = nil
	env.InCombatLockdown = function() return false end
	env.IsInRaid = function() return false end
	env.GetNumGroupMembers = function() return env.groupedWith and 1 or 0 end
	env.GetUnitName = function(unit) if unit == "party1" then return env.groupedWith end end
	env.C_QuestLog = setmetatable({ GetAllCompletedQuestIDs = function() return env.completed end }, { __index = C_QuestLog })
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function() return true end,
		SendAddonMessage = function(prefix, message, distribution, target)
			wire[#wire + 1] = { from = env.player, to = target, prefix = prefix, message = message, distribution = distribution }
			return 0
		end,
	}
	env.StaticPopupDialogs = {}
	env.StaticPopup_Show = function(which, text, _, data) env.popup = { which = which, text = text, data = data } end
	env.printed = {}
	env.print = function(...) env.printed[#env.printed + 1] = table.concat({ ... }, " ") end
	env.QuestTogetherApart, env.QuestTogetherApartDB = nil, nil
	local namespace = {}
	for _, path in ipairs(tocFiles) do
		local chunk = assert(loadfile(root .. "/" .. path))
		setfenv(chunk, env)
		chunk("QuestTogetherApart", namespace)
	end
	env.QT = env.QuestTogetherApart
	env.QT:InitializeDatabase()
	env.QT:EnsureRuntimeStateStore()
	env.QT.isInitialized = true
	env.QT.isEnabled = true
	env.QT:InitializePartyState()
	env.QT:SetOption("compareQuestArea", "all") -- test quests have no zone data
	env.QT.BuildQuestCompareEntries = function() return env.quests or {}, nil, {} end
	env.QT.ReadQuestCompareObjectives = function(_, id) return env.objectives and env.objectives[id] end
	clients[env.player:lower()] = env -- the server routes whispers regardless of case
	return env
end

-- Send every queued piece and deliver it, until both sides are quiet.
local delivered = {}
local function Settle()
	for _ = 1, 500 do
		local busy = false
		for _, env in pairs(clients) do
			while env.QT:ApartSyncPump() do busy = true end
		end
		while #wire > 0 do
			busy = true
			local packet = table.remove(wire, 1)
			local op = packet.message:match("^%x+:1/%d+:(%u+)")
			if op then delivered[op] = (delivered[op] or 0) + 1 end
			local to = clients[packet.to:lower()]
			if to then to.QT:ReceiveApartSyncMessage(packet.prefix, packet.message, packet.distribution, packet.from) end
		end
		if not busy then return end
	end
	error("sync never settled")
end

local passed, failed = 0, 0
local function Test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name .. ": " .. tostring(err)) end
end
local function Equal(a, b, what)
	if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function Sync(env) return env.QT.db.global.apartSync or { people = {} } end
local function Snapshot(of, name)
	for _, person in pairs(Sync(of).people) do
		if person.characters[name] then return person.characters[name] end
	end
end

local aliceQuests = {}
for i = 1, 700 do aliceQuests[i] = i * 137 end -- a long history, sent in many pieces
local alice = Client("Alice", "Ashford", aliceQuests)
local bob = Client("Bob", "Brook", { 5, 9, 12, 95426, 99582 })
bob.quests = { { questId = "95426", questTitle = "Rog'mar ~Supplies^, 100% `real`; |test|", isComplete = false } }
bob.objectives = { [95426] = { { text = "3/8 Rog'mar Supply Crate; with, commas", finished = false, current = 3, required = 8 } } }

Test("quest id lists survive encoding", function()
	local text, count = alice.QT:EncodeApartQuestIDs({ 99582, 5, 12, 9 })
	Equal(count, 4, "count")
	local ids = alice.QT:DecodeApartQuestIDs(text)
	Equal(table.concat(ids, ","), "5,9,12,99582", "ids")
end)

Test("nothing is exchanged before pairing", function()
	alice.groupedWith, bob.groupedWith = bob.player, alice.player
	alice.QT:RunApartSyncRound(true)
	Settle()
	Equal(next(Sync(alice).people), nil, "alice has no friends")
	Equal(next(Sync(bob).people), nil, "bob has no friends")
end)

Test("a declined request pairs nobody", function()
	alice.QT:RequestApartFriend("Bob Brook")
	Settle()
	Equal(bob.popup and bob.popup.text, "Alice Ashford", "bob is asked")
	bob.StaticPopupDialogs.QUESTTOGETHERAPART_SYNC_REQUEST.OnCancel(nil, bob.popup.data, "clicked")
	Settle()
	Equal(next(Sync(bob).people), nil, "bob added nobody")
	Equal(next(Sync(alice).people), nil, "alice added nobody")
	bob.popup = nil
end)

Test("an accepted request pairs both sides, which then sync each other's quests", function()
	alice.target = { "Bob", "Brook" } -- a request without a name goes to the target
	alice.QT:RequestApartFriend("")
	alice.target = nil
	Settle()
	bob.StaticPopupDialogs.QUESTTOGETHERAPART_SYNC_REQUEST.OnAccept(nil, bob.popup.data)
	Settle()
	Equal(Sync(alice).people[Sync(bob).accountID] ~= nil, true, "alice has bob")
	Equal(Sync(bob).people[Sync(alice).accountID] ~= nil, true, "bob has alice")
	for op in pairs(delivered) do delivered[op] = nil end
	alice.QT:RunApartSyncRound(true)
	bob.QT:RunApartSyncRound(true) -- both sides check at the same moment
	Settle()
	Equal(delivered.DATA, 2, "each side's data sent once")
	local ofBob = assert(Snapshot(alice, "Bob Brook"), "alice has bob's data")
	Equal(ofBob.completedCount, 5, "bob's completed count")
	Equal(table.concat(alice.QT:DecodeApartQuestIDs(ofBob.completed), ","), "5,9,12,95426,99582", "bob's ids")
	Equal(ofBob.quests[1].id, 95426, "bob's quest")
	Equal(ofBob.quests[1].title, bob.quests[1].questTitle, "title with separators survives")
	Equal(ofBob.quests[1].objectives[1].text, bob.objectives[95426][1].text, "objective text")
	Equal(ofBob.quests[1].objectives[1].current, 3, "objective progress")
	Equal(ofBob.quests[1].objectives[1].finished, false, "objective state")
	local ofAlice = assert(Snapshot(bob, "Alice Ashford"), "bob has alice's data")
	Equal(ofAlice.completedCount, 700, "alice's long history")
	Equal(alice.QT:DecodeApartQuestIDs(ofAlice.completed)[700], 700 * 137, "last id")
end)

Test("only changed data is sent again, and it replaces the old snapshot", function()
	local before = #wire
	alice.QT:RunApartSyncRound(true)
	local pulls = 0
	for _ = 1, 100 do
		if not alice.QT:ApartSyncPump() and not bob.QT:ApartSyncPump() and #wire == 0 then break end
		while #wire > 0 do
			local packet = table.remove(wire, 1)
			if packet.message:find("PULL", 1, true) then pulls = pulls + 1 end
			clients[packet.to:lower()].QT:ReceiveApartSyncMessage(packet.prefix, packet.message, packet.distribution, packet.from)
		end
	end
	Equal(pulls, 0, "no data requested when nothing changed")
	bob.completed = { 5, 9, 12, 95426, 99582, 99600 }
	bob.quests, bob.clock = {}, bob.clock + 60
	alice.QT:RunApartSyncRound(true)
	Settle()
	local ofBob = Snapshot(alice, "Bob Brook")
	Equal(ofBob.completedCount, 6, "new completion arrived")
	Equal(#ofBob.quests, 0, "old quest list replaced")
	Equal(before, 0, "wire was empty")
end)

Test("in combat the quest log is not read; data follows once combat ends", function()
	local reads = 0
	local build = bob.QT.BuildQuestCompareEntries
	bob.QT.BuildQuestCompareEntries = function(...) reads = reads + 1; return build(...) end
	bob.completed = { 5, 9, 12, 95426, 99582, 99600, 99700 }
	bob.clock = bob.clock + 60
	bob.InCombatLockdown = function() return true end
	alice.QT:RunApartSyncRound(true)
	Settle()
	Equal(reads, 0, "no quest log read in combat")
	Equal(Snapshot(alice, "Bob Brook").completedCount, 6, "nothing new sent in combat")
	bob.InCombatLockdown = function() return false end
	alice.QT:RunApartSyncRound(true)
	Settle()
	Equal(Snapshot(alice, "Bob Brook").completedCount, 7, "new data after combat")
	bob.QT.BuildQuestCompareEntries = build
end)

Test("a loaded friend is a Party Quest Log column filled from the saved snapshot", function()
	local QT = alice.QT
	Equal(QT:RefreshPartyQuestCompare(), true, "party quest log session")
	QT:LoadApartFriend("bob")
	local session = QT.partyQuestCompareSession
	local member = assert(session.byName["Bob Brook"], "bob's column")
	Equal(member.apartOffline, true, "offline column")
	Equal(member.state, "ready", "ready")
	Equal(member.classFile, "PRIEST", "class")
	Equal(member.supportsShareRequests, false, "no sharing to an offline friend")
	Equal(QT:GetPartyQuestSnapshotLabel(member):match("^Synced ") ~= nil, true, "column label")
	-- Alice has a shareable quest bob lacks: nobody live can receive it, so no Share.
	local own = session.byName[session.playerName]
	own.state = "ready"
	own.entries[4242] = { questId = "4242", questTitle = "Shareable", isComplete = false, isPushable = true }
	local found = false
	for _, row in ipairs(QT:BuildPartyQuestDiffRows()) do
		if row.questId == 4242 then found = true end
		Equal(row.action, nil, "no share action for " .. tostring(row.title))
	end
	Equal(found, true, "alice's shareable quest is listed")
	own.entries[4242] = nil
	Equal(QT:RefreshPartyQuestCompareMember("Bob Brook"), true, "refresh stays offline")
	Equal(#wire, 0, "nothing sent for an offline column")
	-- Quests not in bob's log: completed ones come from his saved history.
	session.historyInterestOrder = { 12, 777 }
	QT:UpdatePartyQuestCompletion()
	Equal(QT:GetPartyQuestAbsenceState(member, 12), "Completed", "completed in history")
	Equal(QT:GetPartyQuestAbsenceState(member, 777), "Missing", "never done")
	-- Loading survives a refresh of the window, unloading removes the column.
	QT:RefreshPartyQuestCompare()
	Equal(QT.partyQuestCompareSession.byName["Bob Brook"] ~= nil, true, "still loaded after refresh")
	QT:UnloadApartFriend("Bob Brook")
	Equal(QT.partyQuestCompareSession.byName["Bob Brook"], nil, "unloaded")
	Equal(QT:IsApartFriendLoaded("Bob Brook"), false, "not loaded")
end)

Test("a loaded friend's objectives come from the snapshot", function()
	local QT = alice.QT
	bob.quests = { { questId = "95426", questTitle = "Rog'mar Supplies", isComplete = false } }
	bob.clock = bob.clock + 60
	alice.QT:RunApartSyncRound(true)
	Settle()
	QT:RefreshPartyQuestCompare()
	QT:LoadApartFriend("Bob Brook")
	local member = QT.partyQuestCompareSession.byName["Bob Brook"]
	Equal(member.entries[95426].questTitle, "Rog'mar Supplies", "quest entry")
	QT:LoadPartyQuestObjectives(member)
	Equal(member.objectiveDetails[95426].state, "ready", "objective detail")
	Equal(member.objectiveDetails[95426].objectives[1].current, 3, "objective progress")
	-- The window's own row building, with the quest expanded to show objectives.
	local session = QT.partyQuestCompareSession
	session.expandedQuestIds = { [95426] = true }
	QT:LoadPartyQuestObjectives(member)
	local rows = QT:BuildPartyQuestCompareDisplayRows(QT:BuildPartyQuestDiffRows())
	local quest, memberRow, objectiveRow
	for _, row in ipairs(rows) do
		if row.questId == 95426 and row.kind ~= "member" and row.kind ~= "objective" then quest = row end
		if row.kind == "member" and row.title == "Bob Brook" then memberRow = row end
		if row.kind == "objective" and tostring(row.title):find("Rog'mar Supply Crate", 1, true) then objectiveRow = row end
	end
	assert(quest, "bob's quest is a row")
	assert(memberRow, "bob's member row under the expanded quest")
	assert(objectiveRow, "bob's objective row")
	QT:UnloadApartFriend()
end)

Test("zones: unknown-zone quests can be included, and RESET filters goes back to the current zone", function()
	local QT = alice.QT
	QT:RefreshPartyQuestCompare()
	local session = QT.partyQuestCompareSession
	local own = session.byName[session.playerName]
	own.state = "ready"
	own.entries[1] = { questId = "1", questTitle = "Here", isComplete = false }
	own.entries[2] = { questId = "2", questTitle = "Nowhere known", isComplete = false }
	own.entries[3] = { questId = "3", questTitle = "Elsewhere", isComplete = false }
	-- Fixed zone data (in game it comes from QuestieDB or Blizzard's waypoints).
	local prepare = QT.PreparePartyQuestPresentation
	QT.PreparePartyQuestPresentation = function() end
	session.questPresentation = { [1] = { questAreaMapID = 101 }, [2] = {}, [3] = { questAreaMapID = 102 } }
	session.questAreaContext = { mapID = 101, name = "Forest", areas = { [101] = "Forest", [102] = "Marsh" } }
	local function IDs()
		local ids = {}
		for _, row in ipairs(QT:BuildPartyQuestDiffRows()) do ids[#ids + 1] = row.questId end
		table.sort(ids)
		return table.concat(ids, ",")
	end
	QT:SetPartyQuestCompareFilter("area", "current")
	QT:SetOption("apartIncludeUnknownZone", true)
	Equal(IDs(), "1,2", "current zone plus unknown")
	QT:SetOption("apartIncludeUnknownZone", false)
	Equal(IDs(), "1", "current zone only")
	QT:SetPartyQuestCompareFilter("area", "map:102")
	Equal(IDs(), "3", "one zone")
	QT:SetPartyQuestCompareFilter("area", "unknown")
	QT:SetOption("apartIncludeUnknownZone", true)
	Equal(IDs(), "2", "unknown only")
	session.questAreaContext = { areas = {} } -- the player's own zone unknown: "Current zone" shows all
	QT:SetPartyQuestCompareFilter("area", "current")
	QT:SetOption("apartIncludeUnknownZone", false)
	Equal(IDs(), "1,2,3", "current zone unknown")
	session.questAreaContext = { mapID = 101, name = "Forest", areas = { [101] = "Forest", [102] = "Marsh" } }
	QT:SetPartyQuestCompareFilter("ownership", "mine")
	QT:ResetPartyQuestCompareFilters()
	Equal(QT:GetOption("compareQuestArea"), "current", "reset zone")
	Equal(QT:GetPartyQuestCompareFilters().ownership, "all", "reset other filters")
	for id = 1, 3 do own.entries[id] = nil end
	QT.PreparePartyQuestPresentation = prepare
	session.questPresentation, session.questAreaContext = nil, nil
	QT:SetOption("compareQuestArea", "all")
end)

Test("your own characters are saved, loadable as columns, and can be deleted from tracking", function()
	local QT = alice.QT
	local s = QT:GetApartSyncStore()
	Equal(QT:IsApartAltTracking(), true, "tracking on by default")
	Equal(QT:SaveApartOwnSnapshot(), true, "this character saved")
	Equal(s.mine["Alice Ashford"].completedCount, 700, "own snapshot")
	-- An alt saved earlier (as if it had logged in).
	s.mine["Alice Altmore"] = { class = "MAGE", level = 12, completedCount = 2, completed = QT:EncodeApartQuestIDs({ 12, 30 }),
		quests = { { id = 777, title = "Alt quest", complete = false, objectives = {} } }, revision = "r", syncedAt = alice.time() }
	Equal(table.concat(QT:GetApartAlts(), ","), "Alice Altmore", "alts exclude the character you play")
	QT:RefreshPartyQuestCompare()
	QT:LoadApartFriend("alice")
	Equal(QT.partyQuestCompareSession.byName["Alice Ashford"].apartOffline, nil, "current character never loads as an alt")
	QT:LoadApartFriend("Alice Altmore")
	local member = assert(QT.partyQuestCompareSession.byName["Alice Altmore"], "alt column")
	Equal(member.entries[777].questTitle, "Alt quest", "alt quest")
	Equal(QT:GetPartyQuestSnapshotLabel(member):match("^Saved ") ~= nil, true, "alt label")
	-- Tracking off hides alts; on again shows them.
	QT:SetOption("apartTrackAlts", false)
	QT:RefreshPartyQuestCompare()
	Equal(QT.partyQuestCompareSession.byName["Alice Altmore"], nil, "hidden while tracking is off")
	Equal(QT:SaveApartOwnSnapshot(), false, "no saving while off")
	QT:SetOption("apartTrackAlts", true)
	QT:RefreshPartyQuestCompare()
	Equal(QT.partyQuestCompareSession.byName["Alice Altmore"] ~= nil, true, "back when on")
	-- Delete: data gone, character no longer tracked, until tracked again.
	QT:DeleteApartAlt("Alice Altmore")
	Equal(s.mine["Alice Altmore"], nil, "alt deleted")
	Equal(QT.partyQuestCompareSession.byName["Alice Altmore"], nil, "alt column gone")
	QT:DeleteApartAlt("Alice Ashford")
	Equal(QT:SaveApartOwnSnapshot(), false, "deleted character is not saved again")
	Equal(s.mine["Alice Ashford"], nil, "own data deleted")
	QT:TrackApartCurrentCharacter()
	Equal(s.mine["Alice Ashford"] ~= nil, true, "tracked again")
end)

Test("an unreadable quest log never replaces saved or synced data with an empty list", function()
	local QT = alice.QT
	local s = QT:GetApartSyncStore()
	local build = QT.BuildQuestCompareEntries
	alice.quests = { { questId = "55", questTitle = "Kept", isComplete = false } }
	alice.clock = alice.clock + 60
	QT:SaveApartOwnSnapshot()
	Equal(#s.mine["Alice Ashford"].quests, 1, "saved with its quest")
	QT.BuildQuestCompareEntries = function() return nil, "restricted" end -- e.g. the map is open
	alice.clock = alice.clock + 60
	Equal(QT:SaveApartOwnSnapshot(), false, "nothing saved while unreadable")
	Equal(#s.mine["Alice Ashford"].quests, 1, "saved quest kept")
	-- Bob asks for Alice's data meanwhile: it comes later, never as an empty list.
	bob.groupedWith, alice.groupedWith = alice.player, bob.player
	bob.QT:RunApartSyncRound(true)
	Settle()
	local ofAlice = Snapshot(bob, "Alice Ashford")
	Equal(ofAlice == nil or #ofAlice.quests ~= 0 or ofAlice.completedCount == 700, true, "no empty list sent")
	QT.BuildQuestCompareEntries = build
	alice.quests = nil
	bob.groupedWith, alice.groupedWith = nil, nil
end)

Test("strangers are ignored", function()
	local eve = Client("Eve", "Eavesdrop", { 1 })
	eve.groupedWith = alice.player
	eve.QT:ReceiveApartSyncMessage("QTApart1", "1:1/1:PING^nobody^abc", "WHISPER", "Alice Ashford")
	alice.QT:ReceiveApartSyncMessage("QTApart1", "1:1/1:PULL^nobody", "WHISPER", "Eve Eavesdrop")
	Settle()
	Equal(Snapshot(eve, "Alice Ashford"), nil, "eve got nothing")
	clients[eve.player:lower()] = nil
end)

Test("an offline friend's known characters are tried when none is seen online", function()
	alice.groupedWith, bob.groupedWith = nil, nil
	local person = Sync(alice).people[Sync(bob).accountID]
	person.lastGuess = nil
	alice.QT:RunApartSyncRound()
	local tried = false
	while alice.QT:ApartSyncPump() do end
	for _, packet in ipairs(wire) do
		if packet.to == "Bob Brook" then tried = true end
	end
	Settle()
	Equal(tried, true, "bob's character was pinged")
end)

Test("forget removes one character, remove removes the friend", function()
	alice.QT:HandleSlashCommand("friend forget bob")
	Equal(Snapshot(alice, "Bob Brook"), nil, "bob's data gone")
	Equal(Sync(alice).people[Sync(bob).accountID] ~= nil, true, "bob still a friend")
	alice.QT:HandleSlashCommand("friend remove Bob Brook")
	Equal(next(Sync(alice).people), nil, "bob removed")
end)

print(string.format("Sync tests: %d passed, %d failed", passed, failed))
if failed > 0 then error("Sync tests failed", 0) end
