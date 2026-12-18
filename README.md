# QuestTogether Apart

Quest progress with your friends in World of Warcraft: Forever: see where a friend is in their quests, catch up to them, and keep their progress (and their alts') to look at while they're offline.

**Not a fork of QuestTogether.** QuestTogether Apart is written from scratch and shares no code with [QuestTogether](https://www.curseforge.com/wow/addons/questtogether) (by Chev, [source on GitHub](https://github.com/AlexAllocated/QuestTogether)); it is only inspired by it. The two can't be used at the same time: with QuestTogether installed, QuestTogether Apart stays off and offers to disable QuestTogether for the character.

**Test build.** `0.1-test.00` only collects data for development (see below); the party quest log, friend sync and options come in the next builds. Installing it replaces an earlier QuestTogether Apart (the old fork of QuestTogether, versions `10.5.x-apart.n`): its sync data (paired friends, their saved progress, your characters) is carried over once, everything else (all of its settings) is dropped.

## Commands

- `/qta` or `/qta status`: version, what was carried over from the earlier QuestTogether Apart, whether debug data is collected.
- `/qta debug on` / `/qta debug off`: collect debug data or not (from the next login or `/reload` it loads or not).

## QuestTogether Apart Debug

Comes in the same download: a companion that collects data to help develop QuestTogether Apart into its own file, `QuestTogetherApart_Debug.lua` in your SavedVariables (written on `/reload` or logout). It's only loaded while debug data is on; off by default. It records your characters' names and your friends' character names (from your friends list and group), so it stays on your computer unless you send it yourself. It never records BattleTags or account names, only whether they are there.

## Licence

MIT (`LICENSE`).
