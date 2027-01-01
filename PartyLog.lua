-- QuestTogetherApart: the party quest log. Columns: you, your party members, and the friends' characters and your
-- own alts you chose to show (db.loaded). Two views:
--   Quests    every quest in anyone's log shown, by zone, with each person's state (the window's Legend lists them):
--             progress (3/8), Have, Completed (in their log, objectives finished), Turned in, "—" (neither), or "?"
--             (not in their log, turned-in quests not known)
--   Catch up  pick who catches up to whom: the quests in their log that aren't in yours, then the quests they have
--             turned in that you haven't, lowest level first (titles asked from the game all at once)
-- It never shifts while you read it: new data is drawn once per completed snapshot (a friend's sync, a party
-- member's update, your own quest changes), never per message, and nothing shows as "loading".

local _, A = ...
local U = A.U

local ROW, QUEST_WIDTH, CELL_WIDTH, MAX_ROWS = 18, 280, 96, 400
local window, scroll, content, header, tabs, view = nil, nil, nil, nil, {}, "quests"
local rows, headerCells = {}, {}
local catchWho, catchTo

---------------------------------------------------------------------------
-- Who is shown
---------------------------------------------------------------------------

local function Short(name)
  return (name or "?"):match("^(%S+)") or name
end

-- A member's first name in their class colour.
local function Who(m) return U.ClassName(m.name, U.ClassOf(m.name, m.snapshot)) end

local function FriendCharacter(name)
  for _, person in pairs(A.db.people) do
    if person.characters[name] then return person.characters[name], person end
  end
end

-- A party member's quests from the best source: QuestTogetherApart (live, else a paired friend's saved data),
-- QuestTogether (not read yet), Questie (live, else a kept character's saved data). Returns the snapshot (nil when
-- there's none) and a note naming where the quests come from (a QuestTogether user whose quests come from Questie
-- is labelled Questie; the addons they run are in the party log column's tooltip). `own`: your own snapshot.
function A:PartySource(name, own)
  local snapshot, note = self.party[name], nil
  if not snapshot then
    local stored = FriendCharacter(name)
    if stored then snapshot, note = stored, self:SnapshotAge(stored) end
  end
  if not snapshot then
    snapshot = self:QuestieSnapshot(name, own)
    if snapshot then note = snapshot.savedAt and ("Questie, " .. self:Age(snapshot.savedAt)) or "Questie" end
  end
  if not snapshot then
    local peer = self.peers[name]
    note = peer and peer.kind == "questtogether" and "QuestTogether"
      or peer and peer.kind == "fork" and "old version"
      or peer and peer.kind == "newer" and "newer version" or "no addon"
  end
  return snapshot, note
end

local function Members()
  local list, shown = {}, {}
  local function Add(m)
    if shown[m.name] then return end
    shown[m.name] = true
    list[#list + 1] = m
  end
  local me = U.MyName()
  Add({ name = me, kind = "me", snapshot = A.db.mine[me] or A:ReadSnapshot(), note = "you" })
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local name = U.Name(GetUnitName((raid and "raid" or "party") .. i, true))
    if name and name ~= me then
      local snapshot, note = A:PartySource(name, list[1].snapshot)
      Add({ name = name, kind = "party", snapshot = snapshot, note = note })
    end
  end
  local loaded = {}
  for name in pairs(A.db.loaded) do loaded[#loaded + 1] = name end
  table.sort(loaded)
  for _, name in ipairs(loaded) do
    local friend = FriendCharacter(name)
    local alt = A.db.mine[name]
    if friend then Add({ name = name, kind = "friend", snapshot = friend, note = A:SnapshotAge(friend) })
    elseif alt then Add({ name = name, kind = "alt", snapshot = alt, note = "your alt, " .. A:Age(alt.syncedAt) })
    elseif A.db.kept[name] then
      local kept = A:QuestieSnapshot(name, list[1].snapshot)
      if kept then Add({ name = name, kind = "kept", snapshot = kept, note = "Questie, " .. A:Age(kept.savedAt) }) end
    end
  end
  for _, m in ipairs(list) do
    m.who = A:WhoOf(m.name, m.snapshot)
    if m.snapshot then
      m.log = {}
      for _, q in ipairs(m.snapshot.quests or {}) do m.log[q.id] = q end
      m.done = m.snapshot.completed and U.IDSet(m.snapshot.completed) or nil
    end
  end
  return list
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function Row(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, content)
  row:SetHeight(ROW)
  row.back = row:CreateTexture(nil, "BACKGROUND")
  row.back:SetAllPoints()
  row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.title:SetPoint("LEFT", 6, 0)
  row.title:SetWidth(QUEST_WIDTH - 10)
  row.title:SetJustifyH("LEFT")
  row.title:SetWordWrap(false)
  row.cells = {}
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", function(self, mouse)
    if self.section and mouse ~= "RightButton" then
      -- A section header or a chain: fold or unfold it (saved).
      A.db.collapsed[self.section] = not self.folded
      A:RenderPartyLog()
    elseif mouse == "RightButton" and view == "catchup" then
      A.CatchUpRowMenu(self)
    elseif mouse == "RightButton" then
      A.QuestRowMenu(self)
    end
  end)
  row:SetScript("OnEnter", function(self)
    local q = self.quest
    if q then A:ShowQuestTip(self, q.id, q.members, q.title, q.extra, window); return end
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for n, line in ipairs(self.tip) do
      if n == 1 then GameTooltip:AddLine(line, 1, 1, 1) else GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  rows[i] = row
  return row
end

local function Cell(row, c)
  local cell = row.cells[c]
  if cell then return cell end
  cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cell:SetWidth(CELL_WIDTH - 6)
  cell:SetJustifyH("CENTER")
  cell:SetWordWrap(false)
  cell:SetPoint("LEFT", QUEST_WIDTH + (c - 1) * CELL_WIDTH, 0)
  row.cells[c] = cell
  return cell
end

local function Paint(fs, color)
  fs:SetTextColor(color[1], color[2], color[3])
end
local PICK = { 1, 0.82, 0 } -- the game's gold: Catch up's picked quest

-- A quest that's part of a chain gets the chain icon after its title (our own texture, Media/ChainLink).
local CHAIN_ICON = " |TInterface\\AddOns\\QuestTogetherApart\\Media\\ChainLink:12:12|t"
local function QuestLabel(id, title, level)
  local facts = A:QuestFacts(id)
  level = level or A:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or nil
  local chain = A:ChainsAvailable() and A:QuestChain(id)
  return (level and ("[" .. level .. "] ") or "") .. (title or A:QuestTitle(id) or (facts and facts.name)
    or ("Quest " .. id)) .. (chain and CHAIN_ICON or "")
end

-- One person's state for a quest: text, status key, tooltip line. Their focused quest gets a dot (Focus.lua).
local FOCUS_DOT = A.FOCUS_DOT
-- The states BaseState shows, for the window's Legend: status key (its colour), text, meaning.
A.STATE_LEGEND = {
  { "have", "3/8", "Objectives done / needed" },
  { "have", "Have", "In log, nothing to count" },
  { "ready", "Completed", "Ready to turn in" },
  { "done", "Turned in", "Handed in" },
  { "missing", "—", "Not picked up" },
  { "unknown", "?", "Not in log, turned-in not known" },
  { "unknown", "Other class", "Not for their class" },
  { "unknown", "Other faction", "Not for their faction" },
}
local BaseState
-- On their own version of the quest (another class's or faction's version of the same step, Chains.lua).
local function State(m, id)
  if not m.snapshot then return "", "unknown" end
  local version, why = A:VersionFor(id, m.who, m.log, m.done)
  if not version then return why == "faction" and "Other faction" or "Other class", "unknown" end
  local text, status = BaseState(m, version)
  if (m.kind == "me" or m.kind == "party") and A:FocusOf(m.name) == version then
    return A:FocusDot(U.ClassOf(m.name, m.snapshot)) .. text, status
  end
  return text, status
end
BaseState = function(m, id)
  if not m.snapshot then return "", "unknown" end
  local q = m.log and m.log[id]
  if q then
    if q.complete then return "Completed", "ready" end
    local done, total = 0, 0
    for _, o in ipairs(q.objectives or {}) do
      if o.required and o.required > 0 then done, total = done + math.min(o.current or 0, o.required), total + o.required end
    end
    return total > 0 and (done .. "/" .. total) or "Have", "have"
  end
  if m.done then
    if m.done[id] then return "Turned in", "done" end
    return "—", "missing"
  end
  return "?", "unknown"
end

local function Line(i, y, text, color, back)
  local row = Row(i)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", 0, y)
  row:SetPoint("RIGHT", content, "RIGHT")
  -- Catch up has no person columns: its lines use the whole width.
  row.title:SetWidth(view == "catchup" and math.max(QUEST_WIDTH, (content:GetWidth() or QUEST_WIDTH) - 16)
    or QUEST_WIDTH - 10)
  row.title:SetText(text)
  Paint(row.title, color)
  row.back:SetColorTexture(back[1], back[2], back[3], back[4] or 1)
  for _, cell in pairs(row.cells) do cell:SetText("") end
  row.tip, row.questID, row.questTitle, row.section, row.quest = nil, nil, nil, nil, nil
  row:Show()
  return row
end

-- A line that folds (click it): a + or − in front, the state saved in db.collapsed[key] (true / false; unset:
-- `defaultFolded`). Returns the row and whether it's folded.
local PLUS = "|TInterface\\Buttons\\UI-PlusButton-Up:14:14|t "
local MINUS = "|TInterface\\Buttons\\UI-MinusButton-Up:14:14|t "
local function Section(i, y, key, text, defaultFolded, color, back)
  local saved = A.db.collapsed[key]
  local folded
  if saved == nil then folded = defaultFolded == true else folded = saved == true end
  local row = Line(i, y, (folded and PLUS or MINUS) .. text, color or A.ui:Color("heading"), back or A.ui:Color("header"))
  row.section, row.folded = key, folded
  row.tip = { text, folded and "Click to unfold." or "Click to fold." }
  return row, folded
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------

local function DrawHeader(members)
  for c, m in ipairs(members) do
    local cell = headerCells[c]
    if not cell then
      cell = CreateFrame("Button", nil, header)
      cell:SetSize(CELL_WIDTH, 34)
      cell:SetPoint("TOPLEFT", QUEST_WIDTH + (c - 1) * CELL_WIDTH, 0)
      cell.name = cell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      cell.name:SetPoint("TOP", 0, -4)
      cell.name:SetWidth(CELL_WIDTH - 6)
      cell.note = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      cell.note:SetPoint("TOP", cell.name, "BOTTOM", 0, -2)
      cell.note:SetWidth(CELL_WIDTH - 6)
      cell.note:SetWordWrap(false)
      cell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.full or "", 1, 1, 1)
        if self.detail then GameTooltip:AddLine(self.detail, 0.85, 0.85, 0.85, true) end
        GameTooltip:Show()
      end)
      cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
      -- Right-click: keep (or stop keeping) the quests of someone without QuestTogetherApart.
      cell:RegisterForClicks("RightButtonUp")
      cell:SetScript("OnClick", function(self)
        local m = self.member
        if not m or m.kind == "me" or m.kind == "alt" or m.kind == "friend" then return end
        if not A.db.kept[m.name] and A:RunsQTA(m.name) then return end
        MenuUtil.CreateContextMenu(self, function(_, root)
          root:CreateTitle(m.name)
          if A.db.kept[m.name] then
            root:CreateButton("Stop keeping their quests", function() A:KeepCharacter(m.name, false) end)
          else
            root:CreateButton("Keep their quests (QuestTogether / Questie)", function() A:KeepCharacter(m.name, true) end)
          end
        end)
      end)
      headerCells[c] = cell
    end
    cell.name:SetText(Short(m.name))
    local class = U.ClassOf(m.name, m.snapshot)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then cell.name:SetTextColor(color.r, color.g, color.b) else Paint(cell.name, A.ui:Color("heading")) end
    cell.note:SetText(m.note or "")
    cell.full = U.ClassName(m.name, class, m.name)
    local s = m.snapshot
    cell.detail = s and string.format("Level %s. %s quests in the log, %s completed.", tostring(s.level or "?"),
      #(s.quests or {}), s.completedCount and tostring(s.completedCount) or "unknown number of") or m.note
    if s and s.source == "questie" then
      local qt = A.peers[m.name] and A.peers[m.name].kind == "questtogether"
      cell.detail = cell.detail .. " Quests from Questie" .. (qt and " (QuestTogether's aren't read yet)" or "")
        .. ": only those with objectives"
        .. (A.db.kept[m.name] and ", saved while you're grouped." or ", while in your group.")
    end
    local carried = A:CarriedText(s)
    if carried then cell.detail = cell.detail .. "\n" .. carried end
    local addons = m.kind ~= "me" and A:AddonsText(m.name)
    if addons then cell.detail = (cell.detail or "") .. "\nRuns: " .. addons .. "." end
    -- Without QuestTogetherApart: say outright whether their QuestTogether was detected, and when we last heard it
    -- (their profile: this session, or saved for kept characters).
    if (m.kind == "party" or m.kind == "kept") and not A:RunsQTA(m.name) then
      local p = A:Profile(m.name)
      local qt = p and p.qt
      cell.detail = (cell.detail or "") .. "\nQuestTogether: " .. (qt and ("detected" .. (qt.version
        and (" (" .. qt.version .. ")") or "") .. ", last heard " .. U.Ago(qt.at)) or "not detected") .. "."
    end
    if m.kind == "party" and not A:RunsQTA(m.name) then
      cell.detail = (cell.detail or "") .. "\nRight-click: " .. (A.db.kept[m.name] and "stop keeping their quests."
        or "keep their quests when they leave.")
    end
    cell.member = m
    cell:Show()
  end
  for c = #members + 1, #headerCells do headerCells[c]:Hide() end
end

local function DrawQuests(members)
  -- One row per quest, or per step that has versions for other classes or factions (Chains.lua): the first version
  -- seen (yours first) gives the row its title and zone; each column shows that person's own version.
  local zones, byZone, placed = {}, {}, {}
  for _, m in ipairs(members) do
    for _, q in ipairs(m.snapshot and m.snapshot.quests or {}) do
      local key = A:QuestVersions(q.id)[1]
      if not placed[key] then
        placed[key] = true
        local zone = q.zone or "Other"
        if not byZone[zone] then byZone[zone] = {}; zones[#zones + 1] = zone end
        table.insert(byZone[zone], q)
      end
    end
  end
  table.sort(zones)
  local i, y = 0, 0
  local ui = A.ui
  for _, zone in ipairs(zones) do
    local list = byZone[zone]
    table.sort(list, function(a, b)
      if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
      return (a.title or "") < (b.title or "")
    end)
    i = i + 1
    local _, folded = Section(i, y, "zone:" .. zone, string.format("%s (%d)", zone, #list))
    y = y - ROW
    for n, q in ipairs(folded and {} or list) do
      if i >= MAX_ROWS then break end
      i = i + 1
      local row = Line(i, y, QuestLabel(q.id, q.title, q.level), ui:Color("body"), n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
      for c, m in ipairs(members) do
        local text, status = State(m, q.id)
        local cell = Cell(row, c)
        cell:SetText(text)
        Paint(cell, ui:Status(status))
      end
      -- The same tooltip as on the game's quest logs (Tooltips.lua), for these columns.
      row.quest = { id = q.id, members = members, title = q.title,
        extra = #A:ShareOwners(q.id, members) > 0 and { "Right-click: ask for it to be shared." } or nil }
      y = y - ROW
    end
  end
  if i == 0 then
    i = 1
    Line(i, y, "No quests to show. Party members with QuestTogetherApart or Questie, and friends' characters you "
      .. "choose under \"Show\", appear here.", ui:Color("muted"), { 0, 0, 0, 0 })
    y = y - ROW
  end
  return i, y
end

-- Who catches up to whom, from the party quest log's columns: the ones picked in the Catch up view, else you and
-- the first other column with data.
function A:CatchUpPair(members)
  local function Find(name)
    for _, m in ipairs(members) do if m.name == name then return m end end
  end
  local who = Find(catchWho) or members[1]
  local to = Find(catchTo)
  if not to or to == who then
    for _, m in ipairs(members) do if m ~= who and m.snapshot then to = m; break end end
  end
  catchWho, catchTo = who and who.name, to and to.name
  return who, to
end
function A:PartyMembers() return Members() end

-- The quest picked to catch up on for `who` (right-click menu in Catch up), per catching-up character. Once they've
-- turned it in: in a chain, the next part of it they haven't turned in becomes the pick (their own version of the
-- chain); otherwise, or after the chain's last part, the pick is done with.
function A:CatchUpPick(who)
  local s = self.db.catchup
  s.picks = s.picks or {}
  local pick = who and s.picks[who.name]
  if pick and who.kind == "me" and who.done and who.done[pick] then
    local chain = self:ChainsAvailable() and self:QuestChain(pick, who.who) or nil
    local nextPart
    for n = (chain and chain.index[pick] or math.huge) + 1, chain and #chain.parts or 0 do
      if not self:ChainPart(chain, n, who.done) then nextPart = chain.parts[n]; break end
    end
    s.picks[who.name], pick = nextPart, nextPart
  end
  return pick
end

-- The checkbox and opacity slider for the catch-up window (CatchWindow.lua), beside the pinned pick.
local pinControls
local function PinControls()
  if pinControls then return pinControls end
  local ui = A.ui
  local settings = A:CatchWindowSettings()
  local c = CreateFrame("Frame", nil, content)
  c:SetSize(250, ROW)
  local check = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
  check:SetSize(18, 18)
  check:SetPoint("LEFT", 0, 0)
  check:SetScript("OnClick", function(self)
    settings.shown = self:GetChecked() and true or false
    A:UpdateCatchWindow()
  end)
  local label = ui:Text(c, "GameFontHighlightSmall", "body")
  label:SetPoint("LEFT", check, "RIGHT", 0, 0)
  label:SetText("Window")
  local opacity = ui:Text(c, "GameFontHighlightSmall", "muted")
  opacity:SetPoint("LEFT", label, "RIGHT", 10, 0)
  opacity:SetText("Opacity")
  local slider = CreateFrame("Frame", nil, c, "MinimalSliderWithSteppersTemplate")
  slider:SetSize(120, 16)
  slider:SetPoint("LEFT", opacity, "RIGHT", 6, 0)
  slider:Init(settings.opacity, 0.2, 1, 16, {})
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, v)
    settings.opacity = v
    A:UpdateCatchWindow()
  end, slider)
  c.check, c.slider = check, slider
  pinControls = c
  return c
end

local pendingTitles = false
local function DrawCatchUp(members)
  local ui = A.ui
  local who, to = A:CatchUpPair(members)
  window.catchLabel:SetText(to and (Who(who) .. " catching up to " .. Who(to)) or "")
  local i, y = 0, 0
  local function Text(text, color, back)
    i = i + 1
    Line(i, y, text, color, back or { 0, 0, 0, 0 })
    y = y - ROW
  end
  if not to then
    Text("Nobody to compare with: show a friend's character under \"Show\", or group up with someone who has "
      .. "QuestTogetherApart.", ui:Color("muted"))
    return i, y
  end
  local s = A.db.catchup
  local race = who.kind == "me" and select(3, UnitRace("player")) or nil
  local minLevel = math.max(s.minLevel or 0, (to.snapshot.level or 0) - (s.belowTarget or 999))
  -- Why a quest is left out of the list (nil: shown). checkLevel: only for completed quests.
  local hidden = {}
  local function Reason(id, title, checkLevel)
    title = title or A:QuestTitle(id)
    if A.db.hiddenQuests[id] or (title and A.db.hiddenNames[title]) then return "hidden by you" end
    -- Our chain table's class and faction (Chains.lua); `id` is already their own version where one exists.
    local open, closed = A:QuestOpenTo(id, who.who)
    if not open and closed == "class" and s.hideOtherClass then return "other class" end
    if not open and closed == "faction" and s.hideOtherRace then return "other faction" end
    local facts = A:QuestFacts(id)
    if facts then
      if s.hideProfession and facts.profession then return "profession" end
      if s.hideOtherClass and A:IsOtherClassQuest(facts, who.snapshot and who.snapshot.class) then return "other class" end
      if s.hideOtherRace and A:IsOtherRaceQuest(facts, race) then return "other race" end
    end
    if s.hideUnnamed and not title and A.titleFailed[id] then return "no name" end
    local level = A:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or nil
    if checkLevel and level and level < minLevel then return "below level " .. minLevel end
  end
  local function Keep(id, title, checkLevel)
    local why = Reason(id, title, checkLevel)
    if not why then return true end
    hidden[why] = (hidden[why] or 0) + 1
    return s.showHidden
  end
  -- A quest's line: right-click to hide it; hover for the same quest tooltip as everywhere (Tooltips.lua).
  -- The quest picked to catch up on: in gold wherever it's listed, and again at the top.
  local pick = A:CatchUpPick(who)
  local function Mark(row, id, title, why)
    row.questID, row.questTitle = id, title or A:QuestTitle(id)
    row.quest = { id = id, members = members, title = title }
    if id == pick then Paint(row.title, PICK) end
    if why then row.title:SetText(row.title:GetText() .. "  |cff888888(" .. why .. ")|r") end
  end

  -- Their version of a quest of the friend's (another class's or faction's version of the same step), else the
  -- quest itself.
  local function Theirs(id) return A:VersionFor(id, who.who, who.log, who.done) or id end

  local pinned
  if pick then
    i = i + 1
    pinned = Line(i, y, "Catching up on: " .. QuestLabel(pick), PICK, ui:Color("header"))
    Mark(pinned, pick)
    local controls = PinControls()
    controls:ClearAllPoints()
    controls:SetPoint("RIGHT", pinned, "RIGHT", -6, 0)
    controls.check:SetChecked(A:CatchWindowSettings().shown)
    controls:Show()
    pinned.title:SetWidth(math.max(120, (content:GetWidth() or 400) - 16 - 260))
    y = y - ROW
  end

  -- In their log, not in yours (no level filter: these are current).
  local inLog = {}
  for _, q in ipairs(to.snapshot.quests or {}) do
    if not (who.log and who.log[Theirs(q.id)]) and Keep(Theirs(q.id), q.title, false) then inLog[#inLog + 1] = q end
  end
  table.sort(inLog, function(a, b) return (a.level or 0) < (b.level or 0) end)
  i = i + 1
  local _, inLogFolded = Section(i, y, "catchup:inLog", string.format("In %s's quest log, not in %s (%d)",
    Who(to), who.kind == "me" and "yours" or (Who(who) .. "'s"), #inLog))
  y = y - ROW
  for n, q in ipairs(inLogFolded and {} or inLog) do
    local done = who.done and who.done[Theirs(q.id)]
    local text, status = State(to, q.id)
    local c = ui:Status(status)
    local row = Line(i + 1, y, QuestLabel(q.id, q.title, q.level) .. (done and "  |cff888888(turned in)|r" or "")
      .. "  " .. Who(to) .. ui:Hex(c) .. ": " .. text .. "|r", ui:Color("body"),
      n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
    Mark(row, q.id, q.title, s.showHidden and Reason(q.id, q.title, false))
    i, y = i + 1, y - ROW
  end
  -- Completed by them, not by you.
  if not to.done or not who.done then
    Text(not to.done and (Who(to) .. "'s completed quests aren't known yet.")
      or (Who(who) .. "'s completed quests aren't known yet."), ui:Color("muted"))
    return i, y
  end
  -- Each as their own version: a step the friend turned in for their class is the same step for yours.
  local candidates, seenVersion = {}, {}
  for id in pairs(to.done) do
    local v = Theirs(id)
    if not seenVersion[v] and not who.done[v] and not (who.log and who.log[v]) then
      seenVersion[v] = true
      candidates[#candidates + 1] = v
    end
  end
  local unknown = {}
  for _, id in ipairs(candidates) do if not A:QuestTitle(id) and not A.titleFailed[id] then unknown[#unknown + 1] = id end end
  if #unknown > 0 and not pendingTitles then
    pendingTitles = true
    A:RequestTitles(unknown, function() pendingTitles = false; A:RenderPartyLog() end)
  end
  -- Copies: the same name and the same objectives (our quest table's copy groups, or QuestieDB's objectives) count
  -- once; chain parts that share a name differ in their objectives and stay apart. Without quest data nothing is
  -- merged.
  local missing, copies, firstOf = {}, {}, {}
  for _, id in ipairs(candidates) do
    if Keep(id, nil, true) then
      local facts = A:QuestFacts(id)
      local key = facts and facts.name and (facts.name .. "|" .. facts.objectives)
      if key and firstOf[key] then
        copies[firstOf[key]] = (copies[firstOf[key]] or 1) + 1
      else
        if key then firstOf[key] = id end
        missing[#missing + 1] = id
      end
    end
  end
  table.sort(missing, function(a, b)
    local la, lb = A:QuestLevel(a) or 999, A:QuestLevel(b) or 999
    if la ~= lb then return la < lb end
    return a < b
  end)
  local function Notes()
    local notes = {}
    for why, n in pairs(hidden) do notes[#notes + 1] = n .. " " .. why end
    table.sort(notes)
    window.filterLabel:SetText(#notes > 0 and ((s.showHidden and "Shown though filtered: " or "Filtered out: ")
      .. table.concat(notes, ", ")) or "")
  end
  local you = who.kind == "me" and "you" or Who(who)
  local function Copies(id) return copies[id] and ("  |cff888888x" .. copies[id] .. "|r") or "" end

  -- Without any quest data (neither our table nor QuestieDB): one list, by level.
  if not A:QuestFactsAvailable() then
    Notes()
    i = i + 1
    local _, doneFolded = Section(i, y, "catchup:done", string.format("Turned in by %s, not by %s (%d)", Who(to),
      you, #missing))
    y = y - ROW
    for n, id in ipairs(doneFolded and {} or missing) do
      if i >= MAX_ROWS then
        Text(string.format("... and %d more", #missing - n + 1), ui:Color("muted"))
        break
      end
      i = i + 1
      local row = Line(i, y, QuestLabel(id) .. Copies(id), ui:Color("body"), n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
      Mark(row, id, nil, s.showHidden and Reason(id, nil, true))
      y = y - ROW
    end
    return i, y
  end

  -- With quest data: what you can do now, what needs another quest first, what's above your level; chains as one
  -- entry each (CatchUp.lua).
  local plan = A:CatchUpPlan(who, to, missing)
  for why, n in pairs(plan.dropped) do hidden[why] = (hidden[why] or 0) + n end
  Notes()
  local grey = "|cff999999"
  local function Name(id)
    local facts = A:QuestFacts(id)
    return A:QuestTitle(id) or (facts and facts.name) or ("Quest " .. id)
  end
  -- Where a quest starts; under a zone heading only the quest giver (the zone is in the heading).
  local function Where(id, withZone)
    local start = A:QuestStart(id)
    if not start then return "" end
    local parts = {}
    if start.zone and withZone then parts[#parts + 1] = start.zone end
    if start.giver then parts[#parts + 1] = "from " .. start.giver end
    return #parts > 0 and ("  " .. grey .. "— " .. table.concat(parts, ", ") .. "|r") or ""
  end
  local function ZoneOf(entry)
    local start = A:QuestStart(entry.id)
    return start and start.zone
  end
  local function Needs(entry)
    local names = {}
    for _, p in ipairs(entry.missing or {}) do names[#names + 1] = Name(p) end
    return #names > 0 and ("  " .. grey .. "needs: " .. table.concat(names, ", ") .. "|r") or ""
  end
  local function From(entry)
    local facts = A:QuestFacts(entry.id)
    return facts and facts.requiredLevel > 0 and ("  " .. grey .. "from level " .. facts.requiredLevel .. "|r") or ""
  end
  local function Tip(id)
    local facts = A:QuestFacts(id)
    local tip = {}
    if facts then
      if facts.requiredLevel > 0 then tip[#tip + 1] = "From level " .. facts.requiredLevel end
      local start = A:QuestStart(id)
      if start and (start.zone or start.giver) then
        tip[#tip + 1] = "Starts: " .. (start.zone or "?")
          .. (start.x and start.y and string.format(" %.1f, %.1f", start.x, start.y) or "")
          .. (start.giver and (", from " .. start.giver) or "")
      end
      local before = {}
      for _, p in ipairs(facts.preGroup) do before[#before + 1] = Name(p) end
      if #facts.preSingle > 0 then
        local alts = {}
        for _, p in ipairs(facts.preSingle) do alts[#alts + 1] = Name(p) end
        before[#before + 1] = table.concat(alts, " or ")
      end
      if #before > 0 then tip[#tip + 1] = "Needs first: " .. table.concat(before, "; ") end
      local after = {}
      if facts.next then after[#after + 1] = Name(facts.next) end
      for _, c in ipairs(facts.children) do after[#after + 1] = Name(c) end
      if #after > 0 then tip[#tip + 1] = "Leads to: " .. table.concat(after, ", ") end
    end
    tip[#tip + 1] = "Right-click: hide, or catch up on it."
    return tip
  end
  if pinned then pinned.quest.extra = Tip(pick) end
  local function Entry(entry, n, extra)
    if i >= MAX_ROWS then return end
    local back = n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 }
    i = i + 1
    if entry.kind == "quest" then
      local row = Line(i, y, QuestLabel(entry.id) .. Copies(entry.id) .. extra, ui:Color("body"), back)
      Mark(row, entry.id, nil, s.showHidden and Reason(entry.id, nil, true))
      row.quest.extra = Tip(entry.id)
      y = y - ROW
      return
    end
    local label = string.format("%s  %schain of %d:|r %s %s%d/%d,|r %s %s%d/%d|r%s", QuestLabel(entry.id), grey,
      entry.total, Who(to), grey, entry.toDone, entry.total, you, grey, entry.whoDone, entry.total, extra)
    local row, folded = Section(i, y, "chain:" .. entry.id, label, true, ui:Color("body"), back)
    row.questID, row.questTitle = entry.id, A:QuestTitle(entry.id)
    for _, id in ipairs(entry.parts) do if id == pick then Paint(row.title, PICK) end end
    local lines = Tip(entry.id)
    lines[#lines + 1] = folded and "Click: show the chain." or "Click: hide the chain."
    row.quest = { id = entry.id, members = members, extra = lines }
    y = y - ROW
    if folded then return end
    for k, id in ipairs(entry.parts) do
      if i >= MAX_ROWS then return end
      i = i + 1
      local state = entry.partState[id]
      local note = k == 1 and (entry.state == "ready" and "  |cff66dd66next|r" or "")
        or (state == "later" and ("  " .. grey .. "later|r") or "")
      local part = Line(i, y, "      " .. k .. ". " .. QuestLabel(id) .. Copies(id) .. note, ui:Color("body"), back)
      Mark(part, id)
      part.quest.extra = Tip(id)
      y = y - ROW
    end
  end
  -- byZone: the entries under a heading per zone where they start (each folds), the zone you're in first, then by
  -- name, quests without a known zone last.
  local here = U.Try(GetRealZoneText)
  local function Bucket(key, title, entries, extraFn, defaultFolded, byZone)
    i = i + 1
    local _, folded = Section(i, y, key, string.format(title .. " (%d)", #entries), defaultFolded)
    y = y - ROW
    if folded then return end
    if not byZone then
      for n, entry in ipairs(entries) do Entry(entry, n, extraFn(entry)) end
      return
    end
    local zones, byName = {}, {}
    for _, entry in ipairs(entries) do
      local zone = ZoneOf(entry) or ""
      if not byName[zone] then byName[zone] = {}; zones[#zones + 1] = zone end
      table.insert(byName[zone], entry)
    end
    table.sort(zones, function(a, b)
      if (a == here) ~= (b == here) then return a == here end
      if (a == "") ~= (b == "") then return b == "" end
      return a < b
    end)
    for _, zone in ipairs(zones) do
      if i >= MAX_ROWS then return end
      local list = byName[zone]
      i = i + 1
      local label = "   " .. (zone == "" and "Zone not known" or zone) .. (zone == here and "  " .. grey .. "(you're here)|r" or "")
        .. string.format(" (%d)", #list)
      local _, zoneFolded = Section(i, y, key .. ":" .. zone, label, false, ui:Color("heading"), ui:Color("row"))
      y = y - ROW
      if not zoneFolded then
        for n, entry in ipairs(list) do Entry(entry, n, extraFn(entry)) end
      end
    end
  end
  Bucket("catchup:ready", "Ready for " .. you .. " to pick up", plan.ready, function(e) return Where(e.id) end,
    false, true)
  Bucket("catchup:locked", "Needs another quest first", plan.locked,
    function(e) return Where(e.id) .. Needs(e) end, false, true)
  Bucket("catchup:later", "Later: above " .. (who.kind == "me" and "your" or (Who(who) .. "'s")) .. " level",
    plan.later, From, true)
  if i >= MAX_ROWS then Text("... more not shown", ui:Color("muted")) end
  return i, y
end

-- Right-click a quest in the catch-up view: hide it, or every quest of that name (both saved; the Catch up page
-- in the options shows them again).
local function AddShareChoices(root, id)
  local owners = A:ShareOwners(id, window.members or {})
  for _, o in ipairs(owners) do
    root:CreateButton("Ask " .. Short(o.name) .. " to share this" .. (o.qt and " (QuestTogether)" or ""),
      function() A:AskToShare(o.name, o.id, o.qt) end)
  end
  return #owners
end

-- Right-click a quest in the Quests view: ask a party member for it.
A.QuestRowMenu = function(row)
  local q = row.quest
  if not q or #A:ShareOwners(q.id, window.members or {}) == 0 then return end
  MenuUtil.CreateContextMenu(row, function(_, root)
    root:CreateTitle(q.title or A:QuestTitle(q.id) or ("Quest " .. q.id))
    AddShareChoices(root, q.id)
  end)
end

local function RowMenu(row)
  local id, title = row.questID, row.questTitle
  if not id then return end
  local function Toggle(fn) fn(); A:RenderPartyLog(); if A.ui then A.ui:Sync() end end
  local function Fill(root)
    root:CreateTitle(title or ("Quest " .. id))
    AddShareChoices(root, id)
    local picks = A.db.catchup.picks or {}
    A.db.catchup.picks = picks
    if catchWho and picks[catchWho] == id then
      root:CreateButton("Stop catching up on this", function() Toggle(function() picks[catchWho] = nil end) end)
    elseif catchWho then
      root:CreateButton("Catch up on this", function() Toggle(function() picks[catchWho] = id end) end)
    end
    if A.db.hiddenQuests[id] or (title and A.db.hiddenNames[title]) then
      root:CreateButton("Show this quest again", function()
        Toggle(function() A.db.hiddenQuests[id] = nil; if title then A.db.hiddenNames[title] = nil end end)
      end)
    else
      root:CreateButton("Hide this quest", function() Toggle(function() A.db.hiddenQuests[id] = true end) end)
      if title then
        root:CreateButton("Hide all quests named \"" .. title .. "\"", function()
          Toggle(function() A.db.hiddenNames[title] = true end)
        end)
      end
    end
  end
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(row, function(_, root) Fill(root) end)
  end
end
A.CatchUpRowMenu = RowMenu

function A:RenderPartyLog()
  -- The catch-up window follows the same data, also while this window is closed.
  local ok, err = pcall(self.UpdateCatchWindow, self)
  if not ok then self:Debug("error", { where = "catch window", message = tostring(err) }) end
  if not window or not window:IsShown() then return end
  local members = Members()
  window.members = members
  if pinControls then pinControls:Hide() end
  DrawHeader(view == "quests" and members or {})
  window.catchBar:SetShown(view == "catchup")
  window.catchLabel:SetShown(view == "catchup")
  window.filterLabel:SetShown(view == "catchup")
  header:SetShown(view == "quests")
  local count, y
  if view == "quests" then
    content:SetWidth(QUEST_WIDTH + math.max(1, #members) * CELL_WIDTH)
    count, y = DrawQuests(members)
  else
    content:SetWidth(math.max(QUEST_WIDTH + CELL_WIDTH, scroll:GetWidth() or 0))
    count, y = DrawCatchUp(members)
  end
  for n = count + 1, #rows do rows[n]:Hide() end
  content:SetHeight(math.max(10, -y + 4))
  for name, tab in pairs(tabs) do tab:SetEnabled(name ~= view) end
  if view == "catchup" then window.UpdateCatchBar() end
  window.UpdateShow()
end

-- New data: drawn once, half a second after the last change (one snapshot arriving = one redraw).
local renderTimer
function A:RenderSoon()
  self:EscortSoon()
  -- Also while only the catch-up window is open (RenderPartyLog redraws it first).
  local logShown = window and window:IsShown()
  if not logShown and not (self.db and self.db.catchup.window and self.db.catchup.window.shown) then return end
  if renderTimer then renderTimer:Cancel() end
  renderTimer = C_Timer.NewTimer(0.5, function() renderTimer = nil; A:RenderPartyLog() end)
end
A.OnFriendDataChanged = A.RenderSoon
A.OnPeersChanged = A.RenderSoon
A.OnFriendsChanged = function(self) self:RenderSoon(); if self.ui then self.ui:Sync() end end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- The "Show..." menu's lines: headings, and characters as "Name Lastname (level)" in their class colour.
local function ShowItems()
  local items = {}
  local function Add(name, c)
    items[#items + 1] = { name = name, text = U.ClassName(name, c.class, name) .. " (" .. tostring(c.level or "?") .. ")" }
  end
  items[#items + 1] = { title = "Friends' characters" }
  local any = false
  for _, person in pairs(A.db.people) do
    local names = {}
    for name in pairs(person.characters) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do any = true; Add(name, person.characters[name]) end
  end
  if not any then items[#items + 1] = { title = "|cff888888none yet: pair in the options|r" } end
  local kept = {}
  for name, k in pairs(A.db.kept) do if k.quests then kept[#kept + 1] = name end end
  if #kept > 0 then
    table.sort(kept)
    items[#items + 1] = { title = "Kept characters (Questie)" }
    for _, name in ipairs(kept) do Add(name, A.db.kept[name]) end
  end
  items[#items + 1] = { title = "Your characters" }
  local mine = {}
  for name in pairs(A.db.mine) do if name ~= U.MyName() then mine[#mine + 1] = name end end
  table.sort(mine)
  for _, name in ipairs(mine) do Add(name, A.db.mine[name]) end
  return items
end

local function ShowMenu(root)
  for _, item in ipairs(ShowItems()) do
    if item.title then
      root:CreateTitle(item.title)
    else
      local name = item.name
      root:CreateCheckbox(item.text, function() return A.db.loaded[name] == true end,
        function() A.db.loaded[name] = not A.db.loaded[name] or nil; A:RenderPartyLog() end)
    end
  end
end

-- Each member as "Name Lastname (level)" in their class colour (also the dropdown's text once picked).
local function MemberText(m)
  local level = m.snapshot and m.snapshot.level
  return U.ClassName(m.name, U.ClassOf(m.name, m.snapshot), m.name) .. (level and (" (" .. level .. ")") or "")
end
local function MemberMenu(get, set)
  return function(_, root)
    for _, m in ipairs(window.members or {}) do
      if m.snapshot then
        root:CreateRadio(MemberText(m), function() return get() == m.name end, function() set(m.name); A:RenderPartyLog() end)
      end
    end
  end
end

local function CreateWindow()
  local ui = A.ui
  window = ui:Window("QuestTogetherApartPartyLog", "Party Quest Log", 700, 460, "partyLog", 520, 260)
  local bar = CreateFrame("Frame", nil, window.content)
  bar:SetPoint("TOPLEFT", 8, -6)
  bar:SetPoint("TOPRIGHT", -8, -6)
  bar:SetHeight(24)
  local x = 0
  for _, t in ipairs({ { "quests", "Quests" }, { "catchup", "Catch up" } }) do
    local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    b:SetSize(100, 22)
    b:SetPoint("LEFT", x, 0)
    b:SetText(t[2])
    b:SetScript("OnClick", function() view = t[1]; A:RenderPartyLog() end)
    tabs[t[1]] = b
    x = x + 106
  end
  local show = CreateFrame("DropdownButton", nil, bar, "WowStyle1DropdownTemplate")
  show:SetWidth(140)
  show:SetPoint("LEFT", x + 8, 0)
  show:SetDefaultText("Show...")
  show:SetupMenu(function(_, root) ShowMenu(root) end)
  local refresh = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  refresh:SetSize(80, 22)
  refresh:SetPoint("RIGHT", 0, 0)
  refresh:SetText("Refresh")
  refresh:SetScript("OnClick", function()
    A:OutOfCombat(function() A:Capture("refresh") end)
    A:PushToFriends(true)
    A:SendParty()
    A:RenderPartyLog()
  end)
  -- Legend (hover): what each state in the person columns means, in its colour.
  local legend = CreateFrame("Button", nil, bar)
  legend:SetSize(60, 22)
  legend:SetPoint("RIGHT", refresh, "LEFT", -8, 0)
  legend.text = ui:Text(legend, "GameFontHighlightSmall", "muted")
  legend.text:SetPoint("CENTER")
  legend.text:SetText("Legend")
  -- A small table on hover: each state right-aligned in its colour, its meaning left-aligned, rows striped like the
  -- log's.
  local LEGEND_ROW, KEY_WIDTH, TEXT_WIDTH = 18, 84, 190
  local panel = CreateFrame("Frame", nil, window)
  panel:SetFrameStrata("TOOLTIP")
  panel:SetPoint("TOPRIGHT", legend, "BOTTOMRIGHT", 0, -2)
  ui:Solid(panel, "BACKGROUND", "window"):SetAllPoints()
  ui:Border(panel)
  panel.rows = {}
  local entries = {}
  for _, e in ipairs(A.STATE_LEGEND) do entries[#entries + 1] = e end
  entries[#entries + 1] = { nil, FOCUS_DOT, "Their focused quest" }
  entries[#entries + 1] = { nil, "1 hour*", "Brought by a friend" }
  local heading = ui:Text(panel, "GameFontNormalSmall", "heading")
  heading:SetPoint("TOPLEFT", 8, -6)
  heading:SetText("Legend")
  local y = -22
  for n, e in ipairs(entries) do
    if n % 2 == 0 then
      local stripe = ui:Solid(panel, "ARTWORK", "row")
      stripe:SetPoint("TOPLEFT", 1, y)
      stripe:SetPoint("TOPRIGHT", -1, y)
      stripe:SetHeight(LEGEND_ROW)
    end
    local key = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    key:SetPoint("TOPLEFT", 4, y - 3)
    key:SetWidth(KEY_WIDTH)
    key:SetJustifyH("RIGHT")
    key:SetText(e[2])
    if e[1] then ui:Track(function() Paint(key, ui:Status(e[1])) end) end
    local text = ui:Text(panel, "GameFontHighlightSmall", "body")
    text:SetPoint("TOPLEFT", KEY_WIDTH + 16, y - 3)
    text:SetWidth(TEXT_WIDTH)
    text:SetJustifyH("LEFT")
    text:SetText(e[3])
    panel.rows[n] = { key = key, text = text }
    y = y - LEGEND_ROW
  end
  local hint = ui:Text(panel, "GameFontDisableSmall", "muted")
  hint:SetPoint("TOPLEFT", 8, y - 4)
  hint:SetText("Hover a quest for details; Shift for its chain.")
  panel:SetSize(KEY_WIDTH + TEXT_WIDTH + 24, -y + 22)
  panel:Hide()
  legend.panel = panel
  legend:SetScript("OnEnter", function() panel:Show() end)
  legend:SetScript("OnLeave", function() panel:Hide() end)

  local catchBar = CreateFrame("Frame", nil, window.content)
  catchBar:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  catchBar:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
  catchBar:SetHeight(28)
  -- In the smaller font, widened to the longest name (UpdateCatchBar).
  local whoBox = CreateFrame("DropdownButton", nil, catchBar, "WowStyle1DropdownTemplate")
  whoBox:SetWidth(195)
  whoBox:SetPoint("LEFT", 0, 0)
  whoBox:SetupMenu(MemberMenu(function() return catchWho end, function(v) catchWho = v end))
  local word = ui:Text(catchBar, "GameFontHighlight", "body")
  word:SetPoint("LEFT", whoBox, "RIGHT", 8, 0)
  word:SetText("catching up to")
  local toBox = CreateFrame("DropdownButton", nil, catchBar, "WowStyle1DropdownTemplate")
  toBox:SetWidth(195)
  toBox:SetPoint("LEFT", word, "RIGHT", 8, 0)
  toBox:SetupMenu(MemberMenu(function() return catchTo end, function(v) catchTo = v end))
  for _, box in ipairs({ whoBox, toBox }) do
    if box.Text and box.Text.SetFontObject and GameFontHighlightSmall then box.Text:SetFontObject(GameFontHighlightSmall) end
  end
  local measure = catchBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  measure:SetAlpha(0)
  -- The "Show..." dropdown: in the small font too, as wide as its longest character, within the room the bar has
  -- between the tabs and Legend / Refresh.
  if show.Text and show.Text.SetFontObject and GameFontHighlightSmall then show.Text:SetFontObject(GameFontHighlightSmall) end
  window.UpdateShow = function()
    local widest = 0
    for _, item in ipairs(ShowItems()) do
      if item.text then
        measure:SetText(item.text)
        widest = math.max(widest, measure:GetStringWidth() or 0)
      end
    end
    local room = (bar:GetWidth() or 600) - (x + 8) - 68 - 88 - 8
    show:SetWidth(math.max(90, math.min(room, math.ceil(widest) + 44)))
  end
  window.catchBar = catchBar
  window.catchLabel = ui:Text(window.footer, "GameFontDisableSmall", "muted")
  window.catchLabel:SetPoint("LEFT", 16, 0)
  window.filterLabel = ui:Text(window.footer, "GameFontDisableSmall", "muted")
  window.filterLabel:SetPoint("LEFT", window.catchLabel, "RIGHT", 16, 0)
  window.filterLabel:SetPoint("RIGHT", -8, 0)
  window.filterLabel:SetJustifyH("RIGHT")
  window.filterLabel:SetWordWrap(false)
  window.UpdateCatchBar = function()
    if whoBox.GenerateMenu then whoBox:GenerateMenu() end
    if toBox.GenerateMenu then toBox:GenerateMenu() end
    local function Text(name)
      for _, m in ipairs(window.members or {}) do if m.name == name then return MemberText(m) end end
      return name or ""
    end
    whoBox:SetDefaultText(Text(catchWho))
    toBox:SetDefaultText(Text(catchTo))
    -- As wide as the longest name in them, measured in the dropdown's own font.
    local widest = 0
    for _, m in ipairs(window.members or {}) do
      if m.snapshot then
        measure:SetText(MemberText(m))
        widest = math.max(widest, measure:GetStringWidth() or 0)
      end
    end
    local width = math.max(100, math.ceil(widest) + 44)
    whoBox:SetWidth(width)
    toBox:SetWidth(width)
  end

  header = CreateFrame("Frame", nil, window.content)
  header:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
  header:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -4)
  header:SetHeight(34)
  scroll = CreateFrame("ScrollFrame", nil, window.content, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 8, -72)
  scroll:SetPoint("BOTTOMRIGHT", -28, 6)
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(QUEST_WIDTH + CELL_WIDTH, 10)
  scroll:SetScrollChild(content)
  window:SetScript("OnShow", function() A:RenderPartyLog() end)
  window.OnResized = function() A:RenderPartyLog() end
  ui:Track(function() if window:IsShown() then A:RenderSoon() end end)
end

function A:TogglePartyLog()
  if not window then CreateWindow() end
  window:SetShown(not window:IsShown())
end
