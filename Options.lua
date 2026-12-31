-- VibeProf - options section inside the main window (right-click on the launcher)
local VP = _G.VibeProf
local UI = VP.UI

-- Options section inside the main window (right-click on the launcher).
local function optionsAllowed()
  return VP.IsActive() and true or false
end

-- Debug log and help are shown inside the main window.
UI.HELP_TEXT = table.concat({
  "Как пользоваться VibeProf",
  "",
  "ЛКМ по кнопке - выполнить текущее действие: найти или купить материалы на аукционе, изготовить предмет, выучиться у тренера, забрать почту или продать изделия.",
  "ПКМ по кнопке -> Опции - открыть это окно. Внизу находятся все настройки.",
  "Кнопку и окно можно перетаскивать мышью. Окно закрывается крестиком или клавишей Escape.",
  "Оранжевая рамка с отсчётом означает, что нужно подождать.",
  "",
  "Потолок цены - максимальная цена покупки в процентах от обычной цены (100-1000%, по умолчанию 200%). Обычная цена - медиана сохранённых сканов Аукционатора или цена текущего поиска, если она выше. Случайный очень дешёвый лот её не занижает. Кнопки - и + меняют его на 50, в поле можно ввести своё значение.",
  "Сбросить потраченное - обнулить только счётчик расходов на прокачку.",
  "Вернуть кнопку в угол - вернуть кнопку в правый нижний угол.",
  "Журнал отладки - показать последнюю ошибку и события аддона. Текст можно выделить и скопировать через Ctrl+C.",
  "Полный сброс - после подтверждения вернуть кнопку и окно на место и сбросить состояние аукциона и почты.",
  "Ссылка [другой рецепт] в строке Сейчас - выбрать другой вариант для текущего шага.",
}, "\n")

local function setDetailText(p, text)
  p.text = (text or ""):gsub("|", "||")
  p.updating = true
  p.edit:SetText(p.text)
  p.updating = false
end

function UI.ScrollDetail(offset)
  local f = UI.window
  local p = f and f.detail
  if not p then return end
  local h = tonumber((p.edit:GetHeight())) or 0
  local view = tonumber((p.scroll:GetHeight())) or 0
  local max = math.max(0, h - view)
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  p.offset = offset
  p.scroll:SetVerticalScroll(offset)
end

function UI.CloseDetail()
  local f = UI.window
  if not f or not f.detail then return end
  f.detail.edit:ClearFocus()
  f.detail:Hide()
  f.detail.kind = nil
  f.scroll:Show()
  if f.optDebug then f.optDebug:SetText("Журнал отладки") end
end

function UI.ShowDetail(kind)
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  local p = f.detail
  if not p then
    p = CreateFrame("Frame", "VibeProfDetailPanel", f)
    UI.Place(p, f, UI.PAD, f.detailTop or 70, UI.INNER, 200)
    local level = tonumber((f:GetFrameLevel())) or 1
    p:SetFrameLevel(level + 10)
    UI._backdrop(p, 1)
    p:EnableMouse(true)
    f.detail = p

    local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    p.title = title

    local back = UI._makeButton(p, "Назад", 80, 22)
    back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -6)
    back:SetScript("OnClick", function()
      if not VP.IsActive() then return end
      UI.CloseDetail()
      VP.Refresh()
    end)
    p.back = back

    local scroll = CreateFrame("ScrollFrame", nil, p)
    scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -36)
    scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -10, 10)
    scroll:EnableMouseWheel(true)
    p.scroll = scroll
    p.offset = 0

    local edit = CreateFrame("EditBox", "VibeProfDetailEdit", scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    local font = _G.ChatFontNormal or _G.GameFontHighlightSmall
    if font then edit:SetFontObject(font) else edit:SetFont("Fonts\\FRIZQT__.TTF", 12, "") end
    edit:SetTextColor(1, 1, 1)
    edit:SetWidth(UI.INNER - 20)
    edit:SetHeight(300)
    edit:EnableMouse(true)
    p.edit = edit
    scroll:SetScrollChild(edit)

    edit:SetScript("OnTextChanged", function(self)
      if p.updating then return end
      if (self:GetText() or "") ~= (p.text or "") then
        p.updating = true
        self:SetText(p.text or "")
        p.updating = false
      end
    end)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnCursorChanged", function(self, x, y, w, h)
      if p.updating or type(y) ~= "number" then return end
      local top = -y
      local bottom = top + (tonumber(h) or 12)
      local view = tonumber((scroll:GetHeight())) or 0
      local offset = p.offset or 0
      if top < offset then UI.ScrollDetail(top)
      elseif view > 0 and bottom > offset + view then UI.ScrollDetail(bottom - view) end
    end)

    local function wheel(_, delta)
      UI.ScrollDetail((p.offset or 0) - (delta or 0) * 42)
    end
    scroll:SetScript("OnMouseWheel", wheel)
    edit:SetScript("OnMouseWheel", wheel)
    p:SetScript("OnMouseWheel", wheel)
    p:EnableMouseWheel(true)
    if edit.EnableMouseWheel then edit:EnableMouseWheel(true) end
    p:SetScript("OnMouseDown", function() edit:SetFocus() end)

    local selectAll = UI._makeButton(p, "Выделить всё", 110, 22)
    selectAll:SetPoint("RIGHT", back, "LEFT", -6, 0)
    selectAll:SetScript("OnClick", function()
      if not VP.IsActive() then return end
      UI.ScrollDetail(0)
      edit:SetFocus()
      edit:HighlightText()
    end)
    p.selectAll = selectAll

    local refresh = UI._makeButton(p, "Обновить", 90, 22)
    refresh:SetPoint("RIGHT", selectAll, "LEFT", -6, 0)
    refresh:SetScript("OnClick", function()
      if VP.IsActive() then UI.ShowDetail(p.kind or "debug") end
    end)
    p.refresh = refresh

  end

  p.kind = kind
  f.scroll:Hide()
  p:Show()
  if kind == "help" then
    p.title:SetText("|cffffd100Справка|r")
    setDetailText(p, UI.HELP_TEXT)
    p.refresh:Hide()
  else
    p.title:SetText("|cffffd100Журнал отладки|r")
    setDetailText(p, VP.Debug and VP.Debug.Report() or "")
    p.refresh:Show()
  end
  local screenH = tonumber((UIParent:GetHeight())) or 700
  local maxH = math.max(420, math.min(780, screenH - 60))
  local want = math.min(maxH, 640)
  if (tonumber((f:GetHeight())) or 0) < want then f:SetHeight(want) end
  UI.PlaceScroll(f)
  p.edit:ClearFocus()
  UI.ScrollDetail(0)
