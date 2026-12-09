-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: quest-progress sync with whitelisted friends.
-- Two players pair once (a request one of them accepts). Afterwards, whenever
-- both are online, each side keeps a copy of the other's completed quests and
-- current quests per character, so a friend's progress can be looked at after
-- they log off. Only whispers between paired players, on our own addon prefix:
-- QuestTogether's protocol and players running the original are not involved.
local QT = _G.QuestTogetherApart
local PREFIX = "QTApart1"
local PIECE = 240 -- message text per addon message, leaving room for the piece header
local SEND_INTERVAL = 0.25 -- seconds between addon messages
local PING_INTERVAL = 180 -- re-check an online friend this often
local GUESS_INTERVAL = 600 -- try friends' known characters this often when none is seen online
local REQUEST_LIFETIME = 900

local function Print(text)
	print("|cff33ff99QuestTogether Apart|r: " .. text)
end

local function Try(fn, ...)
	if type(fn) ~= "function" then return nil end
	local result = { pcall(fn, ...) }
	if result[1] then return unpack(result, 2) end
end

local function Now()
	return time()
end

-- Storage ----------------------------------------------------------------

local function Store()
	local global = type(QT.db) == "table" and QT.db.global
	if type(global) ~= "table" then return nil end
	local s = type(global.apartSync) == "table" and global.apartSync or {}
	global.apartSync = s
	if type(s.accountID) ~= "string" then
		s.accountID = string.format("%06x%06x%06x", math.random(0, 0xffffff), math.random(0, 0xffffff), math.random(0, 0xffffff))
	end
	s.myCharacters = s.myCharacters or {}
	s.people = s.people or {}
	s.outgoing = s.outgoing or {}
	return s
end

local function Normalize(name)
	if type(name) ~= "string" or name == "" then return nil end
	return QT:NormalizeMemberName(name)
end

local function MyName()
	return Normalize(QT:GetPlayerFullName())
end

local function Log(entry)
	if QT.RecordApartDevEvent then QT:RecordApartDevEvent("syncLog", entry) end
end

-- Encoding: fields "^", records "~", record fields "`", objectives ";" and ",".
-- Text is percent-escaped so it never contains a separator.

local function Esc(text)
	return (tostring(text or ""):gsub("[%%%^~`;,|\r\n]", function(c) return string.format("%%%02X", c:byte()) end))
