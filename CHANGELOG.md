# Changelog

## 0.1-test.01

The first real build: friend sync, the party quest log and options.

- **Party Quest Log** (`/qta`, the minimap button): you, your party and the friends' characters you choose. **Quests**: every quest in anyone's log by zone, with each person's state (done, ready, progress, not done). **Catch up**: what a friend has in their log that you don't, and what they've completed that you haven't, lowest level first, with quest names fetched from the game. Drawn once per update, never piece by piece.
- **Friend sync**: pair once (`/qta pair`, or the Friends page); all your characters are shared (the one you're on first, then the highest levels), only what changed is sent. **Private characters** aren't saved or shared, and friends delete their copy. One identity per Battle.net account: your other computers pair by themselves with your Battle.net friends; a friend not paired on the computer you're on is told so, never ignored.
- **Party**: party members with QuestTogether Apart share their current quests while grouped; QuestTogether users are recognised (nothing is sent to them); the earlier QuestTogether Apart is recognised as an old version.
- **Options** (`/qta options`, right-click the minimap button, Options > AddOns): minimap button, QuestTogether recognition, debug data, paired friends, your characters (private, delete), theme (Apart, Dark, Light), accent colour (Forever blue, gold, class colour), opacity and scale.
- **Minimap button**: our own scroll icon, tinted with the accent colour, dragged around the minimap.
- Debug data: full QuestTogether messages per type, the character friends list, sync and snapshot logs.

## 0.1-test.00

First build of the new QuestTogether Apart, written from scratch (not a fork of QuestTogether).

- Collects debug data only (`/qta debug on`), into its own file: what the game tells addons about your friends lists, quest titles and levels, completed quests, party members' quests, and QuestTogether's messages in your party. The party quest log, friend sync and options come in the next builds.
- Replaces the earlier QuestTogether Apart (the QuestTogether fork, `10.5.x-apart.n`): its sync data (paired friends and their saved progress, your characters, whether debug data was on) is carried over once; all of its other settings are dropped.
- With QuestTogether installed, QuestTogether Apart stays off and offers to disable QuestTogether for the character and reload.