end

local function setCapEdit(edit, value)
  edit.syncing = true
  edit:SetText(value)
  edit.syncing = false
end

local function parseCap(value)
  value = tostring(value or ""):match("^%s*(.-)%s*$")
  if not value:match("^%d+$") then return nil end
  local n = tonumber(value)
  if not n then return nil end
  return math.max(100, math.min(1000, math.floor(n)))
end

local function cancelCapTimer(f)
  if not f then return end
  f.capPending = nil
  if f.capTimer then f.capTimer:SetScript("OnUpdate", nil) end
end

local function saveCap(n)
  if not optionsAllowed() then return end
  if VP.InitDB().capPercent ~= n then
    VP.SetCap(n)
  end
end

function UI.RefreshOptions()
  local f = UI.window
  if not f or not f.optCap then return end
  UI.RefreshSections()
  local db = VP.InitDB()
  f.optCap:SetText("Потолок цены: " .. tostring(db.capPercent or 200) .. "% от обычной цены")
  if f.optEdit and f.optEdit:HasFocus() ~= true and not f.capPending then
    setCapEdit(f.optEdit, tostring(db.capPercent or 200))
  end
  if f.optRaise then
    local A = VP.Auction
    local over = A and A.IsOpen() and A.scanInfo and A.scanInfo.over
    if over and A.itemID and not (A.results and #A.results > 0) and over.needPercent <= 1000
        and over.needPercent > (db.capPercent or 200) then
      f.optRaise.value = over.needPercent
      f.optRaise:SetText("Поднять потолок до " .. tostring(over.needPercent) .. "%")
      f.optRaise:Show()
    else
      f.optRaise.value = nil
      f.optRaise:Hide()
    end
  end
end

function UI.ApplyCapFromOptions(value)
  if not optionsAllowed() then return end
  local f = UI.window
  cancelCapTimer(f)
  local n = tonumber(value)
  if not n or n ~= n then UI.RefreshOptions(); return end
  n = math.max(100, math.min(1000, math.floor(n)))
  saveCap(n)
  if f and f.optEdit then
    f.restoringCap = true
    setCapEdit(f.optEdit, tostring(n))
    f.optEdit:ClearFocus()
    f.restoringCap = false
    setCapEdit(f.optEdit, tostring(n))
  end
  UI.RefreshOptions()
end

-- Save the typed cap without taking focus away (used by the delayed text change).
function UI.SaveCapText(value, normalize)
  local f = UI.window
  if not f or not f.optEdit then return end
  cancelCapTimer(f)
  if not optionsAllowed() then return end
  local n = parseCap(value)
  if n then
    saveCap(n)
    if normalize then setCapEdit(f.optEdit, tostring(n)) end
  elseif normalize then
    setCapEdit(f.optEdit, tostring(VP.InitDB().capPercent or 200))
  end
  UI.RefreshOptions()
end

function UI.CommitCapEdit()
  local f = UI.window
  if not f or not f.optEdit or f.restoringCap then return end
  if f.capDirty or f.capPending then
    f.capDirty = nil
    UI.SaveCapText(f.optEdit:GetText(), true)
  end
end

local function tip(widget, title, text)
  widget:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 0.82, 0)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function sectionTitle(parent, text)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetTexture(1, 0.7, 0.28, 0.35)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetJustifyH("LEFT")
  fs:SetText("|cffffb347" .. text .. "|r")
  fs.line = line
  return fs
end

