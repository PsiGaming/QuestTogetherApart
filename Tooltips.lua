-- QuestTogetherApart: quest tooltips. Hovering one of your quests in the world map's quest list, Blizzard's quest
-- tracker or Questie's tracker shows a small tooltip of ours right above the game's (or Questie's) own, headed by the
-- quest's title in the game's difficulty colour: for each
-- party member and paired friend, whether they're on the quest and how far, from QuestTogetherApart's data, which
-- has no range limit (the game's own party progress only knows members in range). Holding Shift adds the quest's
-- chain (our chain table, Chains.lua): its name, the stage this part is in (other stages one line each) or a window
-- around it for a long chain, numbered, this one highlighted, and how far each of them is in their own version of
-- it, ahead of or behind you. Each person's state is on their own version of the quest (another class's or
-- faction's version of the same step), or "other class" / "other faction". The party
-- quest log's quest rows show the same tooltip for its columns (A:ShowQuestTip).
-- Who is listed:
--   party members with data, from the best source (A:PartySource). With "Leave to the game" (General page,
--     tooltips.nearby), members the game lists itself (in range and on the quest) are left out.
--   paired friends who aren't in the party, chosen per character of yours (Friends page, db.tipPicks): their
--     online character first; else the character you picked; else ("Online Char") their characters with the quest in
--     their log. "Don't show" leaves them out.
-- A tooltip of our own rather than lines added to theirs: Questie redraws its tracker tooltip twice a second, and
-- Shift needs a redraw; ours redraws by itself and leaves Blizzard's and Questie's alone. Above, so the mouse
-- pointer doesn't cover it (below only when there's no room). It hides when the mouse leaves what it belongs to.
-- Hooks: Blizzard's EventRegistry callbacks "QuestMapLogTitleButton.OnEnter" (the map's quest list) and
-- "OnQuestBlockHeader.OnEnter" (the tracker), fired after their own tooltip is set up; Questie's
-- TrackerQuestTooltip.Show (a Questie internal, looked up through QuestieLoader: fails silently when it changes);
-- SetItemRef, which every click on a chat link goes through ("Quest links in chat").

local _, A = ...
local U = A.U

local GREY, GREEN = "|cff999999", "|cff66dd66"
-- Chains (Shift): the chain's name in the game's gold; the current stage as "Stage 1 of 2:" in light blue and its
-- name in white; each part turned in (green, with the ready-check tick), in your log (yellow) or still to do
-- (light grey).
local CHAIN, STAGE, STAGE_NAME = "|cffffd100", "|cff8ec5ff", "|cffffffff"
local DONE, HAVE, TODO = "|cff73f280", "|cffffd447", "|cffb4b4b4"
A.STAGE_COLOURS = { STAGE, STAGE_NAME } -- the catch-up window writes its stage line the same way
local TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"
local tip, hover, watch = nil, nil, 0

-- Priests' white blends with the tooltip's text: their colour here is an option (Appearance page).
local PRIEST = { lavender = "|cffd9ccff", cream = "|cfffff2cc" }
A.PRIEST_COLOURS = PRIEST

-- `text`: the first name by default.
local function Name(p, text)
  local class = U.ClassOf(p.name, p.snapshot)
  local colour = class == "PRIEST" and PRIEST[A.db.tooltips.priest or "white"]
  if colour then return colour .. U.ClassName(p.name, nil, text) .. "|r" end
  return U.ClassName(p.name, class, text)
end
A.TipName = Name -- the catch-up window names people the same way

-- How long ago `at` was, long or short as the option (General page) says.
function A:Age(at) return U.Age(at, self.db.tooltips.times == "short") end

-- Quest `id`'s title colour, as the game's quest log colours it (by difficulty for you); else by its level.
local function TitleColour(id)
  local get = C_PlayerInfo and C_PlayerInfo.GetContentDifficultyQuestForPlayer
  local have = rawget(_G, "HaveQuestData")
  local difficulty = get and (not have or have(id)) and U.Try(get, id)
  local colourOf = rawget(_G, "GetDifficultyColor")
  if difficulty and colourOf then return colourOf(difficulty) end
  local facts = A:QuestFacts(id)
  local byLevel = rawget(_G, "GetQuestDifficultyColor")
  if facts and facts.level and facts.level > 0 and byLevel then return byLevel(facts.level) end
