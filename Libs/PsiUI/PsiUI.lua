-- PsiUI: the shared window, options and theme code of Psipherious' addons. Each addon carries its own copy (no
-- LibStub), so an addon always runs the version it was tested with. MIT, like the addons.
--
--   local ui = ns.PsiUI.New({ name = "MyAddon", title = "My Addon", subtitle = "...", version = "1.0",
--     settings = function() return db.ui end, pages = { { title = "General", build = function(L) ... end }, ... } })
--   ui:ToggleOptions(); ui:RegisterBlizzardOptions(); ui:Sync()      -- the options window, also in Blizzard's
--   ui:Window(name, title, width, height, sizeKey)                    -- a themed window of the same look
--   ui:Color(role), ui:Accent(), ui:Status(key), ui:Track(fn)          -- the theme; Track(fn) repaints on changes
--
-- The look: a flat panel, the pages listed on the left, a footer with the version and Reload, standard Blizzard
-- controls (sliders with − / + and no mouse wheel). The same pages also show in Blizzard's Options > AddOns (the
-- first page is the addon's entry, the others its subcategories); both re-read the settings when shown and after
-- every change. Theme settings (settings()): theme ("apart" | "dark" | "light"), accent ("forever" | "gold" |
-- "class"), opacity (window background, 0.3 to 1), scale (0.6 to 1.5).

local _, ns = ...
local PsiUI = {}
ns.PsiUI = PsiUI

local NAV_WIDTH, HEADER, FOOTER, PAD = 150, 46, 38, 16
local CHECK_SIZE, CHECK_STEP = 24, 20
local LABEL_WIDTH, SLIDER_WIDTH, SLIDER_STEP = 150, 200, 30

-- Palettes: surfaces, lines, text roles and the status colours (quest states) of each theme.
PsiUI.PALETTES = {
  apart = {
    label = "Apart", window = { 0.05, 0.06, 0.08 }, nav = { 0.08, 0.09, 0.11 }, line = { 1, 1, 1, 0.08 },
    row = { 1, 1, 1, 0.03 }, header = { 1, 1, 1, 0.06 },
    heading = { 1, 0.85, 0.55 }, body = { 0.93, 0.92, 0.88 }, muted = { 0.62, 0.62, 0.6 },
    status = { done = { 0.42, 0.78, 0.42 }, ready = { 0.42, 0.78, 0.42 }, have = { 0.93, 0.92, 0.88 },
      missing = { 1, 0.48, 0.36 }, unknown = { 0.55, 0.56, 0.58 } },
  },
  dark = {
    label = "Dark", window = { 0.05, 0.05, 0.05 }, nav = { 0.09, 0.09, 0.09 }, line = { 1, 1, 1, 0.08 },
    row = { 1, 1, 1, 0.03 }, header = { 1, 1, 1, 0.06 },
    heading = { 1, 0.82, 0 }, body = { 0.9, 0.9, 0.9 }, muted = { 0.6, 0.6, 0.6 },
    status = { done = { 0.4, 0.9, 0.48 }, ready = { 0.4, 0.9, 0.48 }, have = { 0.9, 0.9, 0.9 },
      missing = { 1, 0.68, 0.3 }, unknown = { 0.6, 0.6, 0.6 } },
  },
  light = {
    label = "Light", window = { 0.9, 0.88, 0.83 }, nav = { 0.84, 0.82, 0.76 }, line = { 0, 0, 0, 0.12 },
    row = { 0, 0, 0, 0.04 }, header = { 0, 0, 0, 0.07 },
    heading = { 0.35, 0.2, 0.05 }, body = { 0.12, 0.1, 0.08 }, muted = { 0.38, 0.35, 0.3 },
    status = { done = { 0.08, 0.42, 0.14 }, ready = { 0.08, 0.42, 0.14 }, have = { 0.12, 0.1, 0.08 },
      missing = { 0.62, 0.2, 0.04 }, unknown = { 0.4, 0.38, 0.34 } },
  },
}
PsiUI.THEME_ORDER = { "apart", "dark", "light" }

-- Accents: what marks a selection (the selected page, headings' lines, the minimap icon's tint). Forever's blue is
-- the Forever logo's (#1584a3, lightened for text on dark panels).
PsiUI.ACCENTS = {
  forever = { label = "Forever blue", color = { 0.2, 0.7, 0.78 }, icon = { 0.08, 0.52, 0.64 } },
  gold = { label = "Gold", color = { 1, 0.72, 0.2 }, icon = { 0.9, 0.68, 0.18 } },
  class = { label = "Class colour" },
}
PsiUI.ACCENT_ORDER = { "forever", "gold", "class" }

