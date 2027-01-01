-- QuestTogetherApart_Debug: QuestTogetherApart's debug companion (same zip, loaded on demand). QuestTogetherApart
-- loads it at login, or on /qta debug on, and it collects what helps develop QuestTogetherApart into its own saved
-- file, QuestTogetherApart_Debug.lua (written on /reload or logout), apart from QuestTogetherApart's own data.
-- Switched off after loading, nothing more is recorded.
--
-- What it keeps (each kind capped at LIMIT entries, sync at SYNC_LIMIT, oldest dropped):
--   session     at load: client build, version, character, level, class, faction, the import's result, whether
--               QuestTogether is loaded, whether the game gives a BattleTag (only yes or no, never the tag)
--   bnet        the Battle.net friends list at login: per friend the kind of entry (isFriend, isBattleTagFriend,
--               friendLevel, whether an account name and a BattleTag are there: yes or no only) and per game
--               account the program, project ID, online, character name, level, class, faction, realm fields
--   friendList  the character friends list (C_FriendList) once it has loaded: count, and per friend the name,
--               online, level, class, whether a GUID is there
--   questData   titles and levels of quests that aren't in your log: what the game knew before asking, then every
--               quest asked for at once, each answer (QUEST_DATA_LOAD_RESULT) and its delay, what it knows after
--   completed   how many completed quests the game returns (GetAllCompletedQuestIDs) and how long it took: at load,
--               25 seconds later, every 5 minutes and at logout
--   unitOnQuest in a group: for each party member, which of your quests C_QuestLog.IsUnitOnQuest says they have
--   addonMessage  addon messages on QuestTogether's prefixes (QuestTogether3; QuestTogether2 of 7.x/8.x) and the
--               earlier QuestTogetherApart's: prefix, message
--               type, channel, sender, length and the full text (first SAMPLE per prefix and type), counts for all
--   friendList  also read directly 12 seconds after loading (FRIENDLIST_UPDATE may not come)
--   prefixes    the result of registering our watched prefixes at load, and 60 seconds later whether
--               QuestTogether3 / QTApart1 / questie are registered and how many prefixes this client has in all
--   groupTraffic (not a log: db.groupTraffic[prefix][sender]) every addon message from a group member that
--               reaches us, any prefix: count, bytes, channels, first and last time
--   sync        QuestTogetherApart's sync messages sent and received: op, peer, pieces, bytes, delay; refused by the game
--               ("refused", "gave up"), and turned-in lists that got lost ("list missing, asked")
--   snapshot    each save of your own character: reason, completed count, quests, hash, changed or not
--   error       errors QuestTogetherApart reported

local ADDON = ...
local A = _G.QuestTogetherApart
if not A then return end

local LIMIT, SYNC_LIMIT = 200, 1000
local SAMPLE = 5
local TEXT = 2000
-- QuestTogether2: QuestTogether 7.x/8.x's prefix (9.0 changed it to QuestTogether3), listened to only to rule out
-- party members on a version that old; to be removed once ruled out.
local PREFIXES = { "QuestTogether3", "QTApart1", "QTApartDev1", "QuestTogether2" }
local WATCHED = {}
for _, prefix in ipairs(PREFIXES) do WATCHED[prefix] = true end
-- Quests spread over Forever's quest table (wago.tools QuestV2, wowf 1.60.1.71542), the newest Forever quests
-- included; 783 is Northshire's first quest.
local PROBE_QUESTS = { 1, 219, 441, 653, 783, 878, 1100, 1421, 1818, 2842, 3405, 4245, 5094, 5660, 6321, 7498,
  8079, 8492, 8911, 60868, 79536, 82011, 84201, 85627, 89357, 90104, 92449, 92646, 93429, 93976, 94316, 94774,
  94972, 95323, 95504, 96126, 96256, 97000, 97130, 98191, 98203 }
local PROBE_WAIT = 15

local db
local frame = CreateFrame("Frame")
local prefixCounts = {}

local function Collecting()
  return db ~= nil and A.db ~= nil and A.db.debug == true
end

