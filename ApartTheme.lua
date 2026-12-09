-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: the "Apart" window theme. QT Dark, except that quest
-- titles keep the game's own difficulty colours (green, yellow, orange, red,
-- grey) instead of QT's brightened, pastel versions (only green, too dark on
-- this background, is lifted a little), and "Missing" is a redder orange.
local QT = _G.QuestTogetherApart
local apart

local function Linear(value)
	return value <= 0.04045 and value / 12.92 or ((value + 0.055) / 1.055) ^ 2.4
end
local function SRGB(value)
	return value <= 0.0031308 and value * 12.92 or 1.055 * value ^ (1 / 2.4) - 0.055
end

-- Green titles are raised to a modest brightness (QT Dark lifts every colour much further).
local GREEN_LUMINANCE = 0.45
-- The "Missing" status in party columns: a red-orange (QT Dark: about 1, 0.70, 0.40).
local MISSING = { 1, 0.48, 0.36 }
local function QuestTitleColor(r, g, b)
	if not (g > r and g > b) then return r, g, b end
	local red, green, blue = Linear(r), Linear(g), Linear(b)
	local luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
	if luminance >= GREEN_LUMINANCE then return r, g, b end
	local mix = (GREEN_LUMINANCE - luminance) / (1 - luminance)
	return SRGB(red + (1 - red) * mix), SRGB(green + (1 - green) * mix), SRGB(blue + (1 - blue) * mix)
end

local function Active(addon)
	return addon:GetOption("apartTheme") == true
end

local GetScrollWindowTheme = QT.GetScrollWindowTheme
function QT:GetScrollWindowTheme(...)
	if not Active(self) then return GetScrollWindowTheme(self, ...) end
	if not apart then
		-- A copy of QT Dark, read through the original with the dark choice.
		local dark = GetScrollWindowTheme(setmetatable({ GetOption = function() return false end }, { __index = self }))
		apart = {}
		for key, value in pairs(dark) do apart[key] = value end
		apart.apart = true
		-- Its own status colours: "Missing" closer to red than QT Dark's light orange.
		apart.status = {}
		for key, value in pairs(dark.status or {}) do apart.status[key] = value end
		apart.status.Missing = MISSING
	end
	return apart
end

local GetWindowTextColor = QT.GetWindowTextColor
function QT:GetWindowTextColor(r, g, b, dark, purpose, ...)
	if purpose == "questTitle" and Active(self) then return QuestTitleColor(r, g, b) end
	return GetWindowTextColor(self, r, g, b, dark, purpose, ...)
end

local GetWindowThemeChoice = QT.GetWindowThemeChoice
function QT:GetWindowThemeChoice(...)
	if Active(self) then return "apart" end
	return GetWindowThemeChoice(self, ...)
end

local GetWindowThemeLabel = QT.GetWindowThemeLabel
function QT:GetWindowThemeLabel(choice, ...)
	if choice == "apart" then return "Apart" end
	return GetWindowThemeLabel(self, choice, ...)
end

local SelectWindowTheme = QT.SelectWindowTheme
function QT:SelectWindowTheme(choice, ...)
	local applied
	if choice == "apart" then
		applied = self:SetOptions({ apartTheme = true, useDialogueUITheme = false, lightMode = false })
	else
		if Active(self) then self:SetOption("apartTheme", false) end
		applied = SelectWindowTheme(self, choice, ...)
	end
	if self.RefreshWindowThemes then self:RefreshWindowThemes() end
	return applied
end
