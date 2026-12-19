-- QuestTogetherApart: QuestTogether users in the group (option "Recognise QuestTogether users", on by default).
-- Recognised by their messages on QuestTogether's prefix (they send to the party unprompted); nothing is sent to
-- them, and QuestTogether's chat channels are never joined. Their version comes in a STATE message's QTVR record
-- ("...QTVR...1=6:10.5.4"). Reading their quests is not built yet (QuestTogether 10.x's protocol 3: see the plan).

local _, A = ...
local U = A.U

local PREFIX = "QuestTogether3"

A:On("PLAYER_LOGIN", function()
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
end)

A:On("CHAT_MSG_ADDON", function(_, prefix, message, channel, sender)
  if prefix ~= PREFIX or not A.db or not A.db.qtCompat or type(message) ~= "string" then return end
  sender = U.Name(sender)
  if not sender or sender == U.MyName() then return end
  local version = message:match("QTVR.-1=%d+:(%d+%.%d+[%.%d]*)")
  local peer = A.peers[sender]
  if peer and peer.kind == "questtogether" and time() - peer.at < 60 and not version then return end
  A.peers[sender] = { kind = "questtogether", version = version or (peer and peer.version), at = time() }
  A:SeeAddon(sender, "qt", version)
  A:PeersChanged()
end)