end

local function Title(id)
  local facts = A:QuestFacts(id)
  return A:QuestTitle(id) or (facts and facts.name) or ("Quest " .. id)
end

-- The tooltip's heading: "[level] Title", as the game's quest log writes it.
local function Label(id, title)
  local facts = A:QuestFacts(id)
  local level = A:QuestLevel(id) or (facts and facts.level ~= 0 and facts.level) or nil
  return (level and ("[" .. level .. "] ") or "") .. (title or Title(id))
end

-- A snapshot's quest log and completed quests as sets (completed: nil when not known).
local function Sets(snapshot)
  local log = {}
  for _, q in ipairs(snapshot.quests or {}) do log[q.id] = q end
  return log, snapshot.completed and U.IDSet(snapshot.completed) or nil
end

-- Has quest `id` (any class's or faction's version of it) in their log.
local function HasQuest(snapshot, id)
  local versions = {}
  for _, v in ipairs(A:QuestVersions(id)) do versions[v] = true end
  for _, q in ipairs(snapshot.quests or {}) do if versions[q.id] then return true end end
  return false
end

local function WhoOf(p)
  p.who = p.who or A:WhoOf(p.name, p.snapshot)
  return p.who
end

-- "Hunter" for "HUNTER".
local function ClassText(class)
  local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  return names and names[class] or (class:sub(1, 1) .. class:sub(2):lower())
end

-- " (Hunter version)" when `v` is another class's version of quest `id`.
local function VersionNote(v, id)
  local class = v ~= id and A:QuestClass(v)
  return class and ("  " .. GREY .. "(" .. ClassText(class) .. " version)|r") or ""
end

local Redraw -- SafeDraw, below

---------------------------------------------------------------------------
-- Who and what
---------------------------------------------------------------------------

