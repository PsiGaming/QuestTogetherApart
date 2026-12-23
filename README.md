# QuestTogetherApart

Quest progress with your friends in World of Warcraft: Forever: see where a friend is in their quests, catch up to them, and keep their progress (and their alts') to look at while they're offline.

**Not a fork of QuestTogether.** QuestTogetherApart is written from scratch and shares no code with [QuestTogether](https://www.curseforge.com/wow/addons/questtogether) (by Chev, [source on GitHub](https://github.com/AlexAllocated/QuestTogether)); it is only inspired by it. The two can't be used at the same time: with QuestTogether installed, QuestTogetherApart stays off and offers to disable QuestTogether for the character.

**Test build**, for a few friends.

## What it does

- **Party Quest Log** (`/qta`, or left-click the minimap button): you, your party members and the friends' characters you choose, side by side. **Quests** lists every quest in anyone's log by zone, with each person's state: their progress, Completed (finished, still in their log: ready to turn in), Turned in, or neither; the window's **Legend** explains each. **Catch up** shows what a friend has in their log that you don't, and every quest they've turned in that you haven't, lowest level first. The list doesn't jump around while you read it: new data is drawn once per update, never piece by piece. Catch up leaves out what doesn't matter (options' Catch up page): quests far below the level you're catching up to, profession quests, other classes' and races' quests, and copies of the same quest; right-click a quest to hide it. With QuestieDB it sorts the rest into what you can pick up now (with where it starts), what needs another quest first, and what's above your level, and shows quest chains as one entry with their parts in order.
- **Quest tooltips**: hover one of your quests in the world map's quest list or a quest tracker (Blizzard's or Questie's), and a small tooltip above the game's shows whether your party members and paired friends are on it and how far (or whether they've turned it in), wherever they are, names in class colours. The game's own party progress only covers members in range. Hold **Shift** for the quest's chain: its name (e.g. "Onyxia's Lair attunement"), the stage you're in with its quests numbered and this one highlighted (the other stages one line each; a long chain without stages shows the quests around this one), and how far each of them is in their own version of it, ahead of or behind you. The party quest log's quests show the same tooltip. Party members the game already lists are left to the game unless you choose otherwise (General page). For each paired friend you choose, per character of yours, which of their characters to show (Friends page): their online character comes first; otherwise the one you picked, or (automatic) those with the quest in their log, or none.
- **Query a quest** (`/qta query <character name> <quest ID>`, or "Query quest..." in the minimap button's right-click menu): asks that character's QuestTogetherApart, wherever they are, whether they're on the quest (with their progress), whether they've turned it in, and which chain it belongs to and the chain's first quest. Anyone running QuestTogetherApart answers; a private character only says it's private.
- **Quest data: QuestTogetherApart Quests**, a companion in the same download, loaded only when needed: QuestTogetherApart's own table of Forever's quests. It holds quest chains (what each quest needs first, lead-ins, either-or quests), which class, faction and race each quest is for, profession quests, levels, where each quest starts (the quest giver and their coordinates), copies of the same quest, the names of quest givers and of what objectives ask for, the quests that are one step for different classes or factions (e.g. every class's own "An Earnest Proposition" of the Tier 0.5 set), and named chains with stages. So QuestTogetherApart needs no other addon for any of its features. Thanks to it, a step a friend does in their class's version counts as the same step everywhere: one row in the party quest log, the same place in a chain, the same quest in Catch up; a quest no version of which is open to someone shows "Other class" or "Other faction". The table is built (`tools/build-quests.py`) from the facts in [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)' Forever database (MIT, its notice in `QuestTogetherApart_Quests/LICENSE-ATT.txt`) and [QuestieDB](https://github.com/Questie/QuestieDB)'s Forever build, merged, and checked against players' turned-in quests (a requirement the game doesn't enforce is dropped). No code of either is copied. The names and stages of well-known chains are hand-written (`tools/chain-labels.lua`).
- **QuestieDB** (on its own, or with [Questie](https://github.com/Questie/Questie), whose download has the same QuestieDB; used through its public interface, no Questie code is copied), when installed, fills in quests missing from our table, e.g. ones Forever added after our last build. Optional.
- **Paired friends** keep a copy of each other's quests, also while one of you is offline: all your characters (alts included, the one you're playing first, then the highest levels), except the ones you make private. Pair once (`/qta pair <character name>` or the options' Friends page); the other side accepts. Your other computers pair by themselves with your Battle.net friends.
- **Private characters** (`/qta private on`, or the Characters page): not saved or shared; your friends delete their copy.
- **Works alongside QuestTogether and Questie, in priority order.** For each party member, QuestTogetherApart uses the best source they have:
  1. **QuestTogetherApart**: their full quest log and completed quests, shared with the group while you're grouped (and kept between paired friends).
  2. **QuestTogether**: party members running it are recognised as such, with their version; nothing is sent to them, and QuestTogether's chat channels are never joined. Showing their quests is planned.
  3. **Questie**: their quests and progress, read from what their Questie tells the party (only quests with objectives, no completed quests). With Questie installed on your side, your Questie does the asking and QuestTogetherApart only listens; without it, QuestTogetherApart asks for their quest logs the way Questie does.

  Hover a party member's name to see which of the three they run. Party traffic only goes to party members who run QuestTogetherApart.
- **Party quest focus**: the quest each party member has focused (the one they track with the focus button) shows as a dot in their class colour beside the quest on Questie's tracker, and in the party quest log. Between QuestTogetherApart users.
- **Automation** (all off by default): let the party leader set your focused quest. Coming soon: auto-accepting shared quests, sharing the quests you pick up, and announcing quest progress in party chat or a channel of your choice.
- **Kept characters**: for friends who don't run QuestTogetherApart, keep a character's quests (right-click their name in the party quest log, or the Friends page): what their Questie shares while you're grouped is saved, so you can still look at it after they leave.
- **Options** (`/qta options`, "Options" in the minimap button's right-click menu, or Options > AddOns): minimap button, quest tooltips, QuestTogether recognition, Questie users' quests, kept characters, theme (Apart, Dark, Light), accent colour (Forever blue, gold, class colour), window opacity and scale.

Installing it replaces an earlier QuestTogetherApart (the old fork of QuestTogether, versions `10.5.x-apart.n`): its sync data (paired friends, their saved progress, your characters) is carried over once, everything else (all of its settings) is dropped.

## Commands

- `/qta`: the party quest log. `/qta options`, `/qta status`.
- `/qta pair [character name]`: send a pair request (your target without a name).
- `/qta query <character name> <quest ID>`: ask a character about a quest (your target with only the quest ID).
- `/qta private on | off`: this character private or not.
- `/qta debug on | off | clear`: collect debug data or not; empty the debug file (also the options' Debug page).

## QuestTogetherApart Debug

Comes in the same download: a companion that collects data to help develop QuestTogetherApart into its own file, `QuestTogetherApart_Debug.lua` in your SavedVariables (written on `/reload` or logout). It's only loaded while debug data is on; off by default. It records your characters' names and your friends' character names (from your friends list and group), so it stays on your computer unless you send it yourself. It never records BattleTags or account names, only whether they are there.

## Licence

MIT (`LICENSE`).
