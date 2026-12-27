-- QuestTogetherApart: options, in the shared design (Libs/PsiUI): a floating window (/qta options, the minimap
-- button's right-click) and the same pages in Blizzard's Options > AddOns.

local _, A = ...
local U = A.U

-- A list whose lines are rebuilt on every refresh: items() returns { { text, buttons = { { label, onClick,
-- width } } } }. Lines past `lines` aren't shown; each is `lineHeight` high (24 by default), room for its text's
-- lines ("\n"), TEXT_LINE apart.
local TEXT_LINE = 12
local function List(L, lines, items, lineHeight)
  local LINE = lineHeight or 24
  L:Custom(lines * LINE + 4, function(frame, x, y, width)
    local pool = {}
    return function()
      local list = items()
      for i = 1, math.max(#list, #pool) do
        local line = pool[i]
        if not line and list[i] then
          line = { buttons = {}, texts = {} }
          pool[i] = line
        end
        local item = list[i]
        if line then
          for _, fs in ipairs(line.texts) do fs:Hide() end
          for _, b in ipairs(line.buttons) do b:Hide() end
        end
        if item and i <= lines then
          -- Each line of the text on its own, never wrapped (cut short with "..." instead), so entries can't
          -- run into each other.
          local k = 0
          for part in (item.text .. "\n"):gmatch("(.-)\n") do
            k = k + 1
            local fs = line.texts[k]
            if not fs then
              fs = A.ui:Text(frame, "GameFontHighlightSmall", "body")
              fs:SetPoint("TOPLEFT", x, y - (i - 1) * LINE - 5 - (k - 1) * TEXT_LINE)
              fs:SetJustifyH("LEFT")
              fs:SetWordWrap(false)
              line.texts[k] = fs
            end
            fs:SetText(part)
            fs:SetWidth(width - 10 - 110 * #(item.buttons or {}))
            fs:Show()
          end
          local right = width
          for n, spec in ipairs(item.buttons or {}) do
            local b = line.buttons[n]
            if not b then
              b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
              b:SetSize(100, 20)
              line.buttons[n] = b
            end
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT", frame, "TOPLEFT", x + right, y - (i - 1) * LINE)
            right = right - 106
            b:SetText(spec.label)
            b:SetScript("OnClick", function(self) spec.onClick(self); A.ui:Sync() end)
            b:Show()
          end
        end
      end
    end
  end)
end

-- Asks before something that can't be undone: text (with %s for `name`), the button's label, and what to do.
StaticPopupDialogs.QUESTTOGETHERAPART_CONFIRM = {
  text = "%s",
  button1 = OKAY,
  button2 = CANCEL,
  OnAccept = function(_, data) if data then data(); A.ui:Sync() end end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  showAlert = true,
  preferredIndex = 3,
}
local function Confirm(text, action)
  StaticPopup_Show("QUESTTOGETHERAPART_CONFIRM", text, nil, action)
end

local function Status(person)
  if person.status == "notPairedThere" then return "|cffff9966not paired on the computer they're on now|r" end
  local last = 0
  for _, at in pairs(person.seen or {}) do last = math.max(last, at) end
  return last > 0 and ("last heard " .. U.Ago(last)) or "not heard from yet"
end

-- A friend's name in the class colour of their highest-level character; on a tie, the one synced last (the one
-- they played last).
local function FriendName(person)
  local best
  for _, c in pairs(person.characters or {}) do
    local level, bestLevel = c.level or 0, best and (best.level or 0) or -1
    if level > bestLevel or (level == bestLevel and (c.syncedAt or 0) > (best.syncedAt or 0)) then best = c end
  end
  return U.ClassName(person.name, best and best.class, tostring(person.name))
end

local pages = {
  {
    title = "General",
    build = function(L)
      L:Heading("Party Quest Log")
      L:Button("Open the party quest log", "Also: /qta, or left-click the minimap button.", function() A:TogglePartyLog() end)
      L:Check("Minimap button", "The scroll button by the minimap: left-click opens the party quest log, right-click "
        .. "a menu (these options, query a quest); drag it around the minimap.", function() return not A.db.minimap.hide end,
        function(v) A.db.minimap.hide = not v; A:UpdateMinimapButton() end)
      L:Heading("Quest tooltips")
      L:Text("Hovering one of your quests in the world map's quest list or a quest tracker (Blizzard's or Questie's) "
        .. "shows, above the game's tooltip, whether your party members and paired friends are on it and how far, "
        .. "wherever they are (the party quest log's quests show the same). Hold Shift for the quest's chain. Which "
        .. "of a friend's characters are shown: Friends page.")
      L:Choice("Nearby party members", { { key = "show", label = "Always show" },
        { key = "game", label = "Leave to the game" } }, function() return A.db.tooltips.nearby end,
        function(v) A.db.tooltips.nearby = v end)
      L:Text("The game's own tooltip also lists party members on the quest, but only while they're nearby. \"Leave to "
        .. "the game\" hides them from ours then, so nobody is listed twice.")
      L:Choice("Times", { { key = "long", label = "2 mins, 3 hours, 2 days" }, { key = "short", label = "2m, 3h, 2d" } },
        function() return A.db.tooltips.times or "long" end, function(v) A.db.tooltips.times = v end)
      L:Text("Times: how long ago a friend's or Questie user's quests were saved, in the tooltips and the party "
        .. "quest log.")
      L:Heading("QuestTogether")
      L:Check("Recognise QuestTogether users", "Shows party members who run QuestTogether as such in the party "
        .. "quest log, and lets you ask them to share a quest (nothing else is sent to them). Showing their quests "
        .. "comes in a later version.",
        function() return A.db.qtCompat end, function(v) A.db.qtCompat = v end)
      L:Heading("Quest focus")
      L:Check("Show party members' focus on Questie's tracker", "A dot in their class colour beside the quest each "
        .. "party member with QuestTogetherApart has focused (the quest they track with the focus button). The "
        .. "party quest log shows it too.",
        function() return A.db.trackerFocus end, function(v) A.db.trackerFocus = v; A:RedrawFocusSoon() end)
      L:Heading("Questie")
      L:Check("Show Questie users' quests", "Shows the quests of party members who run Questie (without "
        .. "QuestTogetherApart) in the party quest log, from what their Questie tells the party: only quests with "
        .. "objectives, and no completed quests. Nothing is saved. Without Questie installed here, QuestTogetherApart "
        .. "asks for their quest logs when you join a group or log in, as Questie does.",
        function() return A.db.questieCompat end, function(v) A.db.questieCompat = v; A:FriendDataChanged() end)
    end,
  },
  {
    title = "Friends",
    build = function(L)
      L:Text("Paired friends keep a copy of each other's quests (all your characters but the private ones), also "
        .. "while one of you is offline. Both need QuestTogetherApart. Your other computers pair by themselves "
        .. "with your Battle.net friends.")
      L:Entry("Pair with", "Send request", function(text)
        A:RequestFriend(text ~= "" and text or nil)
      end, "A character's full name (\"First Last\"), or leave it empty to use your target. They get a request to "
        .. "accept.")
      L:Heading("Paired friends")
      L:Text("Tooltips: which of a friend's characters your quest tooltips show while they're not in your party, "
        .. "set per character of yours. Online Char: their online one, else those with the quest.")
      L:Custom(16, function(frame, x, y, width)
        local head = A.ui:Text(frame, "GameFontNormalSmall", "heading")
        head:SetPoint("TOPRIGHT", frame, "TOPLEFT", x + width, y)
        head:SetWidth(100)
        head:SetJustifyH("CENTER")
        head:SetText("Tooltips")
      end)
      List(L, 12, function()
        local items = {}
        for id, person in pairs(A.db.people) do
          local names = {}
          for name, c in pairs(person.characters) do names[#names + 1] = name .. " (" .. tostring(c.level or "?") .. ")" end
          table.sort(names)
          items[#items + 1] = { key = tostring(person.name),
            text = string.format("%s  |cff999999%s|r\n|cff999999%s|r\n|cffaaaaaa%s|r", FriendName(person),
            Status(person), A:AddonsText(person.current or person.name)
              or (person.version and ("QuestTogetherApart " .. person.version)) or "addons not seen yet",
            #names > 0 and table.concat(names, ", ") or "no characters synced yet"),
            buttons = { { label = A:TipPickLabel(id), onClick = function(button) A:TipPickMenu(button, id) end },
              { label = "Remove", onClick = function()
              Confirm("Stop syncing with " .. tostring(person.name) .. "?\n\nTheir saved quest progress is deleted "
                .. "from this computer, and their pings are answered with \"not paired\" until one of you pairs again.",
                function() A:RemoveFriend(id) end)
            end } } }
        end
        table.sort(items, function(a, b) return a.key < b.key end)
        if #items == 0 then items[1] = { text = "|cff999999None yet.|r" } end
        return items
      end, 44)
      L:Heading("Kept characters (QuestTogether and Questie users)")
      L:Text("For friends who don't run QuestTogetherApart: while you're grouped with a kept character, what their "
        .. "Questie shares (their quests and progress, no completed quests) is saved, so you still see it after they "
        .. "leave (\"Show...\" in the party quest log). One character at a time. QuestTogether's quests aren't read "
        .. "yet. Also: right-click their column in the party quest log.")
      L:Entry("Keep", "Add", function(text)
        A:KeepCharacter(text ~= "" and text or nil, true)
      end, "A character's full name (\"First Last\"), or leave it empty to use your target.")
      List(L, 8, function()
        local items = {}
        for name, k in pairs(A.db.kept) do
          local saved = k.quests and string.format("%d quests from %s, saved %s", U.Count(k.quests),
            k.source == "questie" and "Questie" or tostring(k.source), U.Ago(k.savedAt)) or "nothing saved yet"
          items[#items + 1] = { text = string.format("%s  |cff999999%s|r\n|cffaaaaaa%s|r", name, saved,
            A:AddonsText(name) or "addons not seen yet"),
            buttons = { { label = "Remove", onClick = function()
              Confirm("Stop keeping " .. name .. "'s quests?\n\nTheir saved quests are deleted from this computer.",
                function() A:KeepCharacter(name, false) end)
            end } } }
        end
        table.sort(items, function(a, b) return a.text < b.text end)
        if #items == 0 then items[1] = { text = "|cff999999None yet.|r" } end
        return items
      end, 34)
    end,
  },
  {
    title = "Carrier Sync",
    build = function(L)
      local function s() return A.db.carrier end
      L:Text("Like carrier pigeons: friends bring you each other's quests when you can't meet online. Only between "
        .. "friends who are paired with the same person, never your private characters. QuestTogetherApart always "
        .. "tries the friend themselves first. Quests brought this way have an asterisk after their time: \"1 hour*\".")
      L:Heading("Receiving")
      L:Check("Receive friends' quests from other friends", "When a friend has newer quests of someone you're both "
        .. "paired with, and that person isn't online, you get them from your friend.",
        function() return s().receive end, function(v) s().receive = v end)
      L:Heading("Carrying")
      L:Check("Carry friends' quests to other friends", "Tells your friends which of the friends you share you have "
        .. "synced with, and passes their quests on. Off: nothing is offered or passed on.",
        function() return s().send end, function(v) s().send = v end)
      L:Choice("Offer to", { { key = "online", label = "All online friends" }, { key = "party", label = "Only my party" } },
        function() return s().scope end, function(v) s().scope = v end)
      L:Choice("Friends offered", { { key = 10, label = "Last 10 synced" }, { key = 25, label = "Last 25 synced" },
        { key = 50, label = "Last 50 synced" }, { key = 0, label = "All" } },
        function() return s().limit end, function(v) s().limit = v end)
      L:Heading("Distance")
      L:Choice("Hops allowed", { { key = 1, label = "1 hop" }, { key = 2, label = "2 hops" },
        { key = 3, label = "3 hops" }, { key = 5, label = "5 hops" } },
        function() return s().hops end, function(v) s().hops = v end)
      L:Text("How many friends a copy may pass through, both for what you receive and what you carry. 1 hop: only "
        .. "from someone who synced with that friend directly.")
    end,
  },
  {
    title = "Characters",
    build = function(L)
      L:Text("Your characters are saved when you log in on them and shared with your paired friends. A private "
        .. "character is neither saved nor shared, and your friends delete their copy.")
      List(L, 14, function()
        local items, names = {}, {}
        for name in pairs(A.db.characters) do names[#names + 1] = name end
        for name in pairs(A.db.mine) do if not A.db.characters[name] then names[#names + 1] = name end end
        table.sort(names)
        for _, name in ipairs(names) do
          local s, c = A.db.mine[name], A.db.characters[name] or {}
          local private = A.db.private[name]
          local text = string.format("%s%s  |cff999999level %s%s|r", name, name == U.MyName() and " (this one)" or "",
            tostring((s and s.level) or c.level or "?"), private and ", private"
            or s and string.format(", %d quests, %s completed, saved %s", #(s.quests or {}),
              s.completedCount and tostring(s.completedCount) or "? ", U.Ago(s.syncedAt)) or ", not saved")
          local buttons = { { label = private and "Track" or "Make private",
            onClick = function() A:SetPrivate(name, not private) end } }
          if s and name ~= U.MyName() then
            buttons[2] = { label = "Delete", onClick = function()
              Confirm("Delete the saved quest data of " .. name .. "?\n\nIt's saved again the next time you log in "
                .. "on " .. name .. " (unless it's private).", function() A:DeleteCharacter(name) end)
            end }
          end
          items[#items + 1] = { text = text, buttons = buttons }
        end
        return items
      end)
    end,
  },
  {
    title = "Catch up",
    build = function(L)
      local s = function() return A.db.catchup end
      L:Text("What the party quest log's Catch up view leaves out of \"Turned in by ..., not by you\".")
      L:Heading("Levels")
      L:Slider("Levels below target", 0, 60, 1, function() return s().belowTarget end,
        function(v) s().belowTarget = v; A:RenderPartyLog() end)
      L:Text("Hides completed quests more than this many levels below the character you're catching up to.")
      L:Slider("Lowest level", 1, 60, 1, function() return s().minLevel end,
        function(v) s().minLevel = v; A:RenderPartyLog() end)
      L:Text("Hides completed quests below this level. The higher of the two limits applies.")
      L:Heading("Quest types")
      L:Text("", function()
        if A:QuestDataAvailable() then
          return "|cff66dd66Quest data found|r (QuestTogetherApart Quests): class, profession and race quests are "
            .. "recognised, and copies of a quest are merged." .. (A:QuestieDB() and " QuestieDB fills in quests "
            .. "it's missing." or "")
        end
        return "|cffff9966Quest data not found|r: QuestTogetherApart Quests (in the same download) isn't installed or "
          .. "enabled" .. (A:QuestieDB() and "; QuestieDB is used instead." or ", so class, profession and race "
          .. "quests can't be recognised. Right-click a quest in the Catch up view to hide it.")
      end)
      L:Check("Hide profession quests", "Quests that need a profession (and Forever's Camping quests).",
        function() return s().hideProfession end, function(v) s().hideProfession = v; A:RenderPartyLog() end)
      L:Check("Hide other classes' quests", "Class quests for a class other than the catching-up character's, in "
        .. "every version.", function() return s().hideOtherClass end, function(v) s().hideOtherClass = v; A:RenderPartyLog() end)
      L:Check("Hide other races' quests", "Quests your race can't take (when you're the one catching up).",
        function() return s().hideOtherRace end, function(v) s().hideOtherRace = v; A:RenderPartyLog() end)
      L:Check("Hide quests without a name", "Quests the game gives no name for (hidden or retired quests).",
        function() return s().hideUnnamed end, function(v) s().hideUnnamed = v; A:RenderPartyLog() end)
      L:Check("Show filtered quests anyway", "Lists them, each with the reason it would be hidden.",
        function() return s().showHidden end, function(v) s().showHidden = v; A:RenderPartyLog() end)
      L:Heading("Hidden by you")
      L:Text("", function()
        return string.format("%d quests and %d quest names hidden (right-click a quest in the Catch up view).",
          A.U.Count(A.db.hiddenQuests), A.U.Count(A.db.hiddenNames))
      end)
      L:Button("Show them all again", "Forgets every quest and name you hid.", function()
        Confirm("Show every quest you hid in the Catch up view again?", function()
          A.db.hiddenQuests, A.db.hiddenNames = {}, {}
          A:RenderPartyLog()
        end)
      end)
    end,
  },
  {
    title = "Automation",
    build = function(L)
      local function share() return A.db.share end
      local function news() return A.db.announce end
      L:Text("Things QuestTogetherApart can do for you. All off unless you turn them on, except joining escorts.")
      L:Heading("Accepting quests")
      L:Check("Accept quests from quest givers", "As soon as you talk to them. Not escorts and staged fights, repeatable "
        .. "quests or quests that turn PvP on. Hold Shift while talking to them to read the quests first.",
        function() return share().givers end, function(v)
          share().givers = v
          if v then A:AskAboutQuestie() end
        end)
      L:Choice("Accept shared quests", { { key = "off", label = "Off" }, { key = "on", label = "On" },
        { key = "paired", label = "Paired Friends Only" } }, function() return share().accept end,
        function(v)
          local wasOff = share().accept == "off"
          share().accept = v
          if wasOff and v ~= "off" then A:AskAboutQuestie() end
        end)
      L:Text("Quests your party shares with you. Never escorts, which start for the whole party.")
      L:Heading("Sharing quests")
      L:Check("Share the quests I pick up", "With your party, when someone in it may need the quest. A quest that "
        .. "was just shared with you isn't shared again.",
        function() return share().push end, function(v) share().push = v end)
      L:Choice("Requests to share", { { key = "ask", label = "Ask me" }, { key = "always", label = "Always share" },
        { key = "never", label = "Never share" } }, function() return share().request end,
        function(v) share().request = v end)
      L:Text("To ask a party member for a quest: right-click it in the party quest log or Catch up.")
      local function escort() return A.db.escort end
      L:Heading("Escorts")
      L:Text("Escorts and staged fights that one player starts for the whole party. Many need another quest turned in "
        .. "first; whoever hasn't done that can't join.")
      L:Check("Join escorts my party members start", "When a party member starts one near you, you join at once, with "
        .. "a clear message on your screen.", function() return share().join end, function(v) share().join = v end)
      L:Check("Show who's ready before an escort", "A small window, when you or a party member with "
        .. "QuestTogetherApart talks to the quest giver. Its x hides it for that escort until you talk to the quest giver again.",
        function() return escort().window end, function(v) escort().window = v; A:UpdateEscortWindow() end)
      L:Check("Play a sound when everyone is ready", nil, function() return escort().sound end,
        function(v) escort().sound = v end)
      L:Check("Warn party members without QTA in party chat", "One line per escort for the whole party, however many "
        .. "of you have QuestTogetherApart: when someone is at the quest giver and not everyone is "
        .. "ready.", function() return escort().chat end, function(v) escort().chat = v end)
      local times = {}
      for n, seconds in ipairs(A.COUNTDOWNS) do times[n] = { key = seconds, label = seconds .. " seconds" } end
      L:Choice("Countdown", times, function() return escort().countdown end,
        function(v) escort().countdown = v; A:UpdateEscortWindow() end)
      L:Button("Show or hide an example", "The window with made-up characters, to see it and drag it where you want it.",
        function() A:ShowEscortExample() end)
      L:Heading("Quest focus")
      L:Check("Let the party leader set my focused quest", "When the party leader (with QuestTogetherApart) "
        .. "focuses a quest you have too, your focus follows. A quest you focus yourself afterwards stays until "
        .. "the leader picks another one.",
        function() return A.db.automation.leaderFocus end, function(v) A.db.automation.leaderFocus = v end)
      L:Heading("Quest news")
      L:Choice("Party chat", { { key = "off", label = "Off" }, { key = "missing", label = "If someone lacks QTA" },
        { key = "always", label = "Always" } }, function() return news().chat end,
        function(v) news().chat = v end)
      L:Text("Your own news as party chat lines everyone in the party sees. \"If someone lacks QTA\": only while a "
        .. "party member doesn't run QuestTogetherApart. Never in raids.")
      L:Check("Show party members' news in my chat", "What party members with QuestTogetherApart pick up, finish and "
        .. "turn in. Only you see it.", function() return news().news end, function(v) news().news = v end)
      L:Gap(6)
      L:Text("Which news, for both:")
      for _, kind in ipairs({ { "accepted", "Picked up" }, { "progress", "Progress" }, { "ready", "Ready to turn in" },
          { "turnedIn", "Turned in" }, { "abandoned", "Abandoned" } }) do
        L:Check(kind[2], nil, function() return news()[kind[1]] end, function(v) news()[kind[1]] = v end)
      end
      L:Gap(6)
      L:Choice("Progress means", { { key = false, label = "Finished objectives" }, { key = true, label = "Every update" } },
        function() return news().every end, function(v) news().every = v end)
      -- Last on the page: empty most of the time, two lines when it isn't.
      L:Text("", function() return A:QuestieAnnounces() end)
      L:Gap(24)
    end,
  },
  {
    title = "Appearance",
    build = function(L)
      local themes, accents = {}, {}
      for _, key in ipairs(A.PsiUI.THEME_ORDER) do themes[#themes + 1] = { key = key, label = A.PsiUI.PALETTES[key].label } end
      for _, key in ipairs(A.PsiUI.ACCENT_ORDER) do accents[#accents + 1] = { key = key, label = A.PsiUI.ACCENTS[key].label } end
      L:Choice("Theme", themes, function() return A.db.ui.theme end, function(v) A.db.ui.theme = v end)
      L:Choice("Accent colour", accents, function() return A.db.ui.accent end,
        function(v) A.db.ui.accent = v; A:UpdateMinimapButton() end)
      L:Slider("Window opacity", 0.3, 1, 0.05, function() return A.db.ui.opacity end, function(v) A.db.ui.opacity = v end)
      L:Slider("Window scale", 0.6, 1.5, 0.05, function() return A.db.ui.scale end, function(v) A.db.ui.scale = v end)
      L:Text("The accent colour also tints the minimap button's scroll.")
      L:Choice("Priest names", { { key = "white", label = "White" },
        { key = "lavender", label = A.PRIEST_COLOURS.lavender .. "Lavender|r" },
        { key = "cream", label = A.PRIEST_COLOURS.cream .. "Cream|r" } },
        function() return A.db.tooltips.priest or "white" end,
        function(v) A.db.tooltips.priest = v; A:RenderPartyLog() end)
      L:Text("Their colour in the quest tooltips and the catch-up window, where white looks like the text.")
    end,
  },
  -- Debug data (its own page, last and set apart, as in Procable): the companion QuestTogetherApart_Debug (same
  -- zip) collects into its own saved file; loaded only while on.
  {
    title = "Debug",
    separated = true,
    build = function(L)
      L:Heading("Debug data")
      L:Text("Collects what helps develop QuestTogetherApart (sync and party messages, Questie messages, quest "
        .. "focus changes, quest data the game gives, errors) into its own file, QuestTogetherApart_Debug.lua in "
        .. "your SavedVariables, written on /reload or logout. It includes your and your friends' character names; "
        .. "it stays on your computer unless you send it. Off: nothing is loaded from the next /reload.")
      L:Check("Collect debug data", nil, function() return A.db.debug end, function(v) A:SetDebug(v) end)
      L:Button("Clear debug data", "Empties the debug file (takes effect at the next /reload or logout).",
        function() A:ClearDebug() end)
    end,
  },
}

function A:SetupOptions()
  self.ui = self.PsiUI.New({
    name = "QuestTogetherApart", title = "QuestTogetherApart", subtitle = "Quest progress with your friends",
    version = self.version, settings = function() return A.db.ui end, pages = pages,
    onError = function(err) A:Debug("error", { where = "options", message = tostring(err) }) end,
  })
  self.ui:RegisterBlizzardOptions()
end

function A:ToggleOptions() self.ui:ToggleOptions() end
