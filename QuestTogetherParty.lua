-- QuestTogetherApart: QuestTogether users in the group (option "QuestTogether users", on by default).
-- Recognised by their messages on QuestTogether's prefix (they send to the party unprompted). QuestTogether's chat
-- channels are never joined. Their version comes in a STATE message's QTVR record ("...QTVR...1=6:10.5.4").
-- Reading their quests is not built yet (QuestTogether 10.x's protocol 3: see the plan).
--
-- One thing is sent to them, and only when you ask for it: a request to share a quest, in QuestTogether's own
-- format (written for this from how its messages look; no QuestTogether code). Whispered, one piece:
--   3|QSHR|<session>|<message>|<request>|1|1|<server time>|<fields>
-- fields "<number>=<length>:<value>": 1 request ID, 2 the character asked, 3 quest ID, 4 status, 5 reason. Status
-- "request" from us; "pending", "sent", "declined", "unavailable" (with a reason) or "expired" from them.

local _, A = ...
local U = A.U

local PREFIX = "QuestTogether3"
local LIFETIME = 65 -- QuestTogether's own is 60 seconds

local session = A.RandomID()
local counter = 0
local requests = {} -- request ID -> { name, id, at }

A:On("PLAYER_LOGIN", function()
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
end)

---------------------------------------------------------------------------
-- Asking a QuestTogether user to share a quest (Sharing.lua)
---------------------------------------------------------------------------

function A:AskQuestTogether(name, id)
  counter = counter + 1
  local request = "share-" .. session .. "-" .. counter
  requests[request] = { name = name, id = id, at = GetTime() }
  local fields = {}
  for n, value in ipairs({ request, name, tostring(id), "request" }) do
    fields[n] = n .. "=" .. #value .. ":" .. value
  end
  local text = table.concat({ "3", "QSHR", session, counter, request, 1, 1, GetServerTime(), table.concat(fields) }, "|")
  U.Try(C_ChatInfo.SendAddonMessage, PREFIX, text, "WHISPER", name)
end

local RESULTS = { pending = "asking", sent = "shared", declined = "declined", expired = "expired" }
local REASONS = { not_owned = "missing", not_shareable = "unshareable", busy = "busy" }

-- "1=5:abcde2=3:xyz" -> { "abcde", "xyz" }; nil when it isn't that.
local function Fields(text)
  local fields, at = {}, 1
  while at <= #text do
    local n, length, start = text:match("^(%d+)=(%d+):()", at)
    n, length = tonumber(n), tonumber(length)
    if not n or not length or start + length - 1 > #text then return nil end
    fields[n] = text:sub(start, start + length - 1)
    at = start + length
  end
  return fields
end

local function OnShareAnswer(sender, message)
  local text = message:match("^3|QSHR|[^|]*|[^|]*|[^|]*|1|1|%d+|(.*)$")
  local f = text and Fields(text)
  local request = f and requests[f[1] or ""]
  if not request or request.name ~= sender or tonumber(f[3]) ~= request.id then return end
  if GetTime() - request.at > LIFETIME then requests[f[1]] = nil; return end
  local result = RESULTS[f[4] or ""] or f[4] == "unavailable" and (REASONS[f[5] or ""] or "unavailable")
  if not result then return end
  if result ~= "asking" then requests[f[1]] = nil end
  A:ShareAnswered(sender, request.id, result)
end

---------------------------------------------------------------------------
-- Recognising them
---------------------------------------------------------------------------

A:On("CHAT_MSG_ADDON", function(_, prefix, message, _, sender)
  if prefix ~= PREFIX or not A.db or not A.db.qtCompat or type(message) ~= "string" then return end
  sender = U.Name(sender)
  if not sender or sender == U.MyName() then return end
  OnShareAnswer(sender, message)
  local version = message:match("QTVR.-1=%d+:(%d+%.%d+[%.%d]*)")
  local peer = A.peers[sender]
  if peer and peer.kind == "questtogether" and time() - peer.at < 60 and not version then return end
  A.peers[sender] = { kind = "questtogether", version = version or (peer and peer.version), at = time() }
  A:SeeAddon(sender, "qt", version)
  A:PeersChanged()
end)
