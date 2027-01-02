-- QuestTogetherApart: core. Saved data, events, the debug companion and /qta.
-- Everything waits for PLAYER_LOGIN: by then every addon that loads at login has loaded (so the QuestTogether
-- check in Conflict.lua is reliable) and the saved variables are in.

local ADDON, A = ...
_G.QuestTogetherApart = A

A.name = ADDON
A.version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
A.SCHEMA = 1

function A:Print(text)
  print("|cff33ff99QuestTogetherApart|r: " .. text)
end

-- A random ID of 18 hex digits.
function A.RandomID()
  return string.format("%06x%06x%06x", math.random(0, 0xffffff), math.random(0, 0xffffff), math.random(0, 0xffffff))
end

-- Debug data: the companion QuestTogetherApart_Debug (same zip, loaded on demand) sets A.debugSink when it loads.
-- Until then A:Debug does nothing.
function A:Debug(kind, data)
  local sink = self.debugSink
  if sink then pcall(sink, kind, data) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}

-- A:On(event, fn): fn(event, ...) runs on every `event`. Several handlers per event are fine. Returns false when
-- this game build doesn't know the event (registering it would be an error).
function A:On(event, fn)
  if not handlers[event] then
    if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return false end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
  return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event]) do
    local ok, err = pcall(fn, event, ...)
    if not ok then
      A:Print("error in " .. event .. ": " .. tostring(err))
      A:Debug("error", { where = event, message = tostring(err) })
    end
  end
end)

-- Runs fn now, or after combat if in combat.
local afterCombat = {}
function A:OutOfCombat(fn)
  if not InCombatLockdown() then return fn() end
  afterCombat[#afterCombat + 1] = fn
end
A:On("PLAYER_REGEN_ENABLED", function()
  local list = afterCombat
  afterCombat = {}
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn)
    if not ok then A:Debug("error", { where = "after combat", message = tostring(err) }) end
  end
end)

---------------------------------------------------------------------------
-- Debug companion
---------------------------------------------------------------------------

function A:LoadDebug()
  self:OutOfCombat(function()
    if self.debugSink then return end
    local ok, loaded, reason = pcall(C_AddOns.LoadAddOn, "QuestTogetherApart_Debug")
    if not ok or not loaded then
      self:Print("couldn't load QuestTogetherApart_Debug (" .. tostring(ok and reason or loaded) .. "): is it installed "
        .. "and enabled in the AddOns list?")
    end
  end)
end

function A:SetDebug(on)
  self.db.debug = on and true or false
  if on then self:LoadDebug() end
end

-- Empties the debug file. With collecting off the companion isn't loaded: it's loaded just to clear its file
-- (it records nothing while off).
function A:ClearDebug()
  self:OutOfCombat(function()
    if not self.debugClear then pcall(C_AddOns.LoadAddOn, "QuestTogetherApart_Debug") end
    if self.debugClear then self.debugClear()
    else self:Print("couldn't load QuestTogetherApart_Debug: is it installed and enabled in the AddOns list?") end
  end)
end

---------------------------------------------------------------------------
-- Login
---------------------------------------------------------------------------

A:On("PLAYER_LOGIN", function()
  A.conflict = A:FindConflict()
  if A.conflict then
    A.off = true
    A:ShowConflict()
    return
  end
  A.db, A.importInfo = A:PrepareDB(QuestTogetherApartDB)
  QuestTogetherApartDB = A.db
  if A.importInfo.kind == "fork" then
    A:Print("carried over your sync data from the earlier QuestTogetherApart; its other settings were dropped. "
      .. "/qta status for details.")
  end
  if A.db.debug then A:LoadDebug() end
  A:StartSync()
  A:SetupOptions()
  A:UpdateMinimapButton()
end)

---------------------------------------------------------------------------
-- /qta
---------------------------------------------------------------------------

local function Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

local function Status()
  A:Print("version " .. A.version .. ".")
  local info = A.db.importInfo
  if info and info.kind == "fork" then
    print(string.format("   Carried over from the earlier QuestTogetherApart (%s): %d paired friend(s) with %d "
      .. "character(s), %d of your characters (%d without completed quests), %d private.",
      date("%Y-%m-%d %H:%M", info.at), info.people, info.friendCharacters, info.mine, info.emptyCompleted,
      info.private))
  end
  print("   Paired friends: " .. Count(A.db.people) .. ", your characters saved: " .. Count(A.db.mine))
  print("   Debug data: " .. (A.db.debug and "on (/qta debug off)" or "off (/qta debug on)"))
end

SLASH_QUESTTOGETHERAPART1 = "/qta"
SlashCmdList.QUESTTOGETHERAPART = function(input)
  local command, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if A.off then
    A:ShowConflict()
    return
  end
  if not A.db then return end
  if command == "" then
    A:TogglePartyLog()
  elseif command == "status" then
    Status()
  elseif command == "options" or command == "settings" or command == "config" then
    A:ToggleOptions()
  elseif command == "pair" then
    -- Names keep their case: take them from the original input.
    local name = (input or ""):match("^%s*%S+%s+(.-)%s*$")
    A:RequestFriend(name ~= "" and name or nil)
  elseif command == "query" then
    -- Names keep their case: take them from the original input.
    A:QueryFromText((input or ""):match("^%s*%S+%s+(.-)%s*$"))
  elseif command == "link" then
    A:ShowLinkQuest((input or ""):match("^%s*%S+%s+(.-)%s*$"))
  elseif command == "private" then
    local me = A.U.MyName()
    if rest == "on" or rest == "off" then A:SetPrivate(me, rest == "on") end
    A:Print(me .. " is " .. (A.db.private[me] and "private: not saved or shared." or "tracked and shared with "
      .. "your paired friends.") .. " /qta private on | off")
  elseif command == "debug" then
    if rest == "on" then
      A:SetDebug(true)
      A:Print("debug data on: collected into QuestTogetherApart_Debug.lua (written on /reload or logout).")
    elseif rest == "off" then
      A:SetDebug(false)
      A:Print("debug data off: nothing more is recorded; the companion isn't loaded from the next /reload.")
    elseif rest == "clear" then
      A:ClearDebug()
    else
      A:Print("debug data is " .. (A.db.debug and "on" or "off") .. ". /qta debug on | off | clear")
    end
  else
    A:Print("commands: /qta (party quest log), /qta options, /qta status, /qta pair [character name], "
      .. "/qta query <character name> <quest ID>, /qta link [quest name or ID], /qta private on | off, /qta debug on | off | clear")
  end
end