local function label(parent, text, x, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  if width then fs:SetWidth(width) end
  fs:SetText(text)
  return fs
end

function UI.CreateOptions(f)
  if f.options then return end
  local box = CreateFrame("Frame", nil, f)
  box:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", UI.PAD, UI.PAD)
  box:SetSize(UI.INNER, UI.PANEL_H)
  f.options = box
  f.sections = {}

  local BH = 22

  -- Режим работы: прокачка / зарабатывание (вверху окна опций)
  local workMode = UI._makeButton(box, "Режим: прокачка", 220, BH)
  workMode:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  workMode:Hide()
  f.tabs = {}
  for _, mode in ipairs(VP.Modes.list) do
    local id = mode.id
    local b = UI._makeButton(box, mode.title, 150, BH)
    b:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      VP.Modes.Set(id)
      if id == "earn" then VP.Earn.Stats() end
      VP.Refresh()
    end)
    f.tabs[id] = b
    tip(b, mode.title, mode.tip or "")
  end
  f.workMode = workMode
  local junkBtn = UI._makeButton(box, "Пометить зеленки в сумках как хлам для распыления", 330, BH)
  junkBtn:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local k = VP.Enchant and VP.Enchant.MarkJunk() or 0
    UI.ShowHint("Помечено для распыления видов вещей: " .. tostring(k))
    VP.Refresh()
  end)
  f.junkBtn = junkBtn
  tip(workMode, "Режим", "Прокачка: помощник ведёт по маршруту прокачки. Зарабатывание: купить камни на аукционе, огранить, выставить огранённые камни и материалы наложения чар.")
  local earnMinus = UI._makeButton(box, "-", 24, BH)
  local earnPlus = UI._makeButton(box, "+", 24, BH)
  local earnLimitLabel = label(box, "", 0, 0, 230)
  f.earnMinus, f.earnPlus, f.earnLimitLabel = earnMinus, earnPlus, earnLimitLabel
  earnMinus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.earnLimit = math.max(1, VP.Earn.Limit() - 1)
    VP.Refresh()
  end)
  earnPlus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.earnLimit = math.min(20, VP.Earn.Limit() + 1)
    VP.Refresh()
  end)
  tip(earnPlus, "Лимит на огранку", "Сколько камней одной огранки делать и держать на аукционе. По умолчанию 3.")
  tip(earnMinus, "Лимит на огранку", "Сколько камней одной огранки делать и держать на аукционе. По умолчанию 3.")

  -- Режим
  f.sections[1] = { title = sectionTitle(box, "Режим"), widgets = {} }
  local targetLabel = label(box, "Цель закупки, уровень:", 4, -24, 164)
  f.bulkLabel = targetLabel
  local tminus = UI._makeButton(box, "-", 24, BH)
  tminus:SetPoint("TOPLEFT", box, "TOPLEFT", 158, -20)
  local tedit = CreateFrame("EditBox", "VibeProfBulkEdit", box, "InputBoxTemplate")
  tedit:SetSize(46, 20)
  tedit:SetPoint("LEFT", tminus, "RIGHT", 8, 0)
  tedit:SetAutoFocus(false)
  tedit:SetNumeric(true)
  tedit:SetMaxLetters(3)
  local tplus = UI._makeButton(box, "+", 24, BH)
  tplus:SetPoint("LEFT", tedit, "RIGHT", 8, 0)
  f.bulkMinus = tminus
  f.bulkPlus = tplus
  local mode = UI._makeButton(box, "Режим: по шагам", 230, BH)
  mode:SetPoint("TOPLEFT", box, "TOPLEFT", 300, -20)
  f.bulkEdit = tedit
  f.bulkMode = mode
  tip(tminus, "Цель закупки", "Уменьшить уровень, до которого закупать реагенты.")
  tip(tplus, "Цель закупки", "Увеличить уровень, до которого закупать реагенты.")
  tip(tedit, "Цель закупки", "Уровень от текущего + 1 до 450. По умолчанию следующая веха.")
  tip(mode, "Режим", "Переключить закупку всех реагентов до выбранного уровня или покупку по шагам.")

  local function setTarget(v)
    if not optionsAllowed() then return end
    local plan = VP.plan
    if not plan then return end
    local db = VP.InitDB()
    db.bulk = db.bulk or {}
    local n = tonumber(v)
    if not n then UI.RefreshOptions(); return end
    db.bulk.target = math.floor(n)
    db.bulk.auth = nil
    tedit:ClearFocus()
    VP.Refresh()
  end
  tminus:SetScript("OnClick", function()
    local plan = VP.plan
    setTarget(VP.Planner.BulkTarget(plan.prof, plan.skill) - 5)
  end)
  tplus:SetScript("OnClick", function()
    local plan = VP.plan
    setTarget(VP.Planner.BulkTarget(plan.prof, plan.skill) + 5)
  end)
  tedit:SetScript("OnEnterPressed", function(self) setTarget(self:GetText()) end)
  tedit:SetScript("OnEscapePressed", function(self) self:ClearFocus(); UI.RefreshOptions() end)
  mode:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.bulk = db.bulk or {}
    db.bulk.on = not db.bulk.on
    db.bulk.auth = nil
    VP.Refresh()
  end)
  local modeInfo = label(box, "", 4, -46, 620)
  f.bulkInfo = modeInfo

  -- Покупки
  f.sections[2] = { title = sectionTitle(box, "Покупки"), widgets = {} }
  f.optCap = label(box, "", 4, -90, 250)
  local minus = UI._makeButton(box, "-", 24, BH)
  minus:SetPoint("TOPLEFT", box, "TOPLEFT", 262, -86)
  minus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    UI.CommitCapEdit()
    UI.ApplyCapFromOptions((VP.InitDB().capPercent or 200) - 50)
  end)
  local edit = CreateFrame("EditBox", "VibeProfCapEdit", box, "InputBoxTemplate")
  edit:SetSize(46, 20)
  edit:SetPoint("LEFT", minus, "RIGHT", 8, 0)
  edit:SetAutoFocus(false)
  edit:SetNumeric(true)
  edit:SetMaxLetters(4)
  local timer = CreateFrame("Frame", nil, box)
  f.capTimer = timer
  edit:SetScript("OnTextChanged", function(self)
    if self.syncing then return end
    f.capDirty = true
    cancelCapTimer(f)
    local value = self:GetText()
    if parseCap(value) then
      f.capPending = value
      local elapsed = 0
      timer:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed >= 0.5 then
          local pending = f.capPending
          cancelCapTimer(f)
          if pending then UI.SaveCapText(pending, false) end
        end
      end)
    end
  end)
  edit:SetScript("OnEnterPressed", function(self)
    f.capDirty = nil
    cancelCapTimer(f)
    local n = parseCap(self:GetText())
    if n then
      UI.ApplyCapFromOptions(n)
    else
      f.restoringCap = true
      setCapEdit(self, tostring(VP.InitDB().capPercent or 200))
      self:ClearFocus()
      f.restoringCap = false
      UI.RefreshOptions()
    end
  end)
  edit:SetScript("OnEditFocusLost", function(self)
    self:HighlightText(0, 0)
    UI.CommitCapEdit()
  end)
  edit:SetScript("OnEscapePressed", function(self)
    cancelCapTimer(f)
    f.capDirty = nil
    f.restoringCap = true
    setCapEdit(self, tostring(VP.InitDB().capPercent or 200))
    self:ClearFocus()
    f.restoringCap = false
    UI.RefreshOptions()
  end)
  f.optEdit = edit
  f.capMinus = minus
  local plus = UI._makeButton(box, "+", 24, BH)
  plus:SetPoint("LEFT", edit, "RIGHT", 8, 0)
  plus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    UI.CommitCapEdit()
    UI.ApplyCapFromOptions((VP.InitDB().capPercent or 200) + 50)
  end)
  f.capPlus = plus
  local raise = UI._makeButton(box, "Поднять потолок", 170, BH)
  raise:SetPoint("TOPLEFT", box, "TOPLEFT", 462, -86)
  raise:SetScript("OnClick", function(self)
    if not optionsAllowed() or not self.value then return end
    UI.ApplyCapFromOptions(self.value)
  end)
  raise:Hide()
  f.optRaise = raise
  tip(minus, "Потолок цены", "Уменьшить потолок на 50%.")
  tip(plus, "Потолок цены", "Увеличить потолок на 50%.")
  tip(edit, "Потолок цены", "Максимальная цена покупки в процентах от обычной цены, от 100 до 1000. Сохраняется автоматически.")
  tip(raise, "Поднять потолок", "Поднять потолок до цены самого дешёвого найденного лота.")

  f.capInfo = label(box, "Потолок цены - единственный предел: лоты дороже потолка не покупаются.", 4, -112, 620)
  local rebuy = UI._makeButton(box, "Письма нет: купить снова", 210, BH)
  rebuy:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -130)
  rebuy:SetScript("OnClick", function()
    if not VP.IsActive() then return end
    local plan = VP.plan
    local est = plan and UI.RebuyItem(plan)
    if est and VP.Auction.IsOpen() then UI.ConfirmMissingMail(plan, est) end
  end)
  rebuy:Hide()
  f.rebuy = rebuy
  tip(rebuy, "Письма нет", "Если купленное письмо так и не пришло, перестать учитывать его. Сначала проверь почту.")
  local clearTransit = UI._makeButton(box, "Очистить почту в пути", 190, BH)
  clearTransit:SetPoint("TOPLEFT", box, "TOPLEFT", 222, -130)
  clearTransit:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if VP.Mail and VP.Mail.ClearTransit then VP.Mail.ClearTransit() end
    VP.Refresh()
  end)
  clearTransit:Hide()
  f.clearTransit = clearTransit
  tip(clearTransit, "Очистить почту в пути", "Убрать все записи о покупках в пути, если письма не пришли или уже забраны.")
  local reauth = UI._makeButton(box, "Разрешить закупку заново", 210, BH)
  reauth:SetPoint("TOPLEFT", box, "TOPLEFT", 222, -130)
  reauth:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local b = VP.Auction.BulkState()
    b.auth = nil
    VP.Refresh()
  end)
  f.bulkReauth = reauth
  tip(reauth, "Закупка", "Сбросить разрешение на закупку, чтобы снова увидеть сумму и список.")

  -- Продажа
  f.sections[3] = { title = sectionTitle(box, "Продажа"), widgets = {} }
  local sellToggle = UI._makeButton(box, "Продавать излишки на аукционе: вкл", 280, BH)
  sellToggle:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -176)
  sellToggle:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.sellAH = not VP.Sell.AHEnabled()
    VP.Refresh()
  end)
  f.sellToggle = sellToggle
  tip(sellToggle, "Продажа излишков", "Если включено, изделия и лишние материалы выгоднее продать на аукционе. Иначе всё идёт торговцу.")
  local priceMode = UI._makeButton(box, "Цена продажи: быстро продать", 280, BH)
  priceMode:SetPoint("LEFT", sellToggle, "RIGHT", 6, 0)
  priceMode:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.sellPriceMode = VP.Auction.SellPriceMode() == "fast" and "high" or "fast"
    VP.Refresh()
  end)
  f.sellPriceMode = priceMode
  tip(priceMode, "Цена продажи", "Быстро продать: ниже минимальной цены и не выше рынка Аукционатора; если дешёвые лоты сильно дороже рынка, чуть ниже рынка. Дороже: на 1 медяк ниже минимальной цены, как раньше.")
  local sellPreview = label(box, "", 4, -202, 624)
  f.sellPreview = sellPreview
  f.sellCells = {}

  -- Сумки
  f.sections[4] = { title = sectionTitle(box, "Сумки"), widgets = {} }
  local bagToggle = UI._makeButton(box, "Складывать ювелирку в сумку с набором ювелира: вкл", 440, BH)
  bagToggle:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -262)
  bagToggle:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if VP.Bags then VP.Bags.SetEnabled(not VP.Bags.Enabled()) end
    VP.Refresh()
  end)
  f.bagToggle = bagToggle
  tip(bagToggle, "Сумки", "Автоматически перекладывать материалы, изделия и эскизы ювелирного дела в сумку, где лежит Набор ювелира.")
  local bagNow = UI._makeButton(box, "Разложить сейчас", 180, BH)
  bagNow:SetPoint("LEFT", bagToggle, "RIGHT", 6, 0)
  bagNow:SetScript("OnClick", function()
    if not VP.Bags then return end
    local started = VP.Bags.Start(true)
    if started then
      local moves, info = VP.Bags.Plan()
      if #moves > 0 then
        UI.ShowHint("Раскладываю ювелирку в сумку с набором ювелира")
      elseif info and info.reason == "no kit" then
        UI.ShowHint("В сумках нет предмета Набор ювелира")
      elseif not (info and info.full) then
        UI.ShowHint("Нечего перекладывать: вся ювелирка уже в нужной сумке")
      end
    end
    VP.Refresh()
  end)
  f.bagNow = bagNow
  tip(bagNow, "Разложить сейчас", "Переложить ювелирку в сумку с набором ювелира, даже если автоматическое перекладывание выключено.")

  -- Сервис
  f.sections[5] = { title = sectionTitle(box, "Сервис"), widgets = {} }
  local corner = UI._makeButton(box, "Вернуть кнопку в угол", 170, BH)
  corner:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -312)
  corner:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.ReturnButton()
  end)
  tip(corner, "Кнопка", "Вернуть кнопку VibeProf в правый нижний угол.")
  local dbg = UI._makeButton(box, "Журнал отладки", 130, BH)
  dbg:SetPoint("LEFT", corner, "RIGHT", 6, 0)
  dbg:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if f.detail and f.detail:IsShown() and f.detail.kind == "debug" then
      UI.CloseDetail(); VP.Refresh()
    else
      UI.ShowDetail("debug")
    end
  end)
  f.optDebug = dbg
  tip(dbg, "Журнал отладки", "Показать последние события и ошибки. Текст можно выделить и скопировать.")
  local help = UI._makeButton(box, "Справка", 80, BH)
  help:SetPoint("LEFT", dbg, "RIGHT", 6, 0)
  local function sectionTitle2(text)
    return sectionTitle(box, text)
  end
  f.extraTitle = sectionTitle2("Эмблемы")
  f.summaryTitle = sectionTitle2("Сводка")
  f.emblemToggle = UI._makeButton(box, "Эмблемы в заработке: выкл", 230, BH)
  f.emblemToggle:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.Emblem.SetEnabled(not VP.Emblem.Enabled())
    UI.RefreshOptions()
    VP.Refresh()
  end)
  tip(f.emblemToggle, "Эмблемы", "В режиме зарабатывания, когда других дел нет: обменять лишние эмблемы вниз до Эмблема героизма и купить эпические камни. Запас Эмблема триумфа не тратится.")
  f.emblemMinus = UI._makeButton(box, "-", 24, BH)
  f.emblemPlus = UI._makeButton(box, "+", 24, BH)
  f.emblemReserveLabel = label(box, "", 0, 0, 300)
  f.emblemMinus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.InitDB().emblemReserve = math.max(0, VP.Emblem.Reserve() - 10)
    UI.RefreshOptions(); VP.Refresh()
  end)
  f.emblemPlus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.InitDB().emblemReserve = VP.Emblem.Reserve() + 10
    UI.RefreshOptions(); VP.Refresh()
  end)
  f.summaryLines = {}
  for i = 1, 2 do
    local fs = label(box, "", 0, 0, UI.INNER)
    fs:Hide()
    f.summaryLines[i] = fs
  end

  help:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if f.detail and f.detail:IsShown() and f.detail.kind == "help" then
      UI.CloseDetail(); VP.Refresh()
    else
      UI.ShowDetail("help")
    end
  end)
  f.optHelp = help
  tip(help, "Справка", "Как пользоваться аддоном.")
  local spent = UI._makeButton(box, "Сбросить потраченное", 160, BH)
  spent:SetPoint("LEFT", help, "RIGHT", 6, 0)
  spent:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.ResetSpent()
  end)
  tip(spent, "Расходы", "Обнулить только счётчик расходов на прокачку.")
  local reset = UI._makeButton(box, "Полный сброс", 110, BH)
  reset:SetPoint("LEFT", spent, "RIGHT", 6, 0)
  reset:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    if StaticPopup_Show then VP.UI.ShowConfirmPopup("VIBEPROF_FULL_RESET") else VP.FullReset() end
  end)
  tip(reset, "Полный сброс", "После подтверждения вернуть кнопку и окно на место и сбросить состояние аукциона и почты.")

  tip(f.alt, "Другой рецепт", "Выбрать другой вариант рецепта для текущего шага.")
  local mailStop = UI._makeButton(box, "Стоп", 100, BH)
  mailStop:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
  mailStop:SetScript("OnClick", function()
    local M = VP.Mail
    if M and M.OpenAllRunning() then
      local done, total = M.OpenAllProgress()
      M.StopOpenAll("cancel", "Забирание почты остановлено: " .. tostring(done) .. "/" .. tostring(total)
        .. ". Нажми ЛКМ у почтового ящика, чтобы продолжить забирать письма.")
    end
    mailStop:Hide()
    if VP.IsActive() then VP.Refresh() end
  end)
  mailStop:Hide()
  f.mailStop = mailStop
  tip(mailStop, "Стоп", "Остановить сбор почты. Закрытие почтового ящика тоже останавливает сбор.")
  f.serviceButtons = { corner, dbg, help, spent, reset }


  if StaticPopupDialogs and not StaticPopupDialogs["VIBEPROF_FULL_RESET"] then
    StaticPopupDialogs["VIBEPROF_FULL_RESET"] = {
      text = "Полный сброс VibeProf: вернуть кнопку и окно на место и сбросить состояние аукциона и почты?",
      button1 = "Да",
      button2 = "Нет",
      OnAccept = function()
        if VP.IsActive() then VP.FullReset() end
      end,
      timeout = 0,
      whileDead = 1,
      hideOnEscape = 1,
    }
  end
  UI.RefreshOptions()
  UI.LayoutOptions(f)
