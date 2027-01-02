-- QuestTogetherApart: link a quest (/qta link [name or ID], or "Link quest..." in the minimap button's menu). A small
-- window with a search box: the ten best matches while you type, by name or quest ID. Hovering one shows who's how far
-- (the quest tooltip, Shift for its chain); Enter or a click puts its link into your current chat, for you to send.
-- The search looks through our quest table (QuestTogetherApart_Quests) and the titles seen in game (db.quests).
-- The server takes the link out of a message when the sender isn't on the quest (seen in game), so such a quest goes out as
-- text, "[Name (ID)]", which everyone's QuestTogetherApart shows as a link; so does Questie.

local _, A = ...
local U = A.U

local RESULTS, ROW = 10, 20
local DONE, HAVE, GREY = "|cff73f280", "|cffffd447", "|cff999999"
local window, selected

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------

local names -- { { id, name, lower-case name }, ... }, made at the first search
local function Names()
  if names then return names end
  names = {}
  local d = A:QuestData()
  for id, name in pairs(d and d.name or {}) do names[#names + 1] = { id, name, name:lower() } end
  for id, q in pairs(A.db.quests) do
    if q.t and not (d and d.name[id]) then names[#names + 1] = { id, q.t, q.t:lower() } end
  end
  return names
end

-- How well `lower` matches `text` (lower is better): the whole name, its start, the start of a word, anywhere; else nil.
local function Match(lower, text)
  local at = lower:find(text, 1, true)
  if not at then return nil end
  if at == 1 then return #lower == #text and 1 or 2 end
  return lower:find("%f[%w]" .. text:gsub("%p", "%%%0")) and 3 or 4
end

-- The best matches for `text`, at most RESULTS: { { id, name, open = can you take it, have = in your log } }. Quests in
-- your log first, then those you can take, by how well they match, then the nearest to your level.
function A:SearchQuests(text)
  text = (text or ""):lower():match("^%s*(.-)%s*$")
  local number = tonumber(text:match("^%d+$"))
  if text == "" or (not number and #text < 2) then return {} end
  local found, me = {}, self:Me()
  local level = UnitLevel("player") or 0
  for _, q in ipairs(Names()) do
    local id = q[1]
    local match = number and (id == number and 0 or tostring(id):sub(1, #text) == text and 5) or Match(q[3], text)
    if match then found[#found + 1] = { id = id, name = q[2], match = match } end
  end
  for _, r in ipairs(found) do
    local facts = self:QuestFacts(r.id)
    r.open = self:QuestOpenTo(r.id, me) == true
    r.have = U.Try(C_QuestLog.IsOnQuest, r.id) == true
    r.away = math.abs((facts and facts.level or 0) - level)
    r.rank = (r.match == 0 and 0) or (r.have and 1) or (r.open and 2) or 3
  end
  table.sort(found, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.match ~= b.match then return a.match < b.match end
    if a.away ~= b.away then return a.away < b.away end
    return a.id < b.id
  end)
  for n = #found, RESULTS + 1, -1 do found[n] = nil end
  return found
end

---------------------------------------------------------------------------
-- The link
---------------------------------------------------------------------------

local function NameOf(id)
  local facts = A:QuestFacts(id)
  return (facts and facts.name) or A:QuestTitle(id), A:QuestLevel(id) or (facts and facts.level) or 0
end

-- What to write in chat for a quest: the game's link while you're on it, else the text.
function A:QuestLink(id)
  if U.Try(C_QuestLog.IsOnQuest, id) == true then
    local link = U.Try(rawget(_G, "GetQuestLink"), id)
    if type(link) == "string" and link:find("|Hquest:" .. id .. ":", 1, true) then return link end
  end
  local name = NameOf(id)
  return name and string.format("[%s (%d)]", name, id) or nil
end

-- "[Name (ID)]" in a chat message -> a link, when that is the quest's name; also with its level first, "[[60] Name (ID)]".
local function Linked(name, id)
  local ours, level = NameOf(tonumber(id))
  if not ours or ours:lower() ~= name:lower() then return nil end
  return string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", id, level, ours)
end
function A:LinkQuestTexts(text)
  if not text:find("%(%d+%)%]") then return text end
  text = text:gsub("%[%[%d+[^%[%]|]*%] ([^%[%]|]+) %((%d+)%)%]", Linked)
  return (text:gsub("%[([^%[%]|]+) %((%d+)%)%]", Linked))
end

local function Filter(_, _, text, ...)
  if issecretvalue and issecretvalue(text) or type(text) ~= "string" then return false end
  local linked = A:LinkQuestTexts(text)
  if linked == text then return false end
  return false, linked, ...
end
A:On("PLAYER_LOGIN", function()
  if A.off or not A.db then return end
  for _, kind in ipairs({ "SAY", "YELL", "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "RAID_WARNING", "INSTANCE_CHAT",
      "INSTANCE_CHAT_LEADER", "GUILD", "OFFICER", "WHISPER", "WHISPER_INFORM", "BN_WHISPER", "BN_WHISPER_INFORM", "CHANNEL" }) do
    U.AddChatFilter("CHAT_MSG_" .. kind, Filter)
  end
end)

-- Into the chat box you're writing in, else a newly opened one on your current channel.
function A:LinkQuest(id)
  local link = self:QuestLink(id)
  if not link then return false end
  if window then window:Hide() end
  if not ChatFrameUtil.InsertLink(link) then ChatFrameUtil.OpenChat(link) end
  return true
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function Select(n)
  selected = window.found[n] and n or nil
  for k, row in ipairs(window.rows) do row.mark:SetShown(k == selected) end
end

local function Refresh()
  local text = window.box:GetText()
  window.found = A:SearchQuests(text)
  local done = A.db.mine[U.MyName()]
  done = done and done.completed and U.IDSet(done.completed) or {}
  for n, row in ipairs(window.rows) do
    local r = window.found[n]
    row.id = r and r.id
    row:SetShown(r ~= nil)
    if r then
      local facts, start = A:QuestFacts(r.id), A:QuestStart(r.id)
      local level = facts and facts.level ~= 0 and facts.level or A:QuestLevel(r.id)
      local colour = r.have and HAVE or done[r.id] and DONE or not r.open and GREY or "|cffffffff"
      row.name:SetText((level and ("[" .. level .. "] ") or "") .. colour .. r.name .. "|r")
      row.you = "You: " .. (r.have and (U.Try(C_QuestLog.IsComplete, r.id) == true and "ready to turn in" or "on it")
        or done[r.id] and "turned in" or r.open and "not picked up" or "can't take this quest")
      row.info:SetText((r.have and "in your log, " or done[r.id] and "turned in, " or not r.open and "not for you, " or "")
        .. (start and start.zone and (start.zone .. ", ") or "") .. r.id)
    end
  end
  window.hint:SetText(#window.found > 0 and "Enter or click: link in chat. Hover: progress, Shift: chain."
    or text:match("^%s*$") and "Type part of a quest's name, or its ID." or "No quest found.")
  Select(1)
end

local function Window()
  if window then return window end
  local ui = A.ui
  window = ui:Window("QuestTogetherApartLinkQuest", "Link a quest", 460, 330, "linkQuest", 380, 330)
  window.found = {}
  local box = CreateFrame("EditBox", nil, window.content, "InputBoxTemplate")
  box:SetPoint("TOPLEFT", 20, -8)
  box:SetPoint("TOPRIGHT", -16, -8)
  box:SetHeight(22)
  box:SetAutoFocus(false)
  box:SetMaxLetters(80)
  box:SetScript("OnTextChanged", Refresh)
  box:SetScript("OnEnterPressed", function()
    local r = window.found[selected or 0]
    if r then A:LinkQuest(r.id) end
  end)
  box:SetScript("OnEscapePressed", function() window:Hide() end)
  box:SetScript("OnArrowPressed", function(_, key)
    if #window.found == 0 then return end
    local step = key == "DOWN" and 1 or key == "UP" and -1 or 0
    Select(((selected or 1) - 1 + step) % #window.found + 1)
  end)
  window.box = box
  window.rows = {}
  for n = 1, RESULTS do
    local row = CreateFrame("Button", nil, window.content)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 12, -36 - (n - 1) * ROW)
    row:SetPoint("TOPRIGHT", -12, -36 - (n - 1) * ROW)
    row.mark = row:CreateTexture(nil, "BACKGROUND")
    row.mark:SetAllPoints()
    row.mark:SetColorTexture(1, 1, 1, 0.12)
    row.info = ui:Text(row, "GameFontHighlightSmall", "muted")
    row.info:SetPoint("RIGHT", -4, 0)
    row.info:SetJustifyH("RIGHT")
    row.name = ui:Text(row, "GameFontHighlightSmall", "body")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row.info, "LEFT", -8, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
      Select(n)
      A:ShowQuestTip(self, self.id, nil, nil, { self.you }, window)
    end)
    row:SetScript("OnClick", function(self) A:LinkQuest(self.id) end)
    window.rows[n] = row
  end
  window.hint = ui:Text(window.footer, "GameFontHighlightSmall", "muted")
  window.hint:SetPoint("LEFT", 12, 0)
  return window
end

-- `text`: what to search for at once.
function A:ShowLinkQuest(text)
  local w = Window()
  w:Show()
  w.box:SetText(text or "")
  Refresh()
  w.box:SetFocus()
end
