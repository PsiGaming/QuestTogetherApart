-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: show a sync friend's saved progress in the Party Quest Log.
-- A loaded friend is one more column, filled from their last synced snapshot:
-- their current quests and objectives, and "completed" for any quest in their
-- saved history, so the chain view, prerequisites and "Quests I don't have"
-- work as for a party member. Nothing is requested over the network for it.
local QT = _G.QuestTogetherApart

local function Print(text)
	print("|cff33ff99QuestTogether Apart|r: " .. text)
end

local function Loaded()
	local s = QT:GetApartSyncStore()
	if not s then return {} end
	s.loaded = type(s.loaded) == "table" and s.loaded or {}
	return s.loaded
end

-- A friend's synced character, or one of your own saved characters (second result true).
local function Snapshot(name)
	local s = QT:GetApartSyncStore()
	for _, person in pairs(s and s.people or {}) do
		local c = person.characters and person.characters[name]
		if c then return c end
	end
	local alt = QT.GetApartAltSnapshot and QT:GetApartAltSnapshot(name)
	if alt then return alt, true end
end

local completedSets = {}
local function Completed(name, c)
	local cached = completedSets[name]
	if cached and cached.revision == c.revision and cached.syncedAt == c.syncedAt then return cached.set end
	local set = {}
	for _, id in ipairs(QT:DecodeApartQuestIDs(c.completed)) do set[id] = true end
	completedSets[name] = { revision = c.revision, syncedAt = c.syncedAt, set = set }
	return set
end

local function Fill(member, c)
	local entries, details = {}, {}
	for _, quest in ipairs(c.quests or {}) do
		entries[quest.id] = { questId = tostring(quest.id), questTitle = quest.title, isComplete = quest.complete,
			isPushable = false }
		local objectives = {}
		for i, o in ipairs(quest.objectives or {}) do
			objectives[i] = { questId = quest.id, objectiveIndex = i, text = o.text, kind = "", finished = o.finished,
				current = o.current, required = o.required }
		end
		details[quest.id] = { questId = quest.id, state = "ready", objectives = objectives }
	end
	local age = math.max(0, time() - (c.syncedAt or time()))
	QT:SetPartyQuestMemberSnapshot(member, entries, c.revision, QT:GetPartyQuestCompareTime() - age)
	member.objectiveDetails, member.state, member.classFile = details, "ready", c.class
end

