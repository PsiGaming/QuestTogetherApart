<!-- SPDX-License-Identifier: GPL-3.0-only -->
# QuestTogether Apart

An unofficial fork of [QuestTogether](https://github.com/AlexAllocated/QuestTogether)
by Chev (Alex Ford), made for a small group of friends playing **World of Warcraft: Forever**.
It is not affiliated with or supported by QuestTogether's author: please report
problems with this fork here, not upstream.

## How it differs from QuestTogether

- **Its own addon.** Folder `QuestTogetherApart`, display name "QuestTogether Apart",
  slash command `/qta`, its own saved settings. It can be installed next to the original.
- **Compatible with the original.** It talks to players running QuestTogether over the
  same protocol, so parties with them keep working. Other clients see the upstream
  version it is based on.
- **Quiet, party-only defaults.** Sharing audience "Party only" (no public channels, no
  nearby-player discovery), no chat output, chat bubbles, emotes or automatic thanks,
  no QuestTogether chat, no QT logo on other players' nameplates or tooltip line, no
  login tips, patch notes or update prompts, no automatic controller shortcut, no
  diagnostics shared with QuestTogether's developer, and future quest names shown in
  quest chains. No welcome window: every option can still be changed in the settings.
- **One shared profile.** New characters use a profile named "Universal".
- **"Apart" theme, the default.** QT Dark, but quest titles keep the game's own difficulty colours
  (green, yellow, orange, red, grey) instead of brighter pastel ones; only green is lifted a little
  to read well on the dark background. Settings > Appearance & Accessibility > Theme switches back.
- **A simpler Party Quest Log toolbar.** **Friends** (load or unload a sync friend's saved progress),
  **Zone** (current zone by default, all zones, unknown zone or one zone, plus "Include unknown
  zones"; moved out of Filters), **Filters** (one-choice markers, and an orange "RESET filters"
  instead of the Reset button, which also puts the zone back to the current zone), a small
  refresh arrow instead of the Refresh button, and **Settings** (quick settings: window scale, group
  by chain, hide future quest names). The line of active filters under the search box is larger,
  white and starts with the zone. The window scale goes down to 60%.
- **Questie's quest tracker.** When Questie's tracker is shown, the party tracker uses it:
  the party panel appears beside a hovered Questie quest, snaps to Questie's tracker, and
  party members' focus rings sit beside Questie's quest titles. Questie itself is not changed.
- **Developer data.** Settings > Developer has "Collect developer data (QuestTogether Apart)"
  (off by default) and "Clear collected data". With collection on, `/qta devdata` saves a
  snapshot and `/qta devping <character>` tests an addon whisper to a friend who also collects.
  The data stays in this addon's saved variables on your computer.
- **Friend sync (first version).** Pair with a friend once and your addons keep a copy of each
  other's completed and current quests per character, so you can look at a friend's progress after
  they log off. Pairing needs a request and an accept; nothing is shared with anyone else. It works
  between friends anywhere in the world, grouped or not, and both of you need QuestTogether Apart.
  - `/qta friend request [character]`: ask an online player, or your current target, to pair (they
    get an Accept/Decline popup).
  - `/qta friend load <character>` / `/qta friend unload [character]`: show a friend's saved progress
    as an extra column in the Party Quest Log ("Offline · synced … ago"), with their objectives, and
    their completed quests feeding the quest chains, prerequisites and "Quests I don't have". Loaded
    friends stay loaded until you unload them.
  - `/qta friend list`: your sync friends, their characters and when each was last synced.
  - `/qta friend show <character>`: a friend's saved quest progress in chat.
  - `/qta friend remove <name>` / `/qta friend forget <character>`: stop syncing with a friend /
    delete one character's data (it comes back if that character syncs again).
  - `/qta friend sync`: look for online friends now (otherwise every few minutes).
  - **Settings > AddOns > QuestTogether Apart > Together Apart** (or `/qta friend options`): send a
    request to your target, and load, unload, forget or remove friends with buttons.

  Friends are found online through Battle.net, your friends list, your group and your guild, and
  their known characters are tried every ten minutes otherwise.
- **Your own characters.** With "Track my characters" on (the default, on the Together Apart page),
  each character saves its quest progress shortly after login, every five minutes and at logout.
  Load another of your characters from the Party Quest Log's **Friends** menu to compare it with the
  one you play. Delete a character on the Together Apart page to stop tracking it ("Track" there
  brings it back while you play it). Nothing is sent anywhere.

## Installing

With WowUp: Get Addons > Install from URL > `https://github.com/PsiGaming/QuestTogetherApart`.
Releases are GitHub pre-releases named `QuestTogetherApart-<version>-forever.zip`.
For quest chains, also install the Forever version of QuestieDB.

Versions are `<upstream version>-apart.<n>`, e.g. `10.5.3-apart.0` is based on QuestTogether 10.5.3.

## Licence and modifications

QuestTogether Apart is licensed under the GNU General Public License, version 3 only
(`GPL-3.0-only`), like QuestTogether since 10.0.0: see [LICENSE](LICENSE),
[LICENSING.md](LICENSING.md) and [NOTICE](NOTICE). Bundled components keep their own licences.

This is a modified version of QuestTogether (currently based on 10.5.4), modified from 2026-12-08 on:
names changed by [apart/rename.py](apart/rename.py), the new files `ApartTranslate.lua`,
`ApartDefaults.lua`, `ApartDevData.lua`, `ApartQuestie.lua`, `ApartSync.lua`, `ApartCompare.lua`,
`ApartOptions.lua`, `ApartWindow.lua`, `ApartTheme.lua`, `ApartAlts.lua`, `README.md` and `apart/`, and small edits
marked "QuestTogether Apart" in `Settings.lua`, `Options.lua`, `SettingsCatalog.lua`,
`WindowLayout.lua`, `QuestCompareFilters.lua` and `QuestCompareWindow.lua`. The git history records every change; see
[apart/MAINTAINING.md](apart/MAINTAINING.md) for how the fork is kept up to date.