local function Add(kind, entry)
  if not Collecting() then return end
  entry.time = date("%Y-%m-%d %H:%M:%S")
  entry.uptime = GetTime()
  entry.combat = InCombatLockdown() and true or nil
  local list = db.log[kind] or {}
  db.log[kind] = list
  list[#list + 1] = entry
  while #list > (kind == "sync" and SYNC_LIMIT or LIMIT) do table.remove(list, 1) end
end

local function Pack(...)
  return { n = select("#", ...), ... }
end

-- fn(...)'s results, or nothing if it is missing or fails (the error is logged). Every result is kept, also after
-- a nil (BNGetInfo's first result is nil).
local function Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local result = Pack(pcall(fn, ...))
  if result[1] then return unpack(result, 2, result.n) end
  Add("error", { where = "probe", message = tostring(result[2]) })
end

local function Has(text)
  return type(text) == "string" and text ~= ""
end

local function Copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = Copy(v) end
  return out
end

---------------------------------------------------------------------------
-- Probes
---------------------------------------------------------------------------

local function Session()
  local version, build, buildDate, interface = GetBuildInfo()
  local _, class = UnitClass("player")
  local _, battleTag, _, _, _, _, realIDEnabled = Try(BNGetInfo)
  Add("session", {
    build = { version = version, build = build, date = buildDate, interface = interface },
    addonVersion = A.version, character = GetUnitName("player", true), level = UnitLevel("player"), class = class,
    faction = UnitFactionGroup("player"), import = Copy(A.importInfo), importedEarlier = Copy(A.db.importInfo),
    questTogetherLoaded = C_AddOns.IsAddOnLoaded("QuestTogether"),
    questTogetherExists = C_AddOns.DoesAddOnExist("QuestTogether"),
    hasBattleTag = Has(battleTag), realIDEnabled = realIDEnabled,
    wowProjectID = WOW_PROJECT_ID, accountIDKind = A.importInfo and A.importInfo.keptAccountID and "fork" or "new",
  })
end

local function BattleNetFriends()
  local total, online = Try(BNGetNumFriends)
  local friends = {}
  for i = 1, total or 0 do
    local a = Try(C_BattleNet.GetFriendAccountInfo, i)
    if type(a) == "table" then
      local entry = { isFriend = a.isFriend, isBattleTagFriend = a.isBattleTagFriend, friendLevel = a.friendLevel,
        hasAccountName = Has(a.accountName), hasBattleTag = Has(a.battleTag), hasNote = Has(a.note), games = {} }
      for j = 1, Try(C_BattleNet.GetFriendNumGameAccounts, i) or 0 do
        local g = Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
        if type(g) == "table" then
          entry.games[#entry.games + 1] = { clientProgram = g.clientProgram, wowProjectID = g.wowProjectID,
            isOnline = g.isOnline, characterName = g.characterName, characterLevel = g.characterLevel,
            className = g.className, factionName = g.factionName, hasRealmInfo = g.hasRealmInfo,
            hasRealmName = Has(g.realmName), realmID = g.realmID, hasPlayerGuid = g.playerGuid ~= nil,
            isInCurrentRegion = g.isInCurrentRegion }
        end
      end
      friends[#friends + 1] = entry
    end
  end
  Add("bnet", { total = total, online = online, friends = friends })
end

local friendListSeen = false
local function CharacterFriends()
  if friendListSeen then return end
  friendListSeen = true
  local friends = {}
  local count = Try(C_FriendList.GetNumFriends) or 0
  for i = 1, count do
    local f = Try(C_FriendList.GetFriendInfoByIndex, i)
    if type(f) == "table" then
      friends[#friends + 1] = { name = f.name, connected = f.connected, level = f.level, className = f.className,
        hasGuid = f.guid ~= nil }
    end
  end
  Add("friendList", { count = count, online = Try(C_FriendList.GetNumOnlineFriends), friends = friends })
end

local function LogQuestIDs()
  local ids = {}
  for i = 1, Try(C_QuestLog.GetNumQuestLogEntries) or 0 do
    local info = Try(C_QuestLog.GetInfo, i)
    if type(info) == "table" and not info.isHeader and info.questID and info.questID > 0 then
      ids[#ids + 1] = info.questID
    end
  end
  return ids
end

local function Completed(when)
  local start = debugprofilestop()
  local ids = Try(C_QuestLog.GetAllCompletedQuestIDs)
  Add("completed", { when = when, count = type(ids) == "table" and #ids or nil, ms = debugprofilestop() - start })
  return ids
end

-- Titles and levels of quests not in your log: one run per session.
local probe
local function QuestData()
  if probe then return end
  local completed, inLog = {}, {}
  for _, id in ipairs(Completed("questData") or {}) do completed[id] = true end
  for _, id in ipairs(LogQuestIDs()) do inLog[id] = true end
  probe = { started = debugprofilestop(), quests = {}, asked = 0, answered = 0, succeeded = 0 }
  for _, id in ipairs(PROBE_QUESTS) do
    probe.quests[id] = { completed = completed[id] or nil, inLog = inLog[id] or nil,
      titleBefore = Try(C_QuestLog.GetTitleForQuestID, id), levelBefore = Try(C_QuestLog.GetQuestDifficultyLevel, id) }
  end
  for _, id in ipairs(PROBE_QUESTS) do
    Try(C_QuestLog.RequestLoadQuestByID, id)
    probe.asked = probe.asked + 1
  end
  C_Timer.After(PROBE_WAIT, function()
    local quests = {}
    for _, id in ipairs(PROBE_QUESTS) do
      local q = probe.quests[id]
      q.id = id
      q.titleAfter = Try(C_QuestLog.GetTitleForQuestID, id)
      q.levelAfter = Try(C_QuestLog.GetQuestDifficultyLevel, id)
      -- Objectives of a quest not in the log: would let copies be merged without QuestieDB.
      local objectives = Try(C_QuestLog.GetQuestObjectives, id)
      q.objectivesAfter = type(objectives) == "table" and #objectives or nil
      q.objectiveText = type(objectives) == "table" and objectives[1] and objectives[1].text or nil
      quests[#quests + 1] = q
    end
    local summary = { asked = probe.asked, answered = probe.answered, succeeded = probe.succeeded, wait = PROBE_WAIT,
      lastAnswerMs = probe.lastAnswerMs, titlesBefore = 0, titlesAfter = 0, quests = quests }
    for _, q in ipairs(quests) do
      if Has(q.titleBefore) then summary.titlesBefore = summary.titlesBefore + 1 end
      if Has(q.titleAfter) then summary.titlesAfter = summary.titlesAfter + 1 end
    end
    Add("questData", summary)
  end)
end

local function QuestDataAnswer(questID, success)
  local q = probe and probe.quests[questID]
  if not q or q.answerMs then return end
  q.answerMs = debugprofilestop() - probe.started
  q.success = success
  probe.answered = probe.answered + 1
  if success then probe.succeeded = probe.succeeded + 1 end
  probe.lastAnswerMs = q.answerMs
end

-- Which of your quests each party member has, by IsUnitOnQuest. At most once per 10 seconds.
local lastUnitCheck = 0
local function UnitsOnQuests(reason)
  if not IsInGroup() or GetTime() - lastUnitCheck < 10 then return end
  lastUnitCheck = GetTime()
  local quests = LogQuestIDs()
  local members = {}
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) then
      local on = {}
      for _, id in ipairs(quests) do
        if Try(C_QuestLog.IsUnitOnQuest, unit, id) then on[#on + 1] = id end
      end
      members[#members + 1] = { unit = unit, name = GetUnitName(unit, true), connected = UnitIsConnected(unit),
        visible = UnitIsVisible(unit), level = UnitLevel(unit), onQuests = on }
    end
  end
  Add("unitOnQuest", { reason = reason, myQuests = quests, members = members })
end

-- Per prefix and message type (QuestTogether's second field, e.g. STATE, QCMP): the first SAMPLE in full.
local function AddonMessage(prefix, text, channel, sender)
  text = text or ""
  local kind = prefix == "QuestTogether3" and (text:match("^%d+|([%w_]+)|") or "?") or "all"
  local key = prefix .. ":" .. kind
  prefixCounts[key] = (prefixCounts[key] or 0) + 1
  db.prefixCounts[key] = (db.prefixCounts[key] or 0) + 1
  if prefixCounts[key] > SAMPLE then return end
  Add("addonMessage", { prefix = prefix, kind = kind, channel = channel, sender = sender, length = #text,
    text = text:sub(1, TEXT) })
end

-- Every addon message from a group member that reaches us, whatever its prefix (only prefixes some addon here
-- registered arrive at all): counts per prefix and sender, with the channels and first/last time. Shows which
-- addons party members talk with, e.g. whether their QuestTogether sends anything we can receive.
local function GroupTraffic(prefix, text, channel, sender)
  local name = A.U.Name(sender)
  if not name or name == A.U.MyName() or not A.U.GroupUnit(name) then return end
  local byPrefix = db.groupTraffic[prefix] or {}
  db.groupTraffic[prefix] = byPrefix
  local e = byPrefix[name]
  local now = date("%Y-%m-%d %H:%M:%S")
  if not e then
    e = { count = 0, bytes = 0, channels = {}, first = now }
    byPrefix[name] = e
  end
  e.count, e.bytes, e.last = e.count + 1, e.bytes + #(text or ""), now
  e.channels[channel or "?"] = true
end

-- Whether the prefixes QuestTogetherApart listens on are registered here (a client can register only so many;
-- an unregistered prefix's messages never arrive), with how many this client has registered in all.
local LISTENED = { "QuestTogether3", "QTApart1", "questie", "QuestTogether2" }
local function Prefixes(when)
  local registered = Try(C_ChatInfo.GetRegisteredAddonMessagePrefixes)
  local entry = { when = when, total = type(registered) == "table" and #registered or nil, registered = {} }
  for _, prefix in ipairs(LISTENED) do
    entry.registered[prefix] = Try(C_ChatInfo.IsAddonMessagePrefixRegistered, prefix) and true or false
  end
  Add("prefixes", entry)
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

local function Start()
  QuestTogetherApart_DebugDB = type(QuestTogetherApart_DebugDB) == "table" and QuestTogetherApart_DebugDB or {}
  db = QuestTogetherApart_DebugDB
  db.log = type(db.log) == "table" and db.log or {}
  db.prefixCounts = type(db.prefixCounts) == "table" and db.prefixCounts or {}
  db.groupTraffic = type(db.groupTraffic) == "table" and db.groupTraffic or {}
  db.version = A.version
  A.debugSink = function(kind, data) Add(kind, type(data) == "table" and data or { value = data }) end
  -- "Clear debug data" (the options' Debug page): empties the file (written at the next /reload or logout); while
  -- collecting, a fresh session entry follows.
  A.debugClear = function()
    db.log, db.prefixCounts, db.groupTraffic = {}, {}, {}
    wipe(prefixCounts)
    Session()
    A:Print("debug data cleared.")
  end
  local results = {}
  for _, prefix in ipairs(PREFIXES) do
    results[prefix] = tostring(Try(C_ChatInfo.RegisterAddonMessagePrefix, prefix))
  end
  Add("prefixes", { when = "registering", results = results })
  C_Timer.After(60, function() Prefixes("60s") end)
  for _, event in ipairs({ "FRIENDLIST_UPDATE", "QUEST_DATA_LOAD_RESULT", "GROUP_ROSTER_UPDATE", "QUEST_LOG_UPDATE",
    "CHAT_MSG_ADDON", "PLAYER_LOGOUT" }) do
    frame:RegisterEvent(event)
  end
  Session()
  Completed("load")
  Try(C_FriendList.ShowFriends)
  C_Timer.After(10, function() if Collecting() then BattleNetFriends() end end)
  -- FRIENDLIST_UPDATE didn't come in test.00: read the list directly too.
  C_Timer.After(12, function() if Collecting() then CharacterFriends() end end)
  C_Timer.After(20, function() if Collecting() then QuestData() end end)
  C_Timer.After(25, function() Completed("25s") end)
  C_Timer.NewTicker(300, function() Completed("5min") end)
  UnitsOnQuests("load")
end

frame:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... == ADDON then
      frame:UnregisterEvent("ADDON_LOADED")
      Start()
    end
    return
  end
  if not Collecting() then return end
  if event == "FRIENDLIST_UPDATE" then
    CharacterFriends()
  elseif event == "QUEST_DATA_LOAD_RESULT" then
    QuestDataAnswer(...)
  elseif event == "GROUP_ROSTER_UPDATE" then
    UnitsOnQuests("group")
  elseif event == "QUEST_LOG_UPDATE" then
    UnitsOnQuests("questLog")
  elseif event == "CHAT_MSG_ADDON" then
    local prefix, text, channel, sender = ...
    if WATCHED[prefix] then AddonMessage(prefix, text, channel, sender) end
    GroupTraffic(prefix, text, channel, sender)
  elseif event == "PLAYER_LOGOUT" then
    Completed("logout")
  end
end)
frame:RegisterEvent("ADDON_LOADED")
