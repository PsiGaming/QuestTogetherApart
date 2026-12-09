-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: opt-in data collection for developing the friend sync.
-- Records what this client exposes (quest history, friend lists, name formats,
-- addon whispers) in the saved variables only; nothing is sent anywhere except
-- the explicit /qta devping test whisper. Off by default; cleared on request.
local QT = _G.QuestTogetherApart
local PING_PREFIX = "QTApartDev1"
local MAX_SNAPSHOTS, MAX_PINGS, SAMPLE = 20, 100, 50

QT:RegisterSetting("apartCollectDevData", {
	default = false,
	label = "Collect developer data (QuestTogether Apart)",
	tooltip = "Save facts about quest history, friend lists and addon whispers to QuestTogether Apart's saved "
		.. "variables, for developing the friend sync. Includes your friends' character names. Stays on this "
		.. "computer. Use \"Clear collected data\" below to remove it.",
})

local function Store(addon)
	local global = type(addon.db) == "table" and addon.db.global
	if type(global) ~= "table" then return nil end
	global.apartDevData = type(global.apartDevData) == "table" and global.apartDevData or {}
	local store = global.apartDevData
	store.snapshots = store.snapshots or {}
	store.pings = store.pings or {}
	return store
end

local function Collecting(addon)
	return addon.isInitialized and addon:GetOption("apartCollectDevData") == true
end

local function Try(fn, ...)
	if type(fn) ~= "function" then return "missing" end
	local result = { pcall(fn, ...) }
	if not result[1] then return "error: " .. tostring(result[2]) end
	return unpack(result, 2)
end