local function AddLoaded(session)
	if not session then return end
	for name in pairs(Loaded()) do
		local c, own = Snapshot(name)
		-- A friend who is in the group right now (or the character you play) shows live data instead.
		if c and not session.byName[name] then
			local member = { name = name, entries = {}, isLocal = false, apartOffline = true, apartAlt = own,
				supportsObjectives = true, supportsShareRequests = false, supportsQuestHistory = false }
			Fill(member, c)
			session.members[#session.members + 1] = member
			session.byName[name] = member
		end
	end
end

local RefreshPartyQuestCompare = QT.RefreshPartyQuestCompare
function QT:RefreshPartyQuestCompare(...)
	local result = RefreshPartyQuestCompare(self, ...)
	if result then
		AddLoaded(self.partyQuestCompareSession)
		self:QueuePartyQuestCompareRender()
	end
	return result
end

-- A loaded friend is refreshed from the snapshot, never requested from the network.
local RefreshPartyQuestCompareMember = QT.RefreshPartyQuestCompareMember
function QT:RefreshPartyQuestCompareMember(name, ...)
	local session = self.partyQuestCompareSession
	local member = session and session.byName[name]
	if member and member.apartOffline then
		local c = Snapshot(name)
		if c then Fill(member, c) end
		self:QueuePartyQuestCompareRender()
		return true
	end
	return RefreshPartyQuestCompareMember(self, name, ...)
end

local LoadPartyQuestObjectives = QT.LoadPartyQuestObjectives
function QT:LoadPartyQuestObjectives(member, ...)
	if member and member.apartOffline then
		local c = Snapshot(member.name)
		if c then Fill(member, c) end
		return
	end
	return LoadPartyQuestObjectives(self, member, ...)
end

-- History for the quests on screen comes from the saved completed list.
local UpdatePartyQuestCompletion = QT.UpdatePartyQuestCompletion
function QT:UpdatePartyQuestCompletion(...)
	local result = UpdatePartyQuestCompletion(self, ...)
	local session = rawget(self, "partyQuestCompareSession")
	if session then
		local now = self.API.GetTime()
		for _, member in ipairs(session.members) do
			local c = member.apartOffline and Snapshot(member.name)
			if c then
				local completed = Completed(member.name, c)
				member.questHistory = member.questHistory or {}
				for _, id in ipairs(session.historyInterestOrder or {}) do
					if not member.entries[id] then
						member.questHistory[id] = { status = completed[id] and "completed" or "incomplete", sampledAt = now }
					end
				end
			end
		end
	end
	return result
end

local GetPartyQuestSnapshotLabel = QT.GetPartyQuestSnapshotLabel
function QT:GetPartyQuestSnapshotLabel(member, ...)
	if member and member.apartOffline then
		local c = Snapshot(member.name)
		return (member.apartAlt and "Saved " or "Synced ") .. self:ApartAgo(c and c.syncedAt)
	end
	return GetPartyQuestSnapshotLabel(self, member, ...)
end

-- A loaded friend can't receive a shared quest: without anyone live in the
-- window, the Share column offers nothing.
local BuildPartyQuestDiffRows = QT.BuildPartyQuestDiffRows
function QT:BuildPartyQuestDiffRows(...)
	local rows = BuildPartyQuestDiffRows(self, ...)
	local session = rawget(self, "partyQuestCompareSession")
	if type(rows) ~= "table" or not session then return rows end
	for _, member in ipairs(session.members) do
		if not member.isLocal and not member.apartOffline then return rows end
	end
	local shareHints = { [QT.Translate("Not shareable")] = true, [QT.Translate("Shareability unknown")] = true }
	for _, row in ipairs(rows) do
		if row.action == "share" then row.action = nil end
		if row.hint and shareHints[row.hint] then row.hint = nil end
	end
	return rows
end

local function Refresh()
	if rawget(QT, "partyQuestCompareSession") then QT:RefreshPartyQuestCompare(nil, nil, true) end
	if QT.RefreshApartOptions then QT:RefreshApartOptions() end
end

function QT:IsApartFriendLoaded(name)
	return Loaded()[name] == true
end

function QT:LoadApartFriend(query)
	local person, name = self:FindApartFriend(query)
	local alt = not person and self.FindApartAlt and self:FindApartAlt(query)
	if alt then
		Loaded()[alt] = true
		Print(alt .. "'s saved progress is in the Party Quest Log. /qta friend unload removes it.")
		if rawget(self, "partyQuestCompareSession") then Refresh() else self:OpenPartyQuestCompare() end
		if self.RefreshApartOptions then self:RefreshApartOptions() end
		return
	end
	if not person then Print("no sync friend or saved character called \"" .. tostring(query) .. "\"."); return end
	if not person.characters[name] then
		-- A person's name may be a character with no data; take one that has some.
		name = nil
		for characterName in pairs(person.characters) do name = name or characterName end
		if not name then Print(person.name .. " has no synced character yet."); return end
	end
	Loaded()[name] = true
	Print(name .. "'s saved progress is in the Party Quest Log. /qta friend unload removes it.")
	if rawget(self, "partyQuestCompareSession") then Refresh() else self:OpenPartyQuestCompare() end
	if self.RefreshApartOptions then self:RefreshApartOptions() end
end

function QT:UnloadApartFriend(name, quiet)
	local loaded = Loaded()
	if name then
		local _, found = self:FindApartFriend(name)
		name = found or (self.FindApartAlt and self:FindApartAlt(name)) or name
		if not loaded[name] then
			if not quiet then Print(name .. " is not loaded.") end
			return
		end
		loaded[name] = nil
	else
		for key in pairs(loaded) do loaded[key] = nil end
	end
	if not quiet then Print((name or "All friends") .. " removed from the Party Quest Log.") end
	Refresh()
end

-- New data for a loaded friend shows up at once.
function QT:OnApartFriendData(name)
	completedSets[name] = nil
	if Loaded()[name] then Refresh() end
end
