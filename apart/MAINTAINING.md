<!-- SPDX-License-Identifier: GPL-3.0-only -->
# Maintaining QuestTogether Apart

The fork follows upstream QuestTogether (`upstream` remote,
https://github.com/AlexAllocated/QuestTogether) and keeps its own changes small:

- **Names** are changed only by `apart/rename.py`, never by hand. It is
  deterministic and idempotent: running it twice changes nothing.
- **Our behaviour** lives in our own files (`ApartDefaults.lua`,
  `ApartDevData.lua`, `ApartQuestie.lua`, `ApartSync.lua`, `ApartCompare.lua`,
  `ApartOptions.lua`, `ApartWindow.lua`, `ApartTheme.lua`, `ApartAlts.lua`, loaded last by the `.toc`, and
  `ApartTranslate.lua`, loaded right after `Localization.lua`), which wrap
  upstream functions instead of editing them. `rename.py` keeps them in the `.toc`.
- **Edits to upstream files** are few and marked `QuestTogether Apart`
  (`grep -n "QuestTogether Apart" *.lua` lists them): `Settings.lua` (the default
  profile is "Universal"), `Options.lua` (two controls on the Developer page, the
  window scale slider from 60%, "Apart" in the theme list), `SettingsCatalog.lua`
  and `WindowLayout.lua` (window scale from 60%), `QuestCompareFilters.lua` (no
  zone submenu in the Filters menu, one-choice markers, an orange "RESET filters",
  the "Include unknown zones" rule, "Current zone" with an unknown own zone),
  `QuestCompareWindow.lua` (quest titles ask for their colour as "questTitle").
- **Never assign a global** from our files (only add our own keys, e.g.
  `StaticPopupDialogs.QUESTTOGETHERAPART_SYNC_REQUEST`): a write taints Blizzard's UI.
- **Never change anything on the wire**: the `QuestTogether3` addon prefix, the
  chat-channel names, message formats and protocol versions stay upstream's, so
  players running the original keep working with us. The version sent to other
  clients is the upstream base (`ApartDefaults.lua` strips `-apart.<n>`). The
  friend sync (`ApartSync.lua`) uses its own addon prefix, `QTApart1`, by whisper
  between paired players only.

## Updating to a new upstream release

```sh
git fetch upstream --tags
git merge v10.x.y                 # the upstream release tag
```

Merge conflicts appear only where upstream changed a line we renamed or edited.
For a renamed line, take upstream's side; the rename script re-applies the name.
For our marked edits, keep ours. Then:

```sh
echo 10.x.y-apart.0 > apart/VERSION
python3 apart/rename.py           # re-applies every rename and the .toc fields
```

Check the result: `git diff` should show only renames and our marked edits on
top of upstream, and the wire strings above must be unchanged.

## Tests (Lua 5.1 or LuaJIT, from the repository root)

```sh
lua apart/run-upstream-tests.lua  # upstream's full suite with upstream's defaults
lua apart/test_apart.lua          # our defaults, profile, version, dev data, Questie adapter
lua apart/test_sync.lua           # friend sync between two addon instances, and a loaded friend in the Party Quest Log
lua scripts/test_loader.lua       # startup and on-demand loading
```

Upstream's suite asserts upstream's default settings, so the runner skips
`ApartDefaults.lua`. Three tests are expected to fail, each a deliberate
difference: two profile tests in `scripts/regression_core_state.lua` (after a
profile is deleted, a character falls back to "Universal" instead of a profile
named after itself), and "quest area and level filters combine ..." in
`scripts/regression_quest_compare.lua` (Reset puts the zone back to the current
zone, not "all").

## Releasing

Versions are `<upstream version>-apart.<n>`. Set `apart/VERSION`, run
`apart/rename.py`, commit, tag `v<version>`, then `apart/build-zip.sh <version>`
builds `QuestTogetherApart-<version>-forever.zip` for a GitHub pre-release.
