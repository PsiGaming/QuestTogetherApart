-- QuestTogetherApart: the party quest log. Columns: you, your party members, and the friends' characters and your
-- own alts you chose to show (db.loaded). Two views:
--   Quests    every quest in anyone's log shown, by zone, with each person's state: Done, Ready (complete, to hand
--             in), progress (objectives), "not done", or "?" (no completed list known)
--   Catch up  pick who catches up to whom: the quests in their log that aren't in yours, then the quests they have
--             completed that you haven't, lowest level first (titles asked from the game all at once)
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

local function FriendCharacter(name)
  for _, person in pairs(A.db.people) do
    if person.characters[name] then return person.characters[name], person end
  end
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
      local peer = A.peers[name]
      local snapshot, note = A.party[name], nil
      if not snapshot then
        local stored = FriendCharacter(name)
        if stored then snapshot, note = stored, "saved " .. U.Ago(stored.syncedAt) end
      end
      if not snapshot then
        note = peer and peer.kind == "questtogether" and "QuestTogether"
          or peer and peer.kind == "fork" and "old version"
          or peer and peer.kind == "newer" and "newer version" or "no addon"
      end
      Add({ name = name, kind = "party", snapshot = snapshot, note = note })
    end
  end
  local loaded = {}
  for name in pairs(A.db.loaded) do loaded[#loaded + 1] = name end
  table.sort(loaded)
  for _, name in ipairs(loaded) do
    local friend = FriendCharacter(name)
    local alt = A.db.mine[name]
    if friend then Add({ name = name, kind = "friend", snapshot = friend, note = "saved " .. U.Ago(friend.syncedAt) })
    elseif alt then Add({ name = name, kind = "alt", snapshot = alt, note = "your alt, " .. U.Ago(alt.syncedAt) })
    end
  end
  for _, m in ipairs(list) do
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
  row:RegisterForClicks("RightButtonUp")
  row:SetScript("OnClick", function(self) if view == "catchup" then A.CatchUpRowMenu(self) end end)
  row:SetScript("OnEnter", function(self)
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

local function QuestLabel(id, title, level)
  level = level or A:QuestLevel(id)
  return (level and ("[" .. level .. "] ") or "") .. (title or A:QuestTitle(id) or ("Quest " .. id))
end

-- One person's state for a quest: text, status key, tooltip line.
local function State(m, id)
  if not m.snapshot then return "", "unknown" end
  local q = m.log and m.log[id]
  if q then
    if q.complete then return "Ready", "ready", "ready to hand in" end
    local done, total, lines = 0, 0, {}
    for _, o in ipairs(q.objectives or {}) do
      if o.required and o.required > 0 then done, total = done + math.min(o.current or 0, o.required), total + o.required end
      lines[#lines + 1] = (o.finished and "|cff66dd66" or "") .. tostring(o.text) .. (o.finished and "|r" or "")
    end
    local text = total > 0 and (done .. "/" .. total) or "Have"
    return text, "have", table.concat(lines, "\n")
  end
  if m.done then
    if m.done[id] then return "Done", "done", "done" end
    return "—", "missing", "not done"
  end
  return "?", "unknown", "completed quests not known"
end

local function Line(i, y, text, color, back)
  local row = Row(i)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", 0, y)
  row:SetPoint("RIGHT", content, "RIGHT")
  row.title:SetText(text)
  Paint(row.title, color)
  row.back:SetColorTexture(back[1], back[2], back[3], back[4] or 1)
  for _, cell in pairs(row.cells) do cell:SetText("") end
  row.tip, row.questID, row.questTitle = nil, nil, nil
  row:Show()
  return row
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
      headerCells[c] = cell
    end
    cell.name:SetText(Short(m.name))
    local class = m.snapshot and m.snapshot.class
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then cell.name:SetTextColor(color.r, color.g, color.b) else Paint(cell.name, A.ui:Color("heading")) end
    cell.note:SetText(m.note or "")
    cell.full = m.name
    local s = m.snapshot
    cell.detail = s and string.format("Level %s. %s quests in the log, %s completed.", tostring(s.level or "?"),
      #(s.quests or {}), s.completedCount and tostring(s.completedCount) or "unknown number of") or m.note
    cell:Show()
  end
  for c = #members + 1, #headerCells do headerCells[c]:Hide() end
end

local function DrawQuests(members)
  local zones, byZone = {}, {}
  for _, m in ipairs(members) do
    for _, q in ipairs(m.snapshot and m.snapshot.quests or {}) do
      local zone = q.zone or "Other"
      if not byZone[zone] then byZone[zone] = {}; zones[#zones + 1] = zone end
      local list = byZone[zone]
      if not list[q.id] then
        list[q.id] = q
        list[#list + 1] = q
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
    Line(i, y, zone, ui:Color("heading"), ui:Color("header"))
    y = y - ROW
    for n, q in ipairs(list) do
      if i >= MAX_ROWS then break end
      i = i + 1
      local row = Line(i, y, QuestLabel(q.id, q.title, q.level), ui:Color("body"), n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
      local tip = { QuestLabel(q.id, q.title, q.level) }
      for c, m in ipairs(members) do
        local text, status, detail = State(m, q.id)
        local cell = Cell(row, c)
        cell:SetText(text)
        Paint(cell, ui:Status(status))
        if detail and detail ~= "" then tip[#tip + 1] = Short(m.name) .. ": " .. detail end
      end
      row.tip = tip
      y = y - ROW
    end
  end
  if i == 0 then
    i = 1
    Line(i, y, "No quests to show. Party members with QuestTogetherApart, and friends' characters you choose under "
      .. "\"Show\", appear here.", ui:Color("muted"), { 0, 0, 0, 0 })
    y = y - ROW
  end
  return i, y
end

local pendingTitles = false
local function DrawCatchUp(members)
  local ui = A.ui
  local function Find(name)
    for _, m in ipairs(members) do if m.name == name then return m end end
  end
  local who = Find(catchWho) or members[1]
  local to = Find(catchTo)
  if not to or to == who then
    for _, m in ipairs(members) do if m ~= who and m.snapshot then to = m; break end end
  end
  catchWho, catchTo = who and who.name, to and to.name
  window.catchLabel:SetText(to and (Short(who.name) .. " catching up to " .. Short(to.name)) or "")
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
  local function Mark(row, id, title, why)
    row.questID, row.questTitle = id, title or A:QuestTitle(id)
    if why then row.title:SetText(row.title:GetText() .. "  |cff888888(" .. why .. ")|r") end
  end

  -- In their log, not in yours (no level filter: these are current).
  local inLog = {}
  for _, q in ipairs(to.snapshot.quests or {}) do
    if not (who.log and who.log[q.id]) and Keep(q.id, q.title, false) then inLog[#inLog + 1] = q end
  end
  table.sort(inLog, function(a, b) return (a.level or 0) < (b.level or 0) end)
  Text(string.format("In %s's quest log, not in %s (%d)", Short(to.name), who.kind == "me" and "yours"
    or (Short(who.name) .. "'s"), #inLog), ui:Color("heading"), ui:Color("header"))
  for n, q in ipairs(inLog) do
    local done = who.done and who.done[q.id]
    local row = Line(i + 1, y, QuestLabel(q.id, q.title, q.level) .. (done and "  |cff888888(done)|r" or ""),
      ui:Color("body"), n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
    Mark(row, q.id, q.title, s.showHidden and Reason(q.id, q.title, false))
    i, y = i + 1, y - ROW
    local text, status = State(to, q.id)
    local cell = Cell(row, 1)
    cell:SetText(text)
    Paint(cell, ui:Status(status))
  end
  -- Completed by them, not by you.
  if not to.done or not who.done then
    Text(not to.done and (Short(to.name) .. "'s completed quests aren't known yet.")
      or (Short(who.name) .. "'s completed quests aren't known yet."), ui:Color("muted"))
    return i, y
  end
  local candidates = {}
  for id in pairs(to.done) do
    if not who.done[id] and not (who.log and who.log[id]) then candidates[#candidates + 1] = id end
  end
  local unknown = {}
  for _, id in ipairs(candidates) do if not A:QuestTitle(id) and not A.titleFailed[id] then unknown[#unknown + 1] = id end end
  if #unknown > 0 and not pendingTitles then
    pendingTitles = true
    A:RequestTitles(unknown, function() pendingTitles = false; A:RenderPartyLog() end)
  end
  -- Copies: the same name and the same objectives (QuestieDB) count once; chain parts that share a name differ in
  -- their objectives and stay apart. Without QuestieDB nothing is merged.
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
  local notes = {}
  for why, n in pairs(hidden) do notes[#notes + 1] = n .. " " .. why end
  table.sort(notes)
  window.filterLabel:SetText(#notes > 0 and ((s.showHidden and "Shown though filtered: " or "Filtered out: ")
    .. table.concat(notes, ", ")) or "")
  Text(string.format("Done by %s, not by %s (%d)", Short(to.name), who.kind == "me" and "you" or Short(who.name),
    #missing), ui:Color("heading"), ui:Color("header"))
  for n, id in ipairs(missing) do
    if i >= MAX_ROWS then
      Text(string.format("... and %d more", #missing - n + 1), ui:Color("muted"))
      break
    end
    i = i + 1
    local row = Line(i, y, QuestLabel(id) .. (copies[id] and ("  |cff888888x" .. copies[id] .. "|r") or ""),
      ui:Color("body"), n % 2 == 0 and ui:Color("row") or { 0, 0, 0, 0 })
    Mark(row, id, nil, s.showHidden and Reason(id, nil, true))
    y = y - ROW
  end
  return i, y
end

-- Right-click a quest in the catch-up view: hide it, or every quest of that name (both saved; the Catch up page
-- in the options shows them again).
local function RowMenu(row)
  local id, title = row.questID, row.questTitle
  if not id then return end
  local function Toggle(fn) fn(); A:RenderPartyLog(); if A.ui then A.ui:Sync() end end
  local function Fill(root)
    root:CreateTitle(title or ("Quest " .. id))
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
  if not window or not window:IsShown() then return end
  local members = Members()
  window.members = members
  DrawHeader(view == "quests" and members or {})
  window.catchBar:SetShown(view == "catchup")
  window.catchLabel:SetShown(view == "catchup")
  window.filterLabel:SetShown(view == "catchup")
  header:SetShown(view == "quests")
  local count, y
  if view == "quests" then count, y = DrawQuests(members) else count, y = DrawCatchUp(members) end
  for n = count + 1, #rows do rows[n]:Hide() end
  content:SetHeight(math.max(10, -y + 4))
  content:SetWidth(QUEST_WIDTH + math.max(1, #members) * CELL_WIDTH)
  for name, tab in pairs(tabs) do tab:SetEnabled(name ~= view) end
  if view == "catchup" then window.UpdateCatchBar() end
end

-- New data: drawn once, half a second after the last change (one snapshot arriving = one redraw).
local renderTimer
function A:RenderSoon()
  if not window or not window:IsShown() then return end
  if renderTimer then renderTimer:Cancel() end
  renderTimer = C_Timer.NewTimer(0.5, function() renderTimer = nil; A:RenderPartyLog() end)
end
A.OnFriendDataChanged = A.RenderSoon
A.OnPeersChanged = A.RenderSoon
A.OnFriendsChanged = function(self) self:RenderSoon(); if self.ui then self.ui:Sync() end end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function ShowMenu(root)
  root:CreateTitle("Friends' characters")
  local any = false
  for _, person in pairs(A.db.people) do
    local names = {}
    for name in pairs(person.characters) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      any = true
      local c = person.characters[name]
      root:CreateCheckbox(string.format("%s (%s)", name, tostring(c.level or "?")),
        function() return A.db.loaded[name] == true end,
        function() A.db.loaded[name] = not A.db.loaded[name] or nil; A:RenderPartyLog() end)
    end
  end
  if not any then root:CreateTitle("|cff888888none yet: pair in the options|r") end
  root:CreateTitle("Your characters")
  local mine = {}
  for name in pairs(A.db.mine) do if name ~= U.MyName() then mine[#mine + 1] = name end end
  table.sort(mine)
  for _, name in ipairs(mine) do
    local c = A.db.mine[name]
    root:CreateCheckbox(string.format("%s (%s)", name, tostring(c.level or "?")),
      function() return A.db.loaded[name] == true end,
      function() A.db.loaded[name] = not A.db.loaded[name] or nil; A:RenderPartyLog() end)
  end
end

local function MemberMenu(get, set)
  return function(_, root)
    for _, m in ipairs(window.members or {}) do
      if m.snapshot then
        root:CreateRadio(m.name, function() return get() == m.name end, function() set(m.name); A:RenderPartyLog() end)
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

  local catchBar = CreateFrame("Frame", nil, window.content)
  catchBar:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  catchBar:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
  catchBar:SetHeight(28)
  local whoBox = CreateFrame("DropdownButton", nil, catchBar, "WowStyle1DropdownTemplate")
  whoBox:SetWidth(170)
  whoBox:SetPoint("LEFT", 0, 0)
  whoBox:SetupMenu(MemberMenu(function() return catchWho end, function(v) catchWho = v end))
  local word = ui:Text(catchBar, "GameFontHighlight", "body")
  word:SetPoint("LEFT", whoBox, "RIGHT", 8, 0)
  word:SetText("catching up to")
  local toBox = CreateFrame("DropdownButton", nil, catchBar, "WowStyle1DropdownTemplate")
  toBox:SetWidth(170)
  toBox:SetPoint("LEFT", word, "RIGHT", 8, 0)
  toBox:SetupMenu(MemberMenu(function() return catchTo end, function(v) catchTo = v end))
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
    whoBox:SetDefaultText(catchWho or "")
    toBox:SetDefaultText(catchTo or "")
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
