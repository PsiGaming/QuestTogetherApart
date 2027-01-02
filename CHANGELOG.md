# Changelog

## 0.1.0

The first version without "test" in its name.

- **Quest chains have parts and steps**: each quest of a chain is a step ("you're on step 10 of 29"), and well-known chains are split into parts. The Tier 0.5 set's are named by what you get: Part 1 & 2: Bracers, Gloves & Belt; Part 3: Boots, Legs & Shoulders; Part 4: Helm & Chest.
- The one-time import from the old QuestTogetherApart (`10.5.x-apart.n`, a fork of QuestTogether) is gone. Data saved by any 0.1 test version is kept.
- A new README, for people who don't know the addon yet.

## 0.1-test.08a

- **Linking a quest you aren't on works now**: the game removes links to such quests from your message, so only the name arrived. They're now sent as "[Name (ID)]", which QuestTogetherApart shows as a clickable link, in every chat channel. Questie does the same for its users; anyone with neither sees the name and ID. Everyone needs this version to see them without Questie.
- Fixed: "No player named ... is currently playing" could appear in chat when QuestTogetherApart looked for an offline friend.
- **The arrow in a chain now means "you are here"**: it marks the quest you're on, in yellow, and both of them when you're on two paths of a chain. It marked the quest you were looking at, which read as your own place. A quest you look at without being on it (a link in chat, for example) says "<- viewing".
- **The chain's first line says where you are**: "you're on part 1 of 29", "you're on parts 7 and 10 of 17", "not started" or "all done".
- **Optional lead-in quests connect their stories**: Pamela's Doll says it also leads to Defenders of Darrowshire (through Uncle Carlin, optional), and Defenders of Darrowshire says what it comes after. It said "No quest chain".
- Fixed: for most classes, hovering a class quest you had turned in (An Earnest Proposition, for example) could show nothing, as the game marks every class's version as turned in.
- Fixed: your own place in a chain could be behind during a fight.

## 0.1-test.08

- **Link a quest**: type part of a quest's name, or its ID, and pick from the ten best matches, also for quests you don't have. `/qta link`, or "Link quest..." in the minimap button's right-click menu. Hover a match to see who's how far on it (Shift for its chain); Enter or a click puts its link into your current chat, ready to send.
- **Newer quest data** (AllTheThings and QuestieDB of January 1 and December 31): 31 more quests, updated chains, and dozens of quests with their faction put right (Learning to Ride and The Great Outdoors, for example).

## 0.1-test.07r

- **Quest chains that split and come back together** are shown as paths: "Path 1 of 2", "Path 2 of 2" and "Both needed for" the quest where they meet (Taking to New Heights and Heading Up the Mountain, both needed for The Staff of the Mountain). They were numbered straight through, or the chain ended too early.
- **Side quests no longer cut a chain short**: they're listed as "Leads on to" at the quest that opens them.
- **Chain tooltips mark everyone on each quest they're on**, not only the furthest one.
- Fixed: the turned-in quests of a party member on an older version could stay incomplete, with every later sync taking them for up to date.
- **Nobody is "ahead" of you on another path**: when a party member or friend is on one path and you're on the other, it says which path they're on.

## 0.1-test.07k

- **The final 0.1-test.07i under a new name.** 07i was replaced shortly after its release, and whoever already had it wouldn't have been offered the better one: a turn-in now takes 2 addon messages instead of up to 18, which keeps them from getting lost.
- **Quest chains no longer mix separate chains**: when a quest opened several chains, all of them were shown as one long chain, with people seemingly far ahead on parts they hadn't reached (Clear the Way in the Western Plaguelands leads to both the Scholomance key and the Scourge Cauldrons). Each is now its own chain, and the tooltip says what else a quest leads to. Either-or quests count as one part, and when quests that can be done in any order are missing, it says "9 of 11 done". Catch up lists each branch as its own entry.
- **Joining an escort**: the game's own question now stays for 2 seconds after QuestTogetherApart joined for you (it was 1).

## 0.1-test.07i

