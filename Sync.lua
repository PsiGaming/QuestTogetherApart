-- QuestTogetherApart: sync with paired friends, and the party.
--
-- Identity: the account ID is a hash of the player's BattleTag, salted, so every computer of the same Battle.net
-- account has the same ID and the tag itself is never sent or saved. Without a BattleTag, the saved random ID.
-- Earlier IDs of ours (the random ones, the fork's) are kept as aliases and sent along, so friends who paired with
-- an old ID find us.
--
-- Messages: whispers (paired friends) or party/raid messages, on the prefix QTApart1, split into pieces of PIECE
-- characters with a "<id>:<n>/<total>:" header, SEND_RATE pieces a second. A message is "<wire>^<op>^<fields...>";
-- a different wire version (or the earlier fork's messages, which have none) is only recognised, never read.
--   PING / PONG  accountID, installID, version, aliases, the account ID we have for them, current character,
--                manifest (character`level`hash`date, ~), private characters (~): friends forget their data, and
--                two fields of Carrier Sync's (Carrier.lua, with its own messages)
--   PULL         accountID, character names (~), in the order wanted
--   DATA         accountID, character, snapshot (QuestLog.lua)
--   HI           accountID, version (to the party on joining a group or logging in; see "The party")
--   PARTY        accountID, version, private, snapshot of the current character (to the party, kept only in
--                memory unless the sender is paired); a completed list of "=" means unchanged. Then "C": the sender
--                knows CHANGE (also after a HI's version)
--   CHANGE       accountID, when, private, level, which parts are whole ("L" turned-in list, "Q" quest log), quests
--                turned in, quests gone from the log (IDs with "."), quests new or changed in the log, hash of the list,
--                hash of the log: to the party after a change of ours ("The party")
--   NEED         accountID, parts: our copy of their list ("L") or log ("Q") doesn't match; they send it whole
--   QUEST        accountID, "T" turned in / "A" accepted / "R" dropped, quest ID, when, the quest as in a snapshot (A):
--                to the party the moment it happens, ahead of everything else; the CHANGE that follows checks it
--   REQ / ACC    accountID, installID, version, aliases, characters (name`class`level, ~); DEC  accountID
--   NOTPAIRED    accountID: "you aren't paired with me on the computer I'm on now"
--   QUERY / ANSWER  one quest of one character, from anyone (Query.lua); FOCUS (Focus.lua) goes to the party
-- Pairing on a second computer of ours: a PING from a Battle.net friend who has us paired (the account ID they send
-- is ours) pairs silently, with one chat line; anyone else gets a prompt. Never ignored silently.

local _, A = ...
local U = A.U

local PREFIX = "QTApart1"
local WIRE = "2"
local PIECE = 240
local SEND_RATE = 4
-- The game's limit on addon messages, per prefix: BURST at once, then REGEN more a second; beyond it a message isn't sent
-- and the call returns 3. Whispers are exempt outside instances. (Warcraft Wiki, C_ChatInfo.SendAddonMessage, which
-- doesn't name Forever; the server can change the numbers.) At SEND_RATE a party message of more than 13 pieces
-- can't get through in one go, so: keep party messages small, and never send more than Allowance() says. RESERVE is
-- kept free for short messages (a quest turned in) while a long one is on its way.
local BURST, REGEN, RESERVE = 10, 1, 2
local PING_INTERVAL = 180
local GUESS_INTERVAL = 600
local PUSH_INTERVAL = 20
local REQUEST_LIFETIME = 900
local SALT = "QuestTogetherApart:account:"

A.peers = {}   -- sender -> { kind = "qta" | "fork" | "questtogether" | "newer", version, at }
A.party = {}   -- party member -> their current character's snapshot (memory only)
A.partyOps = {} -- op -> function(sender, fields): party messages handled by other files
A.anyoneOps = {} -- op -> function(sender, fields): whispers from anyone (paired or not), handled by other files
A.friendOps = {} -- op -> function(sender, person, fields): messages of paired friends, handled by other files

---------------------------------------------------------------------------
-- Identity
---------------------------------------------------------------------------

function A:SetupIdentity()
  local db = self.db
  db.aliases = db.aliases or {}
  local _, tag = U.Try(BNGetInfo)
  if type(tag) == "string" and tag ~= "" then
    local id = "b" .. U.Hash(SALT .. tag) .. U.Hash(tag .. ":" .. SALT)
    if db.accountID ~= id then
      if db.accountID then db.aliases[db.accountID] = true end
      db.accountID = id
    end
  end
  db.aliases[db.accountID] = nil
end

local function IsMe(id)
  return id ~= nil and id ~= "" and (id == A.db.accountID or A.db.aliases[id] == true)
end

local function Aliases(set)
  local out = {}
  for id in pairs(set or {}) do out[#out + 1] = id end
  table.sort(out)
  return table.concat(out, ",")
end

---------------------------------------------------------------------------
-- Sending and receiving
---------------------------------------------------------------------------

-- The queue: short messages to the group first, then PARTY and CHANGE, then whispers; each in the order they came.
local queue, ticker, counter = {}, nil, math.random(0, 4095)
-- What the game can answer when it doesn't send a message but will later: throttled (3, 8), no reason given (9), addon
-- messages off during a boss fight (11). How often to try that piece again, and seconds in between.
local REFUSED = { [3] = { 60, 1 }, [8] = { 60, 1 }, [9] = { 5, 1 }, [11] = { 400, 2 } }
local pausedUntil = 0
local allowance, allowanceAt, whispersCount = BURST, 0, 0 -- whispersCount: until when whispers count too
local function Allowance()
  local now = GetTime()
  allowance = math.min(BURST, allowance + (now - allowanceAt) * REGEN)
  allowanceAt = now
  return allowance
end
local function Counts(item)
  return item.channel ~= "WHISPER" or GetTime() < whispersCount or U.Try(IsInInstance) == true
end
-- The place in the queue of the first message that may go now.
local function Next()
  local left = Allowance()
  for n, item in ipairs(queue) do
    if not Counts(item) or left >= (item.rank == 1 and 1 or 1 + RESERVE) then return n end
  end
end
local whispered = {} -- character -> when we last whispered them (NotFoundFilter)

local function Pump()
  if GetTime() < pausedUntil then return end
  if #queue == 0 then
    if ticker then ticker:Cancel(); ticker = nil end
    return
  end
  local n = Next()
  if not n then return end
  local item = table.remove(queue, n)
  if item.channel == "WHISPER" then whispered[U.Name(item.target) or ""] = time() end
  local result = U.Try(C_ChatInfo.SendAddonMessage, PREFIX, item.text, item.channel, item.target)
  local again = REFUSED[result]
  if result == 3 then
    allowance = 0
    if item.channel == "WHISPER" then whispersCount = GetTime() + 60 end
  elseif not again and Counts(item) then
    allowance = allowance - 1
  end
  if again then
    item.tries = (item.tries or 0) + 1
    if item.tries == 1 or item.tries > again[1] then
      A:Debug("sync", { dir = item.tries == 1 and "refused" or "gave up", op = item.op, peer = item.target or item.channel,
        pieces = item.total, result = tostring(result), queued = #queue })
    end
    if item.tries <= again[1] then
      table.insert(queue, n, item)
      pausedUntil = GetTime() + again[2]
      return
    end
  end
  if item.first then
    A:Debug("sync", { dir = "sent", op = item.op, peer = item.target or item.channel, pieces = item.total,
      bytes = item.bytes, result = tostring(result), queued = #queue })
  end
end

-- Sends op with its fields to a character (whisper) or to the group (channel "PARTY" / "RAID").
local function Send(target, channel, op, ...)
  local fields = { WIRE, op, ... }
  for i, f in ipairs(fields) do fields[i] = tostring(f) end
  local text = table.concat(fields, "^")
  counter = counter + 1
  local id = string.format("%x", counter % 65536)
  local total = math.max(1, math.ceil(#text / PIECE))
  local rank = channel == "WHISPER" and 3 or (op == "PARTY" or op == "CHANGE") and 2 or 1
  local at = #queue + 1
  while at > 1 and queue[at - 1].rank > rank do at = at - 1 end
  for n = 1, total do
    table.insert(queue, at + n - 1, { rank = rank, target = target, channel = channel, op = op, first = n == 1, total = total, bytes = #text,
      text = id .. ":" .. n .. "/" .. total .. ":" .. text:sub((n - 1) * PIECE + 1, n * PIECE) })
  end
  if not ticker then ticker = C_Timer.NewTicker(1 / SEND_RATE, Pump) end
end
local function Whisper(target, op, ...) Send(target, "WHISPER", op, ...) end

-- A whisper of another file (wire, op, accountID, fields).
function A:Whisper(target, op, ...) Whisper(target, op, self.db.accountID, ...) end

local partial = {}
local Handle
A:On("CHAT_MSG_ADDON", function(_, prefix, message, channel, sender)
  if prefix ~= PREFIX or type(message) ~= "string" or not A.db then return end
  sender = U.Name(sender)
  if not sender or sender == U.MyName() then return end
  local id, n, total, piece = message:match("^(%x+):(%d+)/(%d+):(.*)$")
  n, total = tonumber(n), tonumber(total)
  if not id or not n or not total or n < 1 or n > total or total > 400 then return end
  local now = GetTime()
  for key, buffer in pairs(partial) do
    if now - buffer.at > 90 then partial[key] = nil end
  end
  local key = sender .. ":" .. channel .. ":" .. id
  local buffer = partial[key] or { parts = {}, count = 0, total = total, at = now }
  partial[key] = buffer
  if not buffer.parts[n] then buffer.parts[n], buffer.count = piece, buffer.count + 1 end
  if buffer.count < buffer.total then return end
  partial[key] = nil
  local text = table.concat(buffer.parts, "", 1, buffer.total)
  local fields = U.Split(text, "^")
  A:Debug("sync", { dir = "received", op = fields[2], wire = fields[1], peer = sender, channel = channel,
    pieces = total, bytes = #text, ms = math.floor((now - buffer.at) * 1000) })
  if fields[1] ~= WIRE then
    -- The earlier fork's messages start with their op; a number is another wire version.
    local kind = tonumber(fields[1]) and "newer" or "fork"
    A.peers[sender] = { kind = kind, version = kind == "fork" and "earlier QuestTogetherApart" or ("wire " .. fields[1]),
      at = time() }
    A:SeeAddon(sender, "qta", kind == "fork" and "earlier fork" or "newer")
    A:PeersChanged()
    return
  end
  Handle(sender, channel, fields)
end)

---------------------------------------------------------------------------
-- People
---------------------------------------------------------------------------

-- Moves the record kept under an old ID (`from`) into `into`: characters (the newer snapshot wins), known
-- characters, aliases; the old ID becomes an alias. Happens when someone was paired again under a new ID before
-- their client told us that the old ID is theirs too.
local function Merge(into, from, fromID)
  into.aliases = into.aliases or {}
  into.aliases[fromID] = true
  for id in pairs(from.aliases or {}) do into.aliases[id] = true end
  for name in pairs(from.known or {}) do into.known[name] = true end
  for name, c in pairs(from.characters or {}) do
    local mine = into.characters[name]
    if not mine or (c.syncedAt or 0) > (mine.syncedAt or 0) then into.characters[name] = c end
  end
  for name, at in pairs(from.seen or {}) do into.seen[name] = math.max(into.seen[name] or 0, at) end
  into.addedAt = math.min(into.addedAt or time(), from.addedAt or time())
end

-- The paired person this message is from: by account ID, or one of the aliases they send (their earlier IDs). A
-- person found under an old ID is moved to the new one; a second record under an old ID is merged into it.
local function PersonFor(accountID, aliases)
  local people = A.db.people
  local person = people[accountID]
  for _, alias in ipairs(U.Split(aliases or "", ",")) do
    local old = alias ~= "" and alias ~= accountID and people[alias]
    if old then
      people[alias] = nil
      if person then
        Merge(person, old, alias)
        A:Debug("sync", { dir = "merged", from = alias, into = accountID })
      else
        person = old
        person.aliases = person.aliases or {}
        person.aliases[alias] = true
        people[accountID] = person
      end
      A:FriendsChanged()
    end
  end
  return person
end

local function EncodeCharacters()
  local out = {}
  for name, c in pairs(A.db.characters) do
    if not A.db.private[name] then
      out[#out + 1] = U.Esc(name) .. "`" .. U.Esc(c.class) .. "`" .. tostring(c.level or "")
    end
  end
  return table.concat(out, "~")
end
local function DecodeCharacters(text)
  local list = {}
  for _, record in ipairs(U.Split(text, "~")) do
    local f = U.Split(record, "`")
    local name = U.Name(U.Unesc(f[1]))
    if name then list[name] = { class = U.Unesc(f[2]), level = tonumber(f[3]) } end
  end
  return list
end

local function AddPerson(accountID, sender, characters, aliases)
  if A.db.removed then A.db.removed[accountID] = nil end
  local person = A.db.people[accountID] or { name = sender, addedAt = time(), known = {}, characters = {}, seen = {},
    lastPing = {}, aliases = {} }
  A.db.people[accountID] = person
  person.known[sender] = true
  for name in pairs(characters or {}) do person.known[name] = true end
  for _, alias in ipairs(U.Split(aliases or "", ",")) do person.aliases[alias] = true end
  return person
end

-- Is `name` a character a Battle.net friend of ours is playing now (any kind of Battle.net friend)?
local function IsBattleNetFriend(name)
  for i = 1, (U.Try(BNGetNumFriends)) or 0 do
    for j = 1, U.Try(C_BattleNet.GetFriendNumGameAccounts, i) or 0 do
      local g = U.Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
      if type(g) == "table" and g.isOnline and U.Name(g.characterName) == name then return true end
    end
  end
  return false
end

local function Introduce()
  local _, class = UnitClass("player")
  local me = U.MyName()
  if me and not A.db.private[me] then
    A.db.characters[me] = A.db.characters[me] or {}
    A.db.characters[me].class, A.db.characters[me].level = class, UnitLevel("player")
  end
  return A.db.accountID, A.db.installID, A.version, Aliases(A.db.aliases), EncodeCharacters()
end

---------------------------------------------------------------------------
-- Pairing
---------------------------------------------------------------------------

local outgoing, prompted = {}, {}

function A:RequestFriend(target)
  target = U.Name(target)
  if not target and UnitIsPlayer("target") then target = U.Name(GetUnitName("target", true)) end
  if not target then self:Print("target a player, or type /qta pair <character name>."); return end
  if target == U.MyName() then self:Print("that is you."); return end
  outgoing[target:lower()] = time()
  Whisper(target, "REQ", Introduce())
  self:Print("pair request sent to " .. target .. ". They need to be online, with QuestTogetherApart, and to accept.")
end

local function Accept(sender, accountID, characters, aliases)
  local person = AddPerson(accountID, sender, characters, aliases)
  person.status = nil
  Whisper(sender, "ACC", Introduce())
  A:Print("you now sync quest progress with " .. sender .. ".")
  A:FriendsChanged()
  A:SyncSoon(2)
end

StaticPopupDialogs.QUESTTOGETHERAPART_PAIR = {
  text = "%s",
  button1 = ACCEPT,
  button2 = DECLINE,
  OnAccept = function(_, data)
    if data then prompted[data.sender] = nil; Accept(data.sender, data.accountID, data.characters, data.aliases) end
  end,
  OnCancel = function(_, data, reason)
    if not data then return end
    prompted[data.sender] = nil
    if reason == "clicked" then Whisper(data.sender, data.known and "NOTPAIRED" or "DEC", A.db.accountID) end
  end,
  timeout = 120,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

local function Prompt(sender, accountID, characters, aliases, known)
  if prompted[sender] then return end
  prompted[sender] = true
  local text = known
    and (sender .. " has you as a QuestTogetherApart sync friend, but you aren't paired on this computer.\n\n"
      .. "Pair here too?")
    or (sender .. " wants to sync quest progress with you (QuestTogetherApart).\n\nYou would each keep a copy of the "
      .. "other's completed and current quests, also while one of you is offline. Friends you're both paired with may "
      .. "bring them to you (Carrier Sync).")
  StaticPopup_Show("QUESTTOGETHERAPART_PAIR", text, nil,
    { sender = sender, accountID = accountID, characters = characters, aliases = aliases, known = known })
end

-- Removing a friend sticks: their client still has us paired, so their pings get "not paired" (no silent
-- re-pairing) until one of you sends a new pair request.
function A:RemoveFriend(accountID)
  local person = self.db.people[accountID]
  if not person then return end
  self.db.people[accountID] = nil
  self.db.removed = self.db.removed or {}
  self.db.removed[accountID] = true
  for alias in pairs(person.aliases or {}) do self.db.removed[alias] = true end
  for name in pairs(person.known) do self.db.loaded[name] = nil end
  self:Print("you no longer sync with " .. tostring(person.name) .. ".")
  self:FriendsChanged()
end

---------------------------------------------------------------------------
-- Syncing
---------------------------------------------------------------------------

local function Manifest()
  local out = {}
  for name, s in pairs(A.db.mine) do
    if not A.db.private[name] then
      out[#out + 1] = table.concat({ U.Esc(name), tostring(s.level or ""), s.hash or "", tostring(s.syncedAt or "") }, "`")
    end
  end
  return table.concat(out, "~")
end
local function PrivateList()
  local out = {}
  for name in pairs(A.db.private) do out[#out + 1] = U.Esc(name) end
  return table.concat(out, "~")
end

local function Ping(person, target, op, theirID)
  person.lastPing[target] = time()
  Whisper(target, op or "PING", A.db.accountID, A.db.installID, A.version, Aliases(A.db.aliases), theirID or "",
    U.Esc(U.MyName()), Manifest(), PrivateList(), A:CarrierPingFields(person))
end
function A:PingFriend(id, person, name) Ping(person, name, "PING", id) end
local function IDFor(person)
  for id, p in pairs(A.db.people) do
    if p == person then return id end
  end
end

-- One pull at a time per character, until its data arrives (or 60 seconds pass).
local pulling = {}
function A:IsPulling(name) return time() - (pulling[name] or 0) <= 60 end
local function PullChanged(person, sender, current, manifest)
  local wanted, confirmed = {}, false
  for _, record in ipairs(U.Split(manifest, "~")) do
    local f = U.Split(record, "`")
    local name = U.Name(U.Unesc(f[1]))
    if name then
      person.known[name] = true
      local stored = person.characters[name]
      local date = tonumber(f[4])
      if stored and stored.hash == f[3] then
        -- What we have is what they have: its date is theirs, and a copy a friend brought is now confirmed.
        if date and date >= (stored.syncedAt or 0) and (date > (stored.syncedAt or 0) or (stored.hops or 0) > 0) then
          stored.syncedAt, stored.hops, stored.via = date, nil, nil
          confirmed = true
        end
      elseif not A:IsPulling(name) and not (stored and date and date < (stored.syncedAt or 0)) then
        -- (An older one, from another computer of theirs, isn't asked for.)
        wanted[#wanted + 1] = { name = name, level = tonumber(f[2]) or 0, current = name == current }
      end
    end
  end
  if confirmed then A:FriendDataChanged() end
  -- The character they're on first, then the highest levels.
  table.sort(wanted, function(a, b)
    if a.current ~= b.current then return a.current end
    if a.level ~= b.level then return a.level > b.level end
    return a.name < b.name
  end)
  if #wanted == 0 then return end
  local names = {}
  for i, w in ipairs(wanted) do
    names[i] = U.Esc(w.name)
    pulling[w.name] = time()
  end
  Whisper(sender, "PULL", A.db.accountID, table.concat(names, "~"))
end

local function Forget(person, list)
  local changed = false
  for _, name in ipairs(U.Split(list or "", "~")) do
    name = U.Name(U.Unesc(name))
    if name and person.characters[name] then
      person.characters[name] = nil
      A.db.loaded[name] = nil
      changed = true
    end
  end
  if changed then A:FriendDataChanged() end
end
function A:ForgetCharacters(person, list) Forget(person, list) end

-- A snapshot for one of a person's characters: kept if it's newer than the one stored (a friend's characters can
-- come from several of their computers).
local function Store(person, name, snapshot)
  local stored = person.characters[name]
  if stored and (stored.syncedAt or 0) > (snapshot.syncedAt or 0) then return false end
  person.characters[name] = snapshot
  for _, q in ipairs(snapshot.quests) do A:RememberQuest(q.id, q.title, q.level) end
  return true
end
function A:StoreSnapshot(person, name, snapshot) return Store(person, name, snapshot) end

-- `checks`: they know CHANGE ("C" in their HI or PARTY; kept while we only see other messages of theirs).
local function Peer(sender, version, checks)
  local before = A.peers[sender]
  if checks == nil then checks = before and before.version == version and before.checks end
  A.peers[sender] = { kind = "qta", version = version, at = time(), checks = checks }
  A:SeeAddon(sender, "qta", version)
  A:PeersChanged()
end

-- The turned-in list a PARTY's "=" stands for: the one we have with as many quests as they say (`count`). Without one, a
-- PARTY of theirs got lost: the newest we have, and false.
local function ListOf(sender, person, count)
  local newest
  for _, s in pairs({ A.party[sender] or false, person and person.characters[sender] or false }) do
    if s and s.completed then
      if s.completedCount == count then return s, true end
      if not newest or (s.syncedAt or 0) > (newest.syncedAt or 0) then newest = s end
    end
  end
  return newest, false
end

-- Asks them for what we lack, a few times until it comes: the whole of `parts` (NEED), or without `parts` a PARTY with
-- everything (a HI, which every version answers). `paired`: their whole snapshot by whisper (PULL) instead, as versions
-- without CHANGE can't get a long PARTY through the game's limit.
local ASK_AGAIN, ASKS = 25, 4
local asking = {} -- sender -> { times asked, parts }
local function AskFor(sender, parts, delay, paired)
  local this = asking[sender]
  if this then this.parts = parts; return end
  this = { times = 0, parts = parts }
  asking[sender] = this
  local function Ask()
    if asking[sender] ~= this then return end
    if this.times >= ASKS or not U.GroupUnit(sender) then asking[sender] = nil; return end
    this.times = this.times + 1
    A:Debug("sync", { dir = "list missing, asked", parts = this.parts, peer = sender, times = this.times })
    if this.parts then Whisper(sender, "NEED", A.db.accountID, this.parts)
    elseif paired then Whisper(sender, "PULL", A.db.accountID, U.Esc(sender))
    else Whisper(sender, "HI", A.db.accountID, A.version, "C") end
    C_Timer.After(ASK_AGAIN, Ask)
  end
  if delay then C_Timer.After(delay, Ask) else Ask() end
end

-- A party member's snapshot, newer than the one we have.
local function SetParty(sender, snapshot)
  A:OnPartySnapshot(sender, A.party[sender], snapshot)
  A.party[sender] = snapshot
  A:FriendDataChanged()
end

local answered = {} -- party members whose HI we answered with our PARTY: their PARTY needs no answer
Handle = function(sender, channel, f)
  local op, accountID = f[2], f[3]
  -- Party messages of other files (Focus.lua): A.partyOps[op](sender, fields), group members only.
  if A.partyOps[op] then
    if channel == "PARTY" or channel == "RAID" then A.partyOps[op](sender, f) end
    return
  end
  -- Whispers of other files from anyone (Query.lua).
  if A.anyoneOps[op] then
    if channel == "WHISPER" then A.anyoneOps[op](sender, f) end
    return
  end
  if op == "HI" then
    Peer(sender, f[4], f[5] == "C")
    answered[sender] = true
    A:SendParty(2, true)
    return
  end
  if op == "NEED" then
    if U.GroupUnit(sender) then A:SendParts(f[4] or "") end
    return
  end
  if op == "PARTY" then
    Peer(sender, f[4], f[13] == "C")
    if not A.party[sender] and not answered[sender] then A:SendParty(2, true) end
    answered[sender] = nil
    local unchanged = f[10] == "="
    if unchanged then f[10] = "" end
    local snapshot, before, person = A:SnapshotFromFields(f, 6), A.party[sender], PersonFor(accountID)
    if unchanged then
      local list, same = ListOf(sender, person, snapshot.completedCount)
      snapshot.completed, snapshot.completedCount = list and list.completed, list and list.completedCount
      if same then
        asking[sender] = nil
      else
        -- Not what their hash stands for: the next ping finds it different and fetches it.
        snapshot.hash = nil
        AskFor(sender, nil, nil, person ~= nil)
      end
    else
      asking[sender] = nil
    end
    -- Older than what we have (a QUEST overtook it): the next PARTY has both. Only a little older: their clock may
    -- have changed (another computer).
    local age = before and (before.syncedAt or 0) - (snapshot.syncedAt or 0) or -1
    if (age > 0 or (age == 0 and before.quick)) and age < 30 then return end
    SetParty(sender, snapshot)
    for _, q in ipairs(snapshot.quests) do A:RememberQuest(q.id, q.title, q.level) end
    -- A private character's data is for the party view only, never stored.
    if person and f[5] ~= "1" then Store(person, sender, snapshot) end
    return
  end
  if op == "REQ" then
    Peer(sender, f[5])
    if A.db.people[accountID] then Accept(sender, accountID, DecodeCharacters(f[7]), f[6])
    else Prompt(sender, accountID, DecodeCharacters(f[7]), f[6], false) end
    return
  end
  if op == "ACC" or op == "DEC" then
    local asked = outgoing[sender:lower()]
    if not asked or time() - asked > REQUEST_LIFETIME then return end
    outgoing[sender:lower()] = nil
    if op == "DEC" then A:Print(sender .. " declined the pair request."); return end
    Peer(sender, f[5])
    AddPerson(accountID, sender, DecodeCharacters(f[7]), f[6])
    A:Print(sender .. " accepted: you now sync quest progress.")
    A:FriendsChanged()
    A:SyncSoon(2)
    return
  end
  local person = PersonFor(accountID, (op == "PING" or op == "PONG") and f[6] or nil)
  if op == "PING" and not person then
    Peer(sender, f[5])
    if A.db.removed and A.db.removed[accountID] then
      Whisper(sender, "NOTPAIRED", A.db.accountID)
      return
    end
    if IsMe(f[7]) then
      -- They have our account paired (from another computer of ours).
      if IsBattleNetFriend(sender) then
        person = AddPerson(accountID, sender, nil, f[6])
        A:Print(sender .. ": paired on this computer too (already paired with your account).")
        A:FriendsChanged()
      else
        Prompt(sender, accountID, nil, f[6], true)
        Whisper(sender, "NOTPAIRED", A.db.accountID)
        return
      end
    else
      Whisper(sender, "NOTPAIRED", A.db.accountID)
      return
    end
  end
  if not person then
    A:Debug("sync", { dir = "ignored", op = op, peer = sender })
    return
  end
  person.known[sender] = true
  person.seen = person.seen or {}
  person.seen[sender] = time()
  if op == "PING" or op == "PONG" then
    Peer(sender, f[5])
    person.version, person.current, person.status = f[5], U.Name(U.Unesc(f[8])), nil
    for _, alias in ipairs(U.Split(f[6], ",")) do if alias ~= "" then person.aliases[alias] = true end end
    Forget(person, f[10])
    PullChanged(person, sender, person.current, f[9])
    if op == "PING" then Ping(person, sender, "PONG", accountID) end
    A:OnFriendPing(accountID, person, sender, f[11], f[12])
  elseif A.friendOps[op] then
    A.friendOps[op](sender, person, f)
  elseif op == "PULL" then
    for _, name in ipairs(U.Split(f[4], "~")) do
      name = U.Name(U.Unesc(name))
      local s = name and not A.db.private[name] and A.db.mine[name]
      if s then Whisper(sender, "DATA", A.db.accountID, U.Esc(name), unpack(A:SnapshotFields(s))) end
    end
  elseif op == "DATA" then
    local name = U.Name(U.Unesc(f[4]))
    if not name then return end
    pulling[name] = nil
    person.known[name] = true
    local snapshot = A:SnapshotFromFields(f, 5)
    if Store(person, name, snapshot) then
      local party = A.party[name]
      local newer = party and (snapshot.syncedAt or 0) - (party.syncedAt or 0) or -1
      if newer > 0 or (newer == 0 and not party.quick) then
        -- All of it: nothing left to ask for. (Of the same time too: their PARTY may have said "=" for a list we lack.)
        asking[name] = nil
        SetParty(name, snapshot)
      end
      A:FriendDataChanged()
    end
  elseif op == "NOTPAIRED" then
    person.status = "notPairedThere"
    A:FriendsChanged()
  end
end

---------------------------------------------------------------------------
-- Rounds: who is online, pings, guesses
---------------------------------------------------------------------------

local function OnlineNames()
  local online = {}
  local function Add(name)
    name = U.Name(name)
    if name then online[name] = true end
  end
  for i = 1, (U.Try(BNGetNumFriends)) or 0 do
    for j = 1, U.Try(C_BattleNet.GetFriendNumGameAccounts, i) or 0 do
      local g = U.Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
      if type(g) == "table" and g.isOnline and g.clientProgram == "WoW" and g.wowProjectID == WOW_PROJECT_ID then
        Add(g.characterName)
      end
    end
  end
  -- Group members only while connected (an offline one is still listed in the group).
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local unit = (raid and "raid" or "party") .. i
    if UnitIsConnected(unit) then Add(GetUnitName(unit, true)) end
  end
  if IsInGuild() then
    for i = 1, math.min(GetNumGuildMembers() or 0, 1000) do
      local name, _, _, _, _, _, _, _, isOnline = GetGuildRosterInfo(i)
      if isOnline then Add(name) end
    end
  end
  for i = 1, U.Try(C_FriendList.GetNumFriends) or 0 do
    local friend = U.Try(C_FriendList.GetFriendInfoByIndex, i)
    if type(friend) == "table" and friend.connected then Add(friend.name) end
  end
  return online
end

-- Is `name` online (Battle.net friends, group, guild, friends list)? Looked up at most every 5 seconds.
local online, onlineAt = {}, nil
function A:IsOnline(name)
  if not onlineAt or GetTime() - onlineAt > 5 then online, onlineAt = OnlineNames(), GetTime() end
  return online[name] == true
end

-- Whispering a character who is offline makes the game print "No player named ... is currently playing"; that
-- line is hidden for 15 seconds after each of our whispers to them (guesses, or someone who just logged off).
local function NotFoundFilter(_, _, message)
  if type(message) ~= "string" or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then return false end
  local pattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
  local name = U.Name(message:match(pattern))
  local ours = name ~= nil and whispered[name] ~= nil and time() - whispered[name] < 15
  if ours and A.OnWhisperNotFound then A:OnWhisperNotFound(name) end
  if ours then A:CarrierNotFound(name) end
  return ours
end

function A:SyncRound(force)
  if not self.db or InCombatLockdown() then return end
  local online, now = OnlineNames(), time()
  for id, person in pairs(self.db.people) do
    local found = false
    for name in pairs(person.known) do
      if online[name] then
        found = true
        if force or now - (person.lastPing[name] or 0) > PING_INTERVAL then Ping(person, name, "PING", id) end
      end
    end
    if not found and (force or now - (person.lastGuess or 0) > GUESS_INTERVAL) then
      person.lastGuess = now
      local names = {}
      for name in pairs(person.known) do names[#names + 1] = name end
      table.sort(names, function(a, b) return (person.seen[a] or 0) > (person.seen[b] or 0) end)
      for i = 1, math.min(3, #names) do Ping(person, names[i], "PING", id) end
    end
  end
end

local roundTimer
function A:SyncSoon(delay)
  if roundTimer then return end
  roundTimer = C_Timer.NewTimer(delay or 5, function()
    roundTimer = nil
    A:SyncRound()
  end)
end

-- Pings every paired friend who is online now (at most once per PUSH_INTERVAL unless `now`). Those in our party get
-- our changes as party messages: left out unless `now`.
local lastPush = 0
function A:PushToFriends(now)
  if not now and time() - lastPush < PUSH_INTERVAL then return end
  lastPush = time()
  local online = OnlineNames()
  for id, person in pairs(self.db.people) do
    for name in pairs(person.known) do
      if online[name] and (now or not A.party[name]) then Ping(person, name, "PING", id) end
    end
  end
end

-- Our snapshot changed: online friends hear about it soon (their pull follows), the party at once.
function A:OnOwnSnapshotChanged()
  self:SendParty()
  self:PushToFriends()
  -- Our own columns in the party quest log, and the catch-up window (its pick moves on along a chain).
  if self.RenderSoon then self:RenderSoon() end
end

-- A private character is neither saved nor shared, and friends forget its data (the private list goes with every
-- PING). Turning it off saves it again at once.
function A:SetPrivate(name, on)
  if on then
    self.db.private[name] = true
    self.db.mine[name] = nil
  else
    self.db.private[name] = nil
    if name == U.MyName() then self:Capture("tracked") end
  end
  self:PushToFriends(true)
  self:FriendsChanged()
end

-- Deletes the saved data of one of your characters (it's saved again when you log in on it, unless private).
function A:DeleteCharacter(name)
  self.db.mine[name] = nil
  if name ~= U.MyName() then self.db.characters[name] = nil end
  self:FriendsChanged()
end

---------------------------------------------------------------------------
-- The party
---------------------------------------------------------------------------

-- Party traffic only reaches party members who run QuestTogetherApart:
--   HI     when we join a group or log in / reload in one (a few bytes): QuestTogetherApart users answer with
--          their PARTY, and we send ours when theirs arrives
--   PARTY  our snapshot: in answer to a HI or to a new party member's PARTY ("full", completed list included), and
--          on our own quest changes while a party member runs a version without CHANGE; the completed list
--          is sent as "=" ("unchanged since my last PARTY") unless it changed. Its length goes along, so whoever
--          missed the last one notices and asks (ListOf)
--   QUEST  one quest turned in, accepted or dropped, at once, also in combat
--   CHANGE what changed since we last told the party, once our quests are read again (a second or three later), with the
--          hashes of our turned-in list and quest log. Everyone applies it to their copy of us and hashes that:
--          the same, done; else they ask for the part that differs (NEED) and we send it whole, to everyone
-- Clients older than 0.1-test.03 ignore HI and keep sending PARTY on every change, which still reaches us.
local function GroupHasPeer()
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local peer = A.peers[U.Name(GetUnitName((raid and "raid" or "party") .. i, true)) or ""]
    if peer and peer.kind == "qta" then return true end
  end
  return false
end

-- A party message of another file (wire, op, accountID, fields), to group members who run QuestTogetherApart
-- only (nothing when none does).
function A:SendGroup(op, ...)
  if IsInGroup() and GroupHasPeer() then Send(nil, IsInRaid() and "RAID" or "PARTY", op, A.db.accountID, ...) end
end

-- Does a group member run a version without CHANGE?
local function GroupHasOlder()
  local raid = IsInRaid()
  for i = 1, GetNumGroupMembers() or 0 do
    local peer = A.peers[U.Name(GetUnitName((raid and "raid" or "party") .. i, true)) or ""]
    if peer and peer.kind == "qta" and not peer.checks then return true end
  end
  return false
end

-- A CHANGE from `told` to `s` (told: what the party knows of us, { completed, level, quests = { [id] = text } }), with the
-- parts in `whole` whole; nil when there's nothing to tell.
local function Change(s, told, whole)
  local texts, done, gone, changed = A:QuestTexts(s), {}, {}, {}
  local list, log = whole:find("L") ~= nil, whole:find("Q") ~= nil
  if not list and s.completed ~= told.completed then
    local before, now = U.IDSet(told.completed or ""), U.IDSet(s.completed or "")
    for id in pairs(now) do if not before[id] then done[#done + 1] = id end end
    -- Some are no longer turned in (a daily quest's new day), or many are new.
    for id in pairs(before) do if not now[id] then list = true end end
    if #done > 50 then list = true end
  end
  for id, text in pairs(texts) do if log or told.quests[id] ~= text then changed[#changed + 1] = text end end
  if not log then for id in pairs(told.quests) do if not texts[id] then gone[#gone + 1] = id end end end
  if not list and not log and #done + #gone + #changed == 0 and s.level == told.level then return nil end
  local listHash, logHash = A:PartHashes(s)
  return { s.level or "", (list and "L" or "") .. (log and "Q" or ""), list and (s.completed or "") or (U.EncodeIDs(done)),
    table.concat(gone, "."), table.concat(changed, "~"), listHash, logHash }
end

local partyTimer, partyFull, lastCompleted, told
local wholeParts, wholeAt = "", {} -- asked for with NEED; when a part last went out whole
function A:SendParts(parts)
  for part in parts:gmatch("[LQ]") do
    -- Several party members missing the same: once for all.
    if not wholeParts:find(part) and GetTime() - (wholeAt[part] or -60) > 10 then wholeParts = wholeParts .. part end
  end
  if wholeParts ~= "" then self:SendParty(1) end
end
function A:SendParty(delay, full)
  if not IsInGroup() then return end
  if not full and not GroupHasPeer() then return end
  partyFull = partyFull or full
  if partyTimer then partyTimer:Cancel() end
  partyTimer = C_Timer.NewTimer(delay or 1, function()
    partyTimer = nil
    local name = U.MyName()
    local private = name and A.db.private[name]
    -- Out of date since a quest came or went (QUEST told them already): once it's read. (Private ones are read below.)
    if A.captureDue and not partyFull and not private then return A:SendParty(1) end
    local s = name and (private and A:ReadSnapshot() or A.db.mine[name])
    if not s then return end
    local channel = IsInRaid() and "RAID" or "PARTY"
    local whole = wholeParts
    wholeParts = ""
    if told and not partyFull and not GroupHasOlder() then
      local change = Change(s, told, whole)
      told = { completed = s.completed, level = s.level, quests = A:QuestTexts(s) }
      lastCompleted = s.completed
      if not change then return end
      for part in change[2]:gmatch(".") do wholeAt[part] = GetTime() end
      Send(nil, channel, "CHANGE", A.db.accountID, s.syncedAt, private and "1" or "", unpack(change))
      return
    end
    told = { completed = s.completed, level = s.level, quests = A:QuestTexts(s) }
    local fields = A:SnapshotFields(s)
    local full = partyFull or whole:find("L") ~= nil
    if not full and s.completed and s.completed == lastCompleted then fields[5] = "=" end
    lastCompleted, partyFull = s.completed, nil
    fields[8] = "C"
    Send(nil, channel, "PARTY", A.db.accountID, A.version, private and "1" or "", unpack(fields))
    -- A full PARTY answers someone new: what other files share goes along (Focus.lua).
    if full and A.OnFullPartySent then A:OnFullPartySent() end
  end)
end

-- One quest of ours, the moment it's turned in ("T"), accepted ("A") or dropped ("R").
local turnedIn = {} -- quest -> when
A:On("QUEST_TURNED_IN", function(_, id)
  if not id or not A.db then return end
  turnedIn[id] = GetTime()
  A:SendGroup("QUEST", "T", id, time(), "")
end)
A:On("QUEST_ACCEPTED", function(_, id)
  if not id or not A.db or not IsInGroup() then return end
  -- Its objectives are in a moment later.
  C_Timer.After(0.3, function()
    if U.Try(C_QuestLog.IsOnQuest, id) then A:SendGroup("QUEST", "A", id, time(), A:QuestRecord(id)) end
  end)
end)
A:On("QUEST_REMOVED", function(_, id)
  if not id or not A.db or not IsInGroup() then return end
  -- Also fired for a turn-in, before or after its own event.
  C_Timer.After(0.5, function()
    if GetTime() - (turnedIn[id] or -60) < 10 or U.Try(C_QuestLog.IsOnQuest, id) then return end
    A:SendGroup("QUEST", "R", id, time(), "")
  end)
end)

A.partyOps.QUEST = function(sender, f)
  local kind, id, at, before = f[4], tonumber(f[5]), tonumber(f[6]), A.party[sender]
  -- Without their PARTY there's nothing to change yet.
  if not id or not at or not before then return end
  local now = {}
  for k, v in pairs(before) do now[k] = v end
  now.quests, now.syncedAt, now.quick = {}, at, at
  now.touched = {}
  for q, when in pairs(before.touched or {}) do now.touched[q] = when end
  now.touched[id] = at
  for _, q in ipairs(before.quests or {}) do if q.id ~= id then now.quests[#now.quests + 1] = q end end
  if kind == "A" then
    local quest = A:QuestFromRecord(f[7])
    if not quest then return end
    if quest.title == "" then quest.title = A:QuestTitle(id) end
    now.quests[#now.quests + 1] = quest
    A:RememberQuest(id, quest.title, quest.level)
  elseif kind == "T" and before.completed then
    local ids, had = U.DecodeIDs(before.completed), false
    for _, done in ipairs(ids) do if done == id then had = true end end
    if not had then
      ids[#ids + 1] = id
      now.completed, now.completedCount = U.EncodeIDs(ids)
    end
  end
  SetParty(sender, now)
end

A.partyOps.CHANGE = function(sender, f)
  local at, private, level, whole, before = tonumber(f[4]), f[5] == "1", tonumber(f[6]), f[7] or "", A.party[sender]
  if not at then return end
  -- We know nothing of them yet: their PARTY may be on its way.
  if not before then return AskFor(sender, nil, 20) end
  local list, log = whole:find("L") ~= nil, whole:find("Q") ~= nil
  -- Quests a QUEST told us about after this was read stay as they are; then the next CHANGE checks.
  local touched, overtaken = {}, false
  for id, when in pairs(before.touched or {}) do
    if when > at and when - at < 30 then touched[id], overtaken = when, true end
  end
  local now = {}
  for k, v in pairs(before) do now[k] = v end
  now.syncedAt, now.level, now.quick, now.touched, now.quests = at, level or before.level, nil, nil, {}
  if overtaken then now.quick, now.touched, now.syncedAt = before.quick, touched, before.syncedAt end
  -- The turned-in list.
  if list then
    now.completed, now.completedCount = f[8], #U.DecodeIDs(f[8])
  elseif (f[8] or "") ~= "" and before.completed then
    local ids, had = U.DecodeIDs(before.completed), U.IDSet(before.completed)
    for _, id in ipairs(U.DecodeIDs(f[8])) do if not had[id] then ids[#ids + 1] = id end end
    now.completed, now.completedCount = U.EncodeIDs(ids)
  end
  -- The quest log.
  local replaced = {}
  for id in (f[9] or ""):gmatch("%d+") do replaced[tonumber(id)] = true end
  local quests = A:QuestsFromText(f[10])
  for _, q in ipairs(quests) do replaced[q.id] = true end
  for _, q in ipairs(before.quests or {}) do
    if touched[q.id] or (not log and not replaced[q.id]) then now.quests[#now.quests + 1] = q end
  end
  for _, q in ipairs(quests) do
    if not touched[q.id] then
      now.quests[#now.quests + 1] = q
      A:RememberQuest(q.id, q.title, q.level)
    end
  end
  local differs = ""
  if not overtaken then
    local listHash, logHash = A:PartHashes(now)
    differs = (listHash ~= f[11] and "L" or "") .. (logHash ~= f[12] and "Q" or "")
    A:Debug("sync", { dir = "checked", peer = sender, differs = differs, whole = whole })
  end
  SetParty(sender, now)
  if differs ~= "" then
    AskFor(sender, differs)
  elseif not overtaken then
    asking[sender] = nil
    now.hash = A:SnapshotHash(now)
    -- As with a PARTY: a private character's data is never stored.
    local person = not private and PersonFor(f[3])
    if person then Store(person, sender, now) end
  end
end

local groupSize = 0
A:On("GROUP_ROSTER_UPDATE", function()
  if not A.db then return end
  local size = GetNumGroupMembers() or 0
  -- Members who left: their party data goes.
  local present = {}
  local raid = IsInRaid()
  for i = 1, size do
    local name = U.Name(GetUnitName((raid and "raid" or "party") .. i, true))
    if name then present[name] = true end
  end
  local changed = false
  for name in pairs(A.party) do
    if not present[name] then A.party[name] = nil; changed = true end
  end
  if changed then A:FriendDataChanged() end
  if groupSize == 0 and size > 0 then
    C_Timer.After(2, function()
      if IsInGroup() then Send(nil, IsInRaid() and "RAID" or "PARTY", "HI", A.db.accountID, A.version, "C") end
    end)
  end
  if size == 0 then told = nil end
  groupSize = size
  A:SyncSoon(5)
end)

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

function A:StartSync()
  self:SetupIdentity()
  -- Imported data lacks some fields.
  for _, person in pairs(self.db.people) do
    person.known, person.characters = person.known or {}, person.characters or {}
    person.seen, person.lastPing, person.aliases = person.seen or {}, person.lastPing or {}, person.aliases or {}
  end
  for _, s in pairs(self.db.mine) do
    if not s.hash then s.hash = self:SnapshotHash(s) end
  end
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  if ChatFrame_AddMessageEventFilter then ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", NotFoundFilter) end
  C_Timer.After(5, function() A:OutOfCombat(function() A:Capture("login") end) end)
  C_Timer.After(15, function() A:SyncRound() end)
  C_Timer.NewTicker(60, function() A:SyncRound() end)
  C_Timer.NewTicker(300, function() A:OutOfCombat(function() A:Capture("timer") end) end)
  for _, event in ipairs({ "BN_FRIEND_INFO_CHANGED", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    A:On(event, function() A:SyncSoon(10) end)
  end
end

-- Hooks for the windows (PartyLog.lua, Options.lua) to follow changes; batched there.
function A:FriendsChanged() if self.OnFriendsChanged then self:OnFriendsChanged() end end
function A:FriendDataChanged() if self.OnFriendDataChanged then self:OnFriendDataChanged() end end
function A:PeersChanged() if self.OnPeersChanged then self:OnPeersChanged() end end
