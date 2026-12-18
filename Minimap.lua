-- QuestTogether Apart: the minimap button. Our own round scroll icon on a circle just outside the minimap (not the
-- standard tracking-border ring), dragged around it; left-click opens the party quest log, right-click the options.
-- The front scroll is a white layer tinted with the theme's accent colour. db.minimap = { angle, hide }.

local ADDON, A = ...

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local button

local function Position()
  local angle = math.rad(A.db.minimap.angle or 225)
  local x, y = math.cos(angle), math.sin(angle)
  local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
  if shape == "SQUARE" then
    local edge = math.max(math.abs(x), math.abs(y))
    x, y = x / edge, y / edge
  end
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + 8), y * (Minimap:GetHeight() / 2 + 8))
end

local function Create()
  button = CreateFrame("Button", "QuestTogetherApartMinimapButton", Minimap)
  button:SetSize(32, 32)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  local base = button:CreateTexture(nil, "ARTWORK", nil, 0)
  base:SetAllPoints()
  base:SetTexture(MEDIA .. "MinimapButton")
  button.accent = button:CreateTexture(nil, "ARTWORK", nil, 1)
  button.accent:SetAllPoints()
  button.accent:SetTexture(MEDIA .. "MinimapButtonAccent")
  local outline = button:CreateTexture(nil, "ARTWORK", nil, 2)
  outline:SetAllPoints()
  outline:SetTexture(MEDIA .. "MinimapButtonOutline")
  local highlight = button:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetTexture(MEDIA .. "MinimapButton")
  highlight:SetBlendMode("ADD")
  highlight:SetAlpha(0.3)
  button:SetScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then A:ToggleOptions() else A:TogglePartyLog() end
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("QuestTogether Apart " .. A.version, 1, 1, 1)
    GameTooltip:AddLine("Left-click: party quest log", 0.85, 0.85, 0.85)
    GameTooltip:AddLine("Right-click: options", 0.85, 0.85, 0.85)
    GameTooltip:AddLine("Drag: move around the minimap", 0.85, 0.85, 0.85)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Only while dragging: follow the cursor around the minimap.
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local scale = Minimap:GetEffectiveScale()
      local cx, cy = GetCursorPosition()
      A.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
      Position()
    end)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
end

function A:UpdateMinimapButton()
  if not self.db then return end
  if self.db.minimap.hide then
    if button then button:Hide() end
    return
  end
  if not button then Create() end
  local c = self.ui:Accent(true)
  button.accent:SetVertexColor(c[1], c[2], c[3])
  Position()
  button:Show()
end
