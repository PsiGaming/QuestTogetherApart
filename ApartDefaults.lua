-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: our defaults and identity. Loaded after every upstream
-- file, before the saved settings are read, so new profiles start from these.
local QT = _G.QuestTogetherApart

-- Party-only and quiet by default: no public discovery, chat output, bubbles,
-- emotes or upstream release prompts. Every option stays changeable in game.
local APART_DEFAULTS = {
	sharingAudience = "party",
	showProgressFor = "party_only",
	showStartupTips = false,
	showAutomaticReleaseNotes = false,
	showUpdateNotifications = false,
	automaticGamepadLauncher = false,
	announceQuestPartners = false,
	announceToNonQTParty = false,
	hidePartyChatReminder = true,
	showQTChat = false,
	showChatLogs = false,
	showChatBubbles = false,
	ownChatBubbleMode = "hidden",
	emoteOnQuestCompletion = false,
	emoteOnNearbyPlayerQuestCompletion = false,
	emoteOnLevelUp = false,
	emoteOnNearbyPlayerLevelUp = false,
	autoThankBuffs = false,
	nameplatePlayerIconEnabled = false,
	playerTooltipIdentifierMode = "hidden",
	audioChatEnabled = false,
	shareDeveloperDiagnostics = false,
	compareHideFutureQuestNames = false,
	compareQuestArea = "current", -- the Party Quest Log's Zone button starts on the current zone
}

for key, value in pairs(APART_DEFAULTS) do
	local definition = assert(QT.SettingDefinitions[key], "unknown setting: " .. key)
	definition.default = value
	QT.DEFAULTS.profile[key] = value
end

-- The "Apart" window theme (ApartTheme.lua) is the default.
QT:RegisterSetting("apartTheme", {
	default = true,
	label = "Apart theme",
	tooltip = "QT Dark with the game's own quest difficulty colours.",
})

-- Together Apart: save each of your characters' quest progress, to compare them (ApartAlts.lua).
QT:RegisterSetting("apartTrackAlts", {
	default = true,
	label = "Track my characters",
	tooltip = "Save each of your characters' quest progress, so you can compare them in the Party Quest Log.",
})

-- Party Quest Log, Zone menu: with a zone chosen, also list quests without zone data.
QT:RegisterSetting("apartIncludeUnknownZone", {
	default = true,
	label = "Include unknown zones",
	tooltip = "With a zone chosen, also show quests whose zone is not known.",
})

-- The .toc version is "<upstream>-apart.<n>". Other clients only ever see the
-- upstream base version, so version checks keep working with the original.
local FullAddonVersion = QT.GetAddonVersion
function QT:GetApartVersion()
	return FullAddonVersion(self)
end
function QT:GetAddonVersion()
	return (FullAddonVersion(self):gsub("%-apart%.%d+$", ""))
end

-- No welcome/preset window: our defaults replace the presets on a new install.
local InitializeDatabase = QT.InitializeDatabase
function QT:InitializeDatabase(...)
	local result = InitializeDatabase(self, ...)
	local global = type(self.db) == "table" and self.db.global
	if type(global) == "table" and global.welcomeSetupComplete == false then
		global.welcomeSetupComplete = true
		global.releaseNotesSeenVersion = self:GetAddonVersion()
	end
	return result
end
