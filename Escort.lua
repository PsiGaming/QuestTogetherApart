-- QuestTogetherApart: getting ready for an escort (`escort` in our quest table: escorts and staged fights). One
-- player starts it for the whole party, and many of them need another quest turned in first: whoever hasn't done
-- that can't join and is left out. The escort window (db.escort, off by default) shows who's ready:
--   green   ready                                   yellow  finished the quest before it, not turned in
--   orange  still working on the quest before it    red     further back in the chain
--   grey    not known (no QuestTogetherApart, so no turned-in quests), or not concerned (done it already, too low a
--           level, another class or faction, hasn't begun the chain)
-- For party members without QuestTogetherApart the game itself is watched while they're nearby ("The others" below).
-- It appears only when you or a party member (with QuestTogetherApart) talks to a quest giver who offers one, for
-- quests you can still do yourself; having the quest before it in a log isn't enough. It goes when the quest is
-- started, or STALE seconds after the last change. It turns red for everyone while someone is at the giver and not
-- all are ready; nothing can stop the quest from being accepted. The x hides it for that quest until you talk
-- to its giver again yourself (a party member doing so doesn't bring it back) or the next login.
-- Its buttons are the game's own ready check (party leader only) and countdown (db.escort.countdown seconds;
-- right-click: another time, just this once).
-- Joining an escort a party member started: Sharing.lua (QUEST_ACCEPT_CONFIRM), its message below.

local _, A = ...
local U = A.U

local WIDTH = 270
A.COUNTDOWNS = { 3, 5, 10, 15, 30 } -- seconds to choose from
local STALE = 300 -- seconds the window stays without anything changing, once nobody is at the giver
local AT_GIVER = 120 -- seconds a party member counts as being at the quest giver
local COLOURS = { ready = { 0.4, 0.87, 0.4 }, turnin = { 1, 0.9, 0.3 }, working = { 1, 0.6, 0.2 },
  behind = { 1, 0.33, 0.3 }, unknown = { 0.6, 0.6, 0.6 }, out = { 0.6, 0.6, 0.6 } }
local HOLDS_UP = { turnin = 1, working = 2, behind = 3 } -- the higher, the longer the wait

local frame, current, currentAt, atGiver
local givers = {} -- party member -> { id, at }: the escort open at its giver for them
-- warned[quest]: the party chat line. "waiting" for our turn, "claimed" by us, "quiet" (someone else claimed it),
-- "said" (written, or seen).
local dismissed, warned, wasReady = {}, {}, {}

local function Settings() return A.db.escort end
local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
local function Title(id)
  local facts = A:QuestFacts(id)
  return A:QuestTitle(id) or (facts and facts.name) or ("Quest " .. id)
end

---------------------------------------------------------------------------
-- Who is ready
---------------------------------------------------------------------------

-- Is any class's or faction's version of quest `id` in `set`? Returns it.
local function Find(set, id)
  if not set then return nil end
  for _, v in ipairs(A:QuestVersions(id)) do if set[v] then return v end end
end

-- The others, without QuestTogetherApart: the game says which quests a nearby party member is on, not what they've turned
-- in. Someone seen on the quest before an escort who then isn't any more has turned it in (or dropped it: no telling).
local onQuest, handedIn = {}, {} -- party member -> { [quest] = looks since they were last on it }, { [quest] = true }
local LOOK, LOOKS = 2, 2 -- seconds between looks; looks without the quest before it counts as turned in
local function HasDone(m, id) return Find(m.done, id) or (not m.done and Find(handedIn[m.name], id)) end

local leads -- the quests right before an escort or staged fight
local function Leads()
  if leads then return leads end
  local d = A:QuestData()
  leads = {}
  for _, before in ipairs({ d.pre, d.any }) do
    for id, list in pairs(before) do
      if A:IsEscort(id) then for _, p in ipairs(list) do leads[p] = true end end
    end
  end
  return leads
end

local function Look()
  if not A.db or not (Settings().window or Settings().chat) or not IsInGroup() or IsInRaid() or not A:QuestData() then
    return
  end
  local present, changed = {}, false
  for i = 1, 4 do
    local unit = "party" .. i
    local name = UnitExists(unit) and U.Name(GetUnitName(unit, true))
    if name then present[name] = true end
    if name and not A.party[name] and UnitIsConnected(unit) and UnitIsVisible(unit) then
      onQuest[name], handedIn[name] = onQuest[name] or {}, handedIn[name] or {}
      local on, handed = onQuest[name], handedIn[name]
      for id in pairs(Leads()) do
        if U.Try(C_QuestLog.IsUnitOnQuest, unit, id) == true then
          if not on[id] then changed = true end
          on[id], handed[id] = 0, nil
        elseif on[id] then
          on[id] = on[id] + 1
          if on[id] >= LOOKS then on[id], handed[id], changed = nil, true, true end
        end
      end
    end
  end
  for name in pairs(onQuest) do if not present[name] then onQuest[name], handedIn[name] = nil, nil end end
  if changed then A:EscortSoon() end
end
A:On("PLAYER_LOGIN", function()
  if not A.off and A.db then C_Timer.NewTicker(LOOK, Look) end
end)

-- The quests right before `id` that `m` hasn't turned in ({} when they're past them all).
local function Missing(m, id)
  local d = A:QuestData()
  local missing = {}
  for _, p in ipairs(d.pre[id] or {}) do
    if not HasDone(m, p) then missing[#missing + 1] = p end
  end
  local any = d.any[id]
  if any then
    -- One of these is enough: the one they're on, else the first.
    local pick = any[1]
    for _, p in ipairs(any) do
      if HasDone(m, p) then pick = nil; break end
      if Find(m.log, p) then pick = p end
    end
    if pick then missing[#missing + 1] = pick end
  end
  return missing
end

-- How many quests `m` still has to turn in before `id`, and whether they've begun the chain at all.
local function Behind(m, id)
  local d, seen, count, begun = A:QuestData(), {}, 0, false
  local function Visit(q)
    for _, p in ipairs(Missing(m, q)) do
      if not seen[p] then
        seen[p] = true
        count = count + 1
        if Find(m.log, p) then begun = true else Visit(p) end
      end
    end
    for _, list in ipairs({ d.pre[q] or {}, d.any[q] or {} }) do
      for _, p in ipairs(list) do if Find(m.done, p) then begun = true end end
    end
  end
  Visit(id)
  return count, begun
end

-- Where `m` stands for escort `id`: a state (COLOURS), its text, and the quest they're held up by.
local function Standing(m, id)
  local d = A:QuestData()
  if not A:QuestOpenTo(id, m.who) then return "out", "can't take this quest" end
  if m.done and m.done[id] then return "out", "already done" end
  if m.log and m.log[id] then return "started", "" end
  local level = m.snapshot and m.snapshot.level
  if level and d.req[id] and level < d.req[id] then return "out", "too low (needs level " .. d.req[id] .. ")" end
  local missing = Missing(m, id)
  for _, p in ipairs(missing) do
    local v = Find(m.log, p)
    -- With several quests missing, one in their log only decides when it's the last.
    if v and (#missing == 1 or not m.done) then
      local q = m.log[v]
      if q.complete then return "turnin", "still needs to turn in", v end
      local done, need = 0, 0
      for _, o in ipairs(q.objectives or {}) do
        if o.required and o.required > 0 then
          done, need = done + math.min(o.current or 0, o.required), need + o.required
        end
      end
      return "working", "still working on it" .. (need > 0 and (", " .. done .. "/" .. need) or ""), v
    end
  end
  if not m.done then
    if #missing == 0 then return "ready", "ready" end
    for _, p in ipairs(missing) do
      if Find(onQuest[m.name], p) then return "turnin", "hasn't turned in yet", p end
    end
    return "unknown", "not known (no QTA)"
  end
  if #missing == 0 then return "ready", "ready" end
  local count, begun = Behind(m, id)
  if not begun and count > 1 then return "out", "hasn't begun this chain" end
  return "behind", count == 1 and "1 quest behind" or (count .. " quests behind"), missing[1]
end

-- Everyone's standing for escort `id`: { id, rows = { { name, class, state, text, quest } }, worst (what holds the
-- party up most, nil: nothing), unknown, started, matters (you can still do it, and so can someone else) }.
local function Assess(id, members)
  local r = { id = id, rows = {}, unknown = false, started = false, matters = false }
  local others, mine = false, false
  for _, m in ipairs(members) do
    local state, text, quest = "unknown", "not known (no QTA)", nil
    if m.snapshot or onQuest[m.name] then state, text, quest = Standing(m, id) end
    if state == "started" then r.started = true end
    if state ~= "out" then
      if m.kind == "me" then mine = true else others = true end
      if state == "unknown" then r.unknown = true end
      if HOLDS_UP[state] and (not r.worst or HOLDS_UP[state] > HOLDS_UP[r.worst]) then r.worst = state end
    end
    r.rows[#r.rows + 1] = { name = m.name, class = U.ClassOf(m.name, m.snapshot), state = state, text = text,
      quest = quest }
  end
  r.matters = mine and others
  return r
end

local function NeedsQuest(id)
  local d = A:QuestData()
  return A:IsEscort(id) and (d.pre[id] or d.any[id]) ~= nil
end

-- You and the party members who are online.
local function Party()
  local list = {}
  for _, m in ipairs(A:PartyMembers()) do
    local unit = m.kind == "party" and U.GroupUnit(m.name)
    if m.kind == "me" or (unit and UnitIsConnected(unit)) then list[#list + 1] = m end
  end
  return list
end

-- The escort to show: the one open at its giver, else the one shown already.
local function Choose(members)
  local function Try(id)
    if not id or dismissed[id] then return nil end
    local r = Assess(id, members)
    return r.matters and not r.started and r or nil
  end
  local r = Try(atGiver)
  if r then r.giver = U.MyName(); return r end
  for name, g in pairs(givers) do
    r = GetTime() - g.at < AT_GIVER and U.GroupUnit(name) and Try(g.id)
    if r then r.giver = name; return r end
  end
  return current and GetTime() - currentAt < STALE and Try(current) or nil
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function CanReadyCheck() return IsInGroup() and UnitIsGroupLeader("player") == true end

local function Frame()
  if frame then return frame end
  local ui = A.ui
  frame = CreateFrame("Frame", nil, UIParent)
  frame:SetSize(WIDTH, 100)
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint(1)
    Settings().point = { point, relativePoint, x, y }
  end)
  local p = Settings().point
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else frame:SetPoint("CENTER", UIParent, "CENTER", -280, 0) end
  local back = ui:Solid(frame, "BACKGROUND", "window")
  back:SetAllPoints()
  frame.edges = {}
  for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
      { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil } }) do
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetPoint(side[1])
    t:SetPoint(side[2])
    if side[3] then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
    frame.edges[#frame.edges + 1] = t
  end
  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 10, -8)
  frame.title:SetWidth(WIDTH - 34)
  frame.title:SetJustifyH("LEFT")
  frame.need = ui:Text(frame, "GameFontHighlightSmall", "muted")
  frame.need:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
  frame.need:SetWidth(WIDTH - 20)
  frame.need:SetJustifyH("LEFT")
  frame.rows = {}
  frame.note = ui:Text(frame, "GameFontHighlightSmall", "body")
  frame.note:SetWidth(WIDTH - 20)
  frame.note:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, frame)
  close:SetSize(14, 14)
  close:SetPoint("TOPRIGHT", -4, -4)
  close.text = close:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  close.text:SetPoint("CENTER")
  close.text:SetText("x")
  close:SetScript("OnClick", function()
    if frame.id then dismissed[frame.id] = true end
    current, frame.example = nil, nil
    frame:Hide()
    A:UpdateEscortWindow()
  end)
  frame.close = close
  local function Button(text, tip, onClick)
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize((WIDTH - 28) / 2, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    -- Tooltips on a disabled button too: why it's disabled.
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  frame.check = Button("Ready check", "The game's ready check. Only the party leader can start one.",
    function() U.Try(C_PartyInfo.DoReadyCheck) end)
  frame.check:SetPoint("BOTTOMLEFT", 10, 10)
  local function Countdown(seconds)
    if U.Try(C_PartyInfo.DoCountdown, seconds) == false then A:Print("the game didn't start the countdown.") end
  end
  frame.countdown = Button("Countdown", "A countdown on everyone's screen. Right-click: another time, just this once.",
    function(self, mouse)
      if mouse ~= "RightButton" then return Countdown(Settings().countdown) end
      MenuUtil.CreateContextMenu(self, function(_, root)
        root:CreateTitle("Countdown")
        for _, seconds in ipairs(A.COUNTDOWNS) do
          root:CreateButton(seconds .. " seconds", function() Countdown(seconds) end)
        end
      end)
    end)
  frame.countdown:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  frame.countdown:SetPoint("BOTTOMRIGHT", -10, 10)
  frame:Hide()
  return frame
end

local function Row(n)
  local row = frame.rows[n]
  if not row then
    row = { name = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"),
      text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") }
    row.name:SetWidth(84)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.text:SetPoint("TOPLEFT", row.name, "TOPRIGHT", 4, 0)
    row.text:SetWidth(WIDTH - 20 - 88)
    row.text:SetJustifyH("LEFT")
    frame.rows[n] = row
  end
  return row
end

-- Draws an assessment (Assess, or the options page's example, which brings its own `title` and `needs`).
local function Draw(r)
  local f = Frame()
  f.id = r.id
  local title = r.title or Title(r.id)
  local colour = COLOURS[r.worst or (r.unknown and "unknown") or "ready"]
  if r.giver and r.worst then
    colour = COLOURS.behind
    f.title:SetText("Wait! Not everyone is ready: " .. title)
  elseif r.worst or r.unknown then
    f.title:SetText("Get ready together: " .. title)
  else
    f.title:SetText("Everyone is ready: " .. title)
  end
  f.title:SetTextColor(colour[1], colour[2], colour[3])
  f.need:SetText(r.needs)
  for _, t in ipairs(f.edges) do t:SetColorTexture(colour[1], colour[2], colour[3], 1) end
  local y = 8 + (f.title:GetStringHeight() or 12) + 4 + (f.need:GetStringHeight() or 12) + 8
  for n, item in ipairs(r.rows) do
    local row, c = Row(n), COLOURS[item.state] or COLOURS.out
    row.name:SetPoint("TOPLEFT", 10, -y)
    row.name:SetText(U.ClassName(item.name, item.class))
    row.text:SetText(item.text)
    row.text:SetTextColor(c[1], c[2], c[3])
    row.name:Show()
    row.text:Show()
    y = y + math.max(12, row.text:GetStringHeight() or 12) + 3
  end
  for n = #r.rows + 1, #f.rows do f.rows[n].name:Hide(); f.rows[n].text:Hide() end
  f.note:SetText(r.note or "")
  if r.note then
    f.note:SetPoint("TOPLEFT", 10, -y - 4)
    y = y + 4 + (f.note:GetStringHeight() or 12)
  end
  f.check:SetEnabled(CanReadyCheck())
  f.countdown:SetText("Countdown " .. Settings().countdown)
  f:SetHeight(y + 8 + 22 + 10)
  f:Show()
end

-- "Turn in first: A Shred of Hope (to Marshal Windsor, Blackrock Depths)".
local function NeedsText(id)
  local d, parts = A:QuestData(), {}
  local function Quest(p)
    local place = A:QuestEnd(p)
    local where = place and place.giver and ("to " .. place.giver .. (place.zone and ", " .. place.zone or ""))
    return "\"" .. Title(p) .. "\"" .. (where and " (" .. where .. ")" or "")
  end
  for _, p in ipairs(d.pre[id] or {}) do parts[#parts + 1] = Quest(p) end
  if d.any[id] then
    local any = {}
    for _, p in ipairs(d.any[id]) do any[#any + 1] = "\"" .. Title(p) .. "\"" end
    parts[#parts + 1] = table.concat(any, " or ")
  end
  return "Everyone must turn in first: " .. table.concat(parts, " and ")
end

-- Would Questie accept escort `id` from the quest giver itself, starting it at once? It leaves out the ones on its own
-- list (a Questie internal: not found, it's taken to accept).
local function QuestieAccepts(id)
  if not A:QuestieAutoAccept() then return false end
  local loader = rawget(_G, "QuestieLoader")
  local list = type(loader) == "table" and type(loader._modules) == "table" and loader._modules.AutoQuesting
  for _, key in ipairs({ "private", "disallowedQuests", "accept" }) do list = type(list) == "table" and list[key] end
  return not (type(list) == "table" and list[id])
end

---------------------------------------------------------------------------
-- Party chat, for those without QuestTogetherApart
---------------------------------------------------------------------------

-- One line per escort for the whole party. Everyone with QuestTogetherApart who has this on takes their turn, the
-- party leader first, then in the order of their names, TURN seconds apart; whoever's turn comes first claims it (ESCORTSAY: the quest ID) and the
-- others keep quiet. Someone who already saw the line answers a claim with ESCORTSAID (after a reload, the claimant
-- wouldn't know).
local TURN, CLAIM = 3, 1.5

-- Does `a` go before `b`? Everyone's client has to agree.
local function GoesFirst(a, b)
  local function Leads(name) return UnitIsGroupLeader(name == U.MyName() and "player" or U.GroupUnit(name) or "none") end
  local leadsA, leadsB = Leads(a) == true, Leads(b) == true
  if leadsA ~= leadsB then return leadsA end
  return a < b
end

-- Our place among the party members with QuestTogetherApart (0: first).
local function Turn()
  local me, before = U.MyName(), 0
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = "party" .. i
    local name = UnitExists(unit) and UnitIsConnected(unit) and U.Name(GetUnitName(unit, true))
    if name and GoesFirst(name, me) and (A.party[name] or (A.peers[name] and A.peers[name].kind == "qta")) then before = before + 1 end
  end
  return before
end

-- Only while someone is at the quest giver and not everyone is ready.
local function WarnParty(r)
  if not Settings().chat or warned[r.id] or not r.giver or not (r.worst or r.unknown)
    or not A:SomeoneWithoutQTA() then return end
  warned[r.id] = "waiting"
  C_Timer.After(1 + Turn() * TURN, function()
    if warned[r.id] ~= "waiting" then return end
    warned[r.id] = "claimed"
    A:SendGroup("ESCORTSAY", r.id)
    C_Timer.After(CLAIM, function()
      if warned[r.id] ~= "claimed" then return end
      -- As things are now.
      local now = Assess(r.id, Party())
      if now.started or not (now.worst or now.unknown) or not A:SomeoneWithoutQTA() then warned[r.id] = nil; return end
      warned[r.id] = "said"
      local names = {}
      for _, row in ipairs(now.rows) do
        if HOLDS_UP[row.state] then names[#names + 1] = row.name:match("^(%S+)") end
      end
      A:SayInParty("Hold on before starting " .. Title(r.id) .. ": " .. (#names > 0 and
        (table.concat(names, ", ") .. (#names == 1 and " isn't" or " aren't") .. " ready yet. ") or "")
        .. NeedsText(r.id))
    end)
  end)
end

A.partyOps.ESCORTSAY = function(sender, f)
  local id = tonumber(f[4])
  if not id then return end
  if warned[id] == "said" then A:SendGroup("ESCORTSAID", id); return end
  -- Two at once: the first in line goes ahead.
  if warned[id] == "claimed" and GoesFirst(U.MyName(), sender) then return end
  -- Giving way isn't having seen the line: without one, our turn comes again.
  warned[id] = "quiet"
  C_Timer.After(30, function() if warned[id] == "quiet" then warned[id] = nil end end)
end
A.partyOps.ESCORTSAID = function(_, f)
  local id = tonumber(f[4])
  if id then warned[id] = "said" end
end

-- Someone's "[QTA] Hold on before starting <title>" in party chat (Announce.lua).
function A:OnPartyLine(text)
  local title = text:match("Hold on before starting (.-): ")
  if not title or not self:QuestData() then return end
  for id in pairs(self:QuestData().together) do
    if Title(id) == title then warned[id] = "said" end
  end
end

---------------------------------------------------------------------------
-- Keeping it current
---------------------------------------------------------------------------

function A:UpdateEscortWindow()
  if not self.db or self.off or not self.ui then return end
  if frame and frame.example then return end
  local r
  if (Settings().window or Settings().chat) and IsInGroup() and not IsInRaid() and self:QuestData() then
    r = Choose(Party())
  end
  if r then WarnParty(r) end
  if not r or not Settings().window then
    current = nil
    if frame then frame:Hide() end
    return
  end
  if current ~= r.id then current, currentAt = r.id, GetTime() end
  local state = (r.worst or (r.unknown and "unknown") or "ready")
  if wasReady[r.id] ~= state then
    currentAt = GetTime()
    -- Only when it becomes true while you watch.
    if state == "ready" and wasReady[r.id] and Settings().sound and SOUNDKIT and SOUNDKIT.READY_CHECK then
      PlaySound(SOUNDKIT.READY_CHECK)
    end
    wasReady[r.id] = state
  end
  r.needs = NeedsText(r.id)
  if r.giver and r.giver ~= U.MyName() then
    r.note = (r.giver:match("^(%S+)")) .. " is at the quest giver now."
  elseif QuestieAccepts(r.id) then
    r.note = "Questie's auto-accept is on: it may start this quest as soon as you talk to the quest giver."
  end
  Draw(r)
end

local timer
function A:EscortSoon()
  if timer then return end
  timer = C_Timer.NewTimer(0.5, function()
    timer = nil
    local ok, err = pcall(A.UpdateEscortWindow, A)
    if not ok then A:Debug("error", { where = "escort window", message = tostring(err) }) end
  end)
end

A:On("GROUP_ROSTER_UPDATE", function() if A.db then A:EscortSoon() end end)

-- At the quest giver: the stop sign, at once, here and for the party (ESCORT: the quest ID, or 0 when we walked
-- away). Already when the giver only lists the quest, so there's time before its text is even open.
local leaving
local function AtGiver(id)
  if leaving then leaving:Cancel(); leaving = nil end
  if atGiver == id then return end
  atGiver = id
  -- A new visit of ours: shown again after the x.
  if id then dismissed[id] = nil end
  A:SendGroup("ESCORT", id or 0)
  A:UpdateEscortWindow()
end
-- The list closes when a quest is picked from it, just before the quest's text opens: not walking away.
local function Leave()
  if not atGiver or leaving then return end
  leaving = C_Timer.NewTimer(0.5, function() leaving = nil; AtGiver(nil) end)
end

-- The first escort among the quests a giver offers.
local function Offered(ids)
  if not A.db or A.off or not IsInGroup() or IsInRaid() or not A:QuestData() then return end
  for _, id in ipairs(ids) do
    if id and id ~= 0 and NeedsQuest(id) then return AtGiver(id) end
  end
end
A:On("GOSSIP_SHOW", function()
  local ids = {}
  for _, q in ipairs(U.Try(C_GossipInfo.GetAvailableQuests) or {}) do ids[#ids + 1] = q.questID end
  Offered(ids)
end)
A:On("QUEST_GREETING", function()
  local ids = {}
  for i = 1, GetNumAvailableQuests() or 0 do ids[#ids + 1] = select(5, GetAvailableQuestInfo(i)) end
  Offered(ids)
end)
A:On("QUEST_DETAIL", function()
  if not UnitIsPlayer("questnpc") then Offered({ GetQuestID() }) end
end)
A:On("GOSSIP_CLOSED", Leave)
A:On("QUEST_FINISHED", Leave)

A.partyOps.ESCORT = function(sender, f)
  local id = tonumber(f[4])
  if not id then return end
  -- Earlier versions also send quests that aren't escorts.
  givers[sender] = A:IsEscort(id) and { id = id, at = GetTime() } or nil
  A:UpdateEscortWindow()
end

---------------------------------------------------------------------------
-- An escort someone else started (Sharing.lua)
---------------------------------------------------------------------------

-- Big text in the upper middle of the screen for BANNER seconds. Our own frame: Forever's RaidNotice_AddMessage is only
-- there while a setting for deprecated functions is on.
local BANNER = 8
local banner
local function ShowBanner(heading, detail)
  if not banner then
    banner = CreateFrame("Frame", nil, UIParent)
    banner:SetSize(700, 70)
    banner:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
    banner:SetFrameStrata("HIGH")
    banner.heading = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    banner.heading:SetPoint("TOP")
    banner.heading:SetTextColor(1, 0.5, 0.25)
    banner.detail = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    banner.detail:SetPoint("TOP", banner.heading, "BOTTOM", 0, -6)
  end
  banner.heading:SetText(heading)
  banner.detail:SetText(detail)
  banner:Show()
  if banner.timer then banner.timer:Cancel() end
  banner.timer = C_Timer.NewTimer(BANNER, function() banner:Hide() end)
end

-- Told loudly: the banner, a sound, and a chat line that stays. Only called once the quest is in our log.
function A:EscortJoined(name, title, id)
  local who = name:match("^(%S+)") or name
  local kind = self:IsFight(id) and "FIGHT" or self:IsEscort(id) and "ESCORT" or "QUEST"
  local detail = "QTA accepted it for you (" .. who .. " started it)"
  ShowBanner(kind .. " STARTED: " .. title, detail)
  if SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
  self:Print("|cffff8040" .. kind .. " STARTED: " .. title .. "|r. " .. detail .. "; it's in your quest log.")
end

---------------------------------------------------------------------------
-- The options page's example
---------------------------------------------------------------------------

function A:ShowEscortExample()
  if frame and frame.example then
    frame.example = nil
    frame:Hide()
    self:EscortSoon()
    return
  end
  Draw({ title = "Jail Break!", needs = "Everyone must turn in first: \"A Shred of Hope\" (to Marshal Windsor, "
    .. "Blackrock Depths)", worst = "behind", rows = {
      { name = "Cersei", class = "PALADIN", state = "ready", text = "ready" },
      { name = "Daenerys", class = "MAGE", state = "turnin", text = "still needs to turn in" },
      { name = "Eddard", class = "WARRIOR", state = "working", text = "still working on it, 3/8" },
      { name = "Gendry", class = "HUNTER", state = "behind", text = "2 quests behind" },
      { name = "Hodor", class = "DRUID", state = "unknown", text = "not known (no QTA)" } },
    note = "This is an example. Drag it where you want it; press the button again to close it." })
  frame.example = true
end
