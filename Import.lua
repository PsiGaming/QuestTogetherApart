-- QuestTogetherApart: the saved data's layout, and the one-time import from the earlier QuestTogetherApart (a fork
-- of QuestTogether, versions 10.5.x-apart.n), which saved into the same QuestTogetherApartDB. From its file only the
-- sync data is taken (paired friends and their characters' progress, your own characters, the friends loaded in the
-- party quest log, characters left out of alt tracking, and whether debug data was on); all of its settings are
-- dropped. Its sync data is also kept unchanged in `legacy` as a safety net, until the import is removed.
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
--   importInfo   what the import found; legacy  the fork's sync data as it was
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

local function Keys(t)
  local out = {}
  for k, v in pairs(type(t) == "table" and t or {}) do
    if v then out[k] = true end
  end
  return out
end

local function Quests(list)
  local out = {}
  for _, q in ipairs(type(list) == "table" and list or {}) do
    if type(q) == "table" and tonumber(q.id) then
      local objectives = {}
      for _, o in ipairs(type(q.objectives) == "table" and q.objectives or {}) do
        if type(o) == "table" then
          objectives[#objectives + 1] = { text = o.text, finished = o.finished, current = o.current,
            required = o.required }
        end
      end
      out[#out + 1] = { id = tonumber(q.id), title = q.title, complete = q.complete == true, objectives = objectives }
    end
  end
  return out
end

-- A fork snapshot in the new layout. An empty completed list is left out (unknown), never stored as "none done":
-- the fork could save an empty list by mistake over a good one.
local function Snapshot(c, info)
  if type(c) ~= "table" then return nil end
  local count = tonumber(c.completedCount) or 0
  local hasCompleted = type(c.completed) == "string" and c.completed ~= "" and count > 0
  if not hasCompleted and info then info.emptyCompleted = info.emptyCompleted + 1 end
  return {
    class = c.class, level = tonumber(c.level), quests = Quests(c.quests), syncedAt = tonumber(c.syncedAt),
    revision = c.revision, completed = hasCompleted and c.completed or nil,
    completedCount = hasCompleted and count or nil,
  }
end

local function IsFork(old)
  return old.schema == nil and (type(old.global) == "table" or type(old.profiles) == "table"
    or type(old.profile) == "table" or type(old.profileKeys) == "table")
end

local function DebugWasOn(old)
  if type(old.profile) == "table" and old.profile.apartCollectDevData == true then return true end
  for _, profile in pairs(type(old.profiles) == "table" and old.profiles or {}) do
    if type(profile) == "table" and profile.apartCollectDevData == true then return true end
  end
  return false
end

local function Import(old)
  local db = Fresh()
  local info = { kind = "fork", at = time(), people = 0, friendCharacters = 0, mine = 0, emptyCompleted = 0,
    private = 0, keptAccountID = false }
  local s = type(old.global) == "table" and type(old.global.apartSync) == "table" and old.global.apartSync or {}
  if type(s.accountID) == "string" and s.accountID ~= "" then
    db.accountID = s.accountID
    info.keptAccountID = true
  end
  for id, p in pairs(type(s.people) == "table" and s.people or {}) do
    if type(p) == "table" then
      local person = { name = p.name, addedAt = tonumber(p.addedAt), known = Keys(p.known), characters = {} }
      for name, c in pairs(type(p.characters) == "table" and p.characters or {}) do
        person.characters[name] = Snapshot(c, info)
        info.friendCharacters = info.friendCharacters + 1
      end
      db.people[id] = person
      info.people = info.people + 1
    end
  end
  for name, c in pairs(type(s.mine) == "table" and s.mine or {}) do
    db.mine[name] = Snapshot(c, info)
    info.mine = info.mine + 1
  end
  for name, c in pairs(type(s.myCharacters) == "table" and s.myCharacters or {}) do
    if type(c) == "table" then db.characters[name] = { class = c.class, level = tonumber(c.level) } end
  end
  db.private = Keys(s.ignoredAlts)
  for _ in pairs(db.private) do info.private = info.private + 1 end
  db.loaded = Keys(s.loaded)
  db.debug = DebugWasOn(old)
  info.debug = db.debug
  db.legacy = { importedAt = info.at, apartSync = s }
  db.importInfo = info
  return db, info
end

-- The saved data to use, from what the game loaded (`old`, nil on a first start). Returns the data and what was
-- done: kind "fresh" (nothing there), "current" (already this layout), "fork" (imported) or "unknown" (a table of
-- another layout: replaced).
function A:PrepareDB(old)
  if type(old) ~= "table" then return Fresh(), { kind = "fresh" } end
  if old.schema == A.SCHEMA then
    for key, value in pairs(Fresh()) do
      if old[key] == nil then old[key] = value end
    end
    -- Was an on / off checkbox.
    if type(old.share.accept) ~= "string" then old.share.accept = old.share.accept and "on" or "off" end
    -- Replaced by tooltips.nearby, so everyone starts with its default.
    old.tooltips.gameListed = nil
    old.tooltips.nearby = old.tooltips.nearby or "show"
    local escort = old.escort
    if not escort.offByDefault then escort.window, escort.chat, escort.offByDefault = false, false, true end
    return old, { kind = "current" }
  end
  if IsFork(old) then return Import(old) end
  return Fresh(), { kind = "unknown" }
end
