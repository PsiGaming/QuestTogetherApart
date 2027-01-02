# QuestTogetherApart

Quest with your friends in World of Warcraft: Forever, even when you're apart. See where everyone is in their quests and quest chains, catch up with each other, and look at a friend's progress while they're offline or on another character.

It works best when your friends have it too, and shows what it can for party members who use Questie.

## What you get

- **Everyone's quests side by side.** The Party Quest Log (`/qta`, or left-click the minimap button) shows your party's and friends' quests by zone, with each person's progress.
- **Quest chains that make sense.** Hover a quest and hold **Shift**: which step you're on, what comes before and after it, where the chain splits, and how far your friends are. Tier 0.5 and Onyxia's attunement are split into parts you'll know.
- **Progress wherever they are.** Hover a quest on the map or in the tracker to see who's on it, how far, or whether they've turned it in, across the world. In a party, turn-ins and new quests show up within a second or two.
- **Catch up.** Pick a friend: what have they done that you haven't, what can you pick up now and where, and what needs another quest first.
- **Friends who are offline, and their alts.** Pair once, and you keep a copy of each other's quests.
- **Look up and link any quest** by part of its name or its ID (`/qta link`), also quests you don't have.
- **Escorts together.** When someone in your party starts an escort, you join it automatically. A small window can show who's ready before it starts.

Nothing in it accepts, shares or announces quests for you unless you turn it on, except joining escorts your own party starts. That can be turned off as well.

## Getting started

1. Install it with [WowUp](https://wowup.io): Get Addons > Install from URL, with this page's address. Or unpack the zip of the [newest release](https://github.com/PsiGaming/QuestTogetherApart/releases) into `Interface/AddOns` (three folders).
2. Pair with your friends: `/qta pair Their Name`, while they're online. They accept once, and you both keep each other's progress from then on.
3. Hover a quest and hold Shift.

Right-click the minimap button for the options and quest lookup.

**With QuestTogether installed**, QuestTogetherApart stays off and offers to disable QuestTogether for that character, as the two can't run together. **Questie** works fine beside it, and neither Questie nor QuestieDB is needed.

## In detail

### Party Quest Log
**Quests** lists every quest in anyone's log by zone: their progress, Completed (ready to turn in), Turned in, or neither. The **Legend** explains each state. Your own class's or faction's version of a quest counts as the same quest. Hover a name to see which addons that person runs.

**Catch up** lists what a friend has done or is on that you haven't: what you can pick up now (with the quest giver and coordinates), what needs another quest first, and what's above your level, with chains as one entry. Quests far below your level, profession quests, other classes' and races' quests and copies are left out (options, Catch up page). Right-click a quest to hide it, or to pick it and follow it in a small window of its own.

### Quest tooltips and chains
- **>** and yellow: the quest you're on. Green with a tick: turned in. "<- viewing": the quest you're looking at, when you're not on it.
- **Path 1, Path 2**: quests you can do side by side, all needed for the quest where they meet.
- **Also leads to**: other chains that start here.
- For friends who aren't in your party you choose which of their characters to show (Friends page).

Clicking a quest link in chat shows the same above the quest's window.

### Linking quests
`/qta link` finds a quest while you type. Enter or a click puts it into your current chat, ready to send. The game removes links to quests you aren't on from your message, so those go out as "[Name (ID)]"; everyone with QuestTogetherApart or Questie sees them as a link.

### Paired friends
All your characters are shared with paired friends, except the ones you make private (`/qta private on`, or the Characters page): your friends delete their copy of those. Your other computers pair by themselves with your Battle.net friends.

**Carrier Sync**: friends bring each other the quests of friends they share, so you get newer progress even when you're never online together. Only people that person is paired with can get their quests. An asterisk after the time ("1 hour*") marks quests brought by a friend.

### Party members without QuestTogetherApart
- **Questie**: their quests and progress, as their Questie tells the party (only quests with objectives, and not what they've turned in). Keep a character (right-click their name in the Party Quest Log) to look at it after they leave.
- **QuestTogether**: recognised, and you can ask them to share a quest. Their quests aren't shown.

### Escorts, sharing and automation
All on the options' Automation page, and off unless it says otherwise:
- Join escorts and staged fights your party members start (**on**), with a clear message on your screen.
- The escort window: who's ready, and who still has to turn in the quest before it, with the game's ready check and countdown.
- Accept quests from quest givers (never escorts, staged fights or repeatable quests; hold Shift to read first), and quests your party shares with you.
- Share the quests you pick up. To ask for one, right-click it in the Party Quest Log; the other person decides.
- Quest news in party chat or only in your own, and following the party leader's focused quest.

### Privacy
Your quests go to your party members who run QuestTogetherApart while you're grouped, and to friends you paired with. Nothing is sent anywhere outside the game, and your BattleTag is never sent or saved. A private character is only shown to the party you're in, and nobody keeps it.

## Commands

- `/qta`: the Party Quest Log. `/qta options`, `/qta status`.
- `/qta link [quest name or ID]`: look up and link a quest.
- `/qta pair [character name]`: send a pair request (to your target without a name).
- `/qta query <character name> <quest ID>`: ask any character who runs QuestTogetherApart about a quest.
- `/qta private on | off`: this character private or not.
- `/qta debug on | off | clear`: collect debug data, or empty the debug file.

## Quest data

The `QuestTogetherApart_Quests` folder holds our own table of Forever's quests. It's built (`tools/build-quests.py`) from facts in [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)' Forever database (MIT, notice in `QuestTogetherApart_Quests/LICENSE-ATT.txt`) and [QuestieDB](https://github.com/Questie/QuestieDB)'s Forever build, and checked against quests players have turned in. No code of either is copied. If QuestieDB is installed, it fills in quests our table lacks.

If a chain looks wrong, please [open an issue](https://github.com/PsiGaming/QuestTogetherApart/issues) with the quest's name.

## Debug data

The `QuestTogetherApart_Debug` folder is only loaded while you turn on debug data (off by default). It then records what helps to fix problems in `QuestTogetherApart_Debug.lua` in your SavedVariables. That includes character names of yours and your friends, so it stays on your computer unless you send it yourself. It never records BattleTags or account names.

## Licence and thanks

MIT (`LICENSE`). Written from scratch, and inspired by [QuestTogether](https://www.curseforge.com/wow/addons/questtogether) by Chev, with no code from it.
