-- Offline only: exercise real settings constructors, never load in /qt test.
local root = arg[1] or "."
local file = assert(io.open(root .. "/scripts/test.lua"))
local setup = file:read("*a")
file:close()
assert((loadstring or load)(assert(setup:match("^(.-)local clientChecks ="))))()
local namespace = {}
for line in io.lines(root .. "/QuestTogetherApart.toc") do
	local name = line:match("^%s*(.-)%s*$")
	if name:match("%.lua$") and name ~= "Tests.lua" and not name:match("^scripts/") then
		assert(loadfile(root .. "/" .. name))("QuestTogetherApart", namespace)
	end
end
local regions, methods = {}, {}
local function Region(kind, parent)
	local f = setmetatable({ kind = kind, parent = parent, children = {}, scripts = {}, value = 0, width = 700, height = 400 }, { __index = methods })
	regions[#regions + 1] = f
	if parent then parent.children[#parent.children + 1] = f end
	return f
end
function methods:CreateFontString(_, _, fontObject)
	local region = Region("FontString")
	region.parent, region.fontObject = self, fontObject
	return region
end
function methods:CreateTexture()
	local region = Region("Texture")
	region.parent = self
	return region
end
function methods:SetScript(key, fn)
	self.scripts[key] = fn
end
function methods:GetScript(key) return self.scripts[key] end
function methods:HasScript() return self.kind ~= "FontString" and self.kind ~= "Texture" end
function methods:GetChildren() return (unpack or table.unpack)(self.children) end
function methods:GetRegions() end
function methods:HookScript(key, fn)
	local previous = self.scripts[key]
	self.scripts[key] = function(...)
		if previous then
			previous(...)
		end
		fn(...)
	end
end
function methods:SetText(text)
	self.text = text
end
function methods:GetFontString()
	if not self.fontString then self.fontString = Region("FontString", self) end
	return self.fontString
end
function methods:SetChecked(v)
	self.checked = v
end
function methods:GetChecked()
	return self.checked
end
function methods:SetValue(v)
	if self.Slider then return self.Slider:SetValue(v) end
	if self.minimum then v = math.max(self.minimum, math.min(self.maximum, v)) end
	self.value = v
	if self.scripts.OnValueChanged then
		self.scripts.OnValueChanged(self, v)
	end
end
function methods:GetValue() return self.value end
function methods:RegisterCallback(event, callback, owner)
	self.callbacks = self.callbacks or {}
	assert(not self.callbacks[event], "settings slider callbacks must not accumulate")
	self.callbacks[event] = { callback, owner }
end
function methods:Init(value, minimum, maximum, steps, formatters)
	if self.kind == "EventFrame" then
		self.visibleExtent, self.panExtent, self.percentage = value, minimum, 0
		return
	end
	self.Slider:SetMinMaxValues(minimum, maximum)
	self.Slider:SetValueStep((maximum - minimum) / steps)
	self.Slider:SetValue(value)
	local function Update(_, current)
		self.RightText:SetText(formatters[MinimalSliderWithSteppersMixin.Label.Right](current))
		self.Back:SetEnabled(current > minimum)
		self.Forward:SetEnabled(current < maximum)
		local listener = self.callbacks and self.callbacks.OnValueChanged
		if listener then listener[1](listener[2], current) end
	end
	Update(nil, value)
	self.nativeOnValueChanged = Update
	self.Slider:SetScript("OnValueChanged", Update)
end
function methods:SetMinMaxValues(lo, hi)
	self.minimum, self.maximum = lo, hi
end
function methods:SetValueStep(v)
	self.step = v
end
function methods:IsForbidden()
	return false
end
function methods:IsProtected()
	return false
end
for _, key in ipairs({
	"SetTextInsets", "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetClampedToScreen", "SetDrawLayer",
	"SetFont", "SetFrameLevel", "SetFrameStrata", "SetHighlightFontObject", "SetNormalFontObject",
	"SetScale", "SetStatusBarColor", "SetStatusBarTexture", "SetTextColor", "SetNameplateIconKind",
	"SetAutoFocus", "SetMaxLetters", "ClearFocus", "SetAlpha", "ClearAllPoints",
	"SetAllPoints", "SetAtlas", "SetTexCoord", "SetVertexColor", "SetBlendMode",
	"SetSpacing", "SetNormalTexture", "SetHighlightTexture", "SetPushedTexture", "SetDisabledTexture",
	"SetPoint",
	"SetSize",
	"SetWidth",
	"SetHeight",
	"SetJustifyH",
	"SetWordWrap",
	"SetMaxLines",
	"SetHitRectInsets",
	"EnableMouse",
	"EnableMouseWheel",
	"SetScrollChild",
	"SetOrientation",
	"SetObeyStepOnDrag",
	"SetColorTexture",
	"SetTexture",
	"SetThumbTexture",
}) do
	methods[key] = function() end
end
function methods:SetPoint(...)
	self.points = self.points or {}
	self.points[#self.points + 1] = { ... }
end
function methods:ClearAllPoints() self.points, self.allPoints = {}, nil end
function methods:SetAllPoints(relative) self.allPoints = relative or self.parent end
function methods:SetAtlas(atlas) self.atlas, self.texture = atlas, nil end
function methods:SetTexture(texture) self.texture, self.atlas = texture, nil end
function methods:SetTexCoord(...) self.texCoord = { ... } end
function methods:SetDrawLayer(layer, sublevel) self.drawLayer, self.drawSublevel = layer, sublevel end
function methods:SetFontObject(fontObject) self.fontObject = fontObject end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetVertexColor(...) self.vertexColor = { ... } end
function methods:SetFont(path, height, flags) self.fontPath, self.fontHeight, self.fontFlags = path, height, flags end
function methods:SetTextHeight(height) self.fontHeight = height end
function methods:SetJustifyH(justify) self.justifyH = justify end
function methods:SetWordWrap(wrap) self.wordWrap = wrap end
function methods:GetJustifyH() return self.justifyH or "LEFT" end
function methods:GetJustifyV() return self.justifyV or "MIDDLE" end
function methods:SetScale(scale) self.scale = scale end
function methods:GetScale() return self.scale or 1 end
function methods:GetEffectiveScale()
	return self:GetScale() * (self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale() or 1)
end
function methods:RegisterEvent(event)
	self.events = self.events or {}
	self.events[event] = true
end
function methods:UnregisterEvent(event) if self.events then self.events[event] = nil end end
function methods:SetWidth(width) self.width = width end
function methods:GetWidth() return self.allPoints and self.allPoints:GetWidth() or self.width end
function methods:SetSize(width, height) self.width, self.height = width, height end
function methods:SetHeight(height) self.height = height end
function methods:GetHeight() return self.allPoints and self.allPoints:GetHeight() or self.height end
function methods:SetScrollChild(child) self.child = child end
function methods:GetVerticalScrollRange() return math.max(0, self.child.height - self.height) end
function methods:GetVerticalScroll() return self.offset or 0 end
function methods:SetVerticalScroll(value)
	self.offset = value
	if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self, value) end
end
function methods:SetInterpolateScroll(value) self.interpolate = value end
function methods:SetHideIfUnscrollable(value) self.hideIfUnscrollable = value end
function methods:SetVisibleExtentPercentage(value)
	self.visibleExtent = value
	if self.hideIfUnscrollable then self:SetShown(value > 0 and value < 1) end
end
function methods:SetPanExtentPercentage(value) self.panExtent = value end
function methods:SetScrollPercentage(value)
	self.percentage = value
	local listener = self.callbacks and self.callbacks.OnScroll
	if listener then listener[1](listener[2], value) end
end
function methods:UnregisterUpdate() self.scripts.OnUpdate = nil end
function methods:SetColorRGB(r, g, b) self.color = { r = r, g = g, b = b } end
function methods:Hide() self.hidden = true end
function methods:Show() self.hidden = false end
function methods:SetShown(shown) self.hidden = not shown end
function methods:GetText() return self.text end
function methods:GetStringHeight() return self.fontHeight or 16 end
function methods:GetStringWidth() return #(self.text or "") * (self.fontHeight or 12) * 0.5 end
function methods:GetFont() return self.fontPath or "font", self.fontHeight or 12, self.fontFlags or "" end
function methods:GetFrameStrata() return "LOW" end
function methods:GetFrameLevel() return 0 end
function methods:IsVisible()
	local frame = self
	while frame do
		if frame.hidden then return false end
		frame = frame.parent
	end
	return true
end
function methods:IsShown() return not self.hidden end
function methods:SetEnabled(enabled)
	self.enabled = enabled
	if self.Dropdown then self.Dropdown:SetEnabled(enabled); self:UpdateSteppers() end
end
function methods:IsEnabled() return self.enabled ~= false end
function methods:SetDefaultText(text) self.defaultText = text end
function methods:SetMenuAnchor(anchor) self.menuAnchor = anchor end
function methods:SetupMenu(generate)
	self.generate = generate
	self:GenerateMenu()
end
function methods:GenerateMenu()
	local menu = {}
	local rootDescription = {}
	function rootDescription:SetMinimumWidth(width) self.minimumWidth = width end
	function rootDescription:CreateHighlightRadio(text, selected, action)
		menu[#menu + 1] = { text = text, selected = selected, func = action }
	end
	self.generate(self, rootDescription)
	self.menu = menu
	self.text = self.defaultText
	for _, entry in ipairs(menu) do if entry.selected() then self.text = entry.text end end
	self.owner:UpdateSteppers()
end
function methods:UpdateSteppers()
	local index
	for i, entry in ipairs(self.Dropdown.menu or {}) do if entry.selected() then index = i end end
	self.DecrementButton:SetEnabled(self.Dropdown:IsEnabled() and index ~= nil and index > 1)
	self.IncrementButton:SetEnabled(self.Dropdown:IsEnabled() and index ~= nil and index < #self.Dropdown.menu)
end
CreateFrame = function(kind, _, parent, template)
	local frame = Region(kind, parent)
	frame.template = template
	if template == "MinimalCheckboxTemplate" then frame:SetSize(24, 24) end
	if template == "SettingsDropdownWithButtonsTemplate" then
		frame.Dropdown, frame.Label = Region("DropdownButton"), Region("FontString")
		frame.Dropdown.owner = frame
		frame.DecrementButton, frame.IncrementButton = Region("Button"), Region("Button")
		local function Step(delta)
			if not frame.Dropdown:IsEnabled() then return end
			for i, entry in ipairs(frame.Dropdown.menu) do
				if entry.selected() then
					local nextEntry = frame.Dropdown.menu[i + delta]
					if nextEntry then nextEntry.func() end
					return
				end
			end
		end
		frame.IncrementButton:SetScript("OnClick", function() Step(1) end)
		frame.DecrementButton:SetScript("OnClick", function() Step(-1) end)
	elseif template == "MinimalSliderWithSteppersTemplate" then
		frame.Slider, frame.Back, frame.Forward = Region("Slider"), Region("Button"), Region("Button")
		frame.RightText, frame.MinText, frame.MaxText = Region("FontString"), Region("FontString"), Region("FontString")
		frame.Slider:SetScript("OnEnter", function() frame.nativeHover = true end)
		frame.Slider:SetScript("OnLeave", function() frame.nativeHover = false end)
		local function Step(button, direction)
			if button:IsEnabled() then frame:SetValue(frame.Slider.value + direction * frame.Slider.step) end
		end
		frame.Back:SetScript("OnClick", function() Step(frame.Back, -1) end)
		frame.Forward:SetScript("OnClick", function() Step(frame.Forward, 1) end)
	elseif template == "ColorSwatchTemplate" then
		frame:SetScript("OnEnter", function() frame.nativeHover = true end)
		frame:SetScript("OnLeave", function() frame.nativeHover = false end)
	elseif template == "MinimalScrollBar" then
		frame.Track, frame.Back, frame.Forward = Region("Frame", frame), Region("Button", frame), Region("Button", frame)
		frame.Track.Thumb = Region("Button", frame.Track)
	end
	return frame
end
AnchorUtil = { CreateAnchor = function(...) return { ... } end }
MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
Settings = {
	RegisterCanvasLayoutCategory = function(_, name)
		return { name = name }
	end,
	RegisterCanvasLayoutSubcategory = function(_, _, name)
		return { name = name }
	end,
	RegisterAddOnCategory = function() end,
}
local tooltipRecords = {}
local attachTooltip = QuestTogetherApart.AttachSettingsTooltip
QuestTogetherApart.AttachSettingsTooltip = function(self, control, title, text)
	assert(type(text) == "string" and text ~= title and #text > #title,
		"settings help must explain the control: " .. tostring(title))
	tooltipRecords[control] = { title = title, text = text }
	return attachTooltip(self, control, title, text)
end
QuestTogetherApart:InitializeDatabase()
local nativeSetOption, settingWrites = QuestTogetherApart.SetOption, {}
QuestTogetherApart.SetOption = function(self, key, value)
	settingWrites[key] = (settingWrites[key] or 0) + 1
	return nativeSetOption(self, key, value)
end
QuestTogetherApart:InitializeAccessibilityWindow({})
QuestTogetherApart:InitializeAnnouncementsWindow({})
QuestTogetherApart:InitializePlayerLocationsWindow({})
QuestTogetherApart:InitializeDeveloperWindow({})
assert(QuestTogetherApart.accessibilityFrame and QuestTogetherApart.playerLocationsFrame)
QuestTogetherApart.accessibilityFrame.scripts.OnShow()
local scale, nearby, sliderCount
sliderCount = 0
for _, f in ipairs(regions) do
	if f.template == "MinimalSliderWithSteppersTemplate" then
		sliderCount = sliderCount + 1
		if f.Slider.minimum == 80 then scale = f else nearby = f end
	end
end
assert(sliderCount == 2, "both numeric settings must use Blizzard's native slider template")
assert(scale and scale.Slider.minimum == 80 and scale.Slider.maximum == 150 and scale.Slider.step == 5)
assert(nearby and nearby.Slider.minimum == 5 and nearby.Slider.maximum == 100 and nearby.Slider.step == 1)
assert(scale.RightText.text == "100%" and nearby.RightText.text == "25%")
assert(not settingWrites.windowScale and not settingWrites.nearbyAnnouncementRange,
	"initializing and showing settings must not persist slider values")
local range = QuestTogetherApart:GetOption("nearbyAnnouncementRange")
scale.Slider:SetValue(125) -- Native drag callback, not an addon-installed child script.
assert(QuestTogetherApart:GetOption("windowScale") == 125)
assert(QuestTogetherApart:GetOption("nearbyAnnouncementRange") == range)
assert(scale.RightText.text == "125%" and settingWrites.windowScale == 1)
scale.Forward.scripts.OnClick()
assert(QuestTogetherApart:GetOption("windowScale") == 130 and scale.RightText.text == "130%")
nearby.Slider:SetValue(60)
nearby.Back.scripts.OnClick()
assert(QuestTogetherApart:GetOption("nearbyAnnouncementRange") == 59 and nearby.RightText.text == "59%")
assert(QuestTogetherApart:GetOption("windowScale") == 130)
for _, control in ipairs({ scale, nearby }) do
	assert(control.Slider.scripts.OnValueChanged == control.nativeOnValueChanged,
		"addon configuration must preserve the native slider value handler")
	control.Slider:SetValue(control.Slider.minimum)
	assert(not control.Back:IsEnabled() and control.Forward:IsEnabled())
	control.Back.scripts.OnClick()
	assert(control.Slider.value == control.Slider.minimum)
	control.Slider:SetValue(control.Slider.maximum)
	assert(control.Back:IsEnabled() and not control.Forward:IsEnabled())
	control.Forward.scripts.OnClick()
	assert(control.Slider.value == control.Slider.maximum)
	for _, region in ipairs({ control.Slider, control.Back, control.Forward }) do
		assert(region.scripts.OnEnter and region.scripts.OnLeave, "slider and both arrows require tooltips")
	end
end
local savedProfile = QuestTogetherApart.db.profile
local scaleWrites, rangeWrites = settingWrites.windowScale, settingWrites.nearbyAnnouncementRange
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(savedProfile)
QuestTogetherApart.db.profile.windowScale, QuestTogetherApart.db.profile.nearbyAnnouncementRange = 85, 10
QuestTogetherApart.accessibilityFrame.scripts.OnShow()
nearby:RefreshNearbyRange()
assert(scale.RightText.text == "85%" and nearby.RightText.text == "10%")
assert(settingWrites.windowScale == scaleWrites and settingWrites.nearbyAnnouncementRange == rangeWrites,
	"profile refresh must update values without saving them back")
QuestTogetherApart.db.profile = savedProfile
QuestTogetherApart.accessibilityFrame.scripts.OnShow()
nearby:RefreshNearbyRange()
local showTooltip, hideTooltip = QuestTogetherApart.ShowSettingsTooltip, QuestTogetherApart.HideSettingsTooltip
local tooltipOwner
QuestTogetherApart.ShowSettingsTooltip = function(_, owner) tooltipOwner = owner end
QuestTogetherApart.HideSettingsTooltip = function(_, owner) assert(tooltipOwner == owner); tooltipOwner = nil end
for _, control in ipairs({ scale, nearby }) do
	control.Slider.scripts.OnEnter(control.Slider)
	assert(control.nativeHover and tooltipOwner == control.Slider, "tooltips must preserve native hover interaction")
	control.Slider.scripts.OnLeave(control.Slider)
	assert(not control.nativeHover and not tooltipOwner)
end
QuestTogetherApart.ShowSettingsTooltip, QuestTogetherApart.HideSettingsTooltip = showTooltip, hideTooltip
QuestTogetherApart.SetOption = nativeSetOption
print("Native settings sliders, stepper bounds, profile refresh, and tooltip interaction passed")
assert(QuestTogetherApart.playerLocationsControls.showPlayerLocations == nil)
assert(QuestTogetherApart.playerLocationsControls.mapAlwaysShowParty == nil)
assert(QuestTogetherApart:GetOption("sharePlayerLocation") == true)
local filter = QuestTogetherApart.playerLocationsControls.filterDropdown
assert(filter and filter.template == "SettingsDropdownWithButtonsTemplate")
assert(filter.Dropdown.menuAnchor[1] == "TOPRIGHT" and filter.Dropdown.menuAnchor[2] == filter.Dropdown
	and filter.Dropdown.menuAnchor[3] == "BOTTOMRIGHT")
assert(filter.Dropdown.text == "All QuestTogether players")
assert(filter.title.text == "Players shown on maps")
assert(filter.Dropdown.scripts.OnEnter and filter.Dropdown.scripts.OnLeave)
local menu = filter.Dropdown.menu
assert(menu[1].selected() and not menu[2].selected() and not menu[3].selected())
for _, f in ipairs(regions) do
	if f.Label and f.Label.text == "Reduce motion" then
		f.checked = true
		f.scripts.OnClick(f)
	end
end
assert(#menu == 3)
for _, case in ipairs({
	{ 3, "None", false, false },
	{ 2, "Players looking for questing partners", true, true },
	{ 1, "All QuestTogether players", true, false },
}) do
	filter.Dropdown.menu[case[1]].func()
	assert(filter.Dropdown.text == case[2] and filter.Dropdown.menu[case[1]].selected())
	assert(QuestTogetherApart:GetOption("showPlayerLocations") == case[3])
	assert(QuestTogetherApart:GetOption("onlyShowQuestPartners") == case[4])
	assert(QuestTogetherApart:GetOption("mapPartyOnly") == nil and QuestTogetherApart:GetOption("mapAlwaysShowParty") == nil)
	assert(QuestTogetherApart:GetOption("sharePlayerLocation") == true)
end
-- Native steppers use the same selection actions and stop at the ends.
assert(not filter.DecrementButton:IsEnabled() and filter.IncrementButton:IsEnabled())
filter.IncrementButton.scripts.OnClick()
assert(filter.Dropdown.menu[2].selected() and QuestTogetherApart:GetOption("onlyShowQuestPartners"))
filter.DecrementButton.scripts.OnClick()
assert(filter.Dropdown.menu[1].selected())
filter:SetEnabled(false)
assert(not filter.DecrementButton:IsEnabled() and not filter.IncrementButton:IsEnabled())
filter.IncrementButton.scripts.OnClick()
assert(filter.Dropdown.menu[1].selected())
filter:SetEnabled(true)
-- Existing preferences and profile changes map to the matching selection.
QuestTogetherApart:SetOption("onlyShowQuestPartners", true)
QuestTogetherApart:RefreshPlayerLocationsWindow()
assert(filter.Dropdown.menu[2].selected())
QuestTogetherApart:SetOption("showPlayerLocations", false)
QuestTogetherApart:RefreshPlayerLocationsWindow()
assert(filter.Dropdown.text == "None" and filter.Dropdown.menu[3].selected())
assert(QuestTogetherApart:GetOption("reduceMotion"))
print("Accessibility and player-location settings constructors and callbacks passed")

assert(QuestTogetherApart.playerLocationsControls.shareDeveloperDiagnostics == nil)
local diagnostics = QuestTogetherApart.developerControls.shareDeveloperDiagnostics
assert(diagnostics.checked == true)
diagnostics.checked = false
diagnostics.scripts.OnClick(diagnostics)
assert(QuestTogetherApart:GetOption("shareDeveloperDiagnostics") == false)
QuestTogetherApart:SetOption("shareDeveloperDiagnostics", true)
QuestTogetherApart.developerFrame.scripts.OnShow()
assert(diagnostics.checked == true)
print("Developer diagnostic preference and profile refresh passed")

QuestTogetherApart:InitializeProfilesWindow({})
QuestTogetherApart:InitializeAnnouncementsWindow({})
QuestTogetherApart:InitializeWhereToAnnounceWindow({})
QuestTogetherApart:InitializeQuestPlatesWindow({})
QuestTogetherApart:InitializeQuestPlatesWindow({}, true)
local dropdownCount = 0

-- Check the controls exposed by each initialized settings page, rather than
-- pinning how many dropdowns happen to exist in this version of the addon.
for name, controls in pairs(QuestTogetherApart) do
	if type(name) == "string" and name:match("Controls$") and type(controls) == "table" then
		for key, region in pairs(controls) do
			if type(key) == "string" and key:match("Dropdown$") then
				dropdownCount = dropdownCount + 1
				assert(region.template == "SettingsDropdownWithButtonsTemplate", name .. "." .. key)
				assert(region.Dropdown.menuAnchor[1] == "TOPRIGHT")
				assert(region.Dropdown.scripts.OnEnter and region.IncrementButton.scripts.OnEnter
					and region.DecrementButton.scripts.OnEnter)
			end
		end
	end
end
assert(dropdownCount > 0, "settings pages must expose their dropdown controls")
local profileControls = QuestTogetherApart.profileControls
assert(not profileControls.copyFromProfileDropdown.Dropdown:IsEnabled())
assert(not profileControls.copyFromProfileDropdown.IncrementButton:IsEnabled())
-- Profile persistence is real; keep gameplay services outside this UI harness.
QuestTogetherApart.ApplyActiveProfileState = function(self)
	self:RefreshOptionsWindow()
	self:RefreshProfilesWindow()
end
local firstProfile = QuestTogetherApart:GetCurrentProfileKey()
assert(QuestTogetherApart:CreateProfile("Dropdown test profile"))
QuestTogetherApart:RefreshProfilesWindow()
local profiles = profileControls.currentProfileDropdown
assert(#profiles.Dropdown.menu == 2)
for _, entry in ipairs(profiles.Dropdown.menu) do
	if entry.text == firstProfile then entry.func(); break end
end
assert(QuestTogetherApart:GetCurrentProfileKey() == firstProfile)
assert(profiles.Dropdown.text == firstProfile)
local chat = QuestTogetherApart.whereToAnnounceControls.chatLogDestinationDropdown
QuestTogetherApart:SetOption("showChatLogs", false)
QuestTogetherApart:RefreshWhereToAnnounceWindow()
assert(not chat.Dropdown:IsEnabled() and not chat.IncrementButton:IsEnabled()
	and not chat.DecrementButton:IsEnabled())
QuestTogetherApart:SetOption("showChatLogs", true)
QuestTogetherApart:RefreshWhereToAnnounceWindow()
assert(chat.Dropdown:IsEnabled())
local scope = QuestTogetherApart.whereToAnnounceControls.qtChatScopeDropdown
scope.Dropdown.menu[2].func()
assert(QuestTogetherApart:GetOption("qtChatScope") == "global")
assert(scope.Dropdown.text == "Global")
scope.DecrementButton.scripts.OnClick()
assert(QuestTogetherApart:GetOption("qtChatScope") == "zone_only")
print("Native settings dropdowns, profile changes, and disabled controls passed")

QuestTogetherApart:InitializeEmotesWindow({})
local autoThankBuffs = assert(QuestTogetherApart.emotesControls.autoThankBuffs)
assert(autoThankBuffs.template == "MinimalCheckboxTemplate")
assert(autoThankBuffs.Label.text == "Automatically thank helpful players")
assert(autoThankBuffs:GetChecked() == true, "buff thanks starts enabled")
autoThankBuffs:SetChecked(false)
autoThankBuffs.scripts.OnClick(autoThankBuffs)
assert(QuestTogetherApart:GetOption("autoThankBuffs") == false, "the checkbox must persist the opt-out")
assert(QuestTogetherApart:SetActiveProfile("Dropdown test profile"))
assert(autoThankBuffs:GetChecked() == true, "buff thanks follows the newly selected profile")
assert(QuestTogetherApart:SetActiveProfile(firstProfile))
assert(autoThankBuffs:GetChecked() == false, "returning to a profile preserves its buff-thanks choice")
local autoThanksPoint = autoThankBuffs.points[#autoThankBuffs.points]
assert(autoThankBuffs.parent == QuestTogetherApart.emotesControls.emoteOnNearbyPlayerLevelUp.parent,
	"buff thanks belongs to the same native settings navigation container as the other emotes")
assert(autoThankBuffs.parent:GetHeight() >= -autoThanksPoint[5] + 48,
	"the emote settings content must leave space below the buff-thanks checkbox")
autoThankBuffs:SetChecked(true)
autoThankBuffs.scripts.OnClick(autoThankBuffs)
print("Buff-thanks opt-out, profile refresh, and scrollable native checkbox placement passed")

local ownBubble = QuestTogetherApart.whereToAnnounceControls.ownChatBubbleModeDropdown
assert(QuestTogetherApart.whereToAnnounceControls.hideMyOwnChatBubbles == nil)
assert(ownBubble.title.text == "My chat bubble")
assert(ownBubble.Dropdown.text == "Show always")
ownBubble.Dropdown.menu[2].func()
assert(QuestTogetherApart:GetOwnChatBubbleMode() == "solo")
assert(ownBubble.Dropdown.text == "Show only when solo")
QuestTogetherApart:SetOption("showChatBubbles", false)
QuestTogetherApart:RefreshWhereToAnnounceWindow()
assert(ownBubble:IsShown() and ownBubble.title:IsShown())
assert(not ownBubble.Dropdown:IsEnabled() and not ownBubble.DecrementButton:IsEnabled()
	and not ownBubble.IncrementButton:IsEnabled())
assert(QuestTogetherApart:GetOwnChatBubbleMode() == "solo")
QuestTogetherApart:SetOption("showChatBubbles", true)
QuestTogetherApart:RefreshWhereToAnnounceWindow()
assert(ownBubble.Dropdown:IsEnabled() and ownBubble.Dropdown.menu[2].selected())
assert(QuestTogetherApart:SetActiveProfile("Dropdown test profile"))
assert(ownBubble.Dropdown.text == "Show always")
assert(QuestTogetherApart:SetActiveProfile(firstProfile))
assert(ownBubble.Dropdown.text == "Show only when solo")
ownBubble.IncrementButton.scripts.OnClick()
assert(QuestTogetherApart:GetOwnChatBubbleMode() == "party" and ownBubble.Dropdown.text == "Show only when in a party")
ownBubble.IncrementButton.scripts.OnClick()
assert(QuestTogetherApart:GetOwnChatBubbleMode() == "hidden" and ownBubble.Dropdown.text == "Hide always")
ownBubble.Dropdown.menu[1].func()
assert(QuestTogetherApart:GetOwnChatBubbleMode() == "always")
print("Personal bubble dropdown preserves profile choices and follows the bubble master switch")

local playerTooltip = QuestTogetherApart.playerPlateControls.playerTooltipIdentifierDropdown
assert(playerTooltip.title.text == "QuestTogether tooltip")
assert(playerTooltip.Dropdown.text == "Hide for friends")
local tooltipChoices = {
	{ "all", "Show for everyone" }, { "friends", "Hide for friends" },
	{ "party", "Hide for party members" }, { "friends_party", "Hide for friends and party members" },
	{ "hidden", "Hide for everyone" },
}
assert(#playerTooltip.Dropdown.menu == #tooltipChoices)
for index, choice in ipairs(tooltipChoices) do
	assert(playerTooltip.Dropdown.menu[index].text == choice[2])
	playerTooltip.Dropdown.menu[index].func()
	assert(QuestTogetherApart:GetPlayerTooltipIdentifierMode() == choice[1])
	assert(playerTooltip.Dropdown.text == choice[2] and playerTooltip.Dropdown.menu[index].selected())
end
QuestTogetherApart:SetOption("nameplatePlayerIconEnabled", false)
QuestTogetherApart:RefreshQuestPlatesWindow(true)
assert(playerTooltip.Dropdown:IsEnabled(), "tooltip visibility is independent of nameplate icons")
assert(QuestTogetherApart:SetActiveProfile("Dropdown test profile"))
assert(playerTooltip.Dropdown.text == "Hide for friends")
assert(QuestTogetherApart:SetActiveProfile(firstProfile))
assert(playerTooltip.Dropdown.text == "Hide for everyone")
playerTooltip.Dropdown.menu[2].func()
QuestTogetherApart:SetOption("nameplatePlayerIconEnabled", true)
print("Player tooltip identifier controls preserve profile choices independently of nameplate visibility")

local checkboxCount, scrollbarCount, swatch = 0, 0
for _, region in ipairs(regions) do
	if region.kind == "CheckButton" then
		checkboxCount = checkboxCount + 1
		assert(region.template == "MinimalCheckboxTemplate")
	elseif region.kind == "ScrollFrame" then
		local bar = region.ScrollBar
		assert(bar and bar.template == "MinimalScrollBar" and not bar.interpolate)
		scrollbarCount = scrollbarCount + 1
		region.scripts.OnScrollRangeChanged(region) -- Native range event after measured page layout.
		local maximum = region:GetVerticalScrollRange()
		local halfway = maximum / 2
		bar:SetScrollPercentage(0.5)
		assert(math.abs(region:GetVerticalScroll() - halfway) < 0.000001)
		region.scripts.OnMouseWheel(region, -1)
		assert(math.abs(region:GetVerticalScroll() - math.min(maximum, halfway + 30)) < 0.000001)
		-- Resize while scrolled: clamp the model and hide an unnecessary bar.
		region:SetHeight(region.child.height + 50)
		region:SetWidth(900)
		region.scripts.OnSizeChanged(region)
		assert(region:GetVerticalScroll() == 0 and bar.percentage == 0 and bar.hidden)
		assert(region.child.width == 892)
		region:SetHeight(200)
		region.scripts.OnSizeChanged(region)
		assert(not bar.hidden and bar.visibleExtent == 200 / region.child.height)
	elseif region.template == "ColorSwatchTemplate" then
		swatch = region
	end
end
assert(checkboxCount > 0 and scrollbarCount > 0 and swatch)
local scrollFrame
for _, region in ipairs(regions) do
	if region.kind == "ScrollFrame" then scrollFrame = region; break end
end
local isRestricted, schedule = QuestTogetherApart.IsRuntimeRestricted, QuestTogetherApart.ScheduleRuntimeWork
local pending
QuestTogetherApart.IsRuntimeRestricted = function() return true end
QuestTogetherApart.ScheduleRuntimeWork = function(_, kind, key, run, options)
	assert(kind == "foreign_frame_mutation" and type(key) == "string" and options.lifetime == "ui")
	pending = run
end
scrollFrame:SetWidth(1000)
scrollFrame.scripts.OnSizeChanged(scrollFrame)
assert(pending and scrollFrame.child.width == 892, "restricted resize must defer native layout changes")
QuestTogetherApart.IsRuntimeRestricted, QuestTogetherApart.ScheduleRuntimeWork = isRestricted, schedule
pending()
assert(scrollFrame.child.width == 992, "deferred refresh must use the latest settings panel width")
local previous = QuestTogetherApart:DeepCopy(QuestTogetherApart:GetOption("nameplateQuestHealthColor"))
local picker
ColorPickerFrame = {
	SetupColorPickerAndShow = function(_, info) picker = info end,
	GetColorRGB = function() return 0.2, 0.4, 0.6 end,
}
swatch.scripts.OnClick(swatch)
picker.swatchFunc()
assert(swatch.color.r == 0.2 and swatch.color.g == 0.4 and swatch.color.b == 0.6)
picker.cancelFunc()
assert(swatch.color.r == previous.r and swatch.color.g == previous.g and swatch.color.b == previous.b)
local activeProfile = QuestTogetherApart.db.profile
swatch.scripts.OnClick(swatch)
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(activeProfile)
picker.swatchFunc()
assert(QuestTogetherApart:GetOption("nameplateQuestHealthColor").r == previous.r,
	"an old color picker must not write to a newly selected profile")
QuestTogetherApart.db.profile = activeProfile
QuestTogetherApart.ShowSettingsTooltip = function(_, owner) tooltipOwner = owner end
QuestTogetherApart.HideSettingsTooltip = function() tooltipOwner = nil end
swatch.scripts.OnEnter(swatch)
assert(swatch.nativeHover and tooltipOwner == swatch)
swatch.scripts.OnLeave(swatch)
assert(not swatch.nativeHover and not tooltipOwner)
QuestTogetherApart.ShowSettingsTooltip, QuestTogetherApart.HideSettingsTooltip = showTooltip, hideTooltip
print("Native checkboxes, swatch cancel/profile safety, and settings scrollbar resize/wheel behavior passed")

QuestTogetherApart:InitializeOptionsWindow()
QuestTogetherApart.optionsFrame.scripts.OnShow()
local startupTips = assert(QuestTogetherApart.homeControls.showStartupTips)
startupTips:SetChecked(false)
startupTips.scripts.OnClick(startupTips)
assert(QuestTogetherApart:GetOption("showStartupTips") == false)
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.optionsFrame.scripts.OnShow()
assert(startupTips:GetChecked() == true, "the home checkbox must refresh from the current profile")
print("Startup tip opt-out and profile refresh passed")

local home = QuestTogetherApart.homeControls
local launchers = QuestTogetherApart.launcherSettingsControls
local broker = QuestTogetherApart.dataBrokerControls
local appearance = QuestTogetherApart.accessibilityControls
local maps = QuestTogetherApart.playerLocationsControls
local trackerSettings = QuestTogetherApart.trackerSettingsControls
local groups = QuestTogetherApart.groupsControls
local featureControls = {
	showAutomaticReleaseNotes = home.showAutomaticReleaseNotes,
	showUpdateNotifications = home.showUpdateNotifications,
	showWorldMapButton = maps.showWorldMapButton,
	showTrackerFocusIndicators = trackerSettings.showTrackerFocusIndicators,
	showDataBrokerLauncher = broker.showDataBrokerLauncher,
	automaticGamepadLauncher = launchers.automaticGamepadLauncher,
	allowIncomingShareRequests = groups.allowIncomingShareRequests,
	automaticLeaderFocus = trackerSettings.automaticLeaderFocus,
}
assert(home.featureControls == nil and home.themeDropdown == nil and home.audience == nil)
assert(QuestTogetherApart.groupsControls.questTrackerHideSolo == nil)
assert(QuestTogetherApart.whereToAnnounceControls.autoThankBuffs == nil)
assert(maps.sharePartyWaypoint and maps.showPartyWaypoints and maps.showWorldMapData)
assert(trackerSettings.sharePartyFocus and trackerSettings.skipPartyFocusFollowConfirmation)
assert(launchers.showMinimapButton and launchers.nativeGamepadNavigation)
assert(appearance.themeDropdown and appearance.reduceMotion)
assert(QuestTogetherApart.whereToAnnounceControls.hidePartyChatReminder)
assert(QuestTogetherApart.launcherSettingsCategory.name == "Controls & Launchers")
assert(QuestTogetherApart.trackerSettingsCategory.name == "Party Tracker & Focus")
assert(QuestTogetherApart.playerLocationsCategory.name == "Maps & Minimap")
local featureCount = 0
local featureDefaults = QuestTogetherApart.db.profile
local featureWrites, featureSetOption = 0, QuestTogetherApart.SetOption
QuestTogetherApart.SetOption = function(self, key, value)
	featureWrites = featureWrites + 1
	return featureSetOption(self, key, value)
end
QuestTogetherApart:RefreshOptionsWindow()
for key, control in pairs(featureControls) do
	featureCount = featureCount + 1
	assert(type(QuestTogetherApart:GetOption(key)) == "boolean")
	assert(control:GetChecked() == QuestTogetherApart:GetOption(key), key .. " must display its saved value on first show")
end
assert(featureCount == 8)
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(featureDefaults)
for key in pairs(featureControls) do QuestTogetherApart.db.profile[key] = not featureDefaults[key] end
QuestTogetherApart:RefreshOptionsWindow()
for key, control in pairs(featureControls) do
	assert(control:GetChecked() == QuestTogetherApart:GetOption(key), key .. " must refresh both true and false values")
end
QuestTogetherApart.db.profile = featureDefaults
QuestTogetherApart:RefreshOptionsWindow()
for key, control in pairs(featureControls) do
	assert(control:GetChecked() == QuestTogetherApart:GetOption(key), key .. " must follow profile replacement")
end
assert(featureWrites == 0, "displaying feature settings must never write options or apply a preset")
QuestTogetherApart.SetOption = featureSetOption
local reloadRequired = QuestTogetherApart.dataBrokerReloadRequired
QuestTogetherApart.dataBrokerReloadRequired = false
QuestTogetherApart:RefreshDataBrokerWindow()
assert(not broker.reload:IsShown(), "reload action must stay hidden unless a registered broker needs it")
QuestTogetherApart.dataBrokerReloadRequired = true
QuestTogetherApart:RefreshDataBrokerWindow()
assert(broker.reload:IsShown())
QuestTogetherApart.dataBrokerReloadRequired = reloadRequired
QuestTogetherApart:RefreshDataBrokerWindow()
print("Organized feature settings reflect defaults and custom profiles without changing settings")
-- The native adapter must not treat disabled-addon SavedVariables as a theme.
local savedAddons, savedDB = C_AddOns, DialogueUI_DB
local loaded = false
C_AddOns = { IsAddOnLoaded = function(name) assert(name == "DialogueUI"); return loaded end }
DialogueUI_DB = { Theme = 2 }
local readTheme = QuestTogetherApart.NativeAdapters.ui.GetDialogueUITheme
assert(readTheme() == nil)
loaded = true
assert(readTheme() == 2)
DialogueUI_DB.Theme = 1; assert(readTheme() == 1)
DialogueUI_DB.FrameSize = 3
local _, parchmentScale = readTheme()
assert(math.abs(parchmentScale - 546.13 / 1024 * 1.25) < 0.00001)
DialogueUI_DB.MobileDeviceMode = true
_, parchmentScale = readTheme()
assert(math.abs(parchmentScale - 546.13 / 1024 * 1.4) < 0.00001)
DialogueUI_DB.FrameSize, DialogueUI_DB.MobileDeviceMode = nil, nil
DialogueUI_DB.Theme = 9; assert(readTheme() == nil)
DialogueUI_DB = nil; assert(readTheme() == nil)
DialogueUI_DB = setmetatable({}, { __index = function() error("unreadable settings") end })
assert(readTheme() == nil)
C_AddOns.IsAddOnLoaded = function() error("unavailable addon status") end
assert(readTheme() == nil)
C_AddOns, DialogueUI_DB = savedAddons, savedDB
local theme = assert(appearance.themeDropdown)
assert(home.lightMode == nil, "the old Light mode checkbox must not remain beside the dropdown")
assert(theme.template == "SettingsDropdownWithButtonsTemplate" and theme.title.text == "Theme")
assert(theme.Dropdown.menuAnchor[1] == "TOPRIGHT" and theme.Dropdown.menuAnchor[3] == "BOTTOMRIGHT")
assert(#theme.Dropdown.menu == 3 and theme.Dropdown.menu[1].text == "QT Dark" and theme.Dropdown.menu[2].text == "QT Light")
local noticeCount, showNotice = 0, QuestTogetherApart.ShowDialogueUIThemeNotice
QuestTogetherApart.ShowDialogueUIThemeNotice = function() noticeCount = noticeCount + 1 end
theme.Dropdown.menu[3].func()
assert(noticeCount == 1 and QuestTogetherApart:GetWindowThemeChoice() == "qt_dark")
assert(theme.Dropdown.text == "QT Dark" and not appearance.dialogueUIHint:IsShown())
QuestTogetherApart.ShowDialogueUIThemeNotice = showNotice
local themesRefreshed, refreshThemes = 0, QuestTogetherApart.RefreshWindowThemes
QuestTogetherApart.RefreshWindowThemes = function() themesRefreshed = themesRefreshed + 1 end
assert(QuestTogetherApart:SetOption("lightMode", "true") == false, "theme preference requires a boolean")
assert(QuestTogetherApart:GetOption("lightMode") == false and themesRefreshed == 0,
	"invalid theme values must not change the preference or refresh windows")
local themeWrites, setOptions = 0, QuestTogetherApart.SetOptions
QuestTogetherApart.SetOptions = function(self, values, key)
	if values.lightMode ~= nil then themeWrites = themeWrites + 1 end
	return setOptions(self, values, key)
end
theme.Dropdown.menu[2].func()
assert(QuestTogetherApart:GetOption("lightMode") == true and theme.Dropdown.text == "QT Light")
assert(theme.Dropdown.menu[2].selected() and theme.IncrementButton:IsEnabled())
assert(themeWrites == 1 and themesRefreshed > 0)
local firstRefreshes = themesRefreshed
theme.DecrementButton.scripts.OnClick()
assert(QuestTogetherApart:GetOption("lightMode") == false and theme.Dropdown.text == "QT Dark")
assert(theme.Dropdown.menu[1].selected() and not theme.DecrementButton:IsEnabled())
assert(themeWrites == 2 and themesRefreshed > firstRefreshes, "each selection must save once and apply theme effects")
QuestTogetherApart.RefreshWindowThemes = refreshThemes
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.db.profile.lightMode = true
local writesBeforeRefresh = themeWrites
QuestTogetherApart.accessibilityFrame.scripts.OnShow()
assert(theme.Dropdown.text == "QT Light" and theme.Dropdown.menu[2].selected())
assert(themeWrites == writesBeforeRefresh, "profile refresh must not write the theme selection back")
QuestTogetherApart.SetOptions = setOptions
local wasEnabled = QuestTogetherApart.isEnabled
QuestTogetherApart.isEnabled = not wasEnabled
QuestTogetherApart.optionsFrame.scripts.OnUpdate(QuestTogetherApart.optionsFrame, 1)
assert(home.statusText.text:find("QuestTogether: " .. (QuestTogetherApart.isEnabled and "Enabled" or "Disabled"), 1, true))
QuestTogetherApart.isEnabled = wasEnabled
print("Home runtime status and native Theme dropdown/profile effects passed")

local brokerChoices = {
	{ "pql", "Party Quest Log" }, { "menu", "Menu" },
	{ "partners", "Looking for Questing Partners" }, { "settings", "Settings" }, { "none", "None" },
}
assert(QuestTogetherApart.dataBrokerCategory.name == "Data Broker" and not launchers.showDataBrokerLauncher)
assert(broker.description.text:find("LibDataBroker", 1, true))
assert(broker.brokerLeftClickDropdown.Dropdown.text == "Party Quest Log")
assert(broker.brokerRightClickDropdown.Dropdown.text == "Menu")
local brokerWrites, brokerSetOption = { brokerLeftClick = 0, brokerRightClick = 0 }, QuestTogetherApart.SetOption
QuestTogetherApart.SetOption = function(self, key, value)
	if brokerWrites[key] then brokerWrites[key] = brokerWrites[key] + 1 end
	return brokerSetOption(self, key, value)
end
for _, key in ipairs({ "brokerLeftClick", "brokerRightClick" }) do
	local control = assert(broker[key .. "Dropdown"])
	assert(control.template == "SettingsDropdownWithButtonsTemplate")
	assert(control.Dropdown:IsEnabled(), "broker clicks can be configured without an installed broker display")
	assert(control.Dropdown.menuAnchor[1] == "TOPRIGHT" and control.Dropdown.menuAnchor[3] == "BOTTOMRIGHT")
	assert(control.Dropdown.scripts.OnEnter and control.IncrementButton.scripts.OnEnter
		and control.DecrementButton.scripts.OnEnter)
	assert(#control.Dropdown.menu == #brokerChoices)
	for index, choice in ipairs(brokerChoices) do
		local writes = brokerWrites[key]
		assert(control.Dropdown.menu[index].text == choice[2])
		control.Dropdown.menu[index].func()
		assert(QuestTogetherApart:GetOption(key) == choice[1] and control.Dropdown.text == choice[2])
		assert(control.Dropdown.menu[index].selected() and brokerWrites[key] == writes + 1,
			"a broker action selection must save once and refresh the native control")
	end
end
local brokerProfile = QuestTogetherApart.db.profile
local leftWrites, rightWrites = brokerWrites.brokerLeftClick, brokerWrites.brokerRightClick
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.db.profile.brokerLeftClick = "settings"
QuestTogetherApart.db.profile.brokerRightClick = "partners"
QuestTogetherApart.dataBrokerFrame.scripts.OnShow()
assert(broker.brokerLeftClickDropdown.Dropdown.text == "Settings"
	and broker.brokerRightClickDropdown.Dropdown.text == "Looking for Questing Partners")
assert(broker.brokerLeftClickDropdown.Dropdown.menu[4].selected()
	and broker.brokerRightClickDropdown.Dropdown.menu[3].selected())
assert(brokerWrites.brokerLeftClick == leftWrites and brokerWrites.brokerRightClick == rightWrites,
	"profile refresh must not persist broker click selections")
QuestTogetherApart.SetOption = brokerSetOption
QuestTogetherApart.db.profile = brokerProfile
QuestTogetherApart:RefreshDataBrokerWindow()
assert(broker.brokerLeftClickDropdown.Dropdown.text == "None" and broker.brokerRightClickDropdown.Dropdown.text == "None")
print("Optional Data Broker native click settings and profile refresh passed")

local tracker = QuestTogetherApart.questTrackerModeDropdown
assert(tracker)
assert(QuestTogetherApart:GetQuestTrackerMode() == "hover")
QuestTogetherApart:RefreshTrackerSettingsWindow()
assert(tracker.Dropdown.text == "Hovered Quest")
assert(#tracker.Dropdown.menu == 4)
tracker.Dropdown.menu[1].func()
assert(QuestTogetherApart:GetQuestTrackerMode() == "hidden")
QuestTogetherApart:RefreshTrackerSettingsWindow()
assert(tracker.Dropdown.text == "Hidden")
assert(QuestTogetherApart:ValidateSetting("questTrackerMode", "invalid") == nil)
for _, mode in ipairs({ "hidden", "focus", "hover", "both" }) do
	QuestTogetherApart.db.profile.questTrackerMode = mode
	QuestTogetherApart:NormalizeSettingsProfile()
	assert(QuestTogetherApart:GetQuestTrackerMode() == mode, "saved display choices must survive normalization")
end
for _, value in ipairs({ false, "invalid" }) do
	QuestTogetherApart.db.profile.questTrackerMode = value or nil
	assert(QuestTogetherApart:GetQuestTrackerMode() == "hover", "missing or invalid modes fall back to hover")
	QuestTogetherApart:NormalizeSettingsProfile()
	assert(QuestTogetherApart:GetQuestTrackerMode() == "hover")
end
QuestTogetherApart.db.profile.showQuestFocusWindow = false
QuestTogetherApart.db.profile.questTrackerMode = "both"
QuestTogetherApart:NormalizeSettingsProfile()
assert(QuestTogetherApart:GetQuestTrackerMode() == "hidden")
assert(QuestTogetherApart.db.profile.showQuestFocusWindow == nil)
QuestTogetherApart:SetOption("questTrackerMode", "hover")
QuestTogetherApart:NormalizeSettingsProfile()
assert(QuestTogetherApart:GetQuestTrackerMode() == "hover")
QuestTogetherApart:SetOption("questTrackerMode", "both")
print("Party Objective Tracker display choices, invalid values and checkbox migration passed")

local hideSolo = assert(QuestTogetherApart.trackerSettingsControls.questTrackerHideSolo)
QuestTogetherApart:RefreshTrackerSettingsWindow()
assert(hideSolo:GetChecked() == true, "new profiles hide POT while solo")
hideSolo:SetChecked(false)
hideSolo.scripts.OnClick(hideSolo)
assert(QuestTogetherApart:GetOption("questTrackerHideSolo") == false)
QuestTogetherApart:SetOption("questTrackerHideSolo", true)
QuestTogetherApart:RefreshTrackerSettingsWindow()
assert(hideSolo:GetChecked() == true, "settings reflects changes from Edit Mode")
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.db.profile.questTrackerHideSolo = false
QuestTogetherApart.trackerSettingsFrame.scripts.OnShow()
assert(hideSolo:GetChecked() == false, "checkbox follows the active profile")
print("Party Objective Tracker solo visibility uses the shared setting and refreshes across profiles")

assert(QuestTogetherApart.trackerSettingsControls.questTrackerHideBlizzardTooltip == nil)
assert(QuestTogetherApart.questTrackerTooltipPlacementDropdown == nil)
QuestTogetherApart.db.profile.questTrackerHideBlizzardTooltip = false
QuestTogetherApart.db.profile.questTrackerTooltipPlacement = "side"
QuestTogetherApart:NormalizeSettingsProfile()
assert(QuestTogetherApart.db.profile.questTrackerHideBlizzardTooltip == nil)
assert(QuestTogetherApart.db.profile.questTrackerTooltipPlacement == nil)
print("Retired Party Objective Tracker tooltip options are removed at the profile boundary")

local audio = assert(QuestTogetherApart.audioControls)
assert(QuestTogetherApart.audioCategory and #audio.rows == 9)
local audioWasEnabled = QuestTogetherApart.isEnabled
QuestTogetherApart.isEnabled = true
local supportsAudioVolume, previewAudioCue = QuestTogetherApart.SupportsAudioVolume, QuestTogetherApart.PreviewAudioCue
QuestTogetherApart.SupportsAudioVolume = function() return true end
local previewed
QuestTogetherApart.PreviewAudioCue = function(_, key) previewed = key end
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.audioFrame.scripts.OnShow()
assert(audio.master:GetChecked() and not audio.muteCombat:GetChecked())
assert(audio.volume.Slider.value == 50 and audio.volume.RightText.text == "50%")
assert(audio.interval.Slider.value == 0.75 and audio.interval.RightText.text == "0.75 sec")
for _, row in ipairs(audio.rows) do
	assert(row.enabled:GetChecked() == true)
	assert(row.preview:IsEnabled() and row.volume.Slider:IsEnabled() and row.sound.Dropdown:IsEnabled(),
		"disabled events remain configurable and can be previewed")
	assert(#row.sound.Dropdown.menu == #QuestTogetherApart:GetAudioSoundOptions())
end
local row = audio.rows[#audio.rows]
row.enabled:SetChecked(false)
row.enabled.scripts.OnClick(row.enabled)
row.volume.Slider:SetValue(35)
assert(QuestTogetherApart:GetAudioVolume(row.cue.volumeKey) == 35)
row.sound.Dropdown.menu[2].func()
assert(QuestTogetherApart:GetAudioSound(row.cue.key) == QuestTogetherApart:GetAudioSoundOptions()[2].value)
row.preview.scripts.OnClick()
assert(previewed == row.cue.key)
QuestTogetherApart.isEnabled = false
QuestTogetherApart:RefreshOptionsWindow()
assert(not row.preview:IsEnabled(), "disabling QuestTogether disables Audio previews")
QuestTogetherApart.isEnabled = true
QuestTogetherApart:RefreshOptionsWindow()
assert(row.preview:IsEnabled(), "enabling QuestTogether restores Audio previews")
audio.master:SetChecked(false)
audio.master.scripts.OnClick(audio.master)
assert(not row.preview:IsEnabled() and row.volume.Slider:IsEnabled())
audio.master:SetChecked(true)
audio.master.scripts.OnClick(audio.master)
audio.interval.Forward.scripts.OnClick()
assert(QuestTogetherApart:GetOption("audioInterval") == 1 and audio.interval.RightText.text == "1.00 sec")
audio.volume.Slider:SetValue(65)
QuestTogetherApart.SupportsAudioVolume = function() return false end
QuestTogetherApart:RefreshAudioWindow()
assert(audio.unavailable:IsShown() and not audio.volume.Slider:IsEnabled()
	and not audio.volume.Back:IsEnabled() and not audio.volume.Forward:IsEnabled())
assert(not row.volume.Slider:IsEnabled() and not row.preview:IsEnabled(), "unavailable playback disables preview and volume controls")
audio.volume.Slider:SetValue(25)
assert(QuestTogetherApart:GetAudioVolume("audioVolume") == 65, "unavailable volume controls cannot persist changes")
QuestTogetherApart.SupportsAudioVolume = function() return true end
QuestTogetherApart:RefreshAudioWindow()
assert(audio.volume.Slider.value == 65 and not audio.unavailable:IsShown())
QuestTogetherApart:SetOption("windowScale", 120)
audio.reset.scripts.OnClick()
assert(QuestTogetherApart:GetOption("windowScale") == 120, "audio reset leaves other settings alone")
assert(audio.volume.Slider.value == 50 and audio.interval.Slider.value == 0.75)
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
QuestTogetherApart.db.profile.audioEnabled = false
QuestTogetherApart.db.profile.audioVolume = 80
QuestTogetherApart.db.profile[row.cue.volumeKey] = 45
QuestTogetherApart.audioFrame.scripts.OnShow()
assert(not audio.master:GetChecked() and audio.volume.Slider.value == 80 and row.volume.Slider.value == 45)
assert(not row.preview:IsEnabled(), "audio controls follow the active profile")
assert(audio.content:GetHeight() > audio.scroll:GetHeight(), "all cue controls remain in scrollable settings content")
QuestTogetherApart.SupportsAudioVolume, QuestTogetherApart.PreviewAudioCue = supportsAudioVolume, previewAudioCue
QuestTogetherApart.isEnabled = audioWasEnabled
print("Audio settings use native controls, respect volume support and master previews, and preserve unrelated preferences")

-- Exercise actual owned preview constructors and their refresh path. No native
-- nameplate templates, live unit frames, or shared client tables are involved.
local originalCVar, originalRegional, originalLevel = QuestTogetherApart.API.GetCVar,
	QuestTogetherApart.API.RegionalUniqueNamesEnabled, QuestTogetherApart.API.UnitLevel
local previewProfile = QuestTogetherApart.db.profile
QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
local foreverPreview, previewCVarReads = true, 0
local thinStyle = Enum and Enum.NamePlateStyle and Enum.NamePlateStyle.Thin or 1
local modernStyle = Enum and Enum.NamePlateStyle and Enum.NamePlateStyle.Modern or 0
local previewCVars = {
	nameplateStyle = thinStyle,
	nameplateSize = 2,
	nameplateInfoDisplay = 3,
	nameplateShowOnlyNameForFriendlyPlayerUnits = 0,
}
QuestTogetherApart.API.GetCVar = function(key)
	previewCVarReads = previewCVarReads + 1
	if previewCVars[key] ~= nil then return tostring(previewCVars[key]) end
	return originalCVar and originalCVar(key)
end
QuestTogetherApart.API.RegionalUniqueNamesEnabled = function() return foreverPreview end
QuestTogetherApart.API.UnitLevel = function(unit) assert(unit == "player"); return 31 end
local playerPreview, questPreview = QuestTogetherApart.playerPlateControls, QuestTogetherApart.questPlateControls
local playerSettings, questSettings = QuestTogetherApart.playerPlatesFrame, QuestTogetherApart.questPlatesFrame
assert(playerPreview and questPreview and playerSettings and questSettings)
local namesOnlyNotice = assert(playerPreview.namesOnlyNotice)
assert(not questPreview.namesOnlyNotice, "the names-only explanation belongs only on Player Plates")
local function RefreshPlatePreviews()
	QuestTogetherApart:RefreshQuestPlatesWindow(false)
	QuestTogetherApart:RefreshQuestPlatesWindow(true)
end
local function LatestPoint(region)
	assert(region.points and #region.points > 0, "preview region must have an anchor")
	return region.points[#region.points]
end
local function SamePoint(first, second)
	for index = 1, 5 do assert(first[index] == second[index], "left and prefix must share the same name-only anchor") end
end
local function AssertCenteredAboveHealth(controls)
	local unit, name = controls.previewUnitFrame, controls.previewUnitFrame.name
	assert(name:GetJustifyH() == "CENTER", "Forever names above the bar must be centered")
	assert(name:GetWidth() <= unit.HealthBarsContainer:GetWidth(),
		"the name region must not extend over the level badge")
	local point = LatestPoint(name)
	assert(point[2] == unit.HealthBarsContainer, "name anchoring must not include the level badge")
	assert((point[1] == "BOTTOM" and point[3] == "TOP")
		or (point[1] == "BOTTOMLEFT" and point[3] == "TOPLEFT"))
	assert(point[4] == 0)
end
for _, frame in ipairs({ playerSettings, questSettings }) do
	frame:Show()
	assert(frame.scripts.OnShow and frame.scripts.OnHide and frame.scripts.OnEvent)
	frame.scripts.OnShow(frame)
	assert(frame.events and frame.events.CVAR_UPDATE, "visible preview pages must react to native nameplate settings")
end
assert(not namesOnlyNotice:IsShown(), "the note must stay hidden while friendly health bars are enabled")
local normalContentHeight = playerPreview.content:GetHeight()
local normalTooltipY = LatestPoint(playerPreview.playerTooltipHeader)[5]
for _, controls in ipairs({ playerPreview, questPreview }) do
	local unit = controls.previewUnitFrame
	local badge = assert(unit.PlayerLevelDiffFrame, "both Forever previews need the native level badge")
	assert(controls.previewIconFrame.parent == unit
		and controls.previewIconFrame:GetEffectiveScale() == unit:GetEffectiveScale(),
		"the preview logo and native artwork must share one uniform scale")
	AssertCenteredAboveHealth(controls)
	assert(unit.healthBar:IsVisible() and badge:IsVisible() and unit.name:IsVisible())
	assert(badge.playerLevelDiffIcon.atlas == "ui-hud-nameplates-levelindicator")
	assert(tostring(badge.playerLevelDiffText.text) == "31", "badge must show the guarded sample player level")
	assert(badge.playerLevelDiffText.fontObject == "SystemFont_NamePlateLevel")
	assert(unit.name.fontObject == "SystemFont_NamePlate_Outlined")
	assert(#badge.points == 2)
	for index, anchor in ipairs({ { "TOPLEFT", "TOPRIGHT", 3 }, { "BOTTOMLEFT", "BOTTOMRIGHT", -2 } }) do
		local point = badge.points[index]
		assert(point[1] == anchor[1] and point[2] == unit.healthBar and point[3] == anchor[2])
		assert(point[4] == 5 and point[5] == anchor[3], "badge should use native health-bar offsets")
	end
end
QuestTogetherApart.API.UnitLevel = function() return 35 end
for _, frame in ipairs({ playerSettings, questSettings }) do
	assert(frame.events.PLAYER_LEVEL_UP, "visible previews must refresh their level sample")
	frame.scripts.OnEvent(frame, "PLAYER_LEVEL_UP", 35)
end
for _, controls in ipairs({ playerPreview, questPreview }) do
	assert(tostring(controls.previewUnitFrame.PlayerLevelDiffFrame.playerLevelDiffText.text) == "35")
end
QuestTogetherApart.API.UnitLevel = function() return nil end
RefreshPlatePreviews()
for _, controls in ipairs({ playerPreview, questPreview }) do
	local levelText = controls.previewUnitFrame.PlayerLevelDiffFrame.playerLevelDiffText.text
	assert(tonumber(levelText) and tonumber(levelText) > 0, "unavailable native levels need a readable preview sample")
end
QuestTogetherApart.API.UnitLevel = function() return 31 end
QuestTogetherApart.db.profile.nameplatePlayerIconStyle = "right"
QuestTogetherApart.db.profile.nameplateQuestIconStyle = "right"
RefreshPlatePreviews()
for _, controls in ipairs({ playerPreview, questPreview }) do
	assert(LatestPoint(controls.previewIconFrame)[2] == controls.previewUnitFrame.PlayerLevelDiffFrame,
		"normal right-position icons must clear the level badge")
end

previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 1
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateShowOnlyNameForFriendlyPlayerUnits", "1")
questSettings.scripts.OnEvent(questSettings, "CVAR_UPDATE", "nameplateShowOnlyNameForFriendlyPlayerUnits", "1")
local playerUnit, questUnit = playerPreview.previewUnitFrame, questPreview.previewUnitFrame
assert(playerUnit.showOnlyName == true and not playerUnit.healthBar:IsVisible()
	and not playerUnit.PlayerLevelDiffFrame:IsVisible() and playerUnit.name:IsVisible())
assert(not playerUnit.questPreviewHealthText:IsVisible(), "name-only mode must hide health values too")
assert(questUnit.showOnlyName ~= true and questUnit.healthBar:IsVisible()
	and questUnit.PlayerLevelDiffFrame:IsVisible(), "friendly-player name-only settings must not alter quest mobs")
assert(namesOnlyNotice:IsVisible() and playerPreview.content:GetHeight() > normalContentHeight,
	"names-only mode must reveal its explanation and extend the scrollable content")
assert(LatestPoint(playerPreview.playerTooltipHeader)[5] < normalTooltipY)
local noteHeight, contentHeight = namesOnlyNotice:GetHeight(), playerPreview.content:GetHeight()
local bodyHeight = namesOnlyNotice.body:GetStringHeight()
namesOnlyNotice.body.GetStringHeight = function() return bodyHeight + 48 end
QuestTogetherApart:RefreshQuestPlatesWindow(true)
assert(namesOnlyNotice:GetHeight() == noteHeight + 48 and playerPreview.content:GetHeight() == contentHeight + 48,
	"wrapped translations must grow the note and move following controls out of the way")
namesOnlyNotice.body.GetStringHeight = nil
local savedOpenNameplates, opens = QuestTogetherApart.API.OpenNativeFriendlyNameplateSettings, 0
QuestTogetherApart.API.OpenNativeFriendlyNameplateSettings = function() opens = opens + 1; return true end
namesOnlyNotice.settingsButton.scripts.OnClick()
assert(opens == 1 and previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits == 1,
	"the note's button opens native settings without changing the player's names-only choice")
local nameOnlyLeft
for _, style in ipairs({ "left", "right", "top", "prefix" }) do
	QuestTogetherApart.db.profile.nameplatePlayerIconStyle = style
	QuestTogetherApart:RefreshQuestPlatesWindow(true)
	local point = LatestPoint(playerPreview.previewIconFrame)
	assert(point[2] == playerUnit.name, "every name-only position must use the same live name-layout path")
	assert(point[1] == (style == "right" and "LEFT" or style == "top" and "BOTTOM" or "RIGHT"))
	assert(QuestTogetherApart:GetNameplatePlayerIconStyle() == style, "preview refresh must preserve the chosen setting")
	if style == "left" then nameOnlyLeft = point elseif style == "prefix" then SamePoint(nameOnlyLeft, point) end
end
previewCVars.nameplateStyle = modernStyle
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateStyle", tostring(modernStyle))
assert(playerUnit.name:GetJustifyH() == "CENTER" and not playerUnit.healthBar:IsVisible())
previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 0
local prepareHide = QuestTogetherApart.PrepareGamepadControlHide
QuestTogetherApart.PrepareGamepadControlHide = function(_, control, fallback)
	assert(control == namesOnlyNotice and fallback == playerPreview.nameplatePlayerIconEnabled)
	return false
end
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateShowOnlyNameForFriendlyPlayerUnits", "0")
assert(namesOnlyNotice:IsShown(), "a selected controller control must not disappear before safe focus handoff")
QuestTogetherApart.PrepareGamepadControlHide = prepareHide
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateShowOnlyNameForFriendlyPlayerUnits", "0")
assert(not namesOnlyNotice:IsShown() and playerPreview.content:GetHeight() == normalContentHeight
	and LatestPoint(playerPreview.playerTooltipHeader)[5] == normalTooltipY,
	"disabling names-only must remove the note and restore the compact layout")
namesOnlyNotice.settingsButton.scripts.OnClick()
assert(opens == 1, "a hidden settings link must not dispatch a stale click")
QuestTogetherApart.API.OpenNativeFriendlyNameplateSettings = savedOpenNameplates
assert(playerUnit.healthBar:IsVisible() and playerUnit.PlayerLevelDiffFrame:IsVisible())
assert(playerUnit.name:GetJustifyH() == "LEFT", "Modern keeps Blizzard's normal inside-bar name layout")
previewCVars.nameplateInfoDisplay = 0
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateInfoDisplay", "0")
local nameWithoutHealthText = playerUnit.name:GetWidth()
assert(not playerUnit.questPreviewHealthText:IsVisible())
previewCVars.nameplateInfoDisplay = 3
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateInfoDisplay", "3")
assert(playerUnit.questPreviewHealthText:IsVisible() and playerUnit.name:GetWidth() < nameWithoutHealthText,
	"inside-bar names reserve space only for visible native health text")
assert(playerUnit.questPreviewHealthText.fontObject == "SystemFont_NamePlate_Outlined")
QuestTogetherApart.db.profile.nameplatePlayerIconStyle = "right"
QuestTogetherApart:RefreshQuestPlatesWindow(true)
assert(LatestPoint(playerPreview.previewIconFrame)[2] == playerUnit.PlayerLevelDiffFrame)

-- Older saved styles can still select Classic even though Forever's current
-- style selector omits it. Its fixed border and bar offsets must also retire.
previewCVars.nameplateStyle = Enum and Enum.NamePlateStyle and Enum.NamePlateStyle.Classic or 6
RefreshPlatePreviews()
for _, controls in ipairs({ playerPreview, questPreview }) do
	local unit = controls.previewUnitFrame
	AssertCenteredAboveHealth(controls)
	assert(unit.questPreviewHealthBackground.texture == "Interface\\Tooltips\\Nameplate-Border")
	assert(unit.questPreviewHealthBackground.texCoord[3] == 0.5
		and unit.questPreviewHealthBackground.texCoord[4] == 1)
	assert(unit.questPreviewHealthBackground.drawLayer == "ARTWORK")
	assert(unit.questPreviewBaseFillTexture.texture == "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
	assert(unit.questPreviewClassicLevel:IsVisible() and not unit.questPreviewDeselectedOverlay:IsVisible())
	assert(not unit.healthBar.allPoints and #unit.healthBar.points == 2)
	assert(unit.healthBar.points[1][4] == 3.5 and unit.healthBar.points[2][4] == -20.75,
		"Classic preview health must fit its fixed native border")
end
previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 1
RefreshPlatePreviews()
assert(playerUnit.name:IsVisible() and not playerUnit.questPreviewHealthBackground:IsVisible()
	and not playerUnit.questPreviewBaseFillTexture:IsVisible() and not playerUnit.questPreviewClassicLevel:IsVisible()
	and not playerUnit.PlayerLevelDiffFrame:IsVisible(), "names-only must hide every Classic health decoration")
assert(questUnit.questPreviewHealthBackground:IsVisible() and questUnit.questPreviewClassicLevel:IsVisible()
	and questUnit.PlayerLevelDiffFrame:IsVisible(), "names-only must leave Classic quest preview artwork alone")
previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 0
previewCVars.nameplateStyle = thinStyle
RefreshPlatePreviews()
for _, controls in ipairs({ playerPreview, questPreview }) do
	local unit = controls.previewUnitFrame
	AssertCenteredAboveHealth(controls)
	assert(unit.questPreviewHealthBackground.atlas == "UI-HUD-CoolDownManager-Bar-BG"
		and unit.questPreviewHealthBackground.texCoord[3] == 0
		and unit.questPreviewHealthBackground.drawLayer == "BACKGROUND")
	assert(unit.questPreviewBaseFillTexture.atlas == (QuestTogetherApart.NAMEPLATE_HEALTH_FILL_ATLAS or "UI-HUD-CoolDownManager-Bar"))
	assert(not unit.questPreviewClassicLevel:IsVisible() and unit.questPreviewDeselectedOverlay:IsVisible())
	assert(unit.healthBar.allPoints == unit.HealthBarsContainer and #unit.healthBar.points == 0,
		"returning from Classic must clear its health-bar offsets")
end
local readsBeforeUnrelated = previewCVarReads
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "Sound_EnableAllSound", "0")
assert(previewCVarReads == readsBeforeUnrelated, "unrelated CVar notifications must not rebuild the preview")

playerSettings.scripts.OnHide(playerSettings)
playerSettings:Hide()
assert(not playerSettings.events.CVAR_UPDATE and not playerSettings.events.PLAYER_LEVEL_UP,
	"hidden preview pages must stop listening to native updates")
previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 1
local readsBeforeHidden = previewCVarReads
playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateShowOnlyNameForFriendlyPlayerUnits", "1")
playerSettings.scripts.OnEvent(playerSettings, "PLAYER_LEVEL_UP", 36)
assert(previewCVarReads == readsBeforeHidden and playerUnit.showOnlyName ~= true,
	"late notifications after hiding must not update retired previews")
playerSettings:Show()
playerSettings.scripts.OnShow(playerSettings)
assert(playerSettings.events.CVAR_UPDATE and playerUnit.showOnlyName
	and not playerUnit.healthBar:IsVisible(), "reopening must read the current native setting")
assert(namesOnlyNotice:IsShown(), "reopening Player Plates must restore the note for changes made in Blizzard settings")
previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 0
previewCVars.nameplateStyle = thinStyle
foreverPreview = false
do
	-- Audited Retail 12.1.5 (70783), client-source commit 297d7aaaa736:
	-- NamePlateConstants, Driver:GetNamePlateScale/UpdateNamePlateOptions, and
	-- UnitFrame:ApplyFrameOptions/UpdateAnchors. These checks exercise the owned
	-- preview constructor; they never run native nameplate mixins on fake units.
	local scales = { { 0.75, 0.8 }, { 1, 1 }, { 1.25, 1.25 }, { 1.4, 1.4 }, { 1.6, 1.6 } }
	local function Near(actual, expected, context)
		assert(math.abs(actual - expected) < 0.00001, context .. ": expected " .. expected .. ", got " .. actual)
	end
	local function HasAnchor(region, point, relative, relativePoint, x, y)
		for _, anchor in ipairs(region.points or {}) do
			if anchor[1] == point and anchor[2] == relative and anchor[3] == relativePoint
				and math.abs(anchor[4] - x) < 0.00001 and math.abs(anchor[5] - y) < 0.00001 then return true end
		end
		return false
	end
	local savedClassColor = QuestTogetherApart.API.GetPlayerNameplatePreviewClassColor
	QuestTogetherApart.API.GetPlayerNameplatePreviewClassColor = function() return 0.25, 0.5, 0.75 end
	previewCVars.nameplateShowFriendlyClassColor = 0
	previewCVars.nameplateUseClassColorForFriendlyPlayerUnitNames = 0
	QuestTogetherApart.db.profile.nameplatePlayerIconStyle = "right"
	QuestTogetherApart.db.profile.nameplateQuestIconStyle = "right"
	-- Include a final Modern pass so stale Classic artwork is exercised too.
	for _, style in ipairs({ 0, 1, 2, 3, 4, 5, 6, 0 }) do
		local classic, inside, large = style == 6, style == 0 or style == 2, style == 0 or style == 2 or style == 3
		previewCVars.nameplateStyle = style
		for size, scale in ipairs(scales) do
			local horizontal, vertical = classic and size == 1 and 0.8 or scale[1], scale[2]
			previewCVars.nameplateSize, previewCVars.nameplateInfoDisplay = size, 0
			RefreshPlatePreviews()
			for _, controls in ipairs({ playerPreview, questPreview }) do
				local unit = controls.previewUnitFrame
				local label = "Retail style " .. style .. ", size " .. size
				Near(unit.HealthBarsContainer:GetWidth(), ((classic and 152 or 230) - 24) * horizontal, label .. " bar width")
				Near(unit.HealthBarsContainer:GetHeight(), (large and 20 or 10) * vertical, label .. " bar height")
				Near(unit.name.fontHeight, (classic and 10 or 12) * vertical, label .. " name font size")
				Near(unit.questPreviewHealthText.fontHeight, (classic and 10 or 12) * vertical, label .. " health font size")
				assert(unit.name.wordWrap == false and unit.questPreviewHealthText.wordWrap == false,
					label .. " constrained native text rows must remain single-line")
				assert(unit.name.fontObject == (inside and "SystemFont_NamePlate_Outlined" or "SystemFont_NamePlate"),
					label .. " must use Retail's name font, with outlines only inside bars")
				assert(unit.questPreviewHealthText.fontObject == ((inside or classic) and "SystemFont_NamePlate_Outlined" or "SystemFont_NamePlate"),
					label .. " must use the health-text font for its own row")
				assert(unit.name:GetJustifyH() == (classic and "CENTER" or "LEFT"), label .. " name justification")
				assert(HasAnchor(unit.name, inside and "LEFT" or classic and "BOTTOM" or "BOTTOMLEFT",
					unit.HealthBarsContainer, inside and "LEFT" or classic and "TOP" or "TOPLEFT",
					classic and 0 or 4, inside and 0 or (classic and 4 or 2) * vertical), label .. " name anchor")
				assert(HasAnchor(unit.questPreviewHealthText, (inside or classic) and "RIGHT" or "BOTTOMRIGHT",
					unit.healthBar, (inside or classic) and "RIGHT" or "TOPRIGHT", -4, classic and -0.5 or inside and 0 or 2),
					label .. " health text must match the native inside/above row")
				assert(unit.healthBar:IsVisible() and not unit.PlayerLevelDiffFrame:IsVisible(),
					label .. " same-level samples must not inherit Forever's external level badge")
				assert(unit.questPreviewClassicLevel:IsVisible() == classic, label .. " inline level is Classic-only")
				if classic then
					assert(unit.questPreviewHealthBackground.texture == "Interface\\Tooltips\\Nameplate-Border")
					assert(unit.questPreviewHealthBackground.texCoord[3] == 0.5 and unit.questPreviewHealthBackground.texCoord[4] == 1)
					Near(unit.questPreviewHealthBackground:GetWidth(), 128 * horizontal, label .. " Classic border width")
					Near(unit.questPreviewHealthBackground:GetHeight(), 16 * vertical, label .. " Classic border height")
					assert(unit.questPreviewBaseFillTexture.texture == "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
					assert(HasAnchor(unit.healthBar, "TOPLEFT", unit.HealthBarsContainer, "TOPLEFT", 3.5 * horizontal, 0.5 * vertical))
					assert(HasAnchor(unit.healthBar, "BOTTOMRIGHT", unit.HealthBarsContainer, "BOTTOMRIGHT", -20.75 * horizontal, 0.5 * vertical))
					assert(tostring(unit.questPreviewClassicLevel.text) == "31", label .. " inline level must use the sample player level")
					Near(unit.questPreviewClassicLevel.fontHeight, 10 * vertical, label .. " level text size")
					assert(not unit.questPreviewDeselectedOverlay:IsVisible())
				else
					assert(unit.questPreviewHealthBackground.atlas == "UI-HUD-CoolDownManager-Bar-BG")
					assert(unit.questPreviewHealthBackground.texCoord[3] == 0 and unit.questPreviewHealthBackground.drawLayer == "BACKGROUND")
					assert(unit.questPreviewBaseFillTexture.atlas == "UI-HUD-CoolDownManager-Bar")
					assert(unit.healthBar.allPoints == unit.HealthBarsContainer and #unit.healthBar.points == 0)
					assert(unit.questPreviewDeselectedOverlay:IsVisible())
				end
				assert(LatestPoint(controls.previewIconFrame)[2] == unit.healthBar,
					label .. " right-position QT icons must use the actual Retail bar")
			end
		end
		previewCVars.nameplateSize, previewCVars.nameplateInfoDisplay = 2, 0
		RefreshPlatePreviews()
		local emptyNameWidths = { playerUnit.name:GetWidth(), questUnit.name:GetWidth() }
		-- CVar indexes 1/2 map to mask bits 1/2; bit 4 is rarity only.
		for _, mask in ipairs({ 1, 2, 3, 4, 0 }) do
			previewCVars.nameplateInfoDisplay = mask
			RefreshPlatePreviews()
			for index, unit in ipairs({ playerUnit, questUnit }) do
				local text, shown = unit.questPreviewHealthText, mask > 0 and mask < 4
				assert(text:IsVisible() == shown, "Retail health display must honor only the health mask bits")
				if shown then
					assert((text.text:find("%%") ~= nil) == (mask == 1 or mask == 3), "percent must match its CVar bit")
					assert((text.text:find("241", 1, true) ~= nil) == (mask == 2 or mask == 3), "numeric value must match its CVar bit")
				end
				if shown and not classic then
					assert(unit.name:GetWidth() < emptyNameWidths[index], "shared Retail name/health rows must reserve visible text width")
				else
					Near(unit.name:GetWidth(), emptyNameWidths[index], "hidden health text or a separate Classic row must not consume name width")
				end
			end
		end
		previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 1
		RefreshPlatePreviews()
		assert(playerUnit.name:IsVisible() and playerUnit.name:GetJustifyH() == "CENTER" and namesOnlyNotice:IsVisible())
		assert(not playerUnit.healthBar:IsVisible() and not playerUnit.PlayerLevelDiffFrame:IsVisible()
			and not playerUnit.questPreviewClassicLevel:IsVisible() and not playerUnit.questPreviewHealthText:IsVisible(),
			"Retail names-only must retire all player health/level decorations")
		assert(questUnit.healthBar:IsVisible() and not questUnit.showOnlyName and questUnit.questPreviewClassicLevel:IsVisible() == classic,
			"Retail friendly names-only must not change Quest Plates")
		local left
		for _, position in ipairs({ "left", "right", "top", "prefix" }) do
			QuestTogetherApart.db.profile.nameplatePlayerIconStyle = position
			QuestTogetherApart:RefreshQuestPlatesWindow(true)
			local anchor = LatestPoint(playerPreview.previewIconFrame)
			assert(anchor[2] == playerUnit.name, "Retail names-only icon positions must use the rendered name")
			assert(anchor[1] == (position == "right" and "LEFT" or position == "top" and "BOTTOM" or "RIGHT"))
			if position == "left" then left = anchor elseif position == "prefix" then SamePoint(left, anchor) end
		end
		QuestTogetherApart.db.profile.nameplatePlayerIconStyle = "right"
		previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 0
		RefreshPlatePreviews()
		assert(not namesOnlyNotice:IsShown() and playerUnit.healthBar:IsVisible())
	end
	local function ColorMatches(actual, expected, label)
		assert(actual, label .. " color must be set")
		for index = 1, 3 do Near(actual[index], expected[index], label) end
	end
	previewCVars.nameplateStyle = thinStyle
	RefreshPlatePreviews()
	local questNameColor, questBarColor = questUnit.name.textColor, questUnit.questPreviewBaseFillTexture.vertexColor
	local classColor, friendlyColor, white = { 0.25, 0.5, 0.75 }, { 0.22, 0.80, 0.22 }, { 1, 1, 1 }
	ColorMatches(playerUnit.name.textColor, white, "ordinary Retail player name")
	ColorMatches(playerUnit.questPreviewBaseFillTexture.vertexColor, friendlyColor, "ordinary Retail friendly health")
	previewCVars.nameplateShowFriendlyClassColor = 1
	playerSettings.scripts.OnEvent(playerSettings, "CVAR_UPDATE", "nameplateShowFriendlyClassColor", "1")
	ColorMatches(playerUnit.questPreviewBaseFillTexture.vertexColor, classColor, "Retail friendly class-colored health")
	ColorMatches(playerUnit.name.textColor, white, "health coloring must not enable class-colored names")
	previewCVars.nameplateShowFriendlyClassColor = 0
	previewCVars.nameplateUseClassColorForFriendlyPlayerUnitNames = 1
	RefreshPlatePreviews()
	ColorMatches(playerUnit.name.textColor, classColor, "Retail friendly class-colored name")
	ColorMatches(playerUnit.questPreviewBaseFillTexture.vertexColor, friendlyColor, "name coloring must not enable class-colored health")
	ColorMatches(questUnit.name.textColor, questNameColor, "friendly name coloring must not alter quest mobs")
	ColorMatches(questUnit.questPreviewBaseFillTexture.vertexColor, questBarColor, "friendly health coloring must not alter quest tint")
	previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 1
	RefreshPlatePreviews()
	assert(playerUnit.name:IsVisible() and not playerUnit.healthBar:IsVisible())
	ColorMatches(playerUnit.name.textColor, classColor, "names-only must retain its chosen class color")
	QuestTogetherApart.API.GetPlayerNameplatePreviewClassColor = function() return nil end
	previewCVars.nameplateShowOnlyNameForFriendlyPlayerUnits = 0
	previewCVars.nameplateShowFriendlyClassColor = 1
	RefreshPlatePreviews()
	ColorMatches(playerUnit.name.textColor, white, "unavailable class data must restore the normal name color")
	ColorMatches(playerUnit.questPreviewBaseFillTexture.vertexColor, friendlyColor, "unavailable class data must restore friendly health")
	QuestTogetherApart.API.GetPlayerNameplatePreviewClassColor = function() return 0.25, 0.5, 0.75 end
	previewCVars.nameplateShowFriendlyClassColor = 0
	previewCVars.nameplateUseClassColorForFriendlyPlayerUnitNames = 0
	previewCVars.nameplateStyle = 5
	RefreshPlatePreviews()
	ColorMatches(playerUnit.name.textColor, friendlyColor, "Legacy restores native friendly reaction name coloring")
	ColorMatches(questUnit.name.textColor, { 1, 0, 0 }, "Legacy restores native hostile reaction name coloring")
	QuestTogetherApart.API.GetPlayerNameplatePreviewClassColor = savedClassColor
end
QuestTogetherApart.API.GetCVar, QuestTogetherApart.API.RegionalUniqueNamesEnabled, QuestTogetherApart.API.UnitLevel =
	originalCVar, originalRegional, originalLevel
QuestTogetherApart.db.profile = previewProfile
RefreshPlatePreviews()
print("Forever and Retail player/quest previews match native style, size, fonts, level artwork, health text, names-only positions and CVar lifecycle")

-- All visible settings actions need help, including utility buttons and disabled
-- controls. Native dropdown arrows and slider controls are covered separately.
local helpCount = 0
for control in pairs(tooltipRecords) do
	helpCount = helpCount + 1
	assert(control.scripts.OnEnter and control.scripts.OnLeave and control.scripts.OnHide)
end
for _, control in ipairs(regions) do
	if control.template == "MinimalCheckboxTemplate" or control.template == "UIPanelButtonTemplate"
		or control.template == "InputBoxTemplate" or control.template == "ColorSwatchTemplate" then
		assert(tooltipRecords[control], "missing settings help: " .. tostring(control.text or control.Label and control.Label.text))
	end
end
assert(helpCount > 100)
QuestTogetherApart.AttachSettingsTooltip = attachTooltip
print("Every settings action has explanatory hover help, including profile and utility controls")

-- Exhaustive real-control binding audit. Game services are replaced only in this
-- offline harness; all constructors, refreshers and validators remain real.
local auditProfile = QuestTogetherApart.db.profile
local auditSetter, auditSetters = QuestTogetherApart.SetOption, QuestTogetherApart.SetOptions
local auditWrites = {}
local auditVolume = QuestTogetherApart.SupportsAudioVolume
QuestTogetherApart.SupportsAudioVolume = function() return true end
local auditDestination = QuestTogetherApart.GetResolvedChatLogDestination
-- Native chat-window adoption has its own regression coverage; model the
-- successful destination here so this pass can check every dropdown choice.
QuestTogetherApart.GetResolvedChatLogDestination = function(self) return self.db.profile.chatLogDestination end
QuestTogetherApart.SetOption = function(self, key, value)
	local validated = self:ValidateSetting(key, value)
	assert(validated ~= nil, "invalid UI write: " .. tostring(key))
	auditWrites[#auditWrites + 1] = { key, validated }
	self.db.profile[key] = self:DeepCopy(validated)
	return true
end
QuestTogetherApart.SetOptions = function(self, values)
	for key, value in pairs(values) do self:SetOption(key, value) end
	return true
end
local checkboxes, menus, sliders = {}, {}, {}
for _, control in ipairs(regions) do
	if control.qtOptionKey then checkboxes[#checkboxes + 1] = control end
	if control.template == "SettingsDropdownWithButtonsTemplate"
		and control ~= QuestTogetherApart.profileControls.currentProfileDropdown
		and control ~= QuestTogetherApart.profileControls.copyFromProfileDropdown
		and control ~= QuestTogetherApart.profileControls.deleteProfileDropdown then menus[#menus + 1] = control end
	if control.RefreshValue then sliders[#sliders + 1] = control end
end
for _, invert in ipairs({ false, true }) do
	QuestTogetherApart.db.profile = QuestTogetherApart:DeepCopy(QuestTogetherApart.DEFAULTS.profile)
	for key, value in pairs(QuestTogetherApart.db.profile) do
		if type(value) == "boolean" and invert then QuestTogetherApart.db.profile[key] = not value end
	end
	local before = #auditWrites
	QuestTogetherApart:RefreshOptionsWindow()
	for _, control in ipairs(checkboxes) do
		local key = control.qtOptionKey
		assert(control:GetChecked() == QuestTogetherApart:GetOption(key), "checkbox value mismatch: " .. key)
		control:SetChecked(not QuestTogetherApart:GetOption(key))
		control.scripts.OnShow(control)
		assert(control:GetChecked() == QuestTogetherApart:GetOption(key), "checkbox reopen mismatch: " .. key)
	end
	assert(#auditWrites == before, "rendering saved values must not write options")
end
for _, control in ipairs(checkboxes) do
	for _, value in ipairs({ false, true }) do
		local before = #auditWrites
		control:SetChecked(value); control.scripts.OnClick(control)
		assert(#auditWrites == before + 1 and auditWrites[#auditWrites][1] == control.qtOptionKey)
		assert(QuestTogetherApart:GetOption(control.qtOptionKey) == value and control:GetChecked() == value)
	end
end
local savedThemeAdapter = QuestTogetherApart.API.GetDialogueUITheme
QuestTogetherApart.API.GetDialogueUITheme = function() return 1 end
QuestTogetherApart:RefreshAccessibilityWindow()
for _, control in ipairs(menus) do
	for index = 1, #control.Dropdown.menu do
		local entry = control.Dropdown.menu[index]
		entry.func(); QuestTogetherApart:RefreshOptionsWindow()
		assert(control.Dropdown.text == entry.text and control.Dropdown.menu[index].selected(),
			"dropdown value mismatch: " .. control.title.text .. " / " .. entry.text .. " actual=" .. tostring(control.Dropdown.text) .. " restricted=" .. tostring(QuestTogetherApart:IsRuntimeRestricted()))
	end
end
QuestTogetherApart.API.GetDialogueUITheme = savedThemeAdapter
for _, control in ipairs(sliders) do
	local inner = control.Slider
	for _, value in ipairs({ inner.minimum, inner.maximum }) do
		control:SetValue(value)
		local before = #auditWrites
		control:RefreshValue()
		assert(control.Slider:GetValue() == value and #auditWrites == before,
			"slider refresh must preserve zero/bounds without a write: " .. control.title.text)
	end
end
QuestTogetherApart.db.profile = auditProfile
QuestTogetherApart.SetOption, QuestTogetherApart.SetOptions = auditSetter, auditSetters
QuestTogetherApart.GetResolvedChatLogDestination = auditDestination
QuestTogetherApart.SupportsAudioVolume = auditVolume
QuestTogetherApart:RefreshOptionsWindow()
assert(#checkboxes > 45 and #menus > 15 and #sliders > 10)
print(string.format("All settings bindings audited: %d checkboxes, %d dropdowns, %d sliders, plus color/profile controls", #checkboxes, #menus, #sliders))