- **Turn-ins, pickups and dropped quests reach your party at once**, also during a fight, instead of after several seconds or not at all. Everyone needs this version for that.
- **Fixed: a party member's turned-in quests could stay out of date for the rest of the session.** The long message with their list sometimes got lost, and everything after it relied on it. Messages the game refuses are now sent again, and a list that doesn't match is asked for again, also from party members on an older version.
- **The escort window now covers nearby party members without QuestTogetherApart**: "hasn't turned in yet" while the game shows them on the quest before the escort, "ready" once they no longer are. Dropping that quest looks the same.
- **Much less addon traffic**: a change sends only the quests that changed, with a check that lets everyone see whether their copy still matches; only a part that doesn't is sent whole. A turn-in took up to 18 messages, now 2. The game appears to limit addons to 10 messages at once and then 1 a second, which is very likely why the long lists got lost; QuestTogetherApart now stays within that.
- Fixed: in a busy party, your own quest changes could be picked up late.

## 0.1-test.07e

- **Quest links in chat show the chain**: click a quest link and, above the window with its description, you get the quest's chain and how far your party and friends are, as if you were holding Shift. It moves and closes with that window, and works with Questie's version of it too.
- **Chains of quests you can't take** (another class's or faction's) are shown as those who can take them have them. They could be incomplete, or missing altogether.

## 0.1-test.07c

- **Quest tooltips always show nearby party members**: they were left out when the game's own tooltip already listed them, which looked as if they went missing at random. "Nearby party members" on the General page: Always show (now the default, set once for everyone who updates) or Leave to the game.
- **The escort window's x** hides it for that escort until you talk to its quest giver again yourself (it was until your next login). A party member going back there doesn't reopen it.
- Fixed: closing the example escort window with its x kept the real one from showing.

## 0.1-test.07a

