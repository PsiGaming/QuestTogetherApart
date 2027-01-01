-- QuestTogetherApart: this character's quests. Reads the quest log (each quest with its zone header, level and
-- objectives) and the completed quests, keeps a snapshot per own character (db.mine), and the quest titles and
-- levels seen anywhere (db.quests, kept: they don't change).
--
-- A snapshot: class, level, syncedAt, completed (U.EncodeIDs), completedCount, quests[] = { id, title, level,
-- zone, complete, objectives[] = { text, finished, current, required } }, hash (of everything but syncedAt).
-- Rules: never read in combat; a quest log that can't be read in full (collapsed headers) keeps the quests from the
-- last read that you're still on; an empty completed list never replaces a stored one.

local _, A = ...
local U = A.U

---------------------------------------------------------------------------
-- Snapshot text (also the wire format of a snapshot, Sync.lua)
---------------------------------------------------------------------------

local function EncodeQuests(quests)
  local out = {}
  for _, q in ipairs(quests or {}) do
    local objectives = {}
    for _, o in ipairs(q.objectives or {}) do
      local finished = o.finished == true and "1" or (o.finished == false and "0" or "")
      objectives[#objectives + 1] = U.Esc(o.text) .. "," .. finished .. "," .. (tonumber(o.current) or "") .. ","
        .. (tonumber(o.required) or "")
    end
    out[#out + 1] = table.concat({ tostring(q.id), U.Esc(q.title), q.complete and "1" or "0", tostring(q.level or ""),
      U.Esc(q.zone), table.concat(objectives, ";") }, "`")
  end
  return table.concat(out, "~")
end

local function DecodeQuests(text)
  local quests = {}
  for _, record in ipairs(U.Split(text, "~")) do
    local f = U.Split(record, "`")
    local id = tonumber(f[1])
    if id then
      local quest = { id = id, title = U.Unesc(f[2]), complete = f[3] == "1", level = tonumber(f[4]),
        zone = f[5] and f[5] ~= "" and U.Unesc(f[5]) or nil, objectives = {} }
      for _, objective in ipairs(U.Split(f[6], ";")) do
        local o = U.Split(objective, ",")
        local finished
        if o[2] == "1" then finished = true elseif o[2] == "0" then finished = false end
        quest.objectives[#quest.objectives + 1] = { text = U.Unesc(o[1]), finished = finished,
          current = tonumber(o[3]), required = tonumber(o[4]) }
      end
      quests[#quests + 1] = quest
    end
  end
  return quests
end

-- A snapshot as message fields, and back. Fields: class, level, syncedAt, completedCount, completed, quests, hash.
function A:SnapshotFields(s)
  return { U.Esc(s.class), tostring(s.level or ""), tostring(s.syncedAt or ""), tostring(s.completedCount or ""),
    s.completed or "", EncodeQuests(s.quests), s.hash or "" }
end
function A:SnapshotFromFields(f, first)
  first = first or 1
  local completedCount = tonumber(f[first + 3])
  return { class = U.Unesc(f[first]), level = tonumber(f[first + 1]), syncedAt = tonumber(f[first + 2]),
    completedCount = completedCount, completed = (f[first + 4] or "") ~= "" and f[first + 4] or nil,
    quests = DecodeQuests(f[first + 5]), hash = f[first + 6] }
end

-- One quest of ours as message text, and back (Sync.lua, QUEST).
function A:QuestRecord(id)
  local index = U.Try(C_QuestLog.GetLogIndexForQuestID, id)
  local info = index and U.Try(C_QuestLog.GetInfo, index)
  if type(info) == "table" then self:RememberQuest(id, info.title, info.level) end
  local quest = { id = id, title = self:QuestTitle(id), level = self:QuestLevel(id), objectives = {},
    complete = U.Try(C_QuestLog.IsComplete, id) == true }
  for _, o in ipairs(U.Try(C_QuestLog.GetQuestObjectives, id) or {}) do
    quest.objectives[#quest.objectives + 1] = { text = o.text, finished = o.finished, current = o.numFulfilled,
      required = o.numRequired }
  end
  return EncodeQuests({ quest })
end
function A:QuestFromRecord(text) return DecodeQuests(text)[1] end
function A:QuestsFromText(text) return DecodeQuests(text) end

-- Each quest of a snapshot as message text: { [id] = text }.
function A:QuestTexts(s)
  local texts = {}
  for _, q in ipairs(s.quests or {}) do texts[q.id] = EncodeQuests({ q }) end
  return texts
end

-- The hashes of a snapshot's turned-in list and of its quest log (whatever the order of its quests): two copies of it
-- are the same when both are. SnapshotHash, of the whole snapshot, is made from them.
function A:PartHashes(s)
  local list = {}
  for _, text in pairs(self:QuestTexts(s)) do list[#list + 1] = text end
  table.sort(list)
  return U.Hash(s.completed or ""), U.Hash(table.concat(list, "~"))
end
function A:SnapshotHash(s)
  local done, log = self:PartHashes(s)
  return U.Hash(table.concat({ s.class or "", tostring(s.level or ""), done, log }, "^"))
end

---------------------------------------------------------------------------
-- Titles and levels
---------------------------------------------------------------------------

function A:RememberQuest(id, title, level)
  if not id or not self.db then return end
  local q = self.db.quests[id] or {}
  if type(title) == "string" and title ~= "" then q.t = title end
  if tonumber(level) and level > 0 then q.l = level end
  if q.t or q.l then self.db.quests[id] = q end
end

function A:QuestTitle(id)
  local q = self.db.quests[id]
  if q and q.t then return q.t end
  local title = U.Try(C_QuestLog.GetTitleForQuestID, id)
  if type(title) == "string" and title ~= "" then
    self:RememberQuest(id, title, U.Try(C_QuestLog.GetQuestDifficultyLevel, id))
    return title
  end
end

function A:QuestLevel(id)
  local q = self.db.quests[id]
  return q and q.l
end

-- Asks the game for the titles of quests it doesn't know yet (all at once: Forever answers 41 in about a second).
-- onDone runs once, a second after the last answer (or after 5 seconds).
local asking, askDone, askTimer = {}, {}, nil
function A:RequestTitles(ids, onDone)
  local any = false
  for _, id in ipairs(ids) do
    if not self:QuestTitle(id) and not asking[id] then
      asking[id] = true
      any = true
      U.Try(C_QuestLog.RequestLoadQuestByID, id)
    end
  end
  if onDone then askDone[#askDone + 1] = onDone end
  if not any and not askTimer then
    local list = askDone
    askDone = {}
    for _, fn in ipairs(list) do fn() end
    return
  end
  if askTimer then askTimer:Cancel() end
  askTimer = C_Timer.NewTimer(5, function() A:TitlesArrived() end)
end
function A:TitlesArrived()
  askTimer = nil
  local list = askDone
  askDone = {}
  for _, fn in ipairs(list) do fn() end
end
-- Quests the game had no name for when asked (this session).
A.titleFailed = {}
A:On("QUEST_DATA_LOAD_RESULT", function(_, id, success)
  if not asking[id] then return end
  asking[id] = nil
  if success then A:QuestTitle(id) end
  if not A:QuestTitle(id) then A.titleFailed[id] = true end
  if askTimer then askTimer:Cancel() end
  askTimer = C_Timer.NewTimer(next(asking) and 5 or 1, function() A:TitlesArrived() end)
end)

---------------------------------------------------------------------------
-- Reading this character
---------------------------------------------------------------------------

local lastQuests = {}

local function ReadQuestLog()
  local quests, zone, seen = {}, nil, {}
  local count, numQuests = U.Try(C_QuestLog.GetNumQuestLogEntries)
  for i = 1, count or 0 do
    local info = U.Try(C_QuestLog.GetInfo, i)
    if type(info) == "table" then
      if info.isHeader then
        zone = info.title
      elseif info.questID and info.questID > 0 and not info.isHidden then
        local id = info.questID
        local quest = { id = id, title = info.title, level = info.level, zone = zone, objectives = {},
          complete = U.Try(C_QuestLog.IsComplete, id) == true }
        for _, o in ipairs(U.Try(C_QuestLog.GetQuestObjectives, id) or {}) do
          quest.objectives[#quest.objectives + 1] = { text = o.text, finished = o.finished,
            current = o.numFulfilled, required = o.numRequired }
        end
        quests[#quests + 1] = quest
        seen[id] = true
        A:RememberQuest(id, info.title, info.level)
      end
    end
  end
  -- Quests under a collapsed header aren't listed: keep them from the last read while you're still on them.
  if numQuests and #quests < numQuests then
    for _, quest in ipairs(lastQuests) do
      if not seen[quest.id] and U.Try(C_QuestLog.IsOnQuest, quest.id) then quests[#quests + 1] = quest end
    end
  end
  lastQuests = quests
  return quests
end

-- This character's snapshot now (nil in combat). `stored`: the last one, whose completed list stays if the game
-- returns none.
function A:ReadSnapshot(stored)
  if InCombatLockdown() then return nil end
  self.captureDue = nil
  local _, class = UnitClass("player")
  local snapshot = { class = class, level = UnitLevel("player"), quests = ReadQuestLog(), syncedAt = time() }
  local ids = U.Try(C_QuestLog.GetAllCompletedQuestIDs)
  if type(ids) == "table" and #ids > 0 then
    snapshot.completed, snapshot.completedCount = U.EncodeIDs(ids)
  elseif stored and stored.completed then
    snapshot.completed, snapshot.completedCount = stored.completed, stored.completedCount
  end
  snapshot.hash = self:SnapshotHash(snapshot)
  return snapshot
end

-- Saves this character's snapshot unless it's private. Returns the snapshot and whether it changed.
function A:Capture(reason)
  local name = U.MyName()
  if not name or not self.db or self.db.private[name] then return nil end
  local stored = self.db.mine[name]
  local snapshot = self:ReadSnapshot(stored)
  if not snapshot then return stored, false end
  local _, class = UnitClass("player")
  self.db.characters[name] = { class = class, level = snapshot.level, lastPlayed = time() }
  local changed = not stored or stored.hash ~= snapshot.hash
  if changed then self.db.mine[name] = snapshot else stored.syncedAt = snapshot.syncedAt end
  self:Debug("snapshot", { reason = reason, character = name, completedCount = snapshot.completedCount,
    quests = #snapshot.quests, hash = snapshot.hash, changed = changed })
  if changed and self.OnOwnSnapshotChanged then self:OnOwnSnapshotChanged(name) end
  self:OnCaptured(name, self.db.mine[name])
  return self.db.mine[name], changed
end

-- Captures soon after a quest change (several changes at once count as one), never in combat. "progress" never puts off
-- a capture that's already due: in a busy party those events don't stop.
local captureTimer
function A:CaptureSoon(reason)
  if captureTimer then
    if reason == "progress" then return end
    captureTimer:Cancel()
  end
  -- A quest came or went: what we have is known to be out of date until it's read (Sync.lua waits for it).
  if reason ~= "progress" then self.captureDue = true end
  captureTimer = C_Timer.NewTimer(reason == "progress" and 3 or 2, function()
    captureTimer = nil
    A:OutOfCombat(function() A:Capture(reason) end)
  end)
end

for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }) do
  A:On(event, function() if A.db then A:CaptureSoon(event) end end)
end
-- QUEST_LOG_UPDATE comes often (objective progress among them): at most one capture per 3 seconds.
A:On("QUEST_LOG_UPDATE", function() if A.db then A:CaptureSoon("progress") end end)
