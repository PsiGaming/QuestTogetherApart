-- QuestTogetherApart: the catch-up window. A small window of its own (dragged anywhere, its place saved) for the
-- quest picked to catch up on (Catch up view, right-click "Catch up on this"): its title, where it sits in its
-- chain, and where you and each of the others in the party quest log stand, ahead or behind, each on their own
-- version of the chain. Its thin border turns green once you've caught up with the one you're catching up to: in a
-- chain, as many of its quests turned in as they have; otherwise, the quest picked up. Shown with the checkbox
-- beside the pinned pick in the Catch up view (the opacity slider is there too); its small x closes it (and
-- unticks the box). Redrawn whenever the party quest log would be (A:RenderPartyLog), also while that's closed.

local _, A = ...
local U = A.U

local GREY, GREEN = "|cff999999", "|cff66dd66"
local WIDTH = 240
local frame

function A:CatchWindowSettings()
  self.db.catchup.window = self.db.catchup.window or { shown = false, opacity = 0.9 }
  return self.db.catchup.window
end

-- "[level] Title".
local function Label(id)
  local facts = A:QuestFacts(id)
  local level = A:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or nil
  return (level and ("[" .. level .. "] ") or "") .. (A:QuestTitle(id) or (facts and facts.name) or ("Quest " .. id))
end

-- Where `m` stands on the picked quest: a text and a number to compare (in a chain: its quests they've turned in;
-- otherwise 0 none, 1 in their log, 2 turned in), or nil when no version of it is open to them.
local function Standing(m, pick, chain)
  local v, closed = A:VersionFor(pick, m.who, m.log, m.done)
  if not v then return GREY .. (closed == "faction" and "other faction" or "other class") .. "|r", nil end
  if chain then
    local theirs = A:QuestChain(v, m.who) or chain
    local at, have, count, gap = A:ChainReach(theirs, m.done, m.log)
    if at == 0 then return m.done and "not started" or "none in log", 0 end
    if gap then return count .. " of " .. #theirs.parts .. " done", count end
    return have and ("part " .. at) or (at == #theirs.parts and "chain done") or ("done to part " .. at), count
  end
  local q = m.log and m.log[v]
  if q then return q.complete and (GREEN .. "ready to turn in|r") or "on it", 1 end
  if m.done and m.done[v] then return GREEN .. "turned in|r", 2 end
  return m.done and "not picked up" or "not in log", 0
end

local function Frame()
  if frame then return frame end
  local ui = A.ui
  local settings = A:CatchWindowSettings()
  frame = CreateFrame("Frame", nil, UIParent)
  frame:SetSize(WIDTH, 60)
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint(1)
    settings.point = { point, relativePoint, x, y }
  end)
  local p = settings.point
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER", UIParent, "CENTER", 0, 200) end
  frame.back = frame:CreateTexture(nil, "BACKGROUND")
  frame.back:SetAllPoints()
  -- The thin border: grey, green once caught up.
  frame.edges = {}
  for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
      { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetPoint(side[1])
    t:SetPoint(side[2])
    if side[3] then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
    frame.edges[#frame.edges + 1] = t
  end
  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.title:SetPoint("TOPLEFT", 8, -6)
  frame.title:SetWidth(WIDTH - 28)
  frame.title:SetJustifyH("LEFT")
  frame.title:SetWordWrap(false)
  frame.body = ui:Text(frame, "GameFontHighlightSmall", "body")
  frame.body:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
  frame.body:SetWidth(WIDTH - 16)
  frame.body:SetJustifyH("LEFT")
  -- The small x: closes it and unticks the Catch up view's checkbox.
  local close = CreateFrame("Button", nil, frame)
  close:SetSize(14, 14)
  close:SetPoint("TOPRIGHT", -3, -3)
  close.text = close:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  close.text:SetPoint("CENTER")
  close.text:SetText("x")
  close:SetScript("OnEnter", function(self) self.text:SetFontObject(GameFontHighlightSmall) end)
  close:SetScript("OnLeave", function(self) self.text:SetFontObject(GameFontDisableSmall) end)
  close:SetScript("OnClick", function()
    settings.shown = false
    A:RenderPartyLog()
  end)
  frame.close = close
  -- Hover: the quest tooltip, for the same people.
  frame:SetScript("OnEnter", function(self)
    if self.pick then A:ShowQuestTip(self, self.pick, self.members, nil, nil, "vertical") end
  end)
  frame:Hide()
  return frame
end

function A:UpdateCatchWindow()
  if not self.db or self.off or not self.ui then return end
  local settings = self:CatchWindowSettings()
  if not settings.shown and not frame then return end
  local members = self:PartyMembers()
  local who, to = self:CatchUpPair(members)
  local pick = who and self:CatchUpPick(who)
  if not settings.shown or not pick then
    if frame then frame:Hide() end
    return
  end
  local f = Frame()
  local ui = self.ui
  local mine = self:VersionFor(pick, who.who, who.log, who.done) or pick
  local chain = self:ChainsAvailable() and self:QuestChain(mine, who.who) or nil
  local lines = {}
  if chain then
    local here = chain.index[mine]
    lines[#lines + 1] = string.format("%s: part %d of %d", chain.label or "Quest chain", here, #chain.parts)
    for s, stage in ipairs(chain.stages or {}) do
      if here >= stage.from and here <= stage.to then
        local c = A.STAGE_COLOURS
        lines[#lines + 1] = string.format("%sStage %d of %d:|r %s%s|r", c[1], s, #chain.stages, c[2], stage.name)
      end
    end
  end
  local myText, myCount = Standing(who, pick, chain)
  lines[#lines + 1] = (who.kind == "me" and "You" or A.TipName(who)) .. ": " .. myText
  -- The one you're catching up to first, then the others.
  local others = {}
  if to then others[1] = to end
  for _, m in ipairs(members) do
    if m ~= who and m ~= to and m.snapshot then others[#others + 1] = m end
  end
  local caughtUp
  for _, m in ipairs(others) do
    local text, count = Standing(m, pick, chain)
    if chain and count and myCount then
      local diff = count - myCount
      local path = A:OnOtherPath(A:QuestChain(A:VersionFor(pick, m.who, m.log, m.done), m.who) or chain, m.done, m.log,
        chain, who.done, who.log)
      text = text .. ", " .. (path and ("on path " .. path) or diff > 0 and (diff .. " ahead") or diff < 0 and (-diff .. " behind") or "same as you")
    end
    lines[#lines + 1] = A.TipName(m) .. ": " .. text
    if m == to then
      caughtUp = myCount ~= nil and (chain and count ~= nil and myCount >= count or not chain and myCount >= 1)
    end
  end
  if to and caughtUp then lines[#lines + 1] = GREEN .. "Caught up with " .. A.TipName(to) .. GREEN .. "|r" end
  f.pick, f.members = pick, members
  f.title:SetText(Label(pick))
  f.body:SetText(table.concat(lines, "\n"))
  local back = ui:Color("window")
  f.back:SetColorTexture(back[1], back[2], back[3], settings.opacity or 0.9)
  local edge = caughtUp and { 0.4, 0.87, 0.4 } or ui:Color("line")
  for _, t in ipairs(f.edges) do t:SetColorTexture(edge[1], edge[2], edge[3], 1) end
  f:SetHeight(math.ceil((f.title:GetStringHeight() or 12) + (f.body:GetStringHeight() or 12) + 16))
  f:Show()
end

A:On("PLAYER_LOGIN", function()
  if A.off or not A.db then return end
  -- Once the party and friends' data are in.
  C_Timer.After(3, function() A:UpdateCatchWindow() end)
end)
