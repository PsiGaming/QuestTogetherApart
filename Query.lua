-- QuestTogetherApart: /qta query <character> <quest ID> (also "Query quest..." in the minimap button's menu). Asks
-- that character's QuestTogetherApart about one quest, wherever they are, and prints whether they're on it (with
-- their progress, or completed: ready to turn in), whether they've turned it in, and the chain it belongs to (our chain table, for their class) and the chain's first
-- quest (worked out here, Chains.lua). Anyone running QuestTogetherApart answers, paired or not; a private character
-- only answers that it's private. Whispers on the sync prefix (Sync.lua, A.anyoneOps):
--   QUERY   accountID, quest ID, token
--   ANSWER  accountID, quest ID, token, private, on the quest, completed, ready to hand in ("1" or ""), objective
--           texts (~), the quest's title (as their game knows it), their class (for the name's colour)
-- Each asker gets at most one answer a second.

local _, A = ...
local U = A.U

local TIMEOUT = 10
local pending = {}    -- token -> { name, id }
local answeredAt = {} -- asker -> GetTime() of our last answer
local counter = 0

local function Label(id)
  local facts = A:QuestFacts(id)
  local title = A:QuestTitle(id) or (facts and facts.name)
  return title and string.format("\"%s\" (%d)", title, id) or ("quest " .. id)
end

-- The chain of quest `id` for the one asked about (`who`: their class and faction when known).
local function ChainText(id, who)
  local chain = A:QuestChain(id, who)
  if chain == nil then return "unknown (needs QuestTogetherApart Chains, which comes with QuestTogetherApart)" end
  if not chain then return "not part of a chain" end
  return string.format("part %d of %d%s, starting with %s", chain.index[id], #chain.parts,
    chain.label and (" of " .. chain.label) or "", Label(chain.parts[1]))
end

-- This character's answer about quest `id`: private, on the quest, completed, ready to hand in, objective texts.
local function Look(id)
  if A.db.private[U.MyName()] then return true end
  local on = U.Try(C_QuestLog.IsOnQuest, id) == true
  local completed = U.Try(C_QuestLog.IsQuestFlaggedCompleted, id) == true
  local ready, objectives = false, {}
  if on then
    ready = U.Try(C_QuestLog.IsComplete, id) == true
    for _, o in ipairs(U.Try(C_QuestLog.GetQuestObjectives, id) or {}) do
      if type(o) == "table" and type(o.text) == "string" and o.text ~= "" then objectives[#objectives + 1] = o.text end
    end
  end
  return false, on, completed, ready, objectives
end

-- `class`: theirs (from the answer), for the name's colour.
local function Report(name, class, id, private, on, completed, ready, objectives)
  local colored = U.ClassName(name, class or U.ClassOf(name), name)
  A:Print(colored .. ", " .. Label(id) .. ":")
  if private then
    print("   " .. colored .. " is private: no quests shared.")
    return
  end
  local onText = not on and "no" or ready and "yes, completed (ready to turn in)"
    or (#objectives > 0 and ("yes: " .. table.concat(objectives, ", ")) or "yes")
  print("   On it: " .. onText)
  print("   Turned in: " .. (completed and "yes" or "no"))
  print("   Chain: " .. ChainText(id, { class = class or U.ClassOf(name) }))
end

function A:QueryQuest(name, id)
  name, id = U.Name(name), tonumber(id)
  if not name and UnitIsPlayer("target") then name = U.Name(GetUnitName("target", true)) end
  if not name or not id then
    self:Print("/qta query <character's full name> <quest ID>, e.g. /qta query First Last 16876 (or target them and "
      .. "type only the quest ID).")
    return
  end
  self.lastQueried = name
  if name:lower() == (U.MyName() or ""):lower() then
    Report(U.MyName(), nil, id, Look(id))
    return
  end
  counter = counter + 1
  local token = string.format("%x%x", time() % 65536, counter)
  pending[token] = { name = name, id = id }
  self:Whisper(name, "QUERY", id, token)
  self:Print("asking " .. name .. " about " .. Label(id) .. "...")
  C_Timer.After(TIMEOUT, function()
    if not pending[token] then return end
    pending[token] = nil
    self:Print("no answer from " .. name .. " about quest " .. id .. ": they don't run QuestTogetherApart "
      .. "0.1-test.04 or newer, or the name is misspelled.")
  end)
end

-- The game says the character we whispered isn't online (Sync.lua's filter).
function A:OnWhisperNotFound(name)
  for token, p in pairs(pending) do
    if p.name:lower() == name:lower() then
      pending[token] = nil
      self:Print(p.name .. " isn't online (asked about quest " .. p.id .. ").")
    end
  end
end

A.anyoneOps.QUERY = function(sender, f)
  local id, token = tonumber(f[4]), f[5]
  if not id or not token or token == "" then return end
  local now = GetTime()
  if answeredAt[sender] and now - answeredAt[sender] < 1 then return end
  answeredAt[sender] = now
  local private, on, completed, ready, objectives = Look(id)
  local texts = {}
  for n, text in ipairs(objectives or {}) do texts[n] = U.Esc(text) end
  A:Whisper(sender, "ANSWER", id, token, private and "1" or "", on and "1" or "", completed and "1" or "",
    ready and "1" or "", table.concat(texts, "~"), U.Esc(not private and A:QuestTitle(id) or ""),
    not private and select(2, UnitClass("player")) or "")
  A:Debug("query", { dir = "answered", peer = sender, quest = id, private = private or nil })
end

A.anyoneOps.ANSWER = function(sender, f)
  local p = pending[f[5] or ""]
  if not p or p.name:lower() ~= sender:lower() or tonumber(f[4]) ~= p.id then return end
  pending[f[5]] = nil
  local objectives = {}
  for n, text in ipairs(U.Split(f[10] or "", "~")) do objectives[n] = U.Unesc(text) end
  A:RememberQuest(p.id, U.Unesc(f[11] or ""))
  A:SeeAddon(sender, "qta")
  Report(sender, f[12] ~= "" and f[12] or nil, p.id, f[6] == "1", f[7] == "1", f[8] == "1", f[9] == "1", objectives)
end

-- "First Last 16876", or only "16876" for the target (/qta query and the popup).
function A:QueryFromText(text)
  local name, id = (text or ""):match("^%s*(.-)%s+(%d+)%s*$")
  if not id then id = (text or ""):match("^%s*(%d+)%s*$") end
  self:QueryQuest(name ~= "" and name or nil, id)
end

---------------------------------------------------------------------------
-- The popup (minimap button's menu): one box, filled in with the target or the last character asked.
---------------------------------------------------------------------------

local function Submit(text) A:QueryFromText(text) end

StaticPopupDialogs.QUESTTOGETHERAPART_QUERY = {
  text = "Ask a character's QuestTogetherApart about a quest:\ntheir full name, then the quest ID.",
  button1 = OKAY,
  button2 = CANCEL,
  hasEditBox = 1,
  maxLetters = 80,
  OnShow = function(dialog)
    local box = dialog:GetEditBox()
    local name = UnitIsPlayer("target") and U.Name(GetUnitName("target", true)) or A.lastQueried
    box:SetText(name and (name .. " ") or "")
    box:SetFocus()
  end,
  OnAccept = function(dialog) Submit(dialog:GetEditBox():GetText()) end,
  EditBoxOnEnterPressed = function(box)
    Submit(box:GetText())
    box:GetParent():Hide()
  end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

function A:ShowQueryPopup() StaticPopup_Show("QUESTTOGETHERAPART_QUERY") end
