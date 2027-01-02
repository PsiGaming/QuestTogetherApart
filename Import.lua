-- QuestTogetherApart: the saved data's layout, its defaults, and small conversions of older data.
--
-- Layout (schema 1):
--   schema, installID (this installation), accountID (sync identity, Sync.lua), aliases (earlier IDs of ours),
--   debug, qtCompat, questieCompat, minimap { angle, hide }, ui { theme, accent, opacity, scale }, quests[id] =
--   { t, l } (titles and levels seen), catchup { the catch-up view's filters }, hiddenQuests[id],
--   hiddenNames[title], removed[id], kept[name] and playerAddons[name] (Players.lua), trackerFocus and
--   automation { leaderFocus } (Focus.lua), tooltips { nearby = "show" | "game", times = "long" | "short",
--   priest = "white" | "lavender" | "cream" } and tipPicks[your character][friend's id] = "off" | their character
--   (unset: "Online Char", automatic) (Tooltips.lua),
--   carrier { receive, send, scope = "online" | "party", limit (friends offered, 0: all), hops } and grant { hash,
--   at } (our own grant list's date; Carrier.lua), share (Sharing.lua), announce (Announce.lua),
--   escort { window, sound, chat, countdown, point, offByDefault } (Escort.lua; offByDefault: window and chat have
--   been turned off once in data from when both were on by default),
--   collapsed[section] (folded sections of the party quest log: "zone:<name>", "catchup:inLog", "catchup:done")
--   people[id]   paired friends: name, addedAt, known[character], characters[character] = snapshot
--   mine[name]   your own characters' snapshots
--   characters[name]  your characters' class and level
--   private[name]  your characters that are not tracked or shared
--   loaded[name]   friends' characters shown in the party quest log
-- A snapshot: class, level, completed (completed quest IDs, ascending, each the base-36 difference from the one
-- before, joined by "."), completedCount, quests[] = { id, title, complete, objectives[] = { text, finished,
-- current, required } }, syncedAt, revision.

local _, A = ...

local function Fresh()
  return {
    schema = A.SCHEMA, installID = A.RandomID(), accountID = A.RandomID(), debug = false, qtCompat = true,
    questieCompat = true, people = {}, mine = {}, characters = {}, private = {}, loaded = {}, aliases = {}, quests = {},
    minimap = { angle = 225, hide = false },
    ui = { theme = "apart", accent = "forever", opacity = 0.92, scale = 1 },
    catchup = { belowTarget = 15, minLevel = 10, hideProfession = true, hideOtherClass = true, hideOtherRace = true,
      hideUnnamed = true, showHidden = false },
    hiddenQuests = {}, hiddenNames = {}, collapsed = {}, kept = {}, playerAddons = {},
    trackerFocus = true, automation = { leaderFocus = false }, tooltips = { nearby = "show", times = "long", priest = "white" },
    tipPicks = {},
    carrier = { receive = true, send = true, scope = "online", limit = 25, hops = 3 },
    share = { accept = "off", givers = false, push = false, request = "ask", join = true },
    escort = { window = false, sound = true, chat = false, countdown = 10, offByDefault = true },
    announce = { chat = "off", news = false, accepted = true, progress = true, every = false, ready = true,
      turnedIn = true, abandoned = true },
  }
end

-- The saved data to use, from what the game loaded (`old`, nil on a first start). Returns the data and what was
-- done: kind "fresh" (nothing there), "current" (already this layout) or "unknown" (a table of another layout: replaced).
function A:PrepareDB(old)
  if type(old) ~= "table" then return Fresh(), { kind = "fresh" } end
  if old.schema == A.SCHEMA then
    for key, value in pairs(Fresh()) do
      if old[key] == nil then old[key] = value end
    end
    -- From importing an earlier addon's data.
    old.legacy, old.importInfo = nil, nil
    -- Was an on / off checkbox.
    if type(old.share.accept) ~= "string" then old.share.accept = old.share.accept and "on" or "off" end
    -- Replaced by tooltips.nearby, so everyone starts with its default.
    old.tooltips.gameListed = nil
    old.tooltips.nearby = old.tooltips.nearby or "show"
    local escort = old.escort
    if not escort.offByDefault then escort.window, escort.chat, escort.offByDefault = false, false, true end
    return old, { kind = "current" }
  end
  return Fresh(), { kind = "unknown" }
end