end

UI.SELL_COLS = {
  { title = "Предмет",  x = 0,   w = 280, align = "LEFT" },
  { title = "кол-во",   x = 280, w = 64,  align = "RIGHT" },
  { title = "торговец", x = 344, w = 112, align = "RIGHT" },
  { title = "аукцион",  x = 456, w = 112, align = "RIGHT" },
  { title = "куда",     x = 568, w = 124, align = "RIGHT" },
}

function UI.LayoutOptions(f)
  if not f or not f.serviceButtons then return end
  local box = f.options
  local bulk = VP.Planner.BulkOn()
  local y = 0

  local function show(w, on)
    if on then w:Show() else w:Hide() end
  end

  local function section(i)
    if i > 1 then y = y + 12 end
    local sec = f.sections[i]
    sec.top = y
    UI.Place(sec.title.line, box, 0, y, UI.INNER, 1)
    y = y + 6
    UI.Place(sec.title, box, 0, y, 180)
    y = y + 20
  end

  local function finish(i)
    f.sections[i].bottom = y
  end

  -- Режим
  section(1)
  -- Режим работы
  if f.workMode then
    f.workMode:Hide()
    local ww = 0
    local tx = 0
    for _, mode in ipairs(VP.Modes.list) do
      local b = f.tabs[mode.id]
      local bw = math.max(UI.ButtonWidth(b), 120)
      UI.Place(b, box, tx, y, bw, 22)
      if b.SetAlpha then b:SetAlpha(VP.Modes.Current() == mode.id and 1 or 0.6) end
      if b.LockHighlight and b.UnlockHighlight then
        if VP.Modes.Current() == mode.id then b:LockHighlight() else b:UnlockHighlight() end
      end
      tx = tx + bw + 6
    end
    ww = tx
    if f.junkBtn then
      if VP.Modes.Current() == "ench" then
        UI.Place(f.junkBtn, box, tx + 6, y, math.max(UI.ButtonWidth(f.junkBtn), 300), 22)
        f.junkBtn:Show()
      else
        f.junkBtn:Hide()
      end
    end
    local earn = VP.Earn and VP.Earn.On()
    show(f.earnLimitLabel, earn)
    show(f.earnMinus, earn)
    show(f.earnPlus, earn)
    if earn then
      local x = ww + 12
      UI.Place(f.earnLimitLabel, box, x, y + 5, 200)
      x = x + 200 + 4
      UI.Place(f.earnMinus, box, x, y, 24, 22)
      UI.Place(f.earnPlus, box, x + 28, y, 24, 22)
    end
    y = y + 22 + 8
  end

  local modeW = UI.ButtonWidth(f.bulkMode)
  UI.Place(f.bulkMode, box, 0, y, modeW, 22)
  show(f.bulkLabel, bulk)
  show(f.bulkMinus, bulk)
  show(f.bulkEdit, bulk)
  show(f.bulkPlus, bulk)
  if bulk then
    local x = modeW + 20
    local lw = UI.TextWidth(f.bulkLabel:GetText(), 7) + 8
    UI.Place(f.bulkLabel, box, x, y + 5, lw)
    x = x + lw + 6
    UI.Place(f.bulkMinus, box, x, y, 24, 22)
    x = x + 24 + 10
    UI.Place(f.bulkEdit, box, x, y + 1, 46, 20)
    x = x + 46 + 10
    UI.Place(f.bulkPlus, box, x, y, 24, 22)
  end
  if f.mailStop:IsShown() then
    local sw = UI.ButtonWidth(f.mailStop)
    if not bulk then
      UI.Place(f.mailStop, box, UI.INNER - sw, y, sw, 22)
    else
      y = y + 28
      UI.Place(f.mailStop, box, 0, y, sw, 22)
    end
  end
  y = y + 22
  if bulk and tostring(f.bulkInfo:GetText() or "") ~= "" then
    y = y + 5
    UI.Place(f.bulkInfo, box, 0, y, UI.INNER)
    f.bulkInfo:Show()
    y = y + 14
  else
    f.bulkInfo:Hide()
  end
  finish(1)

  -- Покупки
  section(2)
  local capW = math.max(UI.TextWidth(f.optCap:GetText(), 7) + 12, 230)
  UI.Place(f.optCap, box, 0, y + 5, capW)
  local x = capW + 8
  UI.Place(f.capMinus, box, x, y, 24, 22)
  x = x + 24 + 10
  UI.Place(f.optEdit, box, x, y + 1, 52, 20)
  x = x + 52 + 10
  UI.Place(f.capPlus, box, x, y, 24, 22)
  x = x + 24 + 12
  if f.optRaise:IsShown() then
    local rw = UI.ButtonWidth(f.optRaise)
    if x + rw > UI.INNER then
      y = y + 28
      x = 0
    end
    UI.Place(f.optRaise, box, x, y, rw, 22)
  end
  y = y + 22 + 5
  UI.Place(f.capInfo, box, 0, y, UI.INNER)
  y = y + 14
  if f.rebuy:IsShown() or (f.clearTransit and f.clearTransit:IsShown()) or f.bulkReauth:IsShown() then
    y = y + 6
    y = UI.FlowButtons(box, { f.rebuy, f.clearTransit, f.bulkReauth }, y)
  end
  finish(2)

  -- Продажа
  section(3)
  y = UI.FlowButtons(box, { f.sellToggle, f.sellPriceMode }, y)
  local rows = f.sellRows or {}
  local used = 0
  if #rows == 0 then
    y = y + 5
    UI.Place(f.sellPreview, box, 0, y, UI.INNER)
    f.sellPreview:SetText("|cffaaaaaaНечего продавать|r")
    f.sellPreview:Show()
    y = y + 14
  else
    f.sellPreview:Hide()
    y = y + 5
    local function row(values)
      for c, spec in ipairs(UI.SELL_COLS) do
        used = used + 1
        local fs = f.sellCells[used]
        if not fs then
          fs = label(box, "", 0, 0, spec.w)
          if fs.SetWordWrap then fs:SetWordWrap(false) end
          f.sellCells[used] = fs
        end
        UI.Place(fs, box, spec.x + (c == 1 and 0 or 8), y, spec.w - (c == 1 and 0 or 8))
        fs:SetJustifyH(spec.align)
        fs:SetText(VP.Clean(values[c] or ""))
        fs:Show()
      end
      y = y + 15
    end
    local head = {}
    for c, spec in ipairs(UI.SELL_COLS) do head[c] = "|cffffd100" .. spec.title .. "|r" end
    row(head)
    local limit = #rows > 3 and 2 or #rows
    for i = 1, limit do row(rows[i]) end
    if #rows > limit then
      row({ "|cffaaaaaa... и ещё " .. tostring(#rows - limit) .. "|r", "", "", "", "" })
    end
  end
  for i = used + 1, #f.sellCells do f.sellCells[i]:Hide() end
  finish(3)

  -- Сумки
  section(4)
  y = UI.FlowButtons(box, { f.bagToggle, f.bagNow }, y)
  finish(4)

  -- Сервис
  section(5)
  y = UI.FlowButtons(box, f.serviceButtons, y)
  finish(5)

  -- 0.10.0: emblems option and daily summary
  if f.emblemToggle then
    f.sections[6] = f.sections[6] or { title = f.extraTitle }
    section(6)
    y = UI.FlowButtons(box, { f.emblemToggle, f.emblemMinus, f.emblemPlus }, y)
    f.emblemToggle:SetText("Эмблемы в заработке: " .. (VP.Emblem.Enabled() and "вкл" or "выкл"))
    f.emblemReserveLabel:SetText("Запас Эмблема триумфа: " .. VP.Emblem.Reserve())
    UI.Place(f.emblemReserveLabel, box, 0, y + 3, 300)
    y = y + 18
    finish(6)
    f.sections[7] = f.sections[7] or { title = f.summaryTitle }
    section(7)
    for i, lineText in ipairs(VP.Summary.Lines()) do
      local fs = f.summaryLines[i]
      fs:SetText(lineText)
      UI.Place(fs, box, 0, y, UI.INNER)
      fs:Show()
      y = y + 28
    end
    finish(7)
  end

  f.optionsHeight = y
  box:ClearAllPoints()
  box:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", UI.PAD, UI.PAD)
  box:SetSize(UI.INNER, y)
end

function UI.PlaceButtonDefault()
  if UI.button then UI._applyPos(UI.button, nil, UI._DEFAULT_BUTTON) end
end

function UI.ResetPositions()
  local db = VP.InitDB()
  db.button = nil
  db.window = nil
  db.hidden = false
  if UI.button then UI._applyPos(UI.button, nil, UI._DEFAULT_BUTTON) end
  if UI.window then UI._applyPos(UI.window, nil, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }) end
  -- Last resort: drop session state that could otherwise stick.
  if VP.Auction and VP.Auction.ClearSession then VP.Auction.ClearSession() end
  if VP.Mail then
    VP.Mail.buyOverride = nil
    if VP.Mail.DiscardPending then VP.Mail.DiscardPending() end
    VP.InitDB().mailBuys = {}
    VP.InitDB().mail = {}
  end
  VP.lastError = nil
  VP.RequestUpdate()
end

function UI.Init()
  if VP.InCombat() then return end
  UI.CreateButton()
  UI.CreateWindow()
  UI.ApplyState()
  VP.RequestUpdate()
end

function UI.RefreshSections()
  local f = UI.window
  if not f or not f.bulkMode then return end
  local plan = VP.plan
  local db = VP.InitDB()
  if plan and plan.prof then
    local prof = plan.prof
    local target = VP.Planner.BulkTarget(prof, plan.skill or 0)
    if f.bulkEdit and f.bulkEdit:HasFocus() ~= true then f.bulkEdit:SetText(tostring(target)) end
    local on = VP.Planner.BulkOn()
    f.bulkMode:SetText(on and ("Режим: закупить всё до " .. target) or "Режим: по шагам")
    if f.bulkInfo then
      if on then
        local b = plan.bulk
        local left, kinds = 0, 0
        if b then
          for _, n in pairs(b.buy) do if n > 0 then left = left + n; kinds = kinds + 1 end end
        end
        local auth = VP.Auction.BulkAuthorized(plan) and "закупка разрешена" or "закупка ещё не подтверждена"
        f.bulkInfo:SetText("Закупить всё до " .. target .. ": осталось купить " .. left .. " шт., видов " .. kinds .. ". " .. auth .. ".")
      else
        f.bulkInfo:SetText("Покупка по шагам: на аукционе покупаются материалы только текущего шага.")
      end
    end
  end
  if f.workMode then
    f.workMode:SetText(VP.Modes.Get().title)
  end
  if f.earnLimitLabel and VP.Earn then
    f.earnLimitLabel:SetText("Лимит на одну огранку: " .. VP.Earn.Limit())
  end
  if f.sellToggle then
    f.sellToggle:SetText("Продавать излишки на аукционе: " .. (VP.Sell.AHEnabled() and "вкл" or "выкл"))
  end
  if f.sellPriceMode then
    f.sellPriceMode:SetText("Цена продажи: " .. (VP.Auction.SellPriceMode() == "high" and "дороже" or "быстро продать"))
  end
  if f.sellPreview and plan then
    local ah, vendor = VP.Sell.Surplus(plan)
    local rows, present = {}, {}
    local function addRows(list, dest)
      local seen = {}
      for _, st in ipairs(list) do
        if not seen[st.id] and st.where ~= "keep" then
          seen[st.id] = true
          present[st.id] = true
          local n = 0
          for _, o in ipairs(list) do if o.id == st.id and o.where ~= "keep" then n = n + (o.sell or o.count or 0) end end
          local ahPrice = st.market or st.ref
          rows[#rows + 1] = {
            st.name, tostring(n),
            VP.Money((st.vendor or 0)),
            ahPrice and VP.Money(ahPrice) or "?",
            dest,
          }
        end
      end
    end
    addRows(ah, "аукцион")
    addRows(vendor, "торговец")
    for _, e in ipairs(plan.sellList or {}) do
      if not present[e.id] then
        present[e.id] = true
        rows[#rows + 1] = { e.name, tostring(e.count), VP.Money(e.price or 0), "?", "торговец" }
      end
    end
    f.sellRows = rows
  end
  if f.bagToggle and VP.Bags then
    f.bagToggle:SetText("Складывать ювелирку в сумку с набором ювелира: " .. (VP.Bags.Enabled() and "вкл" or "выкл"))
  end
  if f.bulkReauth then
    if VP.Planner.BulkOn() then f.bulkReauth:Show() else f.bulkReauth:Hide() end
  end
  if UI.LayoutOptions then UI.LayoutOptions(f) end
end
