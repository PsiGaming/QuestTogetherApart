-- QuestTogetherApart: quest news (Automation page, db.announce). What: accepted, progress, ready, turnedIn, abandoned
-- (each on or off); progress of finished objectives only, or every update (every).
--   chat   "off" | "missing" | "always": your own news as party chat lines; "missing": only while a party member
--          doesn't run QuestTogetherApart. Never in raids, nor while the game blocks addon chat (boss fights).
--   news   party members' news printed in your own chat, worked out from the quests their QuestTogetherApart sends
--          anyway: no message of its own.
-- News is the difference between two snapshots (QuestLog.lua): changes a few seconds apart become one line, and
-- nothing is read in combat. Your own pickups and removals also need the game's event, so a login after playing
-- elsewhere isn't news. A private character's news isn't announced.

local _, A = ...
local U = A.U

local PREFIX = "[QTA] "
local GRACE = 15    -- seconds a new party member gets to show they run QuestTogetherApart
local MAX_LINES = 5 -- per change
local MAX_BYTES = 255

local function Settings() return A.db.announce end

---------------------------------------------------------------------------
-- What changed
---------------------------------------------------------------------------

local function ByID(snapshot)
  local quests = {}
  for _, q in ipairs(snapshot.quests or {}) do quests[q.id] = q end
  return quests
end