- **The escort window and its party chat warning are now off by default**, and turned off once for everyone who updates (Automation page to turn them on). Joining escorts stays on.
- **The escort window only opens at the quest giver**: when you or a party member with this addon talks to them, no longer because someone has the quest before it in their log. The party chat warning follows the same rule.
- **Only real escorts and staged fights count**: quests to explore, to listen to someone or to wait for something (the Un'Goro pylons, for example) no longer do.
- **Joining an escort or fight a party member started**: it didn't always join; an attempted fix, please report if it still doesn't. The game's own question now stays open until the quest is in your log, so you can still answer it yourself if joining fails. Then a big "ESCORT STARTED" or "FIGHT STARTED" on your screen and a chat line say that QTA accepted it for you.
- **Accept quests from quest givers** (Automation page, off by default): as soon as you talk to them, one after the other when they have several. Never escorts, staged fights, repeatable quests or quests that turn PvP on; hold Shift to read the quests first.
- **Questie's auto-accept**: if it's on when you turn one of ours on, you're asked whether to use only QuestTogetherApart's. Nothing in Questie changes unless you click Yes.
- **Accept shared quests** is now a dropdown: Off, On, or Paired Friends Only (Automation page). Your current setting is kept.
- Fixed: an offline friend's place in a chain could be wrong ("done to part 14" instead of part 6), because both factions' versions of the chain were mixed. Their faction now comes from the quests they've done.

## 0.1-test.07

- **Carrier Sync**: like carrier pigeons, friends bring you each other's quests when you can't meet online. If Arya synced with Bran an hour ago and you're paired with both, you get Bran's quests from Arya, even if you haven't seen Bran in days. Everyone involved needs this version.
  - Only between friends the owner is paired with; removing a friend or making a character private travels along and stops it.
  - The owner is always tried first: their quests are only taken from a friend when they aren't online or don't answer.
  - An asterisk marks quests brought by a friend ("1 hour*"); hover the person's name in the party quest log to see who carried them.
  - Options, new Carrier Sync page (all on by default): receive, carry for others, offer to all online friends or only your party, how many friends to offer, and how many hops (friend to friend) a copy may travel.
- **Sharing quests** (Automation page, all off by default): accept the quests your party shares with you (never a quest giver's), and share the quests you pick up when someone in the party may need them.
- **Ask for a quest**: right-click a quest a party member has and you don't, in the party quest log or Catch up, and ask them to share it. They get a question with Share, Decline and Always, or choose on the Automation page to always or never share. It also works for party members with QuestTogether 10, in its own format.
- **Escorts, ready together**: many escorts need another quest turned in first, and whoever hasn't done that is left out when someone starts it. A small window now shows who's ready (green), still has to turn in (yellow), is still working on it (orange) or is further behind (red). It appears once someone in the party has the quest right before an escort, or talks to a quest giver who offers one, and turns red for everyone while someone is at the giver and not all are ready. With Ready check and Countdown buttons (3 to 30 seconds), a sound when everyone is ready, and one line in party chat for party members who don't run QuestTogetherApart, however many of you do. Drag it anywhere; the Automation page can show an example.
- **Join escorts your party members start**, on by default, with a clear message on your screen (Automation page).
- **Quest news** (Automation page, off by default): your pickups, progress, ready-to-turn-ins, turn-ins and abandoned quests in party chat, always or only while someone in the party doesn't run QuestTogetherApart; and party members' news printed in your own chat, for you only. Choose which news, and finished objectives or every update. Never in raids.
- **Quest data**: coordinates for 4,787 quest givers (4,066 before), where 5,208 quests are turned in, and which quests start for the whole party.
- Fixed: an error in chat at login while QuestTogether is loaded (QuestTogetherApart is off then).
- Fixed: quests of party members known only from Questie were listed under "Other" instead of their zone.
- The Priest name colour moved to the Appearance page.

## 0.1-test.06a

- **The party quest log's quest tooltips sit beside the window** (on its left, level with the hovered line; on its right when there's no room) instead of over the list.
- **Chains: the Catch up pick moves on**: turning in the picked part of a chain makes its next part the pick (and the catch-up window follows), until the chain's last part.
- **The "Show..." dropdown** uses the small font, lists characters in their class colours with their level, and is as wide as its longest entry; the Catch up dropdowns are now just as wide as their longest name.
- Fixed: your own quest changes (picking up, progress, turning in) didn't redraw the party quest log or the catch-up window; now they do, also while only the catch-up window is open.
- **Chains in quest tooltips (Shift) in colour**: the chain's name in gold, the current stage as "Stage 1 of 2:" in light blue with its name in white, and each quest by where you are with it: turned in (green, with a tick), in your log (yellow, marked ">"), still to do (grey).
- **A chain icon** after every quest that's part of a chain in the party quest log (Quests and Catch up).
- The catch-up window's quest tooltip sits below the window in the top half of the screen, above it in the bottom half.

## 0.1-test.06

- **Catch up on a quest**: right-click a quest in Catch up > "Catch up on this". It's shown in gold wherever it's listed (and its chain's line), and pinned at the top ("Catching up on: …"). One pick per character you catch up as; it lasts until that character turns the quest in, or "Stop catching up on this".
- **The catch-up window**: tick "Window" beside the pinned quest (its opacity slider is there too) for a small window you can drag anywhere: the quest, its chain part and stage, where you stand, and where the one you're catching up to and everyone else in the party quest log stand ("part 7, 2 ahead", "same as you"). Its thin border turns green, with "Caught up with …", once you've caught up. The small x closes it.
- **Party members' focus in their class colour**: the focus dot in the party quest log and the quest tooltips is in each person's class colour (it was white for everyone).
- **Who's on each part of a chain** (Shift): "(Arya)" after the part one person is on, "(Arya, Bran)" when several are. "even" is now "same as you".
- The Catch up dropdowns widen to fit the longest name.
- Fixed: the Friends page's entries ran into each other when their text wrapped; each line is now its own (cut short with "…" when too long). Each friend's name is in the colour of their highest-level character (on a tie, the one they played last).

## 0.1-test.05c

- **One quest tooltip everywhere**: the game's quest logs, the party quest log and now **Catch up** show the same tooltip, headed "[level] Title" in the game's difficulty colour. Catch up adds its own lines below (level needed, where it starts, what it needs first, what it leads to, right-click to hide).
- **The Legend is a small table**: each state right-aligned in its colour, a short meaning left-aligned, rows striped like the log's.
- **Friends page**: a "Tooltips" column; its buttons say "Online Char", the character's name, or "Off"; the menu is titled "Quest Tooltips, while on <your character>"; a shorter description.

## 0.1-test.05a

- **Quest tooltips are headed by the quest's title**, in the colour the game's quest log gives it (by difficulty), instead of "QuestTogetherApart".
- **Shorter wording** in quest tooltips: "ready to turn in" (was "completed, ready to turn in"), "not picked up" (was "not on it"), "not in log", times as "2 mins" / "3 hours" / "2 days" (was "saved 2 minutes ago"; also in the party quest log's column names); the focus dot alone marks a focused quest. Shift's chain lines: "part 7, 3 ahead", "done to part 5, 2 behind", "even", "chain done", "not started".
- **New options** (General page, Quest tooltips): **Times** "2 mins" or "2m"; **Priest names** white, lavender or cream (white looks like the tooltip's text).
- The Friends page's "Tooltips: auto" is now "Tooltips: character" (their online character, else their characters with the quest).
- Fixed: the note shown when the quest data is missing named the old "QuestTogetherApart Chains".

## 0.1-test.05

- **Restart the game after updating**: this version adds a third folder, **QuestTogetherApart Quests**.
- **Our own quest data** (the new companion, loaded only when needed): Forever's quests merged from AllTheThings' and QuestieDB's Forever data and checked against players' turned-in quests: chains, class/faction/race, profession quests, levels, where each quest starts (quest giver and coordinates), copies, and names. **Nothing needs QuestieDB or Questie any more**: quest chains, Catch up's "ready / needs another quest / later" sorting and its filters work without them. QuestieDB, when installed (on its own or with Questie), only fills in quests missing from our data.
- Catch up's quest tooltips show the quest giver's coordinates ("Starts: Burning Steppes 85.8, 69.0, from Helendis Riverhorn").
- The Catch up view's character dropdowns are wider, in a smaller font, and show each character's level in their class colour.
- **Named chains with stages**: holding Shift on a quest of a well-known chain shows its name (e.g. "Onyxia's Lair attunement (Alliance)", "Tier 0.5 set"), the stage you're in with its quests, and the other stages one line each. Every chain that unlocks a dungeon or raid is named automatically. A long chain without stages shows the quests around the one you're on.
- **Class and faction versions of the same step** (e.g. each class's own Tier 0.5 quests): one row in the party quest log, each person's column on their own version; in tooltips "(Hunter version)"; in Shift, each person's place in their own version of the chain; in Catch up the same quest.
- **"Other class" / "Other faction"** (party quest log, tooltips, Legend): for a quest none of whose versions that person can take, instead of looking like one they haven't done.

## 0.1-test.04c

- **Clearer quest states.** "Ready" is now **Completed** (finished, still in their log: ready to turn in) and "Done" is now **Turned in** (handed in), everywhere: the party quest log, quest tooltips, Catch up, `/qta query` ("Turned in: yes / no") and the chain details.
- **Legend** in the party quest log (top bar, hover it): every state the columns can show, in its colour, with what it means, and the focus dot.
- **Hold Shift for the whole chain:** every quest of the chain in order, numbered, the one you're hovering highlighted, then how far each person is in it.

## 0.1-test.04a

- **Quest tooltips now sit above** the game's (or Questie's) tooltip instead of below it, where the mouse pointer covered part of them; below only when there's no room at the top of the screen.
- **Names in class colours** everywhere: quest tooltips, the party quest log's column names and their tooltips, the Catch up view's texts, and `/qta query` answers.
- **The party quest log's quests show the same tooltip** as the game's quest logs: each person's progress, notes, focus, and Shift for the quest's chain.
- **Which of a friend's characters the quest tooltips show, per character of yours** (Friends page, "Tooltips: auto / name / off"): their online character comes first; otherwise the character you picked, or with "auto" their characters that have the quest in their log; "off" leaves them out while you're on that character. Replaces 04's single on/off per friend (and its guess at their last-played character).
- Fixed: a friend whose QuestTogetherApart asks Questie users for their quests (when they don't have Questie) was listed as running "Questie 0.0.0".
- Fixed: when the game reports dozens of focus changes a second with nothing actually changed, QuestTogetherApart no longer redraws for each one (or fills the debug data with them).
- Debug data: also listens for QuestTogether 7.x/8.x's messages, to rule out party members on a QuestTogether that old.

## 0.1-test.04

- **Quest tooltips**: hover one of your quests in the world map's quest list, Blizzard's quest tracker or Questie's tracker, and a QuestTogetherApart tooltip below the game's shows, for your party members and paired friends, whether they're on it and their progress ("ready to hand in", "done", "not on it"), wherever they are in the world. The game's own party progress only knows members in range. Friends who aren't in your party show the character that has the quest, else the one they played last.
- **Hold Shift** on such a quest for its chain (needs QuestieDB, which comes with Questie): which part of the chain it is and its first quest, and for each person how far they are in it ("on part 3, 1 quest ahead of you"). For Questie users only the quests in their log are known.
- Options: "Members the game shows" (General page): leave party members the game already lists (in range) to the game, or list them here too. Friends page: "Tooltips: on / off" per paired friend.
- **Query a quest**: `/qta query <character name> <quest ID>` (or target them and type only the ID) asks that character's QuestTogetherApart whether they're on the quest (with progress), whether they've completed it, and, with QuestieDB, which chain it belongs to and the chain's first quest. They need this version or newer; a private character only answers that it's private.
- **Minimap button**: right-click now opens a menu: Options, and "Query quest..." (a box for the character's name and the quest ID, filled in with your target).

## 0.1-test.03c

- A party member's name says where their quests come from (e.g. "Questie"). Hovering it now says outright whether their **QuestTogether** was detected ("QuestTogether: detected (version), last heard …" or "not detected"), besides the addons they run; for a QuestTogether user whose quests come from Questie it says QuestTogether's quests aren't read yet.
- Debug data, to find out why QuestTogether users in the party aren't recognised: whether the addon-message prefixes QuestTogetherApart listens on are registered on your client, and a count of every addon message your party members send that reaches you, per addon and sender.

## 0.1-test.03a

- **Party quest focus**: your focused quest (the one you track with the focus button, e.g. on Questie's tracker) is shared with party members who run QuestTogetherApart. Theirs show as a dot in their class colour beside the quest on Questie's tracker (hover it for who), and as a dot in the party quest log. Can be turned off (General page).
- **New Automation page** in the options, everything off by default: "Let the party leader set my focused quest" (when the leader focuses a quest you have, yours follows; a quest you pick yourself afterwards stays until the leader picks another). More to come: auto-accepting shared quests, sharing the quests you pick up, and quest announcements.
- **New Debug page** in the options (last, set apart): "Collect debug data" moved there from General, plus a **Clear debug data** button (also `/qta debug clear`) that empties the debug file, even while collecting is off.
- Debug data: what noticed each change of your focused quest (the game's event or the check), to learn whether the event alone is enough.
- Options: section headings sit with their own section (less space around the line under a heading, a little more above it).

## 0.1-test.03

- **Fixed: whispers to an offline party member.** A friend who logged off but stayed in your group still counted as online, so QuestTogetherApart kept whispering them and the game printed "No player named ... is currently playing". Offline group members now count as offline, and that line is hidden after any of QuestTogetherApart's whispers.
- **Much less party traffic.** Your quests only go to the party when someone in it runs QuestTogetherApart; with nobody else running it, joining a group sends one tiny hello and nothing more (before: your whole quest log and completed list on every quest change, about 3.7 KB each time). Quest progress no longer resends your completed quests unless they changed.
- **QuestTogetherApart, QuestTogether and Questie in priority order**: each party member's column uses the best source they have, QuestTogetherApart first, then QuestTogether (recognised; showing their quests is planned), then Questie. Hover a name to see which of the three they run and which versions (kept for paired friends' and kept characters).
- **Kept characters**: for friends who don't run QuestTogetherApart, right-click their name in the party quest log (or use the Friends page) to keep their quests: what their Questie shares while you're grouped is saved, so you can still show them (Show...) after they leave. One character at a time; QuestTogetherApart users are paired instead.

## 0.1-test.02

- **Questie users in the party**: party members who run Questie (without QuestTogetherApart) now show their quests in the party quest log, from what their Questie tells the party, with "Questie" under their name instead of "no addon". Their progress (e.g. "3/10") updates as they go; objective names come from your own log when you have the quest too, otherwise from QuestieDB. Questie only shares quests that have objectives and no completed quests, so quests outside their log show "?". Nothing is saved; their quests go when they leave the group. With Questie installed on your side, your Questie asks for their quest logs and QuestTogetherApart only listens; without it, QuestTogetherApart asks when you join a group or log in, as Questie does. Option: "Show Questie users' quests" (General page, on by default).

## 0.1-test.01c

- **A friend paired twice shows once**: someone paired again (e.g. from their second computer) before your client knew their new account ID ended up as two entries; when their client tells yours that the old ID is theirs too, the two are merged into one (their characters from both, the newest data kept).

## 0.1-test.01b

- **Smarter Catch up** (with QuestieDB, which comes with Questie): instead of one long list, what a friend has done that you haven't comes in three sections: **Ready for you to pick up** (your level is high enough and you've done what it needs first, with where it starts: zone and quest giver), **Needs another quest first** (naming the quest), and **Later: above your level** (folded). **Quest chains** show as one entry ("chain of 4: Friend 4/4, you 0/4"); unfold it for the parts in order, the next one marked. Quests you can no longer take are left out: the other side of a choice you made, and lead-ins to a quest you've done. Ready and Needs are **grouped by the zone where each quest starts** (each zone folds; the zone you're in first, marked "you're here"). Hover a quest for its level, where it starts, what it needs and what it leads to. Without QuestieDB, Catch up stays one list by level.
- **Party quest log sections fold**: click a zone (Quests) or a section header (Catch up) to fold or unfold it; remembered.
- **Minimap button**: minimap button collectors no longer take it over. Leatrix Plus' "Enhance minimap" replaced it with a standard round button ("This is a custom button..."); now it stays our own scroll artwork, floating past the minimap's corner, always shown.

## 0.1-test.01a

- **Catch up filters** (new Catch up page in the options): hides completed quests more than 15 levels below the character you're catching up to and below level 10 (both adjustable; the higher limit applies), profession quests (Forever's Camping quests too), other classes' and other races' quests, and quests the game has no name for. Copies of a quest (same name and same objectives) count once, with "x2" etc.; quest chains whose parts share a name stay apart. Class, profession, race and copies need QuestieDB (comes with Questie); without it, right-click a quest to hide it, or every quest of that name. "Show filtered quests anyway" lists them with the reason. The footer says what was filtered out.
- **QuestieDB** is used when installed (optional; nothing needs it).
- **Minimap button**: a new icon in the style of QuestTogether's: the bronze edge follows the two scrolls, no round button frame. With a square minimap (e.g. Leatrix Plus' "Square minimap") it now floats past the minimap's bottom left corner, clear of other buttons, as QuestTogether's does: it used to read the minimap's shape too early and stayed on the ring.
- **Confirmations** before deleting a character's saved data and removing a friend.
- The name is written **QuestTogetherApart** everywhere.
- Debug data: whether the game gives objectives for quests not in the log.

## 0.1-test.01

The first real build: friend sync, the party quest log and options.

- **Party Quest Log** (`/qta`, the minimap button): you, your party and the friends' characters you choose. **Quests**: every quest in anyone's log by zone, with each person's state (done, ready, progress, not done). **Catch up**: what a friend has in their log that you don't, and what they've completed that you haven't, lowest level first, with quest names fetched from the game. Drawn once per update, never piece by piece.
- **Friend sync**: pair once (`/qta pair`, or the Friends page); all your characters are shared (the one you're on first, then the highest levels), only what changed is sent. **Private characters** aren't saved or shared, and friends delete their copy. One identity per Battle.net account: your other computers pair by themselves with your Battle.net friends; a friend not paired on the computer you're on is told so, never ignored.
- **Party**: party members with QuestTogetherApart share their current quests while grouped; QuestTogether users are recognised (nothing is sent to them); the earlier QuestTogetherApart is recognised as an old version.
- **Options** (`/qta options`, right-click the minimap button, Options > AddOns): minimap button, QuestTogether recognition, debug data, paired friends, your characters (private, delete), theme (Apart, Dark, Light), accent colour (Forever blue, gold, class colour), opacity and scale.
- **Minimap button**: our own scroll icon, tinted with the accent colour, dragged around the minimap.
- Debug data: full QuestTogether messages per type, the character friends list, sync and snapshot logs.

## 0.1-test.00

First build of the new QuestTogetherApart, written from scratch (not a fork of QuestTogether).

- Collects debug data only (`/qta debug on`), into its own file: what the game tells addons about your friends lists, quest titles and levels, completed quests, party members' quests, and QuestTogether's messages in your party. The party quest log, friend sync and options come in the next builds.
- Replaces the earlier QuestTogetherApart (the QuestTogether fork, `10.5.x-apart.n`): its sync data (paired friends and their saved progress, your characters, whether debug data was on) is carried over once; all of its other settings are dropped.
- With QuestTogether installed, QuestTogetherApart stays off and offers to disable QuestTogether for the character and reload.
