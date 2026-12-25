-- QuestTogetherApart: Carrier Sync. Paired friends bring each other the saved quests of friends they share: when an
-- owner isn't online, a friend who synced with them more recently passes their copy on. (Below: the owner is whose
-- quests they are, the carrier the friend who has a copy, the receiver whoever gets it.)
--
-- Who may get a copy: only friends the owner is paired with, by the owner's own word. Every owner gives their paired
-- friends a grant list (GRANT): a fingerprint per friend they're paired with ("+") or removed ("-"), mixed with the
-- owner's ID and matched by whoever knows both IDs, and their private characters. One list per
-- computer of the owner; a "-" or a private character on any of them wins. The newest list counts, and lists travel
-- along with the copies.
--
-- Hops (snapshot.hops; nil or 0: from the owner): each pass adds one, and a copy at the limit isn't passed on. A
-- newer copy always replaces an older one; the same copy by a shorter route only lowers the hops. The date is the
-- owner's (snapshot.syncedAt), so every copy of a character compares by it. snapshot.via: who brought it.
--
-- Messages (whispers between paired friends):
--   PING / PONG  two more fields: the grant lists held of the one addressed (install,hash ~), and a token for this
--                session when receiving is on ("" when off): a new token gets an offer at once
--   GRANT        accountID, installID, date, list, private characters: from the owner, when the PING shows an old one
--   OFFER        accountID, owners (~): ownerID`grant dates (install,date ;)`characters (name,hash,date,hops ;)
--   CPULL        accountID, ownerID, character names (~), "1" when the grant lists are wanted too
--   CGRANT       accountID, ownerID, installID, date, list, private characters
--   CARRY        accountID, ownerID, character, hops, snapshot
-- Before asking a carrier for a copy, the receiver tries the owner: their online character, else the last three they
-- were seen on. Whatever the owner sends in WAIT seconds needn't be carried; when the game says none of them is
-- online, the wait ends at once.

local _, A = ...
local U = A.U

local WAIT = 10             -- seconds the owner gets to answer
local OFFER_INTERVAL = 600  -- between offers to the same friend in one session
local SAME_OFFER = 1800     -- before an unchanged offer is repeated (a copy may not have made it)
local FUTURE = 3600         -- a date further ahead than this is wrong
local PENDING = 120         -- seconds a requested copy may take

local token = A.RandomID()

local function Settings() return A.db.carrier end

---------------------------------------------------------------------------
-- Grant lists
---------------------------------------------------------------------------

local function Fingerprint(ownerID, friendID) return U.Hash(ownerID .. ":" .. friendID) end

