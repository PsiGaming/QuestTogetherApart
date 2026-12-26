-- QuestTogetherApart: sharing quests (Automation page, db.share). accept is "off", "on" (everyone in the group) or
-- "paired" (only paired friends' characters); the others are on or off.
--   accept   accept quests a group member shares with you. Only a player from your group counts as the giver: quest
--            givers in the world are never answered for you. Not escorts (they start for the whole party).
--   givers   accept quests from quest givers as soon as you talk to them, picking them from the giver's list one after
--            the other. Not escorts and staged fights, repeatable quests, or quests that turn PvP on; nothing while
--            Shift is held or the quest log is full.
--   join     join escorts a group member started near you, and say so loudly (Escort.lua)
--   push     share every quest you pick up with the party: not one that was just shared with you (it would go round
--            and round), nor an escort (the game asks the party itself), nor one the game can't share, nor one every
--            party member has or has turned in already.
--   request  "ask" | "always" | "never": what happens when a party member asks for a quest from your log
-- Asking (the right-click menu of the party quest log, both views) is a whisper to a party member who has the
-- quest. QuestTogether users are asked in QuestTogether's format (QuestTogetherParty.lua); QuestTogetherApart
-- users in ours, below. Their side shares it the game's normal way, which goes to the whole party
-- and still checks each player's eligibility and distance:
--   ASKSHARE     accountID, quest ID
--   SHAREREPLY   accountID, quest ID, "asking" | "shared" | "declined" | "never" | "missing" | "unshareable" | "busy"

local _, A = ...
local U = A.U

local SHARED_WITH_ME = 300 -- seconds a quest shared with us isn't shared on
local ANSWER = 8           -- seconds until "no answer"
local PROMPT = 60          -- seconds the question stays up

local function Settings() return A.db.share end
local function Title(id) return A:QuestTitle(id) or ("quest " .. id) end

-- Are quests group member `name` shares accepted?
local function Accepts(name)
  local mode = Settings().accept
  return mode == "on" or (mode == "paired" and A:IsPaired(name))
end

---------------------------------------------------------------------------
-- Accepting
---------------------------------------------------------------------------

local sharedWithMe = {} -- quest ID -> when a group member shared it with us

A:On("QUEST_DETAIL", function()
  if not A.db or not UnitIsPlayer("questnpc") then return end
  local id = GetQuestID()
  local name = U.Name(GetUnitName("questnpc", true))
  if not id or id == 0 or not U.GroupUnit(name or "") then return end
  sharedWithMe[id] = GetTime()
  -- Not a quest that starts for the whole party: accepting it may set it off.
  if Accepts(name) and not A:StartsForGroup(id) then AcceptQuest() end
end)

-- Quests from quest givers.
local ESCORT_TAG = 84 -- the game's own quest tag, for escorts our table doesn't have
local AGAIN = 10 -- seconds until a quest picked from a giver's list is tried again (one that can't be accepted)
local picked = {} -- quest ID -> when

local function GiversOn()
  if not A.db or A.off or not Settings().givers or IsShiftKeyDown() or not A:QuestData() then return false end
  local _, count = U.Try(C_QuestLog.GetNumQuestLogEntries)
  local most = U.Try(C_QuestLog.GetMaxNumQuestsCanAccept)
  return not (count and most and count >= most)
end
local function Acceptable(id)
  if not id or id == 0 or A:IsEscort(id) then return false end
  local tag = U.Try(C_QuestLog.GetQuestTagInfo, id)
  return not (type(tag) == "table" and tag.tagID == ESCORT_TAG)
end
local function Pick(id, repeatable)
  if repeatable or not Acceptable(id) or (picked[id] and GetTime() - picked[id] < AGAIN) then return false end
  picked[id] = GetTime()
  return true
end

A:On("GOSSIP_SHOW", function()
  if not GiversOn() then return end
  for _, q in ipairs(U.Try(C_GossipInfo.GetAvailableQuests) or {}) do
    if Pick(q.questID, q.repeatable) then return C_GossipInfo.SelectAvailableQuest(q.questID) end
  end
end)
A:On("QUEST_GREETING", function()
  if not GiversOn() then return end
  for i = 1, GetNumAvailableQuests() or 0 do
    local _, _, repeatable, _, id = GetAvailableQuestInfo(i)
    if Pick(id, repeatable) then return SelectAvailableQuest(i) end
  end
end)
A:On("QUEST_DETAIL", function()
  if UnitIsPlayer("questnpc") or not GiversOn() or not Acceptable(GetQuestID()) then return end
  -- Accepted by the game itself already, or it asks about PvP first.
  if QuestGetAutoAccept() or QuestFlagsPVP() then return end
  AcceptQuest()
end)

-- Questie's own auto-accept (quest givers, shared quests from anyone, escorts): its settings table while it's on. Read
-- from Questie's saved settings, which it looks at each time; nil when they aren't as expected.
function A:QuestieAutoAccept()
  local questie = rawget(_G, "Questie")
  local profile = type(questie) == "table" and type(questie.db) == "table" and questie.db.profile
  local auto = type(profile) == "table" and profile.autoAccept
  return type(auto) == "table" and auto.enabled == true and auto or nil