-- The news between two snapshots of a character: { { kind, title, text }, ... }. `seen`: the game's events for your
-- own quests ({ accepted, removed, turnedIn }, sets of quest IDs), nil for others.
local function Changes(before, after, seen)
  local s, news = Settings(), {}
  local function Add(kind, q, text)
    news[#news + 1] = { kind = kind, title = q.title or A:QuestTitle(q.id) or ("Quest " .. q.id), text = text }
  end
  local old, new = ByID(before), ByID(after)
  local done
  for _, q in ipairs(before.quests or {}) do
    if not new[q.id] and (not seen or seen.removed[q.id] or seen.turnedIn[q.id]) then
      done = done or U.IDSet(after.completed or "")
      if (seen and seen.turnedIn[q.id]) or done[q.id] then
        if s.turnedIn then Add("turnedIn", q) end
      elseif s.abandoned then
        Add("abandoned", q)
      end
    end
  end
  for _, q in ipairs(after.quests or {}) do
    local was = old[q.id]
    if not was then
      if s.accepted and (not seen or seen.accepted[q.id]) then Add("accepted", q) end
    elseif q.complete and not was.complete and s.ready then
      Add("ready", q)
    elseif s.progress then
      for n, o in ipairs(q.objectives or {}) do
        local w = was.objectives and was.objectives[n]
        if w and o.text and ((o.finished and not w.finished) or (s.every and o.text ~= w.text)) then
          Add("progress", q, o.text)
        end
      end
    end
  end
  return news
end

-- The game's texts without its escapes (colours, links, plural forms).
local function Plain(text)
  return (tostring(text):gsub("|4[^:;]*:([^:;]*)[^;]*;", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    :gsub("|H.-|h(.-)|h", "%1"):gsub("|", ""))
end

---------------------------------------------------------------------------
-- Your news in party chat
---------------------------------------------------------------------------

local LINES = { accepted = "Picked up: %s", ready = "Ready to turn in: %s", turnedIn = "Turned in: %s",
  abandoned = "Abandoned: %s" }

local joined = {} -- party member -> when we first saw them in this party
A:On("GROUP_ROSTER_UPDATE", function()
  local now, present = GetTime(), {}
  for i = 1, IsInRaid() and 0 or GetNumGroupMembers() or 0 do
    local name = UnitExists("party" .. i) and U.Name(GetUnitName("party" .. i, true))
    if name then present[name] = joined[name] or now end
  end
  joined = present
end)

local function SomeoneWithout()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = "party" .. i
    local name = UnitExists(unit) and UnitIsConnected(unit) and U.Name(GetUnitName(unit, true))
    if name and not A.party[name] and not (A.peers[name] and A.peers[name].kind == "qta") then
      joined[name] = joined[name] or GetTime()
      if GetTime() - joined[name] >= GRACE then return true end
    end
  end
  return false
end

function A:SomeoneWithoutQTA() return SomeoneWithout() end

-- Can the addon write in party chat now?
local function CanWrite()
  return IsInGroup() and not IsInRaid() and U.Try(C_ChatInfo.InChatMessagingLockdown) ~= true
end
-- May a line of news go to party chat now?
local function ChatOpen()
  local mode = Settings().chat
  return mode ~= "off" and CanWrite() and (mode == "always" or SomeoneWithout())
end

local function Write(text)
  local instance = LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
  U.Try(C_ChatInfo.SendChatMessage, text, instance and "INSTANCE_CHAT" or "PARTY")
end

local outbox, sending = {}, false
local function SendNext()
  local text = table.remove(outbox, 1)
  sending = text ~= nil
  if not text then return end
  if ChatOpen() then Write(text) end
  C_Timer.After(1, SendNext)
end

-- Cut to what a chat line holds, never inside a character.
local function Fit(text)
  if #text <= MAX_BYTES then return text end
  local n = MAX_BYTES - 3
  while n > 0 and text:byte(n + 1) >= 128 and text:byte(n + 1) < 192 do n = n - 1 end
  return text:sub(1, n) .. "..."
end

-- One line of another file's (Escort.lua), whatever the news options say.
function A:SayInParty(text) if CanWrite() then Write(Fit(PREFIX .. Plain(text))) end end

local function Announce(news)
  if #news == 0 or not ChatOpen() then return end
  for n, item in ipairs(news) do
    if n > MAX_LINES then outbox[#outbox + 1] = PREFIX .. "... and " .. (#news - MAX_LINES) .. " more"; break end
    local title = Plain(item.title)
    outbox[#outbox + 1] = Fit(PREFIX .. (item.kind == "progress" and (title .. ": " .. Plain(item.text))
      or string.format(LINES[item.kind], title)))
  end
  if not sending then SendNext() end
end

local function NoEvents() return { accepted = {}, removed = {}, turnedIn = {} } end
local seen, last = NoEvents(), nil -- last: { name, snapshot }, this session's
A:On("QUEST_ACCEPTED", function(_, id) if id then seen.accepted[id] = true end end)
A:On("QUEST_REMOVED", function(_, id) if id then seen.removed[id] = true end end)
A:On("QUEST_TURNED_IN", function(_, id) if id then seen.turnedIn[id] = true end end)

-- After every read of our own quests (QuestLog.lua).
function A:OnCaptured(name, snapshot)
  local before = last and last.name == name and last.snapshot
  last = { name = name, snapshot = snapshot }
  if before and before ~= snapshot then Announce(Changes(before, snapshot, seen)) end
  seen = NoEvents()
end

---------------------------------------------------------------------------
-- Party members' news in your chat
---------------------------------------------------------------------------

local VERBS = { accepted = "picked up", ready = "is ready to turn in", turnedIn = "turned in", abandoned = "abandoned" }

-- Someone who just said it in party chat isn't repeated.
local chatted = {}
local function OnPartyChat(_, text, sender)
  if issecretvalue and issecretvalue(text) then return end
  if type(text) == "string" and text:sub(1, #PREFIX) == PREFIX then
    local name = U.Name(sender)
    if name then chatted[name] = GetTime() end
    A:OnPartyLine(text)
  end
end
for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER" }) do
  A:On(event, OnPartyChat)
end

local function PrintNews(self, name, class, news)
  if chatted[name] and GetTime() - chatted[name] < 10 then return end
  local who = U.ClassName(name, class)
  for n, item in ipairs(news) do
    if n > MAX_LINES then self:Print(who .. ": ... and " .. (#news - MAX_LINES) .. " more"); break end
    self:Print(item.kind == "progress" and string.format("%s: %s (%s)", who, Plain(item.text), Plain(item.title))
      or string.format("%s %s \"%s\"", who, VERBS[item.kind], Plain(item.title)))
  end
end

-- A party member's new snapshot (Sync.lua); `before`: the one we had, nil for their first. Printed a little later: their
-- own line in party chat may still be coming.
local WAIT = 4
function A:OnPartySnapshot(name, before, snapshot)
  if not before or not Settings().news or IsInRaid() then return end
  local news = Changes(before, snapshot)
  if #news > 0 then C_Timer.After(WAIT, function() PrintNews(self, name, snapshot.class, news) end) end
end

-- Questie announces in party chat itself: a note for the options page, or "".
function A:QuestieAnnounces()
  local questie = rawget(_G, "Questie")
  local profile = type(questie) == "table" and type(questie.db) == "table" and questie.db.profile
  local channel = type(profile) == "table" and profile.questAnnounceChannel
  if not channel or channel == "disabled" or Settings().chat == "off" then return "" end
  return "Questie's own announcements are on too: your party may see the same news twice. Turn one of them off."
end
