-- QuestTogether Apart: options, in the shared design (Libs/PsiUI): a floating window (/qta options, the minimap
-- button's right-click) and the same pages in Blizzard's Options > AddOns.

local _, A = ...
local U = A.U

-- A list whose lines are rebuilt on every refresh: items() returns { { text, buttons = { { label, onClick,
-- width } } } }. Lines past `lines` aren't shown; each is `lineHeight` high (24 by default).
local function List(L, lines, items, lineHeight)
  local LINE = lineHeight or 24
  L:Custom(lines * LINE + 4, function(frame, x, y, width)
    local pool = {}
    return function()
      local list = items()
      for i = 1, math.max(#list, #pool) do
        local line = pool[i]
        if not line and list[i] then
          line = { buttons = {} }
          line.text = A.ui:Text(frame, "GameFontHighlightSmall", "body")
          line.text:SetPoint("TOPLEFT", x, y - (i - 1) * LINE - 5)
          line.text:SetJustifyH("LEFT")
          pool[i] = line
        end
        local item = list[i]
        if line then
          line.text:SetShown(item ~= nil and i <= lines)
          for _, b in ipairs(line.buttons) do b:Hide() end
        end
        if item and i <= lines then
          line.text:SetText(item.text)
          line.text:SetWidth(width - 10 - 110 * #(item.buttons or {}))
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
            b:SetScript("OnClick", function() spec.onClick(); A.ui:Sync() end)
            b:Show()
          end
        end
      end
    end
  end)
end

local function Status(person)
  if person.status == "notPairedThere" then return "|cffff9966not paired on the computer they're on now|r" end
  local last = 0
  for _, at in pairs(person.seen or {}) do last = math.max(last, at) end
  return last > 0 and ("last heard from " .. U.Ago(last)) or "not heard from yet"
end

local pages = {
  {
    title = "General",
    build = function(L)
      L:Heading("Party Quest Log")
      L:Button("Open the party quest log", "Also: /qta, or left-click the minimap button.", function() A:TogglePartyLog() end)
      L:Check("Minimap button", "The scroll button by the minimap: left-click opens the party quest log, right-click "
        .. "these options; drag it around the minimap.", function() return not A.db.minimap.hide end,
        function(v) A.db.minimap.hide = not v; A:UpdateMinimapButton() end)
      L:Heading("QuestTogether")
      L:Check("Recognise QuestTogether users", "Shows party members who run QuestTogether as such in the party "
        .. "quest log. Nothing is sent to them. Showing their quests comes in a later version.",
        function() return A.db.qtCompat end, function(v) A.db.qtCompat = v end)
      L:Heading("Debug data")
      L:Check("Collect debug data", "Collects data that helps develop QuestTogether Apart into its own file, "
        .. "QuestTogetherApart_Debug.lua in your SavedVariables (written on /reload or logout). It includes your "
        .. "and your friends' character names; it stays on your computer. Off: nothing is loaded from the next "
        .. "/reload.", function() return A.db.debug end, function(v) A:SetDebug(v) end)
    end,
  },
  {
    title = "Friends",
    build = function(L)
      L:Text("Paired friends keep a copy of each other's quests (all your characters but the private ones), also "
        .. "while one of you is offline. Both need QuestTogether Apart. Your other computers pair by themselves "
        .. "with your Battle.net friends.")
      L:Entry("Pair with", "Send request", function(text)
        A:RequestFriend(text ~= "" and text or nil)
      end, "A character's full name (\"First Last\"), or leave it empty to use your target. They get a request to "
        .. "accept.")
      L:Heading("Paired friends")
      List(L, 12, function()
        local items = {}
        for id, person in pairs(A.db.people) do
          local names = {}
          for name, c in pairs(person.characters) do names[#names + 1] = name .. " (" .. tostring(c.level or "?") .. ")" end
          table.sort(names)
          items[#items + 1] = { text = string.format("%s  |cff999999%s%s|r\n|cffaaaaaa%s|r", tostring(person.name),
            Status(person), person.version and (", " .. person.version) or "",
            #names > 0 and table.concat(names, ", ") or "no characters synced yet"),
            buttons = { { label = "Remove", onClick = function() A:RemoveFriend(id) end } } }
        end
        table.sort(items, function(a, b) return a.text < b.text end)
        if #items == 0 then items[1] = { text = "|cff999999None yet.|r" } end
        return items
      end, 34)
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
            buttons[2] = { label = "Delete", onClick = function() A:DeleteCharacter(name) end }
          end
          items[#items + 1] = { text = text, buttons = buttons }
        end
        return items
      end)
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
    end,
  },
}

function A:SetupOptions()
  self.ui = self.PsiUI.New({
    name = "QuestTogetherApart", title = "QuestTogether Apart", subtitle = "Quest progress with your friends",
    version = self.version, settings = function() return A.db.ui end, pages = pages,
    onError = function(err) A:Debug("error", { where = "options", message = tostring(err) }) end,
  })
  self.ui:RegisterBlizzardOptions()
end

function A:ToggleOptions() self.ui:ToggleOptions() end
