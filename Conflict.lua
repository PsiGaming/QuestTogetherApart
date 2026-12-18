-- QuestTogether Apart: QuestTogether and QuestTogether Apart can't run together. With QuestTogether loaded,
-- QuestTogether Apart stays off for the session (Core.lua: A.off) and shows a window that offers to disable
-- QuestTogether for this character and reload. QuestTogether Apart never disables itself, so it works again
-- after the next reload once QuestTogether is gone.

local _, A = ...

local QUESTTOGETHER = "QuestTogether"
local POPUP = "QUESTTOGETHERAPART_CONFLICT"

-- Facts about QuestTogether when it is loaded, else nil.
function A:FindConflict()
  if not C_AddOns.IsAddOnLoaded(QUESTTOGETHER) then return nil end
  return { version = C_AddOns.GetAddOnMetadata(QUESTTOGETHER, "Version") }
end

StaticPopupDialogs[POPUP] = {
  text = "QuestTogether Apart: QuestTogether is also installed, and the two conflict.\n\nQuestTogether Apart stays "
    .. "off until QuestTogether is removed or disabled.\n\nDisable QuestTogether for this character and reload?",
  button1 = "Disable QuestTogether and reload",
  button2 = CLOSE,
  OnAccept = function()
    C_AddOns.DisableAddOn(QUESTTOGETHER, UnitGUID("player"))
    ReloadUI()
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  showAlert = true,
}

function A:ShowConflict()
  StaticPopup_Show(POPUP)
end
