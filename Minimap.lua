-- QuestTogetherApart: the minimap button. Our own scroll icon just outside the minimap, dragged around it; left-click
-- opens the party quest log, right-click a menu (options, query or link a quest). The front scroll is a white layer tinted with the theme's
-- accent colour. db.minimap = { angle, hide }.
-- Placement as QuestTogether's: 8 px past the minimap's edge at the saved angle. A square minimap (an addon defines
-- GetMinimapShape, e.g. Leatrix Plus' "Square minimap") moves it out to the square's outline, so at the default
-- 225° it floats past the bottom left corner, clear of other buttons. Such addons may set the shape after login, so
-- the button is placed again a moment later and every time it's shown.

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
  -- No global name: minimap button collectors (e.g. Leatrix Plus' "Replace non-standard buttons", which takes named
  -- Minimap children with 3 or more regions) would hide it and put a standard round button in its place.
  button = CreateFrame("Button", nil, Minimap)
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
  -- Only the artwork: no round background, ring or mask, unlike standard minimap buttons. Hovering lights up a
  -- white silhouette of it.
  local highlight = button:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetTexture(MEDIA .. "MinimapButtonHighlight")
  highlight:SetBlendMode("ADD")
  button:SetScript("OnClick", function(self, mouse)
    if mouse ~= "RightButton" then A:TogglePartyLog(); return end
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(self, function(_, root)
      root:CreateButton("Options", function() A:ToggleOptions() end)
      root:CreateButton("Query quest...", function() A:ShowQueryPopup() end)
      root:CreateButton("Link quest...", function() A:ShowLinkQuest() end)
    end)
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("QuestTogetherApart " .. A.version, 1, 1, 1)
    GameTooltip:AddLine("Left-click: party quest log", 0.85, 0.85, 0.85)
    GameTooltip:AddLine("Right-click: menu (options, query or link a quest)", 0.85, 0.85, 0.85)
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
  button:SetScript("OnShow", Position)
  C_Timer.After(2, Position)
  C_Timer.After(10, Position)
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
