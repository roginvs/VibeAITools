-- VibeAITools - mode "Начало": passive launcher, export for AI, talents.
-- LMB does nothing except show "Нажми правой кнопкой, чтобы открыть настройки".
-- The tab in the right-click window has a short instruction and the buttons
-- "Показать экспорт для ИИ" and "Таланты".

local VP = _G.VibeProf
local UI = VP.UI
local S = {}
VP.Start = S

S.TEXT = "Нажми правой кнопкой, чтобы открыть настройки"

VP.Modes.Register({ id = "start", title = "Начало", prof = "jc",
  tip = "Ничего не делает по ЛКМ. Экспорт персонажа для ИИ и таланты." })

function S.On()
  return VP.Modes and VP.Modes.Current() == "start"
end

function S.Decision()
  return { click = "start", start = true, label = S.TEXT, todo = S.TEXT, instruction = S.TEXT }
end

-- Export window from the former VibeExport addon.
function S.ShowExport()
  local VE = _G.VibeExport
  if VE and VE.UI and VE.UI.Show then
    VE.UI.Show()
  else
    UI.ShowHint("Окно экспорта недоступно")
  end
end

local function makeEdit(parent, name, h)
  local sf = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
  sf:SetHeight(h)
  local eb = CreateFrame("EditBox", name .. "Edit", sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject(ChatFontNormal or GameFontHighlight)
  eb:SetWidth(400)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  sf:SetScrollChild(eb)
  sf.edit = eb
  sf:EnableMouse(true)
  sf:SetScript("OnMouseDown", function() eb:SetFocus() end)
  return sf
end

function S.BuildTalents(f)
  if f.startTalents then return f.startTalents end
  local box = f.options
  local p = CreateFrame("Frame", nil, box)
  p:Hide()
  local info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  info:SetJustifyH("LEFT")
  info:SetText("Текущие таланты активной специализации. Формат: название ветки, затем ряды сверху вниз: ранги через пробел, ряды через « / », x = в этом месте нет таланта. Можно заменить текст и нажать «Применить новые таланты» (очки только добавляются).")
  p.info = info
  local sf = makeEdit(p, "VibeAIToolsTalentsScroll", 230)
  sf:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -48)
  p.scroll = sf
  local apply = UI._makeButton(p, "Применить новые таланты", 220, 22)
  apply:SetPoint("TOPLEFT", sf, "BOTTOMLEFT", 0, -8)
  apply:SetScript("OnClick", function()
    if not VP.IsActive() then return end
    S.ApplyTalents()
  end)
  p.apply = apply
  sf.edit:SetScript("OnTextChanged", function()
    if p.filling then return end
    p.keepStatus = false
    S.UpdateTalentButton()
  end)
  local refresh = UI._makeButton(p, "Обновить", 100, 22)
  refresh:SetPoint("LEFT", apply, "RIGHT", 8, 0)
  refresh:SetScript("OnClick", function() S.FillTalents() end)
  local back = UI._makeButton(p, "Назад", 80, 22)
  back:SetPoint("LEFT", refresh, "RIGHT", 8, 0)
  back:SetScript("OnClick", function() S.talentsShown = false; UI.LayoutOptions(f) end)
  local status = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  status:SetPoint("TOPLEFT", apply, "BOTTOMLEFT", 0, -6)
  status:SetJustifyH("LEFT")
  p.status = status
  f.startTalents = p
  return p
end

local function setApply(p, on)
  p.applyOn = on and true or false
  if on then p.apply:Enable() else p.apply:Disable() end
end

function S.UpdateTalentButton()
  local f = UI.window
  local p = f and f.startTalents
  if not p then return end
  if S.talentPending then
    setApply(p, false)
    p.status:SetText("|cffffd100Применяю таланты...|r")
    return
  end
  local kind, msg = VP.Talents.Inspect(p.scroll.edit:GetText())
  p.talentKind = kind
  if kind == "ready" then
    setApply(p, true)
    if p.status:GetText() == "|cff40ff40Таланты такие, как сейчас|r" or p.status:GetText() == "" or not p.keepStatus then
      p.status:SetText("")
    end
  else
    setApply(p, false)
    local color = (kind == "same") and "|cff40ff40" or "|cffff4040"
    p.status:SetText(color .. tostring(msg) .. "|r")
  end
end

-- Writes the current talents. Only when the panel is opened or "Обновить" is pressed.
function S.FillTalents()
  local f = UI.window
  local p = f and f.startTalents
  if not p then return end
  S.talentPending = nil
  S.talentWait = 0
  VP.Talents.ClearIssued()
  p.filling = true
  p.scroll.edit:SetText(VP.Talents.Format())
  p.filling = false
  p.keepStatus = false
  S.UpdateTalentButton()
end