end

StaticPopupDialogs.QUESTTOGETHERAPART_QUESTIE = {
  text = "Questie's auto-accept is also turned on.\n\nIt may interfere with ours.\n\n"
    .. "|cffffd100Use only QuestTogetherApart's auto-accept?|r",
  button1 = "|cff40ff40Yes|r",
  button2 = NO,
  OnAccept = function()
    local auto = A:QuestieAutoAccept()
    if not auto then return end
    auto.enabled = false
    A:Print("Questie's auto-accept is now off. To turn it back on: Questie's options, \"Auto Accept Quests\".")
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}
-- Called when one of our auto-accept settings is turned on.
function A:AskAboutQuestie()
  if self:QuestieAutoAccept() then StaticPopup_Show("QUESTTOGETHERAPART_QUESTIE") end
end

-- A group member started an escort near us: the game asks us to join. It only asks about group members' quests, so
-- the name isn't checked (it may not be written as the group's names are).
-- The game's own question stays open until the quest is certainly in the log: if joining fails, you can still answer.
local JOIN = 5 -- seconds until "couldn't join"
local CLOSE_AFTER = 1 -- seconds the question stays once the quest is in the log
local joining -- { id, name, title, till }
local asked -- the last one asked about, the same table
local function CheckJoined(this)
  if joining ~= this then return end
  if U.Try(C_QuestLog.IsOnQuest, this.id) == true then
    joining = nil
    A:Debug("join", { quest = this.id, joined = true })
    A:EscortJoined(this.name, this.title, this.id)
    -- The question stays a moment, to be seen instead of flashing by; not closed when it's about another quest by then.
    C_Timer.After(CLOSE_AFTER, function()
      if asked == this and U.Try(C_QuestLog.IsOnQuest, this.id) == true then StaticPopup_Hide("QUEST_ACCEPT") end
    end)
  elseif GetTime() >= this.till then
    joining = nil
    A:Debug("join", { quest = this.id, joined = false })
    A:Print("|cffff8040couldn't join|r \"" .. this.title .. "\", which " .. this.name .. " started. If the "
      .. "game's question is still open, click Yes yourself. Is your quest log full?")
  else
    C_Timer.After(0.25, function() CheckJoined(this) end)
  end
end
A:On("QUEST_ACCEPT_CONFIRM", function(_, name, title, id)
  if not A.db then return end
  A:Debug("join", { name = name, title = title, quest = id, join = Settings().join, inGroup = IsInGroup(),
    nameMatches = U.GroupUnit(U.Name(name) or "") ~= nil })
  if not IsInGroup() then return end
  name = U.Name(name) or "someone"
  sharedWithMe[id] = GetTime()
  asked = nil
  if not Settings().join then return end
  local this = { id = id, name = name, title = title or "quest", till = GetTime() + JOIN }
  joining, asked = this, this
  ConfirmAcceptQuest()
  C_Timer.After(0.25, function() CheckJoined(this) end)
end)

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------

-- Shares a quest of ours with the party. Returns "shared", or why not: "missing" | "unshareable".
function A:ShareQuest(id)
  local index = U.Try(C_QuestLog.GetLogIndexForQuestID, id)
  if not index or index <= 0 then return "missing" end
  if not IsInGroup() or U.Try(C_QuestLog.IsPushableQuest, id) ~= true then return "unshareable" end
  QuestLogPushQuest(index)
  return "shared"
end

-- Does a party member lack the quest, as far as we know?
local function SomeoneNeeds(id)
  for i = 1, GetNumGroupMembers() or 0 do
    local name = U.Name(GetUnitName("party" .. i, true))
    if name and UnitExists("party" .. i) and UnitIsConnected("party" .. i) then
      local snapshot, has = A.party[name], false
      for _, q in ipairs(snapshot and snapshot.quests or {}) do if q.id == id then has = true end end
      if not has and not (snapshot and snapshot.completed and U.IDSet(snapshot.completed)[id]) then return true end
    end
  end
  return false
end

local toShare, sharing = {}, false
local function ShareNext()
  local id = table.remove(toShare, 1)
  sharing = id ~= nil
  if not id then return end
  if Settings().push and IsInGroup() and not IsInRaid() and SomeoneNeeds(id) then A:ShareQuest(id) end
  C_Timer.After(1, ShareNext)
end

