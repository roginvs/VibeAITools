-- VibeExport - UI
-- Small draggable minimap-style button (default: bottom-right corner) and the export window.

local VE = _G.VibeExport
local UI = {}
VE.UI = UI

local BUTTON_SIZE = 32
local DEFAULT_POINT = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -20, y = 40 }

local function applyButtonPosition(btn)
  local db = VE.InitDB()
  local p = db.button
  btn:ClearAllPoints()
  if type(p) == "table" and p.point and p.relPoint and tonumber(p.x) and tonumber(p.y) then
    local ok = pcall(btn.SetPoint, btn, p.point, UIParent, p.relPoint, p.x, p.y)
    if ok then return end
    btn:ClearAllPoints()
  end
  btn:SetPoint(DEFAULT_POINT.point, UIParent, DEFAULT_POINT.relPoint, DEFAULT_POINT.x, DEFAULT_POINT.y)
end

local function saveButtonPosition(btn)
  local db = VE.InitDB()
  local point, _, relPoint, x, y = btn:GetPoint(1)
  if point and x and y then
    db.button = { point = point, relPoint = relPoint or point, x = VE.Round(x, 1), y = VE.Round(y, 1) }
  end
end

function UI.CreateButton()
  if UI.button then return UI.button end
  local btn = CreateFrame("Button", "VibeExportButton", UIParent)
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  -- Round minimap-button look
  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Scroll_03")
  icon:SetSize(BUTTON_SIZE - 8, BUTTON_SIZE - 8)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  btn.icon = icon

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(BUTTON_SIZE + 20, BUTTON_SIZE + 20)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  btn.border = border

  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("BOTTOM", btn, "BOTTOM", 0, 3)
  label:SetText("|cff7fd4ffAI|r")
  btn.label = label

  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  btn:SetScript("OnDragStart", function(self)
    self.dragging = true
    self:StartMoving()
  end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    saveButtonPosition(self)
    self.dragging = false
    self.justDragged = true
  end)
  btn:SetScript("OnClick", function(self, mouseButton)
    if self.justDragged then
      self.justDragged = nil
      return
    end
    if mouseButton == "RightButton" then
      UI.ResetButton()
    else
      UI.Toggle()
    end
  end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("VibeExport", 0.5, 0.83, 1)
    GameTooltip:AddLine("Left-click: open character export", 1, 1, 1)
    GameTooltip:AddLine("Drag: move button", 1, 1, 1)
    GameTooltip:AddLine("Right-click or /vibeexport reset: reset position", 1, 1, 1)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  applyButtonPosition(btn)
  UI.button = btn
  return btn
end

function UI.ResetButton()
  local db = VE.InitDB()
  db.button = nil
  if UI.button then
    applyButtonPosition(UI.button)
    UI.button:Show()
  end
  VE.Print("Button position reset to the bottom-right corner.")
end

-- Export window -----------------------------------------------------------------

local function countLines(text)
  local _, n = text:gsub("\n", "\n")
  return n + 1
end

local function statusText(text)
  local db = VE.InitDB()
  local bank
  if db.bank and db.bank.updatedAt then
    bank = "Bank cache: " .. VE.Timestamp(db.bank.updatedAt)
  else
    bank = "Bank cache: none (open bank once)"
  end
  return string.format("%d chars, %d lines | %s", string.len(text or ""), countLines(text or ""), bank)
end

function UI.Refresh()
  if not UI.frame then return end
  local ok, text, errors
  if VE.FileExport then
    -- Rebuilds the in-memory snapshot (if the game state is valid) and stores it.
    local saved, result, value = pcall(VE.FileExport.Save, "window")
    if saved and result then
      ok, text = true, value
    else
      VE.Print("Could not save export to file: " .. tostring(saved and value or result))
      local snap = VE.FileExport.snapshot
      if snap then ok, text = true, snap.text end
    end
  end
  if not text then
    ok, text, errors = pcall(VE.Formatter.Generate)
    if not ok then
      text = "VibeExport error while generating export:\n" .. tostring(text)
    end
  end
  UI.frame.editBox:SetText(text or "")
  UI.frame.editBox:SetCursorPosition(0)
  UI.frame.editBox:HighlightText()
  UI.frame.editBox:SetFocus()
  if UI.frame.status then
    UI.frame.status:SetText(statusText(text))
  end
end

local function saveWindowPosition(f)
  local db = VE.InitDB()
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point and x and y then
    db.window = { point = point, relPoint = relPoint or point, x = x, y = y }
  end
end

function UI.CreateWindow()
  if UI.frame then return UI.frame end
  local f = CreateFrame("Frame", "VibeExportFrame", UIParent)
  f:SetSize(680, 520)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    saveWindowPosition(self)
  end)
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })

  local db = VE.InitDB()
  local w = db.window
  if type(w) == "table" and w.point and tonumber(w.x) and tonumber(w.y) then
    f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x, w.y)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  end

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", f, "TOP", 0, -16)
  title:SetText("|cff7fd4ffVibeExport|r - character data for AI")

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOP", title, "BOTTOM", 0, -4)
  hint:SetText("Text is selected: press Ctrl+C to copy")

  local closeX = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  closeX:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

  -- Scrollable multiline edit box
  local sf = CreateFrame("ScrollFrame", "VibeExportScrollFrame", f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -52)
  sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -40, 50)

  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture(0, 0, 0, 0.6)
  bg:SetPoint("TOPLEFT", sf, "TOPLEFT", -4, 4)
  bg:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 26, -4)

  local eb = CreateFrame("EditBox", "VibeExportEditBox", sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject(ChatFontNormal)
  eb:SetWidth(610)
  eb:SetMaxLetters(0)
  if eb.SetMaxBytes then pcall(eb.SetMaxBytes, eb, 0) end
  eb:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    f:Hide()
  end)
  eb:SetScript("OnTextChanged", function(self)
    if ScrollingEdit_OnTextChanged then
      ScrollingEdit_OnTextChanged(self, self:GetParent())
    end
  end)
  eb:SetScript("OnCursorChanged", function(self, x, y, cw, ch)
    if ScrollingEdit_OnCursorChanged then
      ScrollingEdit_OnCursorChanged(self, x, y, cw, ch)
    end
  end)
  eb:SetScript("OnUpdate", function(self, elapsed)
    if ScrollingEdit_OnUpdate then
      ScrollingEdit_OnUpdate(self, elapsed, self:GetParent())
    end
  end)
  sf:SetScrollChild(eb)
  sf:EnableMouse(true)
  sf:SetScript("OnMouseDown", function() eb:SetFocus() end)
  f.editBox = eb
  f.scroll = sf

  -- Buttons
  local selectBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  selectBtn:SetSize(110, 24)
  selectBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 16)
  selectBtn:SetText("Select All")
  selectBtn:SetScript("OnClick", function()
    eb:SetFocus()
    eb:HighlightText()
  end)

  local refreshBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  refreshBtn:SetSize(110, 24)
  refreshBtn:SetPoint("LEFT", selectBtn, "RIGHT", 8, 0)
  refreshBtn:SetText("Refresh")
  refreshBtn:SetScript("OnClick", function() UI.Refresh() end)

  local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  closeBtn:SetSize(110, 24)
  closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 16)
  closeBtn:SetText("Close")
  closeBtn:SetScript("OnClick", function() f:Hide() end)

  local status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  status:SetPoint("LEFT", refreshBtn, "RIGHT", 10, 0)
  status:SetPoint("RIGHT", closeBtn, "LEFT", -10, 0)
  status:SetJustifyH("LEFT")
  f.status = status

  f:SetScript("OnShow", function()
    UI.Refresh()
  end)

  f:Hide()
  if UISpecialFrames then
    table.insert(UISpecialFrames, "VibeExportFrame")
  end
  UI.frame = f
  return f
end

function UI.Show()
  local f = UI.CreateWindow()
  if f:IsShown() then
    UI.Refresh()
  else
    f:Show()
  end
end

function UI.Toggle()
  local f = UI.CreateWindow()
  if f:IsShown() then
    f:Hide()
  else
    f:Show()
  end
end

function UI.Init()
  -- No separate button: the window opens from the "Начало" tab.
  UI.CreateWindow()
end

-- Refresh lockout list when it arrives while the window is open
VE.On("UPDATE_INSTANCE_INFO", function()
  if UI.frame and UI.frame:IsShown() then
    local FE = VE.FileExport
    if FE and FE.InCombat and FE.InCombat() then
      -- Automatic refresh: defer until combat ends.
      FE.MarkDirty()
    else
      UI.Refresh()
    end
  end
end)
pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, "UPDATE_INSTANCE_INFO")