-- A paired friend's characters to list for quest `id` (none when left out), each { name, snapshot, note }.
local function FriendCharacters(person, pick, id)
  local names = {}
  for name in pairs(person.characters) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    if A:IsOnline(name) then return { { name = name, snapshot = person.characters[name], note = "online" } } end
  end
  local s = pick and person.characters[pick]
  if s then return { { name = pick, snapshot = s, note = A:SnapshotAge(s) } } end
  local out = {}
  for _, name in ipairs(names) do
    local c = person.characters[name]
    if HasQuest(c, id) then out[#out + 1] = { name = name, snapshot = c, note = A:SnapshotAge(c) } end
  end
  return out
end

local function People(id)
  local list, inGroup = {}, {}
  local me = U.MyName()
  local own = A.db.mine[me]
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = (raid and "raid" or "party") .. i
    local name = U.Name(GetUnitName(unit, true))
    if name and name ~= me then
      inGroup[name] = true
      local snapshot, note = A:PartySource(name, own)
      local gameLists = A.db.tooltips.nearby == "game" and U.Try(C_QuestLog.IsUnitOnQuest, unit, id) == true
      if snapshot and not gameLists then list[#list + 1] = { name = name, snapshot = snapshot, note = note } end
    end
  end
  local picks = A.db.tipPicks[me] or {}
  local friends = {}
  for accountID, person in pairs(A.db.people) do
    local grouped = false
    for name in pairs(person.known or {}) do if inGroup[name] then grouped = true end end
    local pick = picks[accountID]
    if pick ~= "off" and not grouped then
      for _, c in ipairs(FriendCharacters(person, pick, id)) do friends[#friends + 1] = c end
    end
  end
  table.sort(friends, function(a, b) return a.name < b.name end)
  for _, f in ipairs(friends) do list[#list + 1] = f end
  return list
end

-- Their state on their own version of quest `id`.
local function Progress(lines, p, id)
  local log, done = Sets(p.snapshot)
  local name = Name(p)
  local v, closed = A:VersionFor(id, WhoOf(p), log, done)
  if not v then
    lines[#lines + 1] = name .. ": " .. GREY .. (closed == "faction" and "other faction" or "other class") .. "|r"
    return
  end
  local q = log[v]
  if A:FocusOf(p.name) == v then name = A:FocusDot(U.ClassOf(p.name, p.snapshot)) .. name end
  local note = (p.kind ~= "me" and VersionNote(v, id) or "")
    .. (p.note and p.kind ~= "me" and ("  " .. GREY .. p.note .. "|r") or "")
  id = v
  if q and q.complete then
    lines[#lines + 1] = name .. ": " .. GREEN .. "ready to turn in|r" .. note
  elseif q then
    lines[#lines + 1] = name .. ": on it" .. note
    for _, o in ipairs(q.objectives or {}) do
      lines[#lines + 1] = "    " .. (o.finished and GREEN or "") .. tostring(o.text) .. (o.finished and "|r" or "")
    end
  elseif done and done[id] then
    lines[#lines + 1] = name .. ": " .. GREEN .. "turned in|r" .. note
  elseif done then
    lines[#lines + 1] = name .. ": not picked up" .. note
  else
    lines[#lines + 1] = name .. ": not in log" .. note
  end
end

-- A long chain without stages shows a window around this part.
local BEFORE, AFTER, LONG = 3, 6, 12
local SPLITS = 5 -- other chains listed at most

-- Your own log and turned-in quests (sets, changed here) as the game has them now, for quests `ids`: the saved ones are
-- behind in combat and for a moment after each change.
local function Live(ids, log, done)
  local stale
  for _, q in ipairs(ids) do
    local on, turnedIn = U.Try(C_QuestLog.IsOnQuest, q), U.Try(C_QuestLog.IsQuestFlaggedCompleted, q)
    if (on == true) ~= (log[q] ~= nil) or (turnedIn == true and done and not done[q]) then stale = stale or q end
    if on == true then log[q] = log[q] or true elseif on == false then log[q] = nil end
    if turnedIn == true and done then done[q] = true end
  end
  if stale and not InCombatLockdown() then
    A:Debug("stale", { quest = stale, due = A.captureDue, syncedAt = (A.db.mine[U.MyName()] or {}).syncedAt, now = time() })
    A:CaptureSoon("progress")
  end
end

-- The quests a lead-in connects `id` with. True when there are any.
local function LeadInLines(lines, id, who)
  local any = false
  for _, l in ipairs(A:LeadIns(id, who)) do
    any = true
    if l.lead == id then
      lines[#lines + 1] = STAGE .. "Optional, leads to:|r " .. Title(l.to)
      if l.after then lines[#lines + 1] = STAGE .. "Comes after:|r " .. Title(l.after) end
    else
      lines[#lines + 1] = STAGE .. "Comes after:|r " .. Title(l.after) .. ", " .. Title(l.lead) .. " " .. GREY .. "(optional)|r"
    end
  end
  return any
end

-- Where you are in `chain`, for its first line: `yours` your parts in your log, `closed`: you can't do this chain.
local function Where(chain, yours, done, closed)
  local total = #chain.parts
  if #yours > 0 and not closed then
    return "you're on part" .. (#yours > 1 and "s " or " ") .. table.concat(yours, ", ", 1, math.max(1, #yours - 1))
      .. (#yours > 1 and (" and " .. yours[#yours]) or "") .. " of " .. total
  end
  if closed or not done then return total .. " parts" end
  local count = select(3, A:ChainReach(chain, done, {}))
  if count == total then return total .. " parts, all done" end
  return count == 0 and (total .. " parts, not started") or (count .. " of " .. total .. " parts done")
end

local titlesAsked = {}
-- Adds quest `id`'s chain to `lines`; true when it has one.
local function Chain(lines, id, people)
  if not A:ChainsAvailable() then
    lines[#lines + 1] = GREY .. "Chains need QuestTogetherApart Quests (restart the game).|r"
    return
  end
  local me = A:Me()
  local own = A.db.mine[U.MyName()] or {}
  local myLog, myDone = Sets(own)
  Live(A:QuestVersions(id), myLog, myDone)
  local mine = A:VersionFor(id, me, myLog, myDone)
  -- A quest you can't take (another class's, say): its chain as those who can take it have it.
  local taker = me
  if not mine then mine, me = id, A:TakerOf(id) end
  local chain = A:QuestChain(mine, me)
  if not chain then
    if LeadInLines(lines, mine, me) then return true end
    lines[#lines + 1] = "No quest chain"
    return
  end
  local all = {}
  for _, q in ipairs(chain.parts) do
    all[#all + 1] = q
    for _, o in ipairs(chain.either[q] or {}) do all[#all + 1] = o end
  end
  Live(all, myLog, myDone)
  local here, total = chain.index[mine], #chain.parts
  -- Where each of the others is in their own version of the chain; who has which part in their log.
  local reach, onPart = {}, {}
  for _, p in ipairs(people) do
    if p.kind ~= "me" then
      local log, done = Sets(p.snapshot)
      local r = { done = done, log = log }
      r.v, r.closed = A:VersionFor(mine, WhoOf(p), log, done)
      if r.v then
        r.theirs = A:QuestChain(r.v, WhoOf(p)) or chain
        r.at, r.have, r.count, r.gap = A:ChainReach(r.theirs, done, log)
        -- On several at once where the chain has more than one way.
        for n = 1, #r.theirs.parts do
          if A:ChainPart(r.theirs, n, log) then
            onPart[n] = onPart[n] or {}
            table.insert(onPart[n], p)
          end
        end
      end
      reach[p] = r
    end
  end
  -- " (Arya)" after a part one person is on; " (Arya, Bran)" when several are.
  local function OnIt(n)
    local list = onPart[n]
    if not list then return "" end
    local names = {}
    for _, p in ipairs(list) do
      local first = p.name:match("^(%S+)") or p.name
      names[#names + 1] = Name(p, #list > 1 and first:sub(1, 4) or first)
    end
    return "  " .. GREY .. "(|r" .. table.concat(names, GREY .. ", |r") .. GREY .. ")|r"
  end
  local shown, pathShown = {}, nil
  -- Your own parts, in your log: one, or several where the chain has more than one way.
  local yours = {}
  for n = 1, total do if A:ChainPart(chain, n, myLog) then yours[#yours + 1] = n end end
  local function Yours(from, to)
    for _, n in ipairs(yours) do if n >= from and n <= to then return HAVE .. "> |r" end end
    return ""
  end
  -- Each part in the colour of where you are with it: turned in (with a tick), in your log (with an arrow: you are
  -- here), or still to do. The part looked at says so when it isn't one you're on (a link in chat, say).
  local function Part(n)
    local q, path = chain.parts[n], chain.paths[n]
    shown[#shown + 1] = q
    -- Ways that run side by side: a heading each, and where they meet again.
    if path and pathShown ~= path.from then
      lines[#lines + 1] = string.format("    %sPath %d of %d:|r", STAGE, path.n, path.of)
    elseif not path and pathShown then
      lines[#lines + 1] = string.format("    %s%s needed for:|r", STAGE, chain.paths[n - 1].of == 2 and "Both" or "All")
    end
    pathShown = path and path.from
    local colour, tick, title = TODO, "", Title(q)
    local on = A:ChainPart(chain, n, myLog)
    if on then colour = HAVE
    elseif A:ChainPart(chain, n, myDone) then colour, tick = DONE, " " .. TICK end
    -- Any one of several is enough.
    local others = #(chain.either[q] or {})
    if others == 1 then
      shown[#shown + 1] = chain.either[q][1]
      if Title(chain.either[q][1]) ~= title then title = title .. " or " .. Title(chain.either[q][1]) end
    elseif others > 1 then title = title .. " (or " .. others .. " others)" end
    lines[#lines + 1] = string.format("    %s%s%s%d. %s|r%s", path and "  " or "", on and (HAVE .. "> |r") or "", colour, n, title, tick)
      .. (n == here and not on and ("  " .. STAGE_NAME .. "<- viewing|r") or "") .. OnIt(n)
  end
  lines[#lines + 1] = string.format("%s%s|r", CHAIN, chain.label or "Quest chain")
    .. (total > 1 and ": " .. Where(chain, yours, myDone, me ~= taker) or "")
  if #chain.stages > 0 then
    -- Named stages: the one this part is in, listed; the others one line each.
    for s, stage in ipairs(chain.stages) do
      local count = stage.to - stage.from + 1
      if here >= stage.from and here <= stage.to then
        lines[#lines + 1] = string.format("%sStage %d of %d:|r %s%s|r", STAGE, s, #chain.stages, STAGE_NAME, stage.name)
        for n = stage.from, stage.to do Part(n) end
      else
        lines[#lines + 1] = string.format("    %s%sStage %d: %s (%d %s)|r", Yours(stage.from, stage.to), GREY, s, stage.name,
          count, count == 1 and "quest" or "quests")
      end
    end
  elseif total > LONG then
    local from, to = math.max(1, here - BEFORE), math.min(total, here + AFTER)
    -- All of the paths this part is one of, and what's right before and after them.
    local path = chain.paths[here]
    if path and path.last - path.first < LONG then
      from, to = math.max(1, math.min(from, path.first - 1)), math.min(total, math.max(to, path.last + 1))
    end
    if from > 1 then lines[#lines + 1] = string.format("    %s%s... %d earlier quests|r", Yours(1, from - 1), GREY, from - 1) end
    for n = from, to do Part(n) end
    if to < total then lines[#lines + 1] = string.format("    %s%s... %d more quests|r", Yours(to + 1, total), GREY, total - to) end
  else
    for n = 1, total do Part(n) end
  end
  -- Where it splits: other chains that start from this quest or from the chain's last one.
  local splits = A:ChainSplits(chain, mine, me)
  if #splits > 0 then
    lines[#lines + 1] = STAGE .. (#splits == 1 and "Also leads to:|r" or "Leads on to separate chains:|r")
    for n, split in ipairs(splits) do
      if n > SPLITS then lines[#lines + 1] = GREY .. "    ... and " .. (#splits - SPLITS) .. " more|r"; break end
      shown[#shown + 1] = split.id
      lines[#lines + 1] = string.format("    %s%s|r%s", TODO, Title(split.id),
        (split.count > 1 and ("  " .. GREY .. "(" .. split.count .. " quests)|r") or "")
        .. (split.via and ("  " .. GREY .. "(through " .. Title(split.via) .. ", optional)|r") or ""))
    end
  end
  LeadInLines(lines, mine, me)
  -- Titles the game hasn't given yet: asked for once, the tooltip redrawn when they're in.
  local unknown = {}
  for _, q in ipairs(shown) do
    if not A:QuestTitle(q) and not titlesAsked[q] then titlesAsked[q] = true; unknown[#unknown + 1] = q end
  end
  if #unknown > 0 then A:RequestTitles(unknown, function() if Redraw then Redraw() end end) end

  -- Where each of them is in their own version of the chain.
  for _, p in ipairs(people) do
    if p.kind ~= "me" then lines[#lines + 1] = " "; break end
  end
  local _, _, myCount = A:ChainReach(chain, myDone, myLog)
  for _, p in ipairs(people) do
    local r = reach[p]
    if r then
      local text
      if not r.v then
        text = GREY .. (r.closed == "faction" and "other faction" or "other class") .. "|r"
      else
        if r.at == 0 then
          text = r.done and "not started" or "none in log"
        else
          local where = r.gap and (r.count .. " of " .. #r.theirs.parts .. " done") or r.have and ("part " .. r.at) or (r.at == #r.theirs.parts and "chain done")
            or ("done to part " .. r.at)
          local diff = r.count - myCount
          local path = A:OnOtherPath(r.theirs, r.done, r.log, chain, myDone, myLog)
          text = where .. ", " .. (path and ("on path " .. path) or diff > 0 and (diff .. " ahead") or diff < 0 and (-diff .. " behind")
            or "same as you")
        end
        text = text .. VersionNote(r.v, mine)
      end
      lines[#lines + 1] = Name(p) .. ": " .. text
    end
  end
  return true
end

---------------------------------------------------------------------------
-- The tooltip
---------------------------------------------------------------------------

-- The top of `frame` in UIParent's coordinates.
local function Top(frame)
  local top = frame:GetTop()
  if not top then return nil end
  return top * frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

-- Puts `t` right above `anchor` (`gap` between them), or below it when there's no room above.
local function PlaceAbove(t, anchor, gap)
  t:ClearAllPoints()
  t:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, gap)
  t:Show()
  local top, screen = Top(anchor), UIParent:GetTop()
  if top and screen and top + (t:GetHeight() or 0) > screen then
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
  end
end

-- `list` without the people whose quests aren't known.
local function Known(list)
  local people = {}
  for _, p in ipairs(list) do if p.snapshot then people[#people + 1] = p end end
  return people
end

-- `t`'s heading: the quest's title in its difficulty colour.
local function Heading(t, id, title)
  local colour = TitleColour(id) or { r = 1, g = 1, b = 1 }
  t:AddLine(Label(id, title), colour.r, colour.g, colour.b)
end

local SafeDraw
local function Draw()
  if not hover then return end
  local owner = hover.owner
  if not owner:IsVisible() or not owner:IsMouseOver() then
    hover = nil
    if tip then tip:Hide() end
    return
  end
  local people = Known(hover.people or People(hover.id))
  local lines, wrap = {}, {}
  for _, p in ipairs(people) do Progress(lines, p, hover.id) end
  -- The view's own lines (Catch up: where it starts, what it needs), wrapped when long.
  for _, line in ipairs(hover.extra or {}) do
    lines[#lines + 1] = line
    wrap[#lines] = true
  end
  if IsShiftKeyDown() then
    if #lines > 0 then lines[#lines + 1] = " " end
    Chain(lines, hover.id, people)
  elseif #lines > 0 and A:ChainsAvailable() then
    local me = A:Me()
    local mine = A:VersionFor(hover.id, me) or hover.id
    local chain = A:QuestChain(mine, me)
    if chain then
      lines[#lines + 1] = GREY .. "Shift: " .. (chain.label or "quest chain") .. (#chain.parts > 1
        and string.format(", part %d of %d", chain.index[mine], #chain.parts) or "") .. "|r"
    end
  end
  if #lines == 0 then
    if tip then tip:Hide() end
    return
  end
  if not tip then
    tip = CreateFrame("GameTooltip", "QuestTogetherApartQuestTooltip", UIParent, "GameTooltipTemplate")
    tip:SetScript("OnUpdate", function(_, elapsed)
      watch = watch + elapsed
      if watch < 0.1 then return end
      watch = 0
      -- Gone when the mouse leaves; placed again when the tooltip it sits on goes away.
      if not hover or not hover.owner:IsVisible() or not hover.owner:IsMouseOver() then
        hover = nil
        tip:Hide()
      elseif hover.on and not hover.on:IsShown() then
        SafeDraw()
      end
    end)
  end
  local main = hover.main
  local on = main and main:IsShown() and main or nil
  local anchor = on or owner
  tip:SetOwner(owner, "ANCHOR_NONE")
  Heading(tip, hover.id, hover.title)
  for n, line in ipairs(lines) do tip:AddLine(line, 0.85, 0.85, 0.85, wrap[n]) end
  tip:ClearAllPoints()
  local side = hover.side
  if side == "vertical" then
    -- The catch-up window: below it while it's in the top half of the screen, above it in the bottom half.
    local top, screen = Top(owner), UIParent:GetTop()
    if top and screen and top - (owner:GetHeight() or 0) / 2 > screen / 2 then
      tip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    else
      tip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 2)
    end
    tip:Show()
  elseif side and side:GetLeft() and owner:GetLeft() then
    -- Beside a window's list (the party quest log): level with the hovered line, outside the window on its left
    -- (its right when there's no room), so the list stays readable. Offsets in the tooltip's own scale.
    local tipScale = tip:GetEffectiveScale()
    local function X(frame, edge) return frame[edge](frame) * frame:GetEffectiveScale() / tipScale end
    local width = tip:GetWidth() or 0
    tip:Show()
    width = tip:GetWidth() or width
    if X(side, "GetLeft") - width - 4 >= 0 then
      tip:SetPoint("TOPRIGHT", owner, "TOPLEFT", -(X(owner, "GetLeft") - X(side, "GetLeft")) - 4, 0)
    else
      tip:SetPoint("TOPLEFT", owner, "TOPRIGHT", X(side, "GetRight") - X(owner, "GetRight") + 4, 0)
    end
    tip:Show()
  else
    PlaceAbove(tip, anchor, on and 0 or 2)
  end
  hover.on = on
end

-- Errors go to the debug data only, and end the hover (no error every tenth of a second).
SafeDraw = function()
  local ok, err = pcall(Draw)
  if not ok then
    hover = nil
    if tip then tip:Hide() end
    A:Debug("error", { where = "tooltip", message = tostring(err) })
  end
end

---------------------------------------------------------------------------
-- Quest links in chat
---------------------------------------------------------------------------

-- Above the window a clicked quest link opens (ItemRefTooltip, filled by the game or by Questie): the same content
-- as with Shift held, for as long as that window shows the quest. A tooltip of its own, so hovering a quest
-- meanwhile doesn't take it away.
local linkTip, linkID, linkWatch = nil, nil, 0

local function HideLink()
  linkID = nil
  if linkTip then linkTip:Hide() end
end

local function LinkFailed(err)
  HideLink()
  A:Debug("error", { where = "link tooltip", message = tostring(err) })
end

local function DrawLink()
  local people, lines = Known(People(linkID)), {}
  for _, p in ipairs(people) do Progress(lines, p, linkID) end
  local chain = {}
  if Chain(chain, linkID, people) then
    if #lines > 0 then lines[#lines + 1] = " " end
    for _, line in ipairs(chain) do lines[#lines + 1] = line end
  end
  if #lines == 0 then return HideLink() end
  if not linkTip then
    linkTip = CreateFrame("GameTooltip", "QuestTogetherApartLinkTooltip", UIParent, "GameTooltipTemplate")
    linkTip:SetScript("OnUpdate", function(_, elapsed)
      linkWatch = linkWatch + elapsed
      if linkWatch < 0.1 then return end
      linkWatch = 0
      -- Gone with the window; the window can be dragged, so there may be no room above it any more.
      if not linkID or not ItemRefTooltip:IsShown() then return HideLink() end
      local ok, err = pcall(PlaceAbove, linkTip, ItemRefTooltip, 0)
      if not ok then LinkFailed(err) end
    end)
  end
  linkTip:SetOwner(ItemRefTooltip, "ANCHOR_NONE")
  Heading(linkTip, linkID)
  for _, line in ipairs(lines) do linkTip:AddLine(line, 0.85, 0.85, 0.85) end
  PlaceAbove(linkTip, ItemRefTooltip, 0)
end

local function SafeDrawLink()
  local ok, err = pcall(DrawLink)
  if not ok then LinkFailed(err) end
end

-- Links that leave the window as it is.
local OTHER_LINKS = { player = true, playerCommunity = true, playerGM = true, BNplayer = true,
  BNplayerCommunity = true, channel = true }

-- After the game has handled a click on a link in chat: "quest:<id>:<level>", or Questie's "questie:<id>:<guid>".
local function LinkClicked(link)
  local secret = rawget(_G, "issecretvalue")
  if (secret and secret(link)) or type(link) ~= "string" or IsModifiedClick() then return end
  local kind = link:match("^(%a+)")
  if OTHER_LINKS[kind] then return end
  local id = (kind == "quest" or kind == "questie") and tonumber(link:match("^%a+:(%d+)"))
  -- A second click on the same link closes the window.
  if not id or not ItemRefTooltip:IsShown() then return HideLink() end
  linkID = id
  SafeDrawLink()
end

Redraw = function()
  SafeDraw()
  if linkID then SafeDrawLink() end
end

-- `owner`: the hovered line; `main`: the tooltip shown for it by Blizzard or Questie, if any; `people` (the party
-- quest log's columns) replaces the default list, `title` the quest's own title (a version group's row title);
-- `extra`: lines of the view's own, after the people.
local function Hover(owner, id, main, people, title, extra, side)
  if not A.db or A.off or type(id) ~= "number" or not owner then return end
  hover = { owner = owner, id = id, main = main, people = people, title = title, extra = extra, side = side }
  watch = 0
  SafeDraw()
end

-- The party quest log's quest rows (Quests and Catch up): the same tooltip for its columns (members with kind,
-- name, snapshot, note), plus the view's own lines.
-- `side`: the window the rows are in (the tooltip goes beside it instead of above the row), or "vertical": below
-- `row` in the top half of the screen, above it in the bottom half (the catch-up window).
function A:ShowQuestTip(row, id, members, title, extra, side) Hover(row, id, nil, members, title, extra, side) end

A:On("MODIFIER_STATE_CHANGED", function()
  if hover then SafeDraw() end
end)

---------------------------------------------------------------------------
-- Friends page: the character of a friend to show, per character of yours
---------------------------------------------------------------------------

-- The button's label for a friend, for the character you're on.
function A:TipPickLabel(accountID)
  local pick = (self.db.tipPicks[U.MyName()] or {})[accountID]
  if pick == "off" then return "Off" end
  return pick and (pick:match("^(%S+)") or pick) or "Online Char"
end

-- The menu of choices for a friend; `owner` is the button.
function A:TipPickMenu(owner, accountID)
  local person = self.db.people[accountID]
  if not person then return end
  local me = U.MyName()
  local function Get() return (self.db.tipPicks[me] or {})[accountID] end
  local function Set(value)
    self.db.tipPicks[me] = self.db.tipPicks[me] or {}
    self.db.tipPicks[me][accountID] = value
    if next(self.db.tipPicks[me]) == nil then self.db.tipPicks[me] = nil end
    if self.ui then self.ui:Sync() end
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Quest Tooltips, while on " .. (me or "?"))
    root:CreateRadio("Online Char (else those with the quest)", function() return Get() == nil end,
      function() Set(nil) end)
    local names = {}
    for name in pairs(person.characters) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local c = person.characters[name]
      root:CreateRadio(U.ClassName(name, c.class, name) .. " (" .. tostring(c.level or "?") .. ")",
        function() return Get() == name end, function() Set(name) end)
    end
    root:CreateRadio("Don't show", function() return Get() == "off" end, function() Set("off") end)
  end)
end

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

local questieHooked = false
local function HookQuestie()
  if questieHooked then return end
  local loader = rawget(_G, "QuestieLoader")
  local modules = type(loader) == "table" and rawget(loader, "_modules")
  local module = type(modules) == "table" and modules.TrackerQuestTooltip
  if type(module) ~= "table" or type(module.Show) ~= "function" then return end
  questieHooked = true
  hooksecurefunc(module, "Show", function(line)
    local quest = type(line) == "table" and line.Quest
    local id = type(quest) == "table" and quest.Id
    if type(id) ~= "number" or (line.mode ~= "quest" and line.mode ~= "objective") then return end
    Hover(line, id, rawget(_G, "QuestieTrackerQuestTooltip"))
  end)
  A:Debug("tooltip", { questieTracker = "hooked" })
end

A:On("PLAYER_LOGIN", function()
  if A.off or not A.db then return end
  local registry = rawget(_G, "EventRegistry")
  if type(registry) == "table" and type(registry.RegisterCallback) == "function" then
    registry:RegisterCallback("QuestMapLogTitleButton.OnEnter", function(_, button, id) Hover(button, id, GameTooltip) end, A)
    registry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(_, block, id)
      Hover(block, id, GameTooltip:IsShown() and GameTooltip:GetOwner() == block and GameTooltip or nil)
    end, A)
  end
  hooksecurefunc("SetItemRef", LinkClicked)
  HookQuestie()
  for _, delay in ipairs({ 5, 15, 30, 60 }) do C_Timer.After(delay, HookQuestie) end
end)