A:On("QUEST_ACCEPTED", function(_, id)
  if not A.db or not Settings().push or not IsInGroup() or IsInRaid() then return end
  if sharedWithMe[id] and GetTime() - sharedWithMe[id] < SHARED_WITH_ME then return end
  if A:StartsForGroup(id) then return end -- the game asks the party itself
  toShare[#toShare + 1] = id
  -- A moment later: the quest has to be in the log.
  if not sharing then sharing = true; C_Timer.After(1, ShareNext) end
end)

---------------------------------------------------------------------------
-- Asking for a quest
---------------------------------------------------------------------------

local asked = {} -- "name|quest ID" -> { answered } until the final answer

-- Party members who can be asked for quest `id` (any version of it that's open to you): { { name, id, qt }, ... };
-- none when you have it. `members`: the party quest log's columns.
function A:ShareOwners(id, members)
  local owners, me = {}, members[1]
  if not me or me.kind ~= "me" then return owners end
  local versions = self:QuestVersions(id)
  for _, v in ipairs(versions) do
    if (me.log and me.log[v]) or (me.done and me.done[v]) then return owners end
  end
  for _, m in ipairs(members) do
    -- QuestTogetherApart, live; else maybe QuestTogether, when we know their quests (from Questie's messages).
    local qta = self.party[m.name] ~= nil
    if m.kind == "party" and m.log and (qta or self.db.qtCompat) then
      for _, v in ipairs(versions) do
        if m.log[v] and self:QuestOpenTo(v, me.who) then
          owners[#owners + 1] = { name = m.name, id = v, qt = not qta }
          break
        end
      end
    end
  end
  return owners
end

-- `qt`: through QuestTogether (QuestTogetherParty.lua).
function A:AskToShare(name, id, qt)
  local key = name .. "|" .. id
  if asked[key] then return end
  local this = { answered = false }
  asked[key] = this
  if qt then self:AskQuestTogether(name, id) else self:Whisper(name, "ASKSHARE", id) end
  self:Print("asking " .. name .. " to share \"" .. Title(id) .. "\"...")
  C_Timer.After(ANSWER, function()
    if asked[key] ~= this or this.answered then return end
    asked[key] = nil
    self:Print("no answer from " .. name .. ": they need " .. (qt and "QuestTogether 10 or "
      or "") .. "QuestTogetherApart 0.1-test.07 or newer.")
  end)
  -- They were asked but never answered: their question timed out.
  C_Timer.After(PROMPT + ANSWER, function() if asked[key] == this then asked[key] = nil end end)
end

local REPLIES = {
  asking = "{name} has been asked.",
  shared = "{name} shared \"{quest}\". If no quest window opens, you may be too far away or not eligible.",
  declined = "{name} declined to share \"{quest}\".",
  expired = "{name} didn't answer in time.",
  never = "{name} doesn't take requests to share quests.",
  missing = "{name} doesn't have \"{quest}\" any more.",
  unshareable = "\"{quest}\" can't be shared.",
  busy = "{name} already has a request open. Try again in a moment.",
  unavailable = "{name} can't share \"{quest}\" right now.",
}
-- An answer from either addon.
function A:ShareAnswered(name, id, result)
  local key = name .. "|" .. tostring(id)
  if not asked[key] or not REPLIES[result] then return end
  -- After "asking" the real answer follows.
  if result == "asking" then asked[key].answered = true else asked[key] = nil end
  local values = { name = name, quest = Title(id) }
  self:Print((REPLIES[result]:gsub("{(%a+)}", values)))
end
A.anyoneOps.SHAREREPLY = function(sender, f) A:ShareAnswered(sender, tonumber(f[4]), f[5]) end

local function Reply(sender, id, result) A:Whisper(sender, "SHAREREPLY", id, result) end

StaticPopupDialogs.QUESTTOGETHERAPART_SHARE = {
  text = "%s asks you to share \"%s\".\n\nThe game shares it with your whole party.",
  button1 = "Share",
  button2 = DECLINE,
  button3 = "Always",
  OnAccept = function(_, data) if data then Reply(data.sender, data.id, A:ShareQuest(data.id)) end end,
  OnAlt = function(_, data)
    if not data then return end
    A.db.share.request = "always"
    if A.ui then A.ui:Sync() end
    Reply(data.sender, data.id, A:ShareQuest(data.id))
  end,
  OnCancel = function(_, data) if data then Reply(data.sender, data.id, "declined") end end,
  timeout = PROMPT,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

local answeredAt = {} -- character -> when we last answered a request
A.anyoneOps.ASKSHARE = function(sender, f)
  local id = tonumber(f[4])
  if not id or not U.GroupUnit(sender) then return end
  if answeredAt[sender] and GetTime() - answeredAt[sender] < 1 then return end
  answeredAt[sender] = GetTime()
  local mode = Settings().request
  if mode == "never" then return Reply(sender, id, "never") end
  if (U.Try(C_QuestLog.GetLogIndexForQuestID, id) or 0) <= 0 then return Reply(sender, id, "missing") end
  if U.Try(C_QuestLog.IsPushableQuest, id) ~= true then return Reply(sender, id, "unshareable") end
  if mode == "always" then
    A:Print(sender .. " asked for \"" .. Title(id) .. "\": shared.")
    return Reply(sender, id, A:ShareQuest(id))
  end
  if StaticPopup_Visible("QUESTTOGETHERAPART_SHARE") then return Reply(sender, id, "busy") end
  StaticPopup_Show("QUESTTOGETHERAPART_SHARE", sender, Title(id), { sender = sender, id = id })
  Reply(sender, id, "asking")
end