-- Our own list for our friends, and our private characters. The date moves only when either changes.
local function OwnGrant()
  local db = A.db
  local entries, aliases = {}, {}
  for id, person in pairs(db.people) do
    entries[#entries + 1] = "+" .. Fingerprint(db.accountID, id)
    for alias in pairs(person.aliases or {}) do aliases[alias] = true end
  end
  for id in pairs(db.removed or {}) do
    if not db.people[id] and not aliases[id] then entries[#entries + 1] = "-" .. Fingerprint(db.accountID, id) end
  end
  table.sort(entries)
  local private = {}
  for name in pairs(db.private) do private[#private + 1] = U.Esc(name) end
  table.sort(private)
  local list, privateText = table.concat(entries, "~"), table.concat(private, "~")
  local hash = U.Hash(list .. "|" .. privateText)
  if not db.grant or db.grant.hash ~= hash then db.grant = { hash = hash, at = time() } end
  return list, privateText, hash, db.grant.at
end

-- Keeps an owner's list when it's newer than the one held for that computer of theirs.
local function KeepGrant(person, install, at, list, private)
  at = tonumber(at)
  if not install or install == "" or not at or at > time() + FUTURE then return end
  person.grants = person.grants or {}
  local held = person.grants[install]
  if held and held.at >= at then return end
  list, private = list or "", private or ""
  person.grants[install] = { at = at, list = list, private = private, hash = U.Hash(list .. "|" .. private) }
  A:ForgetCharacters(person, private)
end

-- Does the owner share with `friend` (one of our paired friends, under `friendID`)?
local function Granted(ownerID, owner, friendID, friend)
  local wanted = { [Fingerprint(ownerID, friendID)] = true }
  for alias in pairs(friend.aliases or {}) do wanted[Fingerprint(ownerID, alias)] = true end
  local granted = false
  for _, grant in pairs(owner.grants or {}) do
    for _, entry in ipairs(U.Split(grant.list, "~")) do
      if wanted[entry:sub(2)] then
        if entry:sub(1, 1) == "-" then return false end
        granted = true
      end
    end
  end
  return granted
end

local function PrivateNames(owner)
  local names = {}
  for _, grant in pairs(owner.grants or {}) do
    for _, name in ipairs(U.Split(grant.private, "~")) do names[U.Unesc(name)] = true end
  end
  return names
end

---------------------------------------------------------------------------
-- Offering what we have
---------------------------------------------------------------------------

-- May this copy be passed on by us?
local function Carriable(name, snapshot, private)
  return snapshot.syncedAt and snapshot.hash and not private[name] and (snapshot.hops or 0) < Settings().hops
end

local function OfferText(friendID, friend)
  local owners = {}
  for id, owner in pairs(A.db.people) do
    if owner ~= friend and Granted(id, owner, friendID, friend) then
      local private, characters, newest = PrivateNames(owner), {}, 0
      for name, s in pairs(owner.characters) do
        if Carriable(name, s, private) then
          characters[#characters + 1] = table.concat({ U.Esc(name), s.hash, s.syncedAt, s.hops or 0 }, ",")
          newest = math.max(newest, s.syncedAt)
        end
      end
      table.sort(characters)
      local dates = {}
      for install, grant in pairs(owner.grants) do dates[#dates + 1] = install .. "," .. grant.at end
      table.sort(dates)
      owners[#owners + 1] = { newest = newest, id = id,
        text = id .. "`" .. table.concat(dates, ";") .. "`" .. table.concat(characters, ";") }
    end
  end
  table.sort(owners, function(a, b)
    if a.newest ~= b.newest then return a.newest > b.newest end
    return a.id < b.id
  end)
  local out, limit = {}, Settings().limit
  for i, owner in ipairs(owners) do
    if limit > 0 and i > limit then break end
    out[i] = owner.text
  end
  return table.concat(out, "~")
end

local offered = {} -- character -> { token, at, text }: the last offer they got from us
local function Offer(friendID, friend, sender, theirToken)
  local s = Settings()
  if not s.send or (theirToken or "") == "" then return end
  if s.scope == "party" and not U.GroupUnit(sender) then return end
  local last = offered[sender]
  if last and last.token == theirToken and time() - last.at < OFFER_INTERVAL then return end
  local text = OfferText(friendID, friend)
  if text == "" or (last and last.token == theirToken and last.text == text and time() - last.at < SAME_OFFER) then
    return
  end
  offered[sender] = { token = theirToken, at = time(), text = text }
  A:Whisper(sender, "OFFER", text)
end

---------------------------------------------------------------------------
-- PING / PONG (Sync.lua)
---------------------------------------------------------------------------

-- The two fields we add to a PING / PONG for `person`.
function A:CarrierPingFields(person)
  local held = {}
  for install, grant in pairs(person.grants or {}) do held[#held + 1] = install .. "," .. grant.hash end
  table.sort(held)
  return table.concat(held, "~"), Settings().receive and token or ""
end

-- A paired friend's PING / PONG: `held` is what they have of our grant lists (nil: a version without Carrier Sync).
function A:OnFriendPing(friendID, friend, sender, held, theirToken)
  if not held then return end
  local list, private, hash, at = OwnGrant()
  local current = false
  for _, entry in ipairs(U.Split(held, "~")) do
    if entry == self.db.installID .. "," .. hash then current = true end
  end
  if not current then self:Whisper(sender, "GRANT", self.db.installID, at, list, private) end
  Offer(friendID, friend, sender, theirToken)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

-- The owner in an offer, among our paired friends (they may have changed their ID since we last met).
local function Owner(id)
  local person = A.db.people[id]
  if person then return person, id end
  for ourID, p in pairs(A.db.people) do
    if p.aliases and p.aliases[id] then return p, ourID end
  end
end

-- Is a copy of `date` that would have `hops` here better than the one we have?
local function Better(stored, date, hops)
  if not stored or not stored.syncedAt or date > stored.syncedAt then return true end
  return date == stored.syncedAt and hops < (stored.hops or 0)
end

local wanted = {}  -- our ID of the owner -> { copies[name] = { date, hops, from, owner }, asked[name], timer }
local pending = {} -- "carrier|character" -> when we asked for it

-- The owner had their chance: asks the carriers for what's still better than ours.
local function Fetch(ourID)
  local w = wanted[ourID]
  wanted[ourID] = nil
  if w.timer then w.timer:Cancel() end
  local person = A.db.people[ourID]
  if not person or not Settings().receive then return end
  local requests = {}
  for name, copy in pairs(w.copies) do
    if Better(person.characters[name], copy.date, copy.hops) and not A:IsPulling(name) then
      local key = copy.from .. "^" .. copy.owner
      requests[key] = requests[key] or { from = copy.from, owner = copy.owner, names = {} }
      table.insert(requests[key].names, U.Esc(name))
      pending[copy.from .. "|" .. name] = time()
    end
  end
  for _, r in pairs(requests) do
    table.sort(r.names)
    A:Whisper(r.from, "CPULL", r.owner, table.concat(r.names, "~"), "")
  end
end

-- Tries the owner themselves first.
local function AskOwner(ourID, person)
  local w = wanted[ourID]
  if w.timer then return end
  w.timer = C_Timer.NewTimer(WAIT, function() w.timer = nil; Fetch(ourID) end)
  local names = {}
  for name in pairs(person.known) do
    if A:IsOnline(name) then names = { name }; break end
    names[#names + 1] = name
  end
  table.sort(names, function(a, b)
    local seenA, seenB = person.seen[a] or 0, person.seen[b] or 0
    if seenA ~= seenB then return seenA > seenB end
    return a < b
  end)
  for i = 1, math.min(3, #names) do
    w.asked[names[i]] = true
    A:PingFriend(ourID, person, names[i])
  end
end

-- The game says `name` isn't online: once that goes for everyone asked, there's nobody to wait for.
function A:CarrierNotFound(name)
  for ourID, w in pairs(wanted) do
    if w.asked[name] then
      w.asked[name] = nil
      if next(w.asked) == nil then
        -- Not from inside the chat filter this is called from.
        C_Timer.After(0, function() if wanted[ourID] == w then Fetch(ourID) end end)
      end
    end
  end
end

function A.friendOps.GRANT(_, person, f) KeepGrant(person, f[4], f[5], f[6], f[7]) end

function A.friendOps.OFFER(sender, _, f)
  if not Settings().receive then return end
  local changed = false
  for _, record in ipairs(U.Split(f[4], "~")) do
    local parts = U.Split(record, "`")
    local person, ourID = Owner(parts[1])
    if person then
      -- Newer grant lists than ours are fetched even when no copy is: a removal or a private character counts.
      for _, entry in ipairs(U.Split(parts[2], ";")) do
        local install, at = entry:match("^([^,]+),(%d+)$")
        local held = install and person.grants and person.grants[install]
        if install and (not held or held.at < tonumber(at)) then
          A:Whisper(sender, "CPULL", parts[1], "", "1")
          break
        end
      end
      local private = PrivateNames(person)
      for _, entry in ipairs(U.Split(parts[3], ";")) do
        local c = U.Split(entry, ",")
        local name, date, hops = U.Name(U.Unesc(c[1])), tonumber(c[3]), (tonumber(c[4]) or 0) + 1
        local stored = name and person.characters[name]
        if name and date and date <= time() + FUTURE and hops <= Settings().hops and not private[name]
            and Better(stored, date, hops) then
          if stored and stored.hash == c[2] then
            -- The same quests: only the date and the route are better.
            stored.syncedAt, stored.hops, stored.via = date, hops, sender
            changed = true
          else
            wanted[ourID] = wanted[ourID] or { copies = {}, asked = {} }
            local copies = wanted[ourID].copies
            local best = copies[name]
            if not best or date > best.date or (date == best.date and hops < best.hops) then
              copies[name] = { date = date, hops = hops, from = sender, owner = parts[1] }
            end
          end
        end
      end
      if wanted[ourID] then AskOwner(ourID, person) end
    end
  end
  if changed then A:FriendDataChanged() end
end

function A.friendOps.CPULL(sender, friend, f)
  local owner = A.db.people[f[4]]
  if not Settings().send or not owner or owner == friend or not Granted(f[4], owner, f[3], friend) then return end
  if Settings().scope == "party" and not U.GroupUnit(sender) then return end
  if f[6] == "1" then
    for install, grant in pairs(owner.grants) do
      A:Whisper(sender, "CGRANT", f[4], install, grant.at, grant.list, grant.private)
    end
  end
  local private = PrivateNames(owner)
  for _, name in ipairs(U.Split(f[5], "~")) do
    name = U.Name(U.Unesc(name))
    local s = name and owner.characters[name]
    if s and Carriable(name, s, private) then
      A:Whisper(sender, "CARRY", f[4], U.Esc(name), s.hops or 0, unpack(A:SnapshotFields(s)))
    end
  end
end

function A.friendOps.CGRANT(_, _, f)
  local person = Settings().receive and Owner(f[4])
  if person then KeepGrant(person, f[5], f[6], f[7], f[8]) end
end

function A.friendOps.CARRY(sender, _, f)
  local person, name = Owner(f[4]), U.Name(U.Unesc(f[5]))
  local key = sender .. "|" .. tostring(name)
  local asked = pending[key]
  pending[key] = nil
  if not person or not name or not asked or time() - asked > PENDING or not Settings().receive then return end
  local snapshot, hops = A:SnapshotFromFields(f, 7), (tonumber(f[6]) or 0) + 1
  local date = snapshot.syncedAt
  if not date or date > time() + FUTURE or hops > Settings().hops or PrivateNames(person)[name]
      or not Better(person.characters[name], date, hops) then return end
  snapshot.hops, snapshot.via = hops, sender
  person.known[name] = true
  if A:StoreSnapshot(person, name, snapshot) then A:FriendDataChanged() end
end

---------------------------------------------------------------------------
-- Shown
---------------------------------------------------------------------------

-- How long ago a snapshot was synced, with an asterisk when a friend brought it.
function A:SnapshotAge(s) return self:Age(s.syncedAt) .. ((s.hops or 0) > 0 and "*" or "") end

-- "Carried by Arya, 2 hops from them.", or nil for a copy from the owner.
function A:CarriedText(s)
  if not s or (s.hops or 0) == 0 then return nil end
  return string.format("* Carried by %s, %d %s from them.", (s.via or "a friend"):match("^(%S+)"), s.hops,
    s.hops == 1 and "hop" or "hops")
end