function S.ApplyTalents()
  local f = UI.window
  local p = f and f.startTalents
  if not p or S.talentPending then return end
  local text = p.scroll.edit:GetText()
  local kind = VP.Talents.Inspect(text)
  if kind ~= "ready" then
    S.UpdateTalentButton()
    return
  end
  local ok, msg, pending = VP.Talents.Apply(text)
  if VP.Debug then VP.Debug.Add("таланты: " .. tostring(msg)) end
  if pending then
    S.talentPending = text
    S.talentWait = 0
    S.UpdateTalentButton()
    return
  end
  p.keepStatus = true
  if ok then
    S.UpdateTalentButton()
    if p.talentKind == "ready" then
      p.status:SetText("|cff40ff40" .. tostring(msg) .. "|r")
    end
  else
    setApply(p, false)
    p.status:SetText("|cffff4040" .. tostring(msg) .. "|r")
  end
end

function S.ContinueTalents()
  if not S.talentPending then return end
  local text = S.talentPending
  local ok, msg, pending = VP.Talents.Apply(text)
  if pending then
    S.talentWait = 0
    return
  end
  S.talentPending = nil
  S.talentWait = 0
  local f = UI.window
  local p = f and f.startTalents
  if not p then return end
  p.keepStatus = true
  if ok then
    S.UpdateTalentButton()
  else
    setApply(p, false)
    p.status:SetText("|cffff4040" .. tostring(msg) .. "|r")
  end
end

function S.RefreshTalents(force)
  if force then S.FillTalents() else S.UpdateTalentButton() end
end

function S.Layout(f)
  if not f or UI.ViewTab() ~= "start" then
    if f and f.startPanel then f.startPanel:Hide() end
    if f and f.startTalents then f.startTalents:Hide() end
    return
  end
  local box = f.options
  local W = UI.CONTENT_W or UI.INNER
  if not f.startPanel then
    local p = CreateFrame("Frame", nil, box)
    local intro = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    intro:SetJustifyH("LEFT")
    intro:SetText("VibeAITools помогает прокачивать профессии и зарабатывать золото.\n"
      .. "Режим выбирается вкладкой вверху этого окна: «Ювелирка», «Наложение чар» и «Кузнечное» - прокачка, «Зарабатывание» - продажа и покупки для прибыли, «Общие» - настройки для всех режимов.\n"
      .. "В рабочих режимах ЛКМ по кнопке делает подсказанное действие, ПКМ открывает это окно. В режиме «Начало» ЛКМ ничего не делает.")
    p.intro = intro
    local exportBtn = UI._makeButton(p, "Показать экспорт для ИИ", 220, 24)
    exportBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -70)
    exportBtn:SetScript("OnClick", function() S.ShowExport() end)
    p.exportBtn = exportBtn
    local talentsBtn = UI._makeButton(p, "Таланты", 120, 24)
    talentsBtn:SetPoint("LEFT", exportBtn, "RIGHT", 8, 0)
    talentsBtn:SetScript("OnClick", function()
      S.talentsShown = true
      S.BuildTalents(f)
      UI.LayoutOptions(f)
      S.FillTalents()
    end)
    p.talentsBtn = talentsBtn
    f.startPanel = p
  end
  local p = f.startPanel
  p:ClearAllPoints()
  p:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  p:SetSize(W, 110)
  p.intro:SetWidth(W)
  local y = 110
  if S.talentsShown then
    local t = S.BuildTalents(f)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
    t:SetSize(W, 330)
    t.info:SetWidth(W)
    t.scroll:SetWidth(W - 30)
    t.scroll.edit:SetWidth(W - 36)
    t.status:SetWidth(W)
    t:Show()
    S.UpdateTalentButton()
    y = y + 330
  elseif f.startTalents then
    f.startTalents:Hide()
  end
  p:Show()
  box:SetSize(W, y)
  f.optionsHeight = y
end

do
  local orig = UI.LayoutOptions
  function UI.LayoutOptions(f, ...)
    orig(f, ...)
    S.Layout(f)
  end
end

VP.On("PLAYER_TALENT_UPDATE", function() S.ContinueTalents() end)
VP.On("CHARACTER_POINTS_CHANGED", function() S.ContinueTalents() end)

do
  local wait = CreateFrame("Frame")
  wait:SetScript("OnUpdate", function(_, elapsed)
    if not S.talentPending then return end
    S.talentWait = (S.talentWait or 0) + (elapsed or 0)
    if S.talentWait < 2 then return end
    S.talentPending = nil
    S.talentWait = 0
    VP.Talents.ClearIssued()
    local f = UI.window
    local p = f and f.startTalents
    if p then
      setApply(p, false)
      S.UpdateTalentButton()
      p.status:SetText("|cffff4040Талант не применился. Нажми «Применить новые таланты» ещё раз.|r")
    end
  end)
end