local function Push(list, entry, limit)
	list[#list + 1] = entry
	while #list > limit do table.remove(list, 1) end
end

local function QuestHistory()
	local info = { api = type(C_QuestLog) == "table" and type(C_QuestLog.GetAllCompletedQuestIDs) == "function" }
	info.isQuestFlaggedCompleted = type(C_QuestLog) == "table" and type(C_QuestLog.IsQuestFlaggedCompleted) == "function"
	info.legacyGetQuestsCompleted = type(GetQuestsCompleted) == "function"
	if info.api then
		local started = debugprofilestop()
		local ok, ids = pcall(C_QuestLog.GetAllCompletedQuestIDs)
		info.ms = debugprofilestop() - started
		if ok and type(ids) == "table" then
			info.count = #ids
			local sorted = {}
			for i, id in ipairs(ids) do sorted[i] = id end
			table.sort(sorted)
			info.min, info.max = sorted[1], sorted[#sorted]
			info.sample = {}
			for i = 1, math.min(SAMPLE, #sorted) do info.sample[i] = sorted[i] end
		else
			info.error = tostring(ids)
		end
	end
	return info
end

local function BattleNetFriends()
	local info = { api = type(C_BattleNet) == "table" and type(C_BattleNet.GetFriendGameAccountInfo) == "function" }
	info.numFriends, info.numOnline = Try(BNGetNumFriends)
	info.wowProjectID = WOW_PROJECT_ID
	info.online = {}
	info.battleTagFriends, info.realIDFriends = 0, 0
	if not info.api or type(info.numFriends) ~= "number" then return info end
	for i = 1, info.numFriends do
		local account = Try(C_BattleNet.GetFriendAccountInfo, i)
		local battleTagFriend = type(account) == "table" and account.isBattleTagFriend or nil
		if battleTagFriend == true then info.battleTagFriends = info.battleTagFriends + 1
		elseif battleTagFriend == false then info.realIDFriends = info.realIDFriends + 1 end
		local accounts = Try(C_BattleNet.GetFriendNumGameAccounts, i)
		for j = 1, type(accounts) == "number" and accounts or 0 do
			local game = Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
			if type(game) == "table" and game.isOnline and game.clientProgram == "WoW" then
				info.online[#info.online + 1] = {
					characterName = game.characterName, realmName = game.realmName, realmID = game.realmID,
					hasRealmInfo = game.hasRealmInfo, wowProjectID = game.wowProjectID,
					isInCurrentRegion = game.isInCurrentRegion, classFilename = game.classFilename,
					characterLevel = game.characterLevel, areaName = game.areaName,
					hasPlayerGuid = game.playerGuid ~= nil, isBattleTagFriend = battleTagFriend,
				}
			end
		end
	end
	return info
end

local function CharacterFriends()
	local info = { api = type(C_FriendList) == "table" and type(C_FriendList.GetFriendInfoByIndex) == "function" }
	info.num = Try(C_FriendList and C_FriendList.GetNumFriends)
	info.numOnline = Try(C_FriendList and C_FriendList.GetNumOnlineFriends)
	info.entries = {}
	if not info.api or type(info.num) ~= "number" then return info end
	for i = 1, info.num do
		local friend = Try(C_FriendList.GetFriendInfoByIndex, i)
		if type(friend) == "table" then
			info.entries[#info.entries + 1] = { name = friend.name, connected = friend.connected,
				level = friend.level, className = friend.className, area = friend.area }
		end
	end
	return info
end

local function Guild()
	local info = { inGuild = Try(IsInGuild) }
	if info.inGuild ~= true then return info end
	if type(C_GuildInfo) == "table" then Try(C_GuildInfo.GuildRoster) end
	info.total, info.online = Try(GetNumGuildMembers)
	info.onlineNames = {}
	for i = 1, type(info.total) == "number" and math.min(info.total, 500) or 0 do
		local name, _, _, level, _, _, _, _, online = Try(GetGuildRosterInfo, i)
		if online == true and #info.onlineNames < 25 then
			info.onlineNames[#info.onlineNames + 1] = { name = name, level = level }
		end
	end
	return info
end

local function Names(addon)
	local fullName, fullRealm = Try(UnitFullName, "player")
	return {
		unitName = Try(UnitName, "player"), unitFullName = fullName, unitFullNameSecond = fullRealm,
		getUnitNameWithServer = Try(GetUnitName, "player", true), realm = Try(GetRealmName),
		qtFullName = Try(addon.GetPlayerFullName, addon), qtCharacterKey = Try(addon.GetCurrentCharacterKey, addon),
	}
end

function QT:CollectApartDevSnapshot(reason)
	local store = Store(self)
	if not store then return false end
	Push(store.snapshots, {
		at = time(), reason = reason, version = self:GetApartVersion(),
		build = { Try(GetBuildInfo) }, names = Names(self), questHistory = QuestHistory(),
		battleNet = BattleNetFriends(), friends = CharacterFriends(), guild = Guild(),
		group = { inGroup = Try(IsInGroup), inRaid = Try(IsInRaid), members = Try(GetNumGroupMembers) },
	}, MAX_SNAPSHOTS)
	return true
end

-- Event lists (the friend sync's message log, friends-list updates), kept only while collecting.
function QT:RecordApartDevEvent(kind, entry)
	if not Collecting(self) then return end
	local store = Store(self)
	if not store then return end
	store[kind] = type(store[kind]) == "table" and store[kind] or {}
	Push(store[kind], entry, 200)
end

function QT:ClearApartDevData()
	local global = type(self.db) == "table" and self.db.global
	if type(global) == "table" then global.apartDevData = nil end
	print("|cff33ff99QuestTogether Apart|r: collected developer data cleared.")
end

-- Whisper ping between two clients that both collect: tests whether addon
-- whispers reach a friend outside the group, and with which name format.
local pending = {}
local function RecordPing(addon, entry)
	local store = Store(addon)
	if store then Push(store.pings, entry, MAX_PINGS) end
end

function QT:SendApartDevPing(target)
	target = self:SafeTrimString(target, "")
	if target == "" then
		print("|cff33ff99QuestTogether Apart|r: usage: /qta devping <character name>")
		return
	end
	local token = tostring(math.random(100000, 999999))
	local result = Try(C_ChatInfo.SendAddonMessage, PING_PREFIX, "PING|" .. token, "WHISPER", target)
	pending[token] = { target = target, sentAt = debugprofilestop() }
	RecordPing(self, { at = time(), direction = "sent", target = target, token = token, result = tostring(result) })
	print("|cff33ff99QuestTogether Apart|r: ping sent to " .. target .. " (result " .. tostring(result) .. ").")
end

local lastFriendCounts
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("FRIENDLIST_UPDATE")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "FRIENDLIST_UPDATE" then
		-- Is the character friends list really empty, or not loaded yet when a snapshot runs?
		local num = Try(C_FriendList and C_FriendList.GetNumFriends)
		local online = Try(C_FriendList and C_FriendList.GetNumOnlineFriends)
		local counts = tostring(num) .. "/" .. tostring(online)
		if counts ~= lastFriendCounts then
			lastFriendCounts = counts
			QT:RecordApartDevEvent("friendListEvents", { at = time(), num = num, numOnline = online })
		end
		return
	end
	if event == "PLAYER_ENTERING_WORLD" then
		local isLogin, isReload = ...
		if (isLogin or isReload) and Collecting(QT) and C_FriendList and C_FriendList.ShowFriends then
			Try(C_FriendList.ShowFriends)
		end
		if (isLogin or isReload) and C_Timer then
			C_Timer.After(15, function()
				if Collecting(QT) then QT:CollectApartDevSnapshot(isLogin and "login" or "reload") end
			end)
		end
		return
	end
	local prefix, message, distribution, sender = ...
	if prefix ~= PING_PREFIX or not Collecting(QT) or type(message) ~= "string" then return end
	local kind, token = message:match("^(%u+)|(%d+)$")
	if kind == "PING" then
		local result = Try(C_ChatInfo.SendAddonMessage, PING_PREFIX, "PONG|" .. token, "WHISPER", sender)
		RecordPing(QT, { at = time(), direction = "received", sender = sender, distribution = distribution,
			token = token, replyResult = tostring(result) })
	elseif kind == "PONG" and pending[token] then
		local ms = debugprofilestop() - pending[token].sentAt
		RecordPing(QT, { at = time(), direction = "answered", sender = sender, target = pending[token].target,
			distribution = distribution, token = token, ms = ms })
		print("|cff33ff99QuestTogether Apart|r: " .. tostring(sender) .. " answered the ping (" .. math.floor(ms) .. " ms).")
		pending[token] = nil
	end
end)
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
	C_ChatInfo.RegisterAddonMessagePrefix(PING_PREFIX)
end

-- Turning collection on takes a snapshot right away.
local ApplyFeaturePolicies = QT.ApplyFeaturePolicies
function QT:ApplyFeaturePolicies(changed, all)
	local result = ApplyFeaturePolicies(self, changed, all)
	if type(changed) == "table" and changed.apartCollectDevData and Collecting(self) then
		self:CollectApartDevSnapshot("enabled")
	end
	return result
end

-- /qta devdata takes a snapshot now; /qta devping <name> tests a whisper.
local HandleSlashCommand = QT.HandleSlashCommand
function QT:HandleSlashCommand(input)
	local command, rest = self:SafeTrimString(input, ""):match("^(%S*)%s*(.-)$")
	command = command and command:lower()
	if command == "devdata" or command == "devping" then
		if not Collecting(self) then
			print("|cff33ff99QuestTogether Apart|r: turn on \"Collect developer data\" (Developer settings) first.")
		elseif command == "devdata" then
			self:CollectApartDevSnapshot("manual")
			print("|cff33ff99QuestTogether Apart|r: snapshot saved; it is written to disk on /reload or logout.")
		else
			self:SendApartDevPing(rest)
		end
		return
	end
	return HandleSlashCommand(self, input)
end