local UI = {}
UI.__index = UI

function PsiUI.New(spec)
  local ui = setmetatable({ spec = spec, painters = {}, instances = {} }, UI)
  return ui
end

---------------------------------------------------------------------------
-- Theme
---------------------------------------------------------------------------

function UI:Settings()
  return self.spec.settings and self.spec.settings() or {}
end

function UI:Palette()
  return PsiUI.PALETTES[self:Settings().theme] or PsiUI.PALETTES.apart
end

-- A palette colour by role ("window", "nav", "line", "row", "header", "heading", "body", "muted").
function UI:Color(role)
  return self:Palette()[role] or { 1, 1, 1 }
end

function UI:Status(key)
  return self:Palette().status[key] or self:Palette().status.unknown
end

-- The accent colour; icon = true for the darker tint used on art.
function UI:Accent(icon)
  local key = self:Settings().accent
  if key == "class" then
    local _, class = UnitClass("player")
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    key = "forever"
  end
  local accent = PsiUI.ACCENTS[key] or PsiUI.ACCENTS.forever
  return icon and accent.icon or accent.color
end

-- fn() runs now and after every theme change.
function UI:Track(fn)
  self.painters[#self.painters + 1] = fn
  fn()
end

function UI:Repaint()
  for _, fn in ipairs(self.painters) do pcall(fn) end
end

function UI:Hex(color)
  return string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

-- A texture filled with a palette role (repainted on theme changes); alpha: the window opacity for "window".
function UI:Solid(parent, layer, role, alphaRole)
  local t = parent:CreateTexture(nil, layer)
  self:Track(function()
    local c = role == "accent" and self:Accent() or self:Color(role)
    local alpha = c[4] or 1
    if alphaRole == "opacity" then alpha = self:Settings().opacity or 0.92 end
    t:SetColorTexture(c[1], c[2], c[3], alpha)
  end)
  return t
end

function UI:Border(frame)
  for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
      { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
    local t = self:Solid(frame, "BORDER", "line")
    t:SetPoint(side[1])
    t:SetPoint(side[2])
    if side[3] then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
  end
end

-- A font string whose colour follows a palette role.
function UI:Text(parent, font, role)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
  self:Track(function()
    local c = role == "accent" and self:Accent() or self:Color(role or "body")
    fs:SetTextColor(c[1], c[2], c[3])
  end)
  return fs
end

local function Tooltip(frame, title, text)
  if not text then return end
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, 1, 1, 1)
    GameTooltip:AddLine(text, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
PsiUI.Tooltip = Tooltip

---------------------------------------------------------------------------
-- Page layout: controls placed top to bottom
---------------------------------------------------------------------------

function UI:NewLayout(frame, refresh, x, y, width)
  local ui = self
  local L = { frame = frame, x = x, y = y, width = width, ui = ui }

  function L:Gap(height) self.y = self.y - height end

  -- A section heading with a thin line under it, kept close to its own section: more room above (except a
  -- page's first heading), little around the line.
  function L:Heading(text)
    self.y = self.y - (self.y == y and 6 or 12)
    local fs = ui:Text(frame, "GameFontNormal", "heading")
    fs:SetPoint("TOPLEFT", self.x, self.y)
    fs:SetText(text)
    local line = ui:Solid(frame, "ARTWORK", "line")
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -2)
    line:SetSize(self.width, 1)
    local height = fs:GetStringHeight()
    self.y = self.y - (type(height) == "number" and height > 0 and height or 12) - 2 - 1 - 6
  end

  function L:Text(text, getText)
    local fs = ui:Text(frame, "GameFontHighlightSmall", "body")
    fs:SetPoint("TOPLEFT", self.x, self.y)
    fs:SetWidth(self.width)
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    if getText then
      refresh[#refresh + 1] = function() fs:SetText(getText()) end
      fs:SetText(getText())
    end
    local height = fs:GetStringHeight()
    self.y = self.y - (type(height) == "number" and height or 12) - 8
    return fs
  end

  function L:Check(label, tooltip, get, set)
    local box = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    box:SetSize(CHECK_SIZE, CHECK_SIZE)
    box:SetPoint("TOPLEFT", self.x - 2, self.y + 2)
    self.y = self.y - CHECK_STEP
    box.Text:ClearAllPoints()
    box.Text:SetPoint("LEFT", box, "LEFT", 20, 0)
    box.Text:SetFontObject("GameFontHighlight")
    box.Text:SetText(label)
    local width = box.Text:GetStringWidth()
    if type(width) == "number" then box:SetHitRectInsets(0, -width, 0, 0) end
    box:SetScript("OnClick", function(b) set(b:GetChecked() and true or false); ui:Sync() end)
    Tooltip(box, label, tooltip)
    refresh[#refresh + 1] = function() box:SetChecked(get() and true or false) end
    return box
  end

  -- A slider: label, Blizzard's slider with − and + (MinimalSliderWithSteppersTemplate; no mouse wheel), a number
  -- box (type a value, Enter).
  function L:Slider(label, minValue, maxValue, step, get, set, format)
    local title = ui:Text(frame, "GameFontHighlight", "body")
    title:SetPoint("TOPLEFT", self.x, self.y - 4)
    title:SetWidth(LABEL_WIDTH - 6)
    title:SetJustifyH("LEFT")
    title:SetText(label)
    local holder = CreateFrame("Frame", nil, frame, "MinimalSliderWithSteppersTemplate")
    holder:SetSize(SLIDER_WIDTH, 20)
    holder:SetPoint("TOPLEFT", self.x + LABEL_WIDTH, self.y)
    local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    box:SetSize(56, 20)
    box:SetPoint("LEFT", holder, "RIGHT", 14, 0)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")
    self.y = self.y - SLIDER_STEP
    local updating = false
    local function Round(v) return math.floor(v / step + 0.5) * step end
    local function Show(v) box:SetText(string.format(format or (step < 1 and "%.2f" or "%d"), Round(v))) end
    local function Apply(v)
      v = math.max(minValue, math.min(maxValue, Round(v)))
      set(v)
      Show(v)
      ui:Sync()
    end
    holder:Init(get(), minValue, maxValue, math.max(1, math.floor((maxValue - minValue) / step + 0.5)), {})
    holder:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, v)
      if not updating then Apply(v) end
    end, holder)
    box:SetScript("OnEnterPressed", function(b)
      local v = tonumber(b:GetText())
      if v then
        updating = true
        holder:SetValue(math.max(minValue, math.min(maxValue, v)))
        updating = false
        Apply(v)
      else
        Show(get())
      end
      b:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(b) Show(get()); b:ClearFocus() end)
    refresh[#refresh + 1] = function()
      updating = true
      holder:SetValue(get())
      updating = false
      Show(get())
    end
    return holder
  end

  -- A dropdown: choices = { { key, label }, ... } (or a function returning them).
  function L:Choice(label, choices, get, set)
    local title = ui:Text(frame, "GameFontHighlight", "body")
    title:SetPoint("TOPLEFT", self.x, self.y - 4)
    title:SetText(label)
    local dropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(220)
    dropdown:SetPoint("TOPLEFT", self.x + LABEL_WIDTH, self.y)
    local function List() return type(choices) == "function" and choices() or choices end
    dropdown:SetupMenu(function(_, root)
      for _, choice in ipairs(List()) do
        root:CreateRadio(choice.label, function() return get() == choice.key end, function()
          set(choice.key)
          ui:Sync()
        end, choice.key)
      end
    end)
    refresh[#refresh + 1] = function() if dropdown.GenerateMenu then dropdown:GenerateMenu() end end
    self.y = self.y - 30
    return dropdown
  end

  function L:Button(text, tooltip, onClick, width)
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(width or 200, 22)
    b:SetPoint("TOPLEFT", self.x, self.y)
    b:SetText(text)
    b:SetScript("OnClick", function() onClick(); ui:Sync() end)
    Tooltip(b, text, tooltip)
    self.y = self.y - 30
    return b
  end

  -- A text box with a button after it; onSubmit(text) on the button or Enter.
  function L:Entry(label, buttonText, onSubmit, tooltip)
    local title = ui:Text(frame, "GameFontHighlight", "body")
    title:SetPoint("TOPLEFT", self.x, self.y - 4)
    title:SetText(label)
    local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    box:SetSize(200, 20)
    box:SetPoint("TOPLEFT", self.x + LABEL_WIDTH + 6, self.y)
    box:SetAutoFocus(false)
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(100, 22)
    b:SetPoint("LEFT", box, "RIGHT", 8, 0)
    b:SetText(buttonText)
    local function Submit()
      onSubmit(box:GetText())
      box:SetText("")
      box:ClearFocus()
      ui:Sync()
    end
    b:SetScript("OnClick", Submit)
    box:SetScript("OnEnterPressed", Submit)
    box:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
    Tooltip(b, buttonText, tooltip)
    self.y = self.y - 30
    return box
  end

  -- Custom content of a given height: build(frame, x, y, width) may return a refresh function.
  function L:Custom(height, build)
    local fn = build(frame, self.x, self.y, self.width)
    if fn then
      refresh[#refresh + 1] = fn
      fn()
    end
    self.y = self.y - height
  end

  function L:OnRefresh(fn) refresh[#refresh + 1] = fn end

  return L
end

---------------------------------------------------------------------------
-- Options: the floating window and Blizzard's Options
---------------------------------------------------------------------------

local function PageTitle(page)
  return type(page.title) == "function" and page.title() or page.title
end

function UI:BuildInstance(page, parent, x, y, width)
  local scroll = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetPoint("BOTTOMRIGHT", -24, 4)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(width, 10)
  scroll:SetScrollChild(content)
  local instance = { frame = parent, refresh = {} }
  local L = self:NewLayout(content, instance.refresh, 0, -4, width - 16)
  page.build(L)
  content:SetHeight(-L.y + 20)
  parent:HookScript("OnShow", function() self:RefreshInstance(instance) end)
  self.instances[#self.instances + 1] = instance
  return instance
end

function UI:RefreshInstance(instance)
  for _, fn in ipairs(instance.refresh) do
    local ok, err = pcall(fn)
    if not ok and self.spec.onError then self.spec.onError(err) end
  end
end

-- Re-reads the settings in every open page and repaints the theme.
function UI:Sync()
  for _, instance in ipairs(self.instances) do
    if instance.frame:IsVisible() then self:RefreshInstance(instance) end
  end
  self:Repaint()
  if self.spec.onSync then self.spec.onSync() end
end

-- A themed window: flat panel, title in the accent colour, close button, movable, resizable from the bottom right
-- corner; its size (and position) is kept in settings()[sizeKey]. Returns the frame, with .content (the area under
-- the header) and .footer (the area at the bottom).
function UI:Window(name, title, width, height, sizeKey, minWidth, minHeight)
  local w = CreateFrame("Frame", name, UIParent)
  local saved = sizeKey and self:Settings()[sizeKey]
  w:SetSize(saved and saved.width or width, saved and saved.height or height)
  if saved and saved.x then w:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", saved.x, saved.y)
  else w:SetPoint("CENTER") end
  w:SetFrameStrata("HIGH")
  w:SetToplevel(true)
  w:SetClampedToScreen(true)
  w:SetMovable(true)
  w:EnableMouse(true)
  w:RegisterForDrag("LeftButton")
  local function Save()
    if not sizeKey then return end
    local s = self:Settings()
    s[sizeKey] = s[sizeKey] or {}
    local box = s[sizeKey]
    box.width, box.height = math.floor(w:GetWidth() + 0.5), math.floor(w:GetHeight() + 0.5)
    box.x, box.y = math.floor((w:GetLeft() or 0) + 0.5), math.floor((w:GetBottom() or 0) + 0.5)
  end
  w:SetScript("OnDragStart", w.StartMoving)
  w:SetScript("OnDragStop", function() w:StopMovingOrSizing(); Save() end)
  if name then table.insert(UISpecialFrames, name) end
  w:Hide()
  self:Solid(w, "BACKGROUND", "window", "opacity"):SetAllPoints()
  self:Border(w)
  self:Track(function() w:SetScale(self:Settings().scale or 1) end)

  local t = self:Text(w, "GameFontNormalLarge", "accent")
  t:SetPoint("TOPLEFT", PAD, -12)
  t:SetText(title)
  w.title = t
  local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)
  local line = self:Solid(w, "BORDER", "line")
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 1, -HEADER)
  line:SetPoint("TOPRIGHT", -1, -HEADER)

  w:SetResizable(true)
  if w.SetResizeBounds then w:SetResizeBounds(minWidth or width, minHeight or 300, 1600, 1200) end
  local grip = CreateFrame("Button", nil, w)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() w:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    w:StopMovingOrSizing()
    Save()
    if w.OnResized then w:OnResized() end
  end)

  local content = CreateFrame("Frame", nil, w)
  content:SetPoint("TOPLEFT", 1, -HEADER - 1)
  content:SetPoint("BOTTOMRIGHT", -1, FOOTER)
  w.content = content
  local footer = CreateFrame("Frame", nil, w)
  footer:SetPoint("BOTTOMLEFT", 1, 1)
  footer:SetPoint("BOTTOMRIGHT", -20, 1)
  footer:SetHeight(FOOTER - 2)
  w.footer = footer
  local fline = self:Solid(w, "BORDER", "line")
  fline:SetHeight(1)
  fline:SetPoint("BOTTOMLEFT", 1, FOOTER)
  fline:SetPoint("BOTTOMRIGHT", -1, FOOTER)
  return w
end

function UI:CreateOptionsWindow()
  local spec = self.spec
  local w = self:Window(spec.name .. "Options", spec.title, 680, 520, "optionsWindow", 680, 300)
  local sub = self:Text(w, "GameFontDisableSmall", "muted")
  sub:SetPoint("LEFT", w.title, "RIGHT", 10, -1)
  sub:SetText(spec.subtitle or "")
  local nav = CreateFrame("Frame", nil, w.content)
  nav:SetPoint("TOPLEFT")
  nav:SetPoint("BOTTOMLEFT")
  nav:SetWidth(NAV_WIDTH)
  self:Solid(nav, "BACKGROUND", "nav"):SetAllPoints()
  w.entries = {}
  local navY = -8
  local function Select(index)
    for i, entry in ipairs(w.entries) do
      local selected = i == index
      entry.page:SetShown(selected)
      entry.marker:SetShown(selected)
      entry.selected = selected
    end
    self:Repaint()
  end
  for i, page in ipairs(spec.pages) do
    -- A page set apart (e.g. Debug, last): a gap and a line above it.
    if page.separated then
      navY = navY - 12
      local gap = self:Solid(nav, "ARTWORK", "line")
      gap:SetHeight(1)
      gap:SetPoint("TOPLEFT", 10, navY + 6)
      gap:SetPoint("TOPRIGHT", -10, navY + 6)
    end
    local button = CreateFrame("Button", nil, nav)
    button:SetSize(NAV_WIDTH, 28)
    button:SetPoint("TOPLEFT", 0, navY)
    navY = navY - 30
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.06)
    local marker = self:Solid(button, "ARTWORK", "accent")
    marker:SetPoint("TOPLEFT")
    marker:SetPoint("BOTTOMLEFT")
    marker:SetWidth(3)
    local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("LEFT", 14, 0)
    label:SetText(PageTitle(page))
    local frame = CreateFrame("Frame", nil, w.content)
    frame:SetPoint("TOPLEFT", nav, "TOPRIGHT", PAD, -8)
    frame:SetPoint("BOTTOMRIGHT", -PAD, 4)
    frame:Hide()
    local entry = { page = frame, marker = marker }
    w.entries[i] = entry
    self:Track(function()
      local c = entry.selected and self:Color("body") or self:Color("muted")
      label:SetTextColor(c[1], c[2], c[3])
    end)
    button:SetScript("OnClick", function() Select(i) end)
    self:BuildInstance(page, frame, 0, 0, 680 - NAV_WIDTH - 2 * PAD - 24)
  end
  local version = self:Text(w.footer, "GameFontDisableSmall", "muted")
  version:SetPoint("LEFT", PAD, 0)
  version:SetText(spec.title .. " " .. (spec.version or ""))
  local reload = CreateFrame("Button", nil, w.footer, "UIPanelButtonTemplate")
  reload:SetSize(110, 22)
  reload:SetPoint("RIGHT", -PAD, 0)
  reload:SetText("Reload UI")
  reload:SetScript("OnClick", ReloadUI)
  Select(1)
  self.optionsWindow = w
end

function UI:ToggleOptions()
  if not self.optionsWindow then self:CreateOptionsWindow() end
  self.optionsWindow:SetShown(not self.optionsWindow:IsShown())
end

function UI:ShowOptions()
  if not self.optionsWindow then self:CreateOptionsWindow() end
  self.optionsWindow:Show()
end

function UI:RegisterBlizzardOptions()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  -- Blizzard's panel is always dark: its pages use the Dark palette whatever the theme.
  local native = setmetatable({ Palette = function() return PsiUI.PALETTES.dark end }, { __index = self })
  local function Canvas(page)
    local canvas = CreateFrame("Frame", nil, UIParent)
    canvas:Hide()
    local title = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(self.spec.title .. ": " .. PageTitle(page))
    native:BuildInstance(page, canvas, 16, -52, 600)
    return canvas
  end
  local pages = self.spec.pages
  local main = Settings.RegisterCanvasLayoutCategory(Canvas(pages[1]), self.spec.title)
  Settings.RegisterAddOnCategory(main)
  if not Settings.RegisterCanvasLayoutSubcategory then return end
  for i = 2, #pages do
    Settings.RegisterCanvasLayoutSubcategory(main, Canvas(pages[i]), PageTitle(pages[i]))
  end
end