end
local function Unesc(text)
	return (tostring(text or ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end
local function Split(text, separator)
	local parts = {}
	if text == nil or text == "" then return parts end
	for part in (text .. separator):gmatch("(.-)%" .. separator) do parts[#parts + 1] = part end
	return parts
end

-- Completed quest IDs: ascending, each as the base-36 difference from the previous one.
local function EncodeIDs(ids)
	local sorted = {}
	for i, id in ipairs(ids) do sorted[i] = id end
	table.sort(sorted)
	local out, previous = {}, 0
	for _, id in ipairs(sorted) do
		local delta, digits = id - previous, ""
		repeat
			local d = delta % 36
			digits = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(d + 1, d + 1) .. digits
			delta = math.floor(delta / 36)
		until delta == 0
		out[#out + 1] = digits
		previous = id
	end
	return table.concat(out, "."), #sorted
end
function QT:DecodeApartQuestIDs(text)
	local ids, previous = {}, 0
	for _, digits in ipairs(Split(text, ".")) do
		local delta = tonumber(digits, 36)
		if delta then
			previous = previous + delta
			ids[#ids + 1] = previous
		end
	end
	return ids
end
QT.EncodeApartQuestIDs = function(_, ids) return EncodeIDs(ids) end

local function EncodeCharacters(characters)
	local out = {}
	for name, info in pairs(characters) do
		out[#out + 1] = Esc(name) .. "`" .. Esc(info.class) .. "`" .. tostring(tonumber(info.level) or 0)
	end
	table.sort(out)
	return table.concat(out, "~")
end
local function DecodeCharacters(text)
	local characters = {}
	for _, record in ipairs(Split(text, "~")) do
		local fields = Split(record, "`")
		local name = Normalize(Unesc(fields[1]))
		if name then characters[name] = { class = Unesc(fields[2]), level = tonumber(fields[3]) } end
	end
	return characters
end

-- Current quests, read the way QuestTogether's Party Quest Log reads them.
-- nil when the quest log can't be read right now (e.g. the map is open), which
-- is not the same as an empty quest log.
local function ReadQuests()
	local quests = {}
	local entries, _, indices = Try(QT.BuildQuestCompareEntries, QT)
	if type(entries) ~= "table" then return nil end
	for _, entry in ipairs(entries) do
		local id = tonumber(entry.questId)
		local quest = { id = id, title = entry.questTitle, complete = entry.isComplete == true, objectives = {} }
		local rows = id and Try(QT.ReadQuestCompareObjectives, QT, id, indices and indices[id])
		for _, row in ipairs(type(rows) == "table" and rows or {}) do
			quest.objectives[#quest.objectives + 1] = { text = row.text, finished = row.finished,
				current = row.current, required = row.required }
		end
		quests[#quests + 1] = quest
	end
	return quests
end
local function EncodeQuests(quests)
	local out = {}
	for _, quest in ipairs(quests) do
		local objectives = {}
		for _, o in ipairs(quest.objectives or {}) do
			local finished = o.finished == true and "1" or (o.finished == false and "0" or "")
			objectives[#objectives + 1] = Esc(o.text) .. "," .. finished .. "," .. (tonumber(o.current) or "")
				.. "," .. (tonumber(o.required) or "")
		end
		out[#out + 1] = tostring(quest.id or "") .. "`" .. Esc(quest.title) .. "`" .. (quest.complete and "1" or "0")
			.. "`" .. table.concat(objectives, ";")
	end
	return table.concat(out, "~")
end
local function DecodeQuests(text)
	local quests = {}
	for _, record in ipairs(Split(text, "~")) do
		local fields = Split(record, "`")
		local quest = { id = tonumber(fields[1]), title = Unesc(fields[2]), complete = fields[3] == "1", objectives = {} }
		for _, objective in ipairs(Split(fields[4], ";")) do
			local o = Split(objective, ",")
			local finished
			if o[2] == "1" then finished = true elseif o[2] == "0" then finished = false end
			quest.objectives[#quest.objectives + 1] = { text = Unesc(o[1]), finished = finished,
				current = tonumber(o[3]), required = tonumber(o[4]) }
		end
		if quest.id then quests[#quests + 1] = quest end
	end
	return quests
end

local function Hash(text)
	local h = 5381
	for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
	return string.format("%08x", h)
end

-- This character's data as sent to friends; the revision changes whenever it
-- does. nil when the quest log or history can't be read right now.
local function MyData()
	local ids = Try(C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs)
	local read = ReadQuests()
	if type(ids) ~= "table" or not read then return nil end
	local completed, count = EncodeIDs(ids)
	local _, class = Try(UnitClass, "player")
	local level = Try(UnitLevel, "player") or 0
	local quests = EncodeQuests(read)
	local body = table.concat({ Esc(class), tostring(level), tostring(count), completed, quests }, "^")
	return body, Hash(body)
end

local function RememberMe(s)
	local name = MyName()
	if not name then return end
	local _, class = Try(UnitClass, "player")
	s.myCharacters[name] = { class = class, level = Try(UnitLevel, "player") }
end

-- Sending: split into pieces with a "<id>:<n>/<total>:" header, sent at a steady pace.

local queue, ticker, messageCounter = {}, nil, math.random(0, 1000)
function QT:ApartSyncPump()
	local item = table.remove(queue, 1)
	if not item then
		if ticker then ticker:Cancel(); ticker = nil end
		return false
	end
	local result = Try(C_ChatInfo.SendAddonMessage, PREFIX, item.text, "WHISPER", item.target)
	if item.first then Log({ at = Now(), dir = "sent", op = item.op, peer = item.target, pieces = item.total,
		bytes = item.bytes, result = tostring(result) }) end
	return true
end
local function Send(target, op, ...)
	local fields = { op, ... }
	local text = table.concat(fields, "^")
	messageCounter = messageCounter + 1
	local id = string.format("%x", messageCounter % 65536)
	local total = math.max(1, math.ceil(#text / PIECE))
	for n = 1, total do
		queue[#queue + 1] = { target = target, op = op, first = n == 1, total = total, bytes = #text,
			text = id .. ":" .. n .. "/" .. total .. ":" .. text:sub((n - 1) * PIECE + 1, n * PIECE) }
	end
	if not ticker and C_Timer and C_Timer.NewTicker then
		ticker = C_Timer.NewTicker(SEND_INTERVAL, function() QT:ApartSyncPump() end)
	end
end

-- Receiving: reassemble pieces per sender and message id.
local partial = {}
local Handle
function QT:ReceiveApartSyncMessage(prefix, message, distribution, sender)
	if prefix ~= PREFIX or distribution ~= "WHISPER" or type(message) ~= "string" then return end
	sender = Normalize(sender)
	if not sender or sender == MyName() then return end
	local id, n, total, piece = message:match("^(%x+):(%d+)/(%d+):(.*)$")
	n, total = tonumber(n), tonumber(total)
	if not id or not n or not total or n < 1 or n > total or total > 200 then return end
	local now = GetTime and GetTime() or Now()
	for key, buffer in pairs(partial) do
		if now - buffer.at > 60 then partial[key] = nil end
	end
	local key = sender .. ":" .. id
	local buffer = partial[key] or { parts = {}, count = 0, total = total, at = now }
	partial[key] = buffer
	if not buffer.parts[n] then buffer.parts[n], buffer.count = piece, buffer.count + 1 end
	if buffer.count < buffer.total then return end
	partial[key] = nil
	local text = table.concat(buffer.parts, "", 1, buffer.total)
	local fields = Split(text, "^")
	Log({ at = Now(), dir = "received", op = fields[1], peer = sender, pieces = total, bytes = #text })
	Handle(sender, fields)
end

-- People ------------------------------------------------------------------

local function PersonFor(s, sender, accountID)
	if accountID and s.people[accountID] then return s.people[accountID] end
	for _, person in pairs(s.people) do
		if person.known[sender] then return person end
	end
end

local function AddPerson(s, accountID, sender, characters)
	local person = s.people[accountID] or { name = sender, addedAt = Now(), known = {}, characters = {}, lastPing = {} }
	s.people[accountID] = person
	person.known[sender] = true
	for name in pairs(characters or {}) do person.known[name] = true end
	return person
end

local requestShown = {}
local function Introduction(s)
	RememberMe(s)
	return s.accountID, EncodeCharacters(s.myCharacters)
end

function QT:RequestApartFriend(target)
	local s = Store()
	target = Normalize(target)
	if not target and Try(UnitIsPlayer, "target") then target = Normalize(self:GetUnitFullName("target")) end
	if not s or not target then Print("target a player, or type /qta friend request <character name>."); return end
	if target:lower() == (MyName() or ""):lower() then Print("that is you."); return end
	s.outgoing[target:lower()] = Now() -- typed names may differ in case from the reply's sender

	Send(target, "REQ", Introduction(s))
	Print("sync request sent to " .. target .. ". They need to be online and to accept it.")
end

local function Accept(s, sender, accountID, characters)
	AddPerson(s, accountID, sender, characters)
	Send(sender, "ACC", Introduction(s))
	Print("you now sync quest progress with " .. sender .. ".")
	QT:ScheduleApartSyncRound(2)
end

-- Only add our own entry: assigning the StaticPopupDialogs global itself would taint Blizzard's UI.
local REQUEST_POPUP = {
	text = "%s wants to sync quest progress with you (QuestTogether Apart).\n\nYou would each keep a copy of the other's "
		.. "completed and current quests, also while one of you is offline.",
	button1 = ACCEPT or "Accept",
	button2 = DECLINE or "Decline",
	OnAccept = function(_, data)
		local s = Store()
		if s and data then
			requestShown[data.sender] = nil
			Accept(s, data.sender, data.accountID, data.characters)
		end
	end,
	OnCancel = function(_, data, reason)
		if data then
			requestShown[data.sender] = nil
			if reason == "clicked" then Send(data.sender, "DEC", Store().accountID) end
		end
	end,
	timeout = 120,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}
if type(StaticPopupDialogs) == "table" then
	StaticPopupDialogs.QUESTTOGETHERAPART_SYNC_REQUEST = REQUEST_POPUP
end

-- Syncing -------------------------------------------------------------------

local function InCombat()
	return InCombatLockdown and InCombatLockdown() == true
end

-- The quest log is restricted in combat: then only the last data read is used.
local myBody, myRevision, myRevisionAt
local function CurrentData(force)
	if InCombat() then return myBody, myRevision end
	local now = GetTime and GetTime() or Now()
	if force or not myBody or not myRevisionAt or now - myRevisionAt > 30 then
		-- A failed read keeps the last good data and is retried next time.
		local body, revision = MyData()
		if body then myBody, myRevision, myRevisionAt = body, revision, now end
	end
	return myBody, myRevision
end

-- This character's data as a snapshot table, as friends store it (nil when it can't be read).
function QT:ReadApartOwnSnapshot()
	if InCombat() then return nil end
	-- Only a fresh read counts: a saved time must never describe older data.
	local body, revision = MyData()
	if not body then return nil end
	myBody, myRevision, myRevisionAt = body, revision, GetTime and GetTime() or Now()
	local fields = Split(body, "^")
	return { class = Unesc(fields[1]), level = tonumber(fields[2]), completedCount = tonumber(fields[3]),
		completed = fields[4], quests = DecodeQuests(fields[5]), revision = revision, syncedAt = Now() }
end

local function Ping(s, person, target)
	local _, revision = CurrentData()
	if not revision then return end
	person.lastPing[target] = Now()
	Send(target, "PING", s.accountID, revision)
end

local pendingPulls, pulling = {}, {}
local function SendData(s, target)
	if InCombat() then pendingPulls[target] = true; return end
	local body, revision = CurrentData(true)
	if not body then pendingPulls[target] = true; return end -- retried on the next round
	Send(target, "DATA", s.accountID, revision, body)
end

Handle = function(sender, fields)
	local s = Store()
	if not s then return end
	local op, accountID = fields[1], fields[2]
	if op == "REQ" then
		if s.people[accountID] then
			Accept(s, sender, accountID, DecodeCharacters(fields[3]))
		elseif not requestShown[sender] then
			requestShown[sender] = true
			StaticPopup_Show("QUESTTOGETHERAPART_SYNC_REQUEST", sender, nil,
				{ sender = sender, accountID = accountID, characters = DecodeCharacters(fields[3]) })
		end
		return
	end
	if op == "ACC" or op == "DEC" then
		local asked = s.outgoing[sender:lower()]
		if not asked or Now() - asked > REQUEST_LIFETIME then return end
		s.outgoing[sender:lower()] = nil
		if op == "DEC" then Print(sender .. " declined the sync request."); return end
		AddPerson(s, accountID, sender, DecodeCharacters(fields[3]))
		Print(sender .. " accepted: you now sync quest progress.")
		QT:ScheduleApartSyncRound(2)
		return
	end
	local person = PersonFor(s, sender, accountID)
	if not person then
		Log({ at = Now(), dir = "ignored", op = op, peer = sender })
		return
	end
	person.known[sender] = true
	person.seen = person.seen or {}
	person.seen[sender] = Now()
	if op == "PING" or op == "PONG" then
		-- Each side compares the other's revision with its copy; a PING is always
		-- answered with a PONG (never answered), so one exchange checks both ways.
		-- One data request at a time per character, until its data arrives.
		local stored = person.characters[sender]
		if (not stored or stored.revision ~= fields[3]) and Now() - (pulling[sender] or 0) > 30 then
			pulling[sender] = Now()
			Send(sender, "PULL", s.accountID)
		end
		local _, revision = CurrentData()
		if op == "PING" and revision then Send(sender, "PONG", s.accountID, revision) end
	elseif op == "PULL" then
		SendData(s, sender)
	elseif op == "DATA" then
		-- A full sync replaces this character's snapshot.
		pulling[sender] = nil
		person.characters[sender] = {
			revision = fields[3], class = Unesc(fields[4]), level = tonumber(fields[5]),
			completedCount = tonumber(fields[6]), completed = fields[7], quests = DecodeQuests(fields[8]),
			syncedAt = Now(),
		}
		if QT.OnApartFriendData then QT:OnApartFriendData(sender) end
	end
end

-- Who is online: Battle.net friends in this game, the group, the guild and the friends list.
local function OnlineNames()
	local online = {}
	local function Add(name)
		name = Normalize(name)
		if name then online[name] = true end
	end
	for i = 1, Try(BNGetNumFriends) or 0 do
		for j = 1, Try(C_BattleNet.GetFriendNumGameAccounts, i) or 0 do
			local game = Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
			if type(game) == "table" and game.isOnline and game.clientProgram == "WoW"
				and game.wowProjectID == WOW_PROJECT_ID then Add(game.characterName) end
		end
	end
	local raid = Try(IsInRaid)
	for i = 1, Try(GetNumGroupMembers) or 0 do
		Add(Try(GetUnitName, (raid and "raid" or "party") .. i, true))
	end
	if Try(IsInGuild) then
		for i = 1, math.min(Try(GetNumGuildMembers) or 0, 1000) do
			local name, _, _, _, _, _, _, _, isOnline = Try(GetGuildRosterInfo, i)
			if isOnline then Add(name) end
		end
	end
	for i = 1, Try(C_FriendList and C_FriendList.GetNumFriends) or 0 do
		local friend = Try(C_FriendList.GetFriendInfoByIndex, i)
		if type(friend) == "table" and friend.connected then Add(friend.name) end
	end
	return online
end

-- Pings to characters that may be offline make the game print "No player named
-- ... is currently playing"; those lines are hidden for a few seconds.
local guessed = {}
local function NotFoundFilter(_, event, message)
	if event ~= "CHAT_MSG_SYSTEM" or type(message) ~= "string" then return false end
	local format = Try(QT.API.GetPlayerNotFoundMessageFormat)
	if type(format) ~= "string" then return false end
	local pattern = "^" .. format:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
	local name = Normalize(message:match(pattern))
	return name ~= nil and guessed[name] ~= nil and Now() - guessed[name] < 15
end

function QT:RunApartSyncRound(force)
	local s = Store()
	if not s or not self.isInitialized or InCombat() then return end
	RememberMe(s)
	local online, now = OnlineNames(), Now()
	for _, person in pairs(s.people) do
		local found = false
		for name in pairs(person.known) do
			if online[name] then
				found = true
				if force or now - (person.lastPing[name] or 0) > PING_INTERVAL then Ping(s, person, name) end
			end
		end
		if not found and (force or now - (person.lastGuess or 0) > GUESS_INTERVAL) then
			person.lastGuess = now
			local names = {}
			for name in pairs(person.known) do names[#names + 1] = name end
			table.sort(names, function(a, b) return (person.seen and person.seen[a] or 0) > (person.seen and person.seen[b] or 0) end)
			for i = 1, math.min(3, #names) do
				guessed[names[i]] = now
				Ping(s, person, names[i])
			end
		end
	end
	for target in pairs(pendingPulls) do
		pendingPulls[target] = nil
		SendData(s, target)
	end
end

local roundTimer
function QT:ScheduleApartSyncRound(delay)
	if roundTimer or not (C_Timer and C_Timer.After) then return end
	roundTimer = true
	C_Timer.After(delay or 5, function()
		roundTimer = nil
		QT:RunApartSyncRound()
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHAT_MSG_ADDON", "BN_FRIEND_INFO_CHANGED", "GROUP_ROSTER_UPDATE",
	"FRIENDLIST_UPDATE", "PLAYER_REGEN_ENABLED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
	if event == "CHAT_MSG_ADDON" then
		QT:ReceiveApartSyncMessage(...)
	elseif event == "PLAYER_ENTERING_WORLD" then
		local isLogin, isReload = ...
		if isLogin or isReload then
			Try(QT.API.AddMessageEventFilter, "CHAT_MSG_SYSTEM", NotFoundFilter)
			QT:ScheduleApartSyncRound(20)
			if C_Timer and C_Timer.NewTicker then
				C_Timer.NewTicker(60, function() QT:RunApartSyncRound() end)
			end
		end
	else
		QT:ScheduleApartSyncRound(5)
	end
end)
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
	C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
end

-- Commands ------------------------------------------------------------------

local function Ago(at)
	if not at then return "never" end
	local seconds = math.max(0, Now() - at)
	if seconds < 120 then return seconds .. " s ago" end
	if seconds < 7200 then return math.floor(seconds / 60) .. " min ago" end
	if seconds < 172800 then return math.floor(seconds / 3600) .. " h ago" end
	return math.floor(seconds / 86400) .. " days ago"
end

-- A person or character by full name, or by first name when that is unique.
local function Find(s, query)
	query = (query or ""):lower()
	if query == "" then return nil end
	local matches = {}
	for id, person in pairs(s.people) do
		if person.name:lower() == query then return person, person.name, id end
		for name in pairs(person.known) do
			local lower = name:lower()
			if lower == query then return person, name, id end
			if lower:match("^(%S+)") == query then matches[#matches + 1] = { person, name, id } end
		end
	end
	if #matches == 1 then return unpack(matches[1]) end
end

-- Shared with the Party Quest Log integration and the settings page.
QT.ApartAgo = function(_, at) return Ago(at) end
function QT:GetApartSyncStore() return Store() end
function QT:FindApartFriend(query) return Find(Store(), query) end

function QT:ListApartFriends()
	local s = Store()
	if not s then return end
	if not next(s.people) then Print("no sync friends yet. Use /qta friend request <character name>."); return end
	for _, person in pairs(s.people) do
		Print(person.name .. ":")
		local names = {}
		for name in pairs(person.known) do names[#names + 1] = name end
		table.sort(names)
		for _, name in ipairs(names) do
			local c = person.characters[name]
			if c then
				print(string.format("   %s, level %s %s: %d quests done, %d in the log, synced %s", name,
					tostring(c.level or "?"), tostring(c.class or ""), c.completedCount or 0, #(c.quests or {}), Ago(c.syncedAt)))
			else
				print("   " .. name .. ": not synced yet")
			end
		end
	end
end

function QT:ShowApartFriend(query)
	local s = Store()
	local person, name = Find(s, query)
	local c = person and person.characters[name]
	if not c then Print("no synced character called \"" .. tostring(query) .. "\"."); return end
	Print(string.format("%s, level %s %s, synced %s: %d quests done.", name, tostring(c.level or "?"),
		tostring(c.class or ""), Ago(c.syncedAt), c.completedCount or 0))
	for i, quest in ipairs(c.quests or {}) do
		if i > 25 then print("   ..."); break end
		local parts = {}
		for _, o in ipairs(quest.objectives) do parts[#parts + 1] = o.text end
		print(string.format("   [%d] %s%s%s", quest.id, quest.title, quest.complete and " (ready)" or "",
			#parts > 0 and ": " .. table.concat(parts, ", ") or ""))
	end
end

function QT:RemoveApartFriend(query)
	local s = Store()
	local person, _, id = Find(s, query)
	if not person then Print("no sync friend called \"" .. tostring(query) .. "\"."); return end
	s.people[id] = nil
	for name in pairs(person.known) do self:UnloadApartFriend(name, true) end
	for name in pairs(person.characters) do self:UnloadApartFriend(name, true) end
	Print("removed " .. person.name .. " and all their saved characters.")
end

function QT:ForgetApartCharacter(query)
	local s = Store()
	local person, name = Find(s, query)
	if not person then Print("no character called \"" .. tostring(query) .. "\"."); return end
	person.characters[name], person.known[name] = nil, nil
	if person.seen then person.seen[name] = nil end
	self:UnloadApartFriend(name, true)
	Print("removed " .. name .. "'s saved data. It returns if that character syncs again.")
end

local HandleSlashCommand = QT.HandleSlashCommand
function QT:HandleSlashCommand(input)
	local command, sub, rest = self:SafeTrimString(input, ""):match("^(%S*)%s*(%S*)%s*(.-)$")
	if command and command:lower() == "friend" then
		sub = sub:lower()
		if sub == "request" then self:RequestApartFriend(rest)
		elseif sub == "list" or sub == "" then self:ListApartFriends()
		elseif sub == "show" then self:ShowApartFriend(rest)
		elseif sub == "remove" then self:RemoveApartFriend(rest)
		elseif sub == "forget" then self:ForgetApartCharacter(rest)
		elseif sub == "sync" then self:RunApartSyncRound(true); Print("checking sync friends now.")
		elseif sub == "load" then self:LoadApartFriend(rest)
		elseif sub == "unload" then self:UnloadApartFriend(rest ~= "" and rest or nil)
		elseif sub == "options" or sub == "settings" then self:OpenApartOptions()
		else
			Print("/qta friend request [character] - ask an online player (or your target) to sync quest progress with you")
			Print("/qta friend list - your sync friends and their characters")
			Print("/qta friend show <character> - a friend's saved quest progress")
			Print("/qta friend load <character> - show a friend's saved progress in the Party Quest Log")
			Print("/qta friend unload [character] - take a friend (or all) out of the Party Quest Log again")
			Print("/qta friend options - manage sync friends in the settings (Together Apart)")
			Print("/qta friend remove <name> - stop syncing with a friend and delete their data")
			Print("/qta friend forget <character> - delete one character's saved data")
			Print("/qta friend sync - check for online sync friends now")
		end
		return
	end
	return HandleSlashCommand(self, input)
end
