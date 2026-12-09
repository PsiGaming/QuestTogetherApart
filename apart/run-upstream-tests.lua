-- SPDX-License-Identifier: GPL-3.0-only
-- Run upstream's offline suite against the fork with upstream's defaults:
-- the suite asserts upstream's default settings, which ApartDefaults.lua
-- changes on purpose, so that one file is skipped here. Everything else
-- (the rename, ApartDevData.lua, ApartQuestie.lua, our edits) is loaded.
-- Run from the repository root: lua apart/run-upstream-tests.lua [mode] [client]
-- Expected failures, each a deliberate difference from upstream:
--   two profile tests in scripts/regression_core_state.lua: a character whose
--   profile was deleted falls back to "Universal";
--   "quest area and level filters combine ..." in scripts/regression_quest_compare.lua:
--   Reset puts the zone back to the current zone, not "all".
local realLoadfile = loadfile
loadfile = function(path, ...)
	if type(path) == "string" and path:match("ApartDefaults%.lua$") then
		return function() end
	end
	return realLoadfile(path, ...)
end
arg = { [0] = "scripts/test.lua", ".", arg and arg[1], arg and arg[2] }
dofile("scripts/test.lua")
