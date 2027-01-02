-- VibeAITools - options section inside the main window (right-click on the launcher)
local VP = _G.VibeProf
local UI = VP.UI

-- Options section inside the main window (right-click on the launcher).
local function optionsAllowed()
  return VP.IsActive() and true or false
end

-- Debug log and help are shown inside the main window.
UI.HELP_TEXT = table.concat({
  "Как пользоваться VibeAITools",
  "",
  "ЛКМ по кнопке - выполнить текущее действие: найти или купить материалы на аукционе, изготовить предмет, выучиться у тренера, забрать почту или продать изделия.",
  "ПКМ по кнопке - открыть это окно. Вверху вкладки режимов и «Общие»; под ними состояние и настройки выбранной вкладки.",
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
    p = CreateFrame("Frame", "VibeAIToolsDetailPanel", f)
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

    local edit = CreateFrame("EditBox", "VibeAIToolsDetailEdit", scroll)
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


-- 0.12.0: on/off options are real checkboxes with the label next to them.
local function makeCheck(parent, text, onToggle, hintTitle, hintText)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local lbl = label(parent, text, 0, 0, 420)
  local w = { cb = cb, fs = lbl, _shown = false, _enabled = true, isCheck = true }
  function w:SetText(t) self.text = t; lbl:SetText(t) end
  function w:GetText() return self.text or "" end
  function w:Show() self._shown = true; cb:Show(); lbl:Show() end
  function w:Hide() self._shown = false; cb:Hide(); lbl:Hide() end
  function w:IsShown() return self._shown end
  function w:SetChecked(v) if cb.SetChecked then cb:SetChecked(v and true or false) end self._checked = v and true or false end
  function w:GetChecked() return self._checked end
  function w:Enable()
    self._enabled = true
    if cb.Enable then cb:Enable() end
    lbl:SetText(self.text or "")
  end
  function w:Disable()
    self._enabled = false
    if cb.Disable then cb:Disable() end
    local t = tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    lbl:SetText("|cff888888" .. t .. "|r")
  end
  function w:IsEnabled() return self._enabled end
  -- Tests and callers that click the old button use the checkbox script.
  function w:GetScript(name) return cb:GetScript(name) end
  setmetatable(w, { __index = function(_, k) if k == "_scripts" then return cb._scripts end return nil end })
  function w:Click() local f = cb:GetScript("OnClick"); if f then f(cb) end end
  w.text = text
  lbl:SetText(text)
  cb:SetScript("OnClick", function(self)
    if not optionsAllowed() or not w._enabled then
      if cb.SetChecked then cb:SetChecked(w._checked and true or false) end
      return
    end
    onToggle()
    UI.RefreshOptions()
    VP.Refresh()
  end)
  if hintTitle then tip(cb, hintTitle, hintText or "") end
  cb:Hide(); lbl:Hide()
  return w
end
UI._makeCheck = makeCheck

function UI.CreateOptions(f)
  if f.options then return end
  local box = CreateFrame("Frame", nil, f.child or f)
  box:SetPoint("TOPLEFT", f.child or f, "TOPLEFT", 0, 0)
  box:SetSize(UI.CONTENT_W or UI.INNER, UI.PANEL_H)
  box:EnableMouseWheel(true)
  box:SetScript("OnMouseWheel", UI.WheelContent)
  f.options = box
  f.sections = {}

  local BH = 22

  -- Режим работы: прокачка / зарабатывание (вверху окна опций)
  local workMode = UI._makeButton(box, "Режим: прокачка", 220, BH)
  workMode:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  workMode:Hide()
  f.tabs = {}
  local tabList = {}
  for _, mode in ipairs(VP.Modes.list) do tabList[#tabList + 1] = { id = mode.id, title = mode.title, tip = mode.tip } end
  tabList[#tabList + 1] = { id = "general", title = "Общие", tip = "Покупки, продажа, сумки, почта, сводка и сервис для всех режимов." }
  f.tabList = tabList
  for _, mode in ipairs(tabList) do
    local id = mode.id
    local b = UI._makeButton(f, mode.title, 150, 28)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetTexture(0.55, 0.36, 0.08, 0.65)
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetTexture(1, 0.72, 0.25, 1)
    b:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      UI.SelectTab(id)
    end)
    if b.EnableMouseWheel then
      b:EnableMouseWheel(true)
      b:SetScript("OnMouseWheel", UI.WheelContent)
    end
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
    db.earnBatch = math.max(1, VP.Earn.Batch() - 1)
    VP.Refresh()
  end)
  earnPlus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    local db = VP.InitDB()
    db.earnBatch = math.min(VP.Earn.MAX_LIMIT, VP.Earn.Batch() + 1)
    VP.Refresh()
  end)
  tip(earnPlus, "Покупать и гранить за раз", "Сколько сырых камней одной огранки покупать и гранить за один заход. По умолчанию " .. tostring(VP.Earn.DEFAULT_LIMIT) .. ", максимум " .. tostring(VP.Earn.MAX_LIMIT) .. ".")
  tip(earnMinus, "Покупать и гранить за раз", "Сколько сырых камней одной огранки покупать и гранить за один заход. По умолчанию " .. tostring(VP.Earn.DEFAULT_LIMIT) .. ", максимум " .. tostring(VP.Earn.MAX_LIMIT) .. ".")
  f.postOptions = {}
  for _, spec in ipairs({
    { key = "ahPostPerClick", title = "Лотов за клик", tip = "Сколько лотов выставлять на аукцион одним нажатием. По умолчанию 10." },
    { key = "ahMaxLot", title = "Максимум в лоте", tip = "До какого размера увеличивать лот, если покупатели берут предмет пачками. По умолчанию 10." },
  }) do
    local o = { spec = spec }
    o.minus = UI._makeButton(box, "-", 24, BH)
    o.plus = UI._makeButton(box, "+", 24, BH)
    o.label = label(box, "", 0, 0, 230)
    local function update()
      o.label:SetText(spec.title .. ": " .. tostring(VP.Auction.Option(spec.key)))
    end
    o.update = update
    o.minus:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      VP.InitDB()[spec.key] = math.max(1, VP.Auction.Option(spec.key) - 1)
      if spec.key == "ahPostPerClick" then VP.Auction.batchFallback = nil end
      update()
      VP.Refresh()
    end)
    o.plus:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      VP.InitDB()[spec.key] = math.min(50, VP.Auction.Option(spec.key) + 1)
      if spec.key == "ahPostPerClick" then VP.Auction.batchFallback = nil end
      update()
      VP.Refresh()
    end)
    tip(o.minus, spec.title, spec.tip)
    tip(o.plus, spec.title, spec.tip)
    update()
    f.postOptions[#f.postOptions + 1] = o
  end

  local earnMaxMinus = UI._makeButton(box, "-", 24, BH)
  local earnMaxPlus = UI._makeButton(box, "+", 24, BH)
  local earnMaxLabel = label(box, "", 0, 0, 230)
  f.earnMaxMinus, f.earnMaxPlus, f.earnMaxLabel = earnMaxMinus, earnMaxPlus, earnMaxLabel
  earnMaxMinus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.InitDB().earnMax = math.max(1, VP.Earn.MaxStock() - 1)
    VP.Refresh()
  end)
  earnMaxPlus:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.InitDB().earnMax = math.min(VP.Earn.MAX_LIMIT, VP.Earn.MaxStock() + 1)
    VP.Refresh()
  end)
  tip(earnMaxPlus, "Максимум на аукционе", "Сколько всего держать одной огранки: наши лоты на аукционе + огранки в сумках + сырые камни в сумках и на почте. По умолчанию " .. tostring(VP.Earn.DEFAULT_MAX) .. ".")
  tip(earnMaxMinus, "Максимум на аукционе", "Сколько всего держать одной огранки: наши лоты на аукционе + огранки в сумках + сырые камни в сумках и на почте. По умолчанию " .. tostring(VP.Earn.DEFAULT_MAX) .. ".")

  -- Режим
  f.sections[1] = { title = sectionTitle(box, "Режим"), widgets = {} }
  local targetLabel = label(box, "Цель закупки, уровень:", 4, -24, 164)
  f.bulkLabel = targetLabel
  local tminus = UI._makeButton(box, "-", 24, BH)
  tminus:SetPoint("TOPLEFT", box, "TOPLEFT", 158, -20)
  local tedit = CreateFrame("EditBox", "VibeAIToolsBulkEdit", box, "InputBoxTemplate")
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

  local shoppingLabel = label(box, "", 0, 0, 500)
  local shopping = CreateFrame("Slider", "VibeAIToolsShoppingSteps", box, "OptionsSliderTemplate")
  shopping:SetOrientation("HORIZONTAL")
  shopping:SetMinMaxValues(1, 2)
  shopping:SetValueStep(1)
  shopping:SetHeight(18)
  for suffix, value in pairs({ Low = "1", High = "Весь маршрут", Text = "" }) do
    local fs = _G["VibeAIToolsShoppingSteps" .. suffix]
    if fs then fs:SetText(value) end
  end
  f.shoppingSteps, f.shoppingStepsLabel = shopping, shoppingLabel
  local function applyShopping(self)
    if self.refreshing or not optionsAllowed() then return end
    local prof = VP.Modes.Profession()
    local _, skill = VP.Planner.GetSkill(prof)
    VP.Planner.SetShoppingSteps(self:GetValue(), prof, skill)
    VP.Refresh()
  end
  shopping:SetScript("OnValueChanged", function(self, value)
    if self.refreshing then return end
    local prof = VP.Modes.Profession()
    local _, skill = VP.Planner.GetSkill(prof)
    local max = VP.Planner.ShoppingCount(prof, skill)
    shoppingLabel:SetText("Шагов закупки (включая текущий): " .. (value >= max and "весь маршрут" or tostring(math.floor(value + 0.5))))
  end)
  shopping:SetScript("OnMouseUp", applyShopping)
  tip(shopping, "Сколько шагов покупать", "1 — все материалы текущего шага; 2, 3 и далее — на несколько шагов. Крайнее правое положение — весь оставшийся маршрут. Настройка общая для ювелирки, чар и кузнечного дела. Покупки только по ЛКМ на аукционе.")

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
  local edit = CreateFrame("EditBox", "VibeAIToolsCapEdit", box, "InputBoxTemplate")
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
          if pending then VP.WithClick(UI.SaveCapText, pending, false) end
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
  local sellToggle = makeCheck(box, "Продавать излишки на аукционе", function()
    local db = VP.InitDB()
    db.sellAH = not VP.Sell.AHEnabled()
  end, "Продажа излишков", "Если включено, изделия и лишние материалы выгоднее продать на аукционе. Иначе всё идёт торговцу.")
  f.sellToggle = sellToggle
  local priceMode = makeCheck(box, "Цена продажи: быстро продать", function()
    local db = VP.InitDB()
    db.sellPriceMode = VP.Auction.SellPriceMode() == "fast" and "high" or "fast"
  end, "Цена продажи", "Включено - быстро продать: ниже минимальной цены и не выше рынка Аукционатора; если дешёвые лоты сильно дороже рынка, чуть ниже рынка. Выключено - дороже: на 1 медяк ниже минимальной цены.")
  f.sellPriceMode = priceMode
  local sellPreview = label(box, "", 4, -202, 624)
  f.sellPreview = sellPreview
  f.sellCells = {}

  -- Сумки
  f.sections[4] = { title = sectionTitle(box, "Сумки"), widgets = {} }
  local bagToggle = makeCheck(box, "Складывать ювелирку в сумку с набором ювелира", function()
    if VP.Bags then VP.Bags.SetEnabled(not VP.Bags.Enabled()) end
  end, "Сумки", "Автоматически перекладывать материалы, изделия и эскизы ювелирного дела в сумку, где лежит Набор ювелира.")
  f.bagToggle = bagToggle
  local bagNow = UI._makeButton(box, "Разложить сейчас", 180, BH)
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
  local bagEvictToggle = makeCheck(box, "Выселять чужие вещи из сумки с набором", function()
    if VP.Bags and VP.Bags.SetEvict then VP.Bags.SetEvict(not VP.Bags.EvictEnabled()) end
  end, "Выселение из сумки с набором", "Если сумка с Набором ювелира заполнена, переносить из неё посторонние предметы в обычные сумки. Профильные сумки не трогаются. По умолчанию включено.")
  f.bagEvictToggle = bagEvictToggle

  -- Сервис
  f.sections[5] = { title = sectionTitle(box, "Сервис"), widgets = {} }
  local corner = UI._makeButton(box, "Вернуть кнопку в угол", 170, BH)
  corner:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -312)
  corner:SetScript("OnClick", function()
    if not optionsAllowed() then return end
    VP.ReturnButton()
  end)
  tip(corner, "Кнопка", "Вернуть кнопку VibeAITools в правый нижний угол.")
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
  f.emblemToggle = makeCheck(box, "Эмблемы в заработке", function()
    VP.Emblem.SetEnabled(not VP.Emblem.Enabled())
  end, "Эмблемы", "В режиме зарабатывания, когда других дел нет: обменять лишние эмблемы вниз до Эмблема героизма и купить эпические камни. Запас Эмблема триумфа не тратится.")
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
      text = "Полный сброс VibeAITools: вернуть кнопку и окно на место и сбросить состояние аукциона и почты?",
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
  local function button(key, text, onClick, hint)
    local b = UI._makeButton(box, text, 200, BH)
    b:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      onClick(VP.InitDB())
      UI.RefreshOptions()
      VP.Refresh()
    end)
    f[key] = b
    if hint then tip(b, text, hint) end
    return b
  end
  local function check(key, text, onToggle, hint)
    local w = makeCheck(box, text, function() onToggle(VP.InitDB()) end, text, hint)
    f[key] = w
    return w
  end
  local function strategyButton(key, id, title)
    return check(key, title, function(d)
      if type(d.earnStrategies) ~= "table" then d.earnStrategies = {} end
      d.earnStrategies[id] = not VP.Earn.StrategyOn(id)
    end, "Включить или выключить этот способ заработка.")
  end
  strategyButton("cutToggle", "cuts", "Огранка камней")
  strategyButton("prospectToggle", "prospect", "Просеивание руды")
  strategyButton("enchMatsToggle", "enchmats", "Продажа материалов для чар")

  check("ownGearToggle", "Чарить свои вещи", function(d)
    d.enchOwnGear = not VP.Enchant.OwnGearOn()
    d.enchOwnDeclined = nil
    d.enchOwnApproved = nil
  end, "При прокачке накладывать чары на свои надетые вещи вместо свитков. Чужие чары, которые ты сам сделать не можешь, без вопроса не заменяются.")
  check("deToggle", "Распыление", function(d)
    d.enchDEOff = not d.enchDEOff
  end, "Предлагать распылить ненужные вещи из сумок.")
  check("deBlueToggle", "Распылять синие", function(d)
    d.enchDEBlueOff = not d.enchDEBlueOff or nil
  end, "Распылять синие вещи, которые ниже твоего уровня или не лучше надетых.")
  check("deEpicToggle", "Распылять эпики", function(d)
    d.enchDEEpicOff = not d.enchDEEpicOff or nil
  end, "Распылять ненужные эпические вещи, требующие уровень ниже 80.")
  check("deBuyToggle", "Покупка зелёнок для распыления", function(d)
    d.enchBuyGreensOff = not d.enchBuyGreensOff
  end, "Предлагать купить на аукционе зелёные и синие вещи, если распылить их дешевле, чем купить материал.")
  button("deClear", "Снять пометки с вещей для распыления", function(d)
    d.enchJunk = {}
  end, "Очистить пометки, поставленные кнопкой выше.")
  check("deConfirm", "Спрашивать подтверждение распыления", function(d)
    d.enchDEConfirmed = not d.enchDEConfirmed or nil
  end, "Переключить: подтверждать распыление перед использованием или разрешить его сразу.")

  check("sellKeepToggle", "Не продавать текущий предмет", function()
    local d = VP.decision
    local st = d and d.sell
    if not st or not st.id then
      VP.Print("Сейчас аддон не предлагает продать предмет. Дождись подсказки о продаже и нажми эту кнопку.")
      return
    end
    local SR = VP.SellRules
    local on = not SR.Kept(st.id)
    SR.SetKeep(st.id, on)
    VP.Print((on and "Не продавать: " or "Снова можно продавать: ") .. tostring(st.name or st.id))
    VP.RequestUpdate()
  end)
  check("sellFirstToggle", "На аукционе сначала продавать излишки", function(d)
    d.sellFirst = not VP.Sell.SellFirst()
  end, "При открытом аукционе сначала продавать все излишки (остатки прокачки, материалы чар, огранённые камни и свитки), а потом покупать для профессии. Выключи, чтобы сначала покупать.")

  check("bsVendorOn", "Покупать реагенты у торговца", function(d)
    d.bsVendorOn = not d.bsVendorOn
  end, "Для кузнечного дела покупать плавни, уголь, краску и молот у указанного торговца.")
  check("bsDesignAHOn", "Чертежи: искать на аукционе", function(d)
    d.bsDesignAHOn = not d.bsDesignAHOn
  end, "Если рецепт кузнечного дела даёт только чертёж — сначала искать его на аукционе, потом у торговца. Если чертёж распродан, использовать запасной рецепт.")
  check("bsSocketsOn", "Предлагать гнёзда кузнеца", function(d)
    d.bsSocketsOn = not d.bsSocketsOn
  end, "После навыка 400 предлагать поставить гнёзда кузнеца (наручи/перчатки) на предметы из сетов Outfitter Протовар и Фури.")

  check("npcMapToggle", "Точка на карте для NPC", function(d)
    d.npcMapPin = d.npcMapPin == false
    if d.npcMapPin == false and VP.NPCMap then VP.NPCMap.Clear() end
  end, "Показывать координаты NPC в подсказке и точку на карте и миникарте, когда нужно идти к NPC.")

  check("auction48hToggle", "Выставлять на 48 часов", function(d)
    d.auction48h = VP.AuctionDuration() ~= 3
  end, "Включено: выставлять и перевыставлять лоты на 48 часов. Выключено: на 24 часа. Залог за 48 часов вдвое больше.")

  check("dailyToggle", "Ежедневки ювелира", function()
    if VP.Daily then VP.Daily.SetEnabled(not VP.Daily.Enabled()) end
  end, "Включить или выключить подсказки по ежедневным заданиям ювелира в Даларане (от 375).")

  f.dailyChecks = {}
  f.dailyLabels = {}
  -- 0.12.3: compact labels for the three-column grid; tooltip keeps the full name.
  local dailyCompact = {
    [12958] = "Амулет из нефрита",
    [12959] = "Статуэтка из бивня",
    [12960] = "Брошь Беспощадного солнца",
    [12961] = "Костяная статуэтка",
    [12962] = "Реликвия из брони",
    [12963] = "Реликвия Восходящего Солнца",
  }
  for _, qid in ipairs(VP.Daily and VP.Daily.QuestOrder or {}) do
    local q = VP.JCDaily and VP.JCDaily.quests and VP.JCDaily.quests[qid]
    local cb = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      VP.Daily.SetQuestEnabled(qid, not VP.Daily.QuestEnabled(qid))
      UI.RefreshOptions()
      VP.Refresh()
    end)
    local short = dailyCompact[qid] or VP.Daily.ShortName(qid)
    local lbl = label(box, short, 0, 0, (UI.CONTENT_W or UI.INNER) - 30)
    if lbl.SetWordWrap then lbl:SetWordWrap(false) end
    lbl.compact = short
    if q then
      cb:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(q.name, 1, 0.82, 0)
        if q.farm and q.farm ~= "" then GameTooltip:AddLine(q.farm, 1, 1, 1, true) end
        if not VP.Daily.QuestEnabled(qid) then
          GameTooltip:AddLine("Пропущено по настройке", 0.7, 0.7, 0.7, true)
        end
        GameTooltip:Show()
      end)
      cb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    cb:Hide()
    lbl:Hide()
    f.dailyChecks[qid] = cb
    f.dailyLabels[qid] = lbl
  end

  check("liqToggle", "Учитывать, что продаётся", function()
    if VP.Earn then VP.Earn.SetLiquidity(not VP.Earn.LiquidityOn()) end
  end, "Покупать сырые камни (Страхолит, Царский янтарь, Багровый рубин и другие) по очереди и реже брать огранки, которые выставлялись, но не продавались. Статистика берётся из своих лотов на аукционе и писем аукциона на почте за 14 дней.")

  check("necklaceToggle", "Починка ожерелья", function()
    if VP.Necklace then VP.Necklace.SetEnabled(not VP.Necklace.Enabled()) end
  end, "Покупать недостающие камни (Кальцедоний) для задания «Починка ожерелья» и подсказывать, как починить ожерелье и сдать его Тимоти Джонсу (от 375).")

  check("cookDailyToggle", "Ежедневки кулинарии", function()
    if VP.CookDaily then VP.CookDaily.SetEnabled(not VP.CookDaily.Enabled()) end
  end, "Включить или выключить ежедневные задания кулинарии Даларана в режиме зарабатывания (Альянс, кулинария от 350). Награда: Даларанская кулинарная награда.")
  f.cookDailyChecks = {}
  f.cookDailyLabels = {}
  for _, qid in ipairs(VP.CookDaily and VP.CookDaily.QuestOrder or {}) do
    local CD = VP.CookDaily
    local q = CD.quests[qid]
    local cb = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetScript("OnClick", function()
      if not optionsAllowed() then return end
      CD.SetQuestEnabled(qid, not CD.QuestEnabled(qid))
      UI.RefreshOptions()
      VP.Refresh()
    end)
    local lbl = label(box, q.short, 0, 0, (UI.CONTENT_W or UI.INNER) - 30)
    if lbl.SetWordWrap then lbl:SetWordWrap(false) end
    lbl.compact = q.short
    cb:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(q.name, 1, 0.82, 0)
      for _, g in ipairs(q.gather or {}) do
        GameTooltip:AddLine(CD.items[g.id] .. " x" .. g.count .. " - " .. g.where, 1, 1, 1, true)
      end
      if q.direct then GameTooltip:AddLine(CD.items[q.direct.id] .. " x" .. q.direct.count .. " - " .. q.direct.where, 1, 1, 1, true) end
      if q.cook then GameTooltip:AddLine(CD.items[q.cook.id] .. " x" .. q.cook.count .. " - " .. CD.items[q.cook.reagent] .. " x" .. q.cook.count .. ", " .. q.cook.where, 1, 1, 1, true) end
      GameTooltip:AddLine("Сдать: " .. q.endWhere, 1, 1, 1, true)
      GameTooltip:AddLine("Награда: " .. CD.tokenName .. " x" .. q.reward, 1, 1, 1, true)
      if not CD.QuestEnabled(qid) then GameTooltip:AddLine("Пропущено по настройке", 0.7, 0.7, 0.7, true) end
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    cb:Hide()
    lbl:Hide()
    f.cookDailyChecks[qid] = cb
    f.cookDailyLabels[qid] = lbl
  end

  f.materialsToggle = UI._makeButton(box, "Материалы до 450: показать", 240, BH)
  f.materialsToggle:SetScript("OnClick", function()
    local tb = f.toggles and f.toggles.total
    if tb then
      f.open = f.open or {}
      f.open[tb.stateKey or "total"] = not tb.expanded
      if f.lastPlan then UI.UpdateWindow(f.lastDecision, f.lastPlan) end
    end
  end)

  f.extraTexts = {}
  f.sectionHeads = {}
  for i, sec in ipairs(f.sections) do
    f.sectionHeads[i] = sec
  end
  f.sectionHeads[6] = { title = f.extraTitle }
  f.sectionHeads[7] = { title = f.summaryTitle }
  f.sectionHeads[8] = { title = sectionTitle(box, "") }
  f.sectionHeads[9] = { title = sectionTitle(box, "") }
  f.sectionHeads[10] = { title = sectionTitle(box, "") }

  -- Conditional controls keep their requested visibility while their tab is hidden.
  for _, key in ipairs({ "optRaise", "rebuy", "bulkReauth", "clearTransit", "mailStop" }) do
    local w = f[key]
    if w then
      local show0, hide0 = w.Show, w.Hide
      w.wanted = w:IsShown()
      w.Show = function(self) self.wanted = true; show0(self) end
      w.Hide = function(self) self.wanted = false; hide0(self) end
      w.layoutShow = function(self, on)
        if on and self.wanted then show0(self) else hide0(self) end
      end
    end
  end
  UI.RefreshOptions()
  UI.LayoutOptions(f)
end

UI.SELL_COLS = {
  { title = "Предмет",  x = 0,   w = 256, align = "LEFT" },
  { title = "кол-во",   x = 256, w = 64,  align = "RIGHT" },
  { title = "торговец", x = 320, w = 112, align = "RIGHT" },
  { title = "аукцион",  x = 432, w = 112, align = "RIGHT" },
  { title = "куда",     x = 544, w = 124, align = "RIGHT" },
}

function UI.ViewTab()
  local d = VP.InitDB()
  if d.optionsGeneral then return "general" end
  return VP.Modes.Current()
end

function UI.SelectTab(id)
  local d = VP.InitDB()
  local f = UI.window
  if f and f.detail and f.detail:IsShown() then UI.CloseDetail() end
  if UI.CommitCapEdit then UI.CommitCapEdit() end
  if id == "general" then
    d.optionsGeneral = true
  else
    d.optionsGeneral = false
    VP.Modes.Set(id)
    if id == "earn" then VP.Earn.Stats() end
  end
  if f then f.offset = 0 end
  VP.Refresh()
  if f and f.lastPlan and not VP.IsActive() then UI.UpdateWindow(f.lastDecision, f.lastPlan) end
end

function UI.LayoutTabs(f)
  if not f.tabList then return end
  local current = UI.ViewTab()
  local n = #f.tabList
  local gap = 6
  local w = math.floor((UI.INNER - gap * (n - 1)) / n)
  for i, mode in ipairs(f.tabList) do
    local b = f.tabs[mode.id]
    local active = current == mode.id
    UI.Place(b, f, UI.PAD + (i - 1) * (w + gap), 42, w, 28)
    b:SetText(active and ("|cffffe066" .. mode.title .. "|r") or ("|cffbfbfbf" .. mode.title .. "|r"))
    if b.SetAlpha then b:SetAlpha(active and 1 or 0.65) end
    if b.LockHighlight and b.UnlockHighlight then
      if active then b:LockHighlight() else b:UnlockHighlight() end
    end
    if b.fill then
      UI.Place(b.fill, b, 3, 3, w - 6, 22)
      if active then b.fill:Show() else b.fill:Hide() end
    end
    if b.mark then
      UI.Place(b.mark, b, 4, 23, w - 8, 3)
      if active then b.mark:Show() else b.mark:Hide() end
    end
    b:Show()
  end
end

function UI.LayoutOptions(f)
  if not f or not f.serviceButtons then return end
  local box = f.options
  local W = UI.CONTENT_W or UI.INNER
  local db = VP.InitDB()
  local view = UI.ViewTab()
  local bulk = VP.Planner.BulkOn()
  local y = 0
  UI.LayoutTabs(f)

  local controls = {
    "workMode", "junkBtn", "earnMinus", "earnPlus", "earnLimitLabel", "earnMaxMinus", "earnMaxPlus", "earnMaxLabel",
    "shoppingSteps", "shoppingStepsLabel", "bulkLabel", "bulkMinus", "bulkEdit", "bulkPlus", "bulkMode", "bulkInfo",
    "optCap", "optEdit", "capMinus", "capPlus", "optRaise", "capInfo",
    "rebuy", "clearTransit", "bulkReauth", "sellToggle", "sellPriceMode", "sellPreview",
    "bagToggle", "bagNow", "bagEvictToggle", "emblemToggle", "emblemMinus", "emblemPlus", "emblemReserveLabel",
    "mailStop", "cutToggle", "prospectToggle", "enchMatsToggle",
    "ownGearToggle", "deToggle", "deBlueToggle", "deEpicToggle", "deBuyToggle", "deClear", "deConfirm", "materialsToggle",
    "bsVendorOn", "bsDesignAHOn", "bsSocketsOn",
    "sellFirstToggle", "auction48hToggle", "npcMapToggle", "sellKeepToggle", "dailyToggle", "necklaceToggle", "liqToggle", "cookDailyToggle", "scrollToggle", "cookToggle",
  }
  for _, key in ipairs(controls) do
    local w = f[key]
    if w then
      if w.layoutShow then w:layoutShow(false) else w:Hide() end
    end
  end
  for _, w in ipairs(f.serviceButtons) do w:Hide() end
  for _, o in ipairs(f.postOptions or {}) do o.minus:Hide(); o.plus:Hide(); o.label:Hide() end
  for _, w in ipairs(f.sellCells or {}) do w:Hide() end
  for _, w in ipairs(f.summaryLines or {}) do w:Hide() end
  for _, w in ipairs(f.extraTexts or {}) do w:Hide() end
  for _, row in ipairs(f.illiquidRows or {}) do row:Hide() end
  for _, w in pairs(f.dailyChecks or {}) do w:Hide() end
  for _, w in pairs(f.dailyLabels or {}) do w:Hide() end
  for _, w in pairs(f.cookDailyChecks or {}) do w:Hide() end
  for _, w in pairs(f.cookDailyLabels or {}) do w:Hide() end
  for _, sec in pairs(f.sectionHeads or f.sections) do
    sec.title:Hide()
    sec.title.line:Hide()
  end

  f.sections = {}
  local function section(title)
    local heads = f.sectionHeads or {}
    local i = #f.sections + 1
    local sec = heads[i]
    if not sec then return end
    if y > 0 then y = y + 16 end
    sec.top = y
    sec.title:SetText("|cffffb347" .. title .. "|r")
    UI.Place(sec.title.line, box, 0, y, W, 1)
    sec.title.line:Show()
    y = y + 8
    UI.Place(sec.title, box, 0, y, W)
    sec.title:Show()
    y = y + 22
    f.sections[i] = sec
  end

  local usedText = 0
  local function gap()
    local sec = f.sections[#f.sections]
    if sec and y > sec.top + 30 then y = y + 8 end
  end

  local function text(w, value)
    local ok = value ~= nil and tostring(value) ~= ""
    if not ok then return end
    gap()
    value = VP.Clean(value)
    UI.Place(w, box, 0, y, W)
    w:SetText(value)
    w:Show()
    local lines = 0
    for line in (tostring(value) .. "\n"):gmatch("(.-)\n") do
      lines = lines + math.max(1, math.ceil(UI.TextWidth(line, 7) / W))
    end
    local h = lines * 13
    local actual = w.GetStringHeight and w:GetStringHeight()
    if type(actual) == "number" and actual > h then h = actual end
    y = y + h
  end

  local function extra(value)
    f.extraTexts = f.extraTexts or {}
    usedText = usedText + 1
    local fs = f.extraTexts[usedText]
    if not fs then
      fs = label(box, "", 0, 0, W)
      f.extraTexts[usedText] = fs
    end
    text(fs, value)
  end

  local function setShown(w, on)
    if not w then return end
    if w.layoutShow then w:layoutShow(on)
    elseif on then w:Show() else w:Hide() end
  end

  local function buttons(list)
    local visible = false
    for _, b in ipairs(list) do
      setShown(b, true)
      if b:IsShown() then visible = true end
    end
    if visible then
      gap()
      y = UI.FlowButtons(box, list, y)
    end
  end

  -- Label, minus, [edit], plus and optional additional controls on one row.
  local function stepper(lbl, minus, edit, plus, before, after)
    gap()
    local items = {}
    if before then items[#items + 1] = { w = before, width = math.min(W, UI.ButtonWidth(before)), h = 22, dy = 0 } end
    if lbl then
      local lw = math.min(W, UI.TextWidth(lbl:GetText(), 7) + 12)
      items[#items + 1] = { w = lbl, width = lw, dy = 4 }
    end
    if minus then items[#items + 1] = { w = minus, width = 28, h = 22, dy = 0 } end
    if edit then items[#items + 1] = { w = edit, width = 52, h = 20, dy = 1 } end
    if plus then items[#items + 1] = { w = plus, width = 28, h = 22, dy = 0 } end
    if after then
      setShown(after, true)
      if after:IsShown() then items[#items + 1] = { w = after, width = math.min(W, UI.ButtonWidth(after)), h = 22, dy = 0 } end
    end
    local x = 0
    for _, it in ipairs(items) do
      if x > 0 and x + it.width > W then
        x = 0
        y = y + 30
      end
      UI.Place(it.w, box, x, y + it.dy, it.width, it.h)
      it.w:Show()
      x = x + it.width + 8
    end
    y = y + 22
  end

  local function onoff(v) return v and "вкл" or "выкл" end

  -- Row of checkboxes: box 24px, label to the right, wraps to the next line.
  local function checks(list)
    local visible = {}
    for _, c in ipairs(list) do
      if c then
        setShown(c, true)
        if c:IsShown() then visible[#visible + 1] = c end
      end
    end
    if #visible == 0 then return end
    gap()
    local x = 0
    for _, c in ipairs(visible) do
      local lw = math.ceil(UI.TextWidth(c:GetText(), 7)) + 6
      local w = 26 + lw
      if x > 0 and x + w > W then
        x = 0
        y = y + 26
      end
      UI.Place(c.cb, box, x, y, 24, 24)
      UI.Place(c.fs, box, x + 26, y + 5, math.min(lw, W - x - 26), 15)
      c.cb:Show(); c.fs:Show()
      x = x + w + 14
    end
    y = y + 24
  end

  if view == "jc" or view == "ench" or view == "bs" then
    local prof = VP.Modes.Get(view).prof
    prof = VP.professions[prof]
    local _, skill = VP.Planner.GetSkill(prof)
    local max = VP.Planner.ShoppingCount(prof, skill)
    local selected = tonumber(db.shoppingSteps)
    local value = selected == 0 and max or math.min(max, selected or 1)
    section("Глубина закупки")
    f.shoppingStepsLabel:SetText("Шагов закупки (включая текущий): " .. (selected == 0 and "весь маршрут" or tostring(value))
      .. (selected == nil and " (сейчас прежний режим)" or ""))
    text(f.shoppingStepsLabel, f.shoppingStepsLabel:GetText())
    f.shoppingSteps.refreshing = true
    f.shoppingSteps:SetMinMaxValues(1, math.max(2, max))
    f.shoppingSteps:SetValue(value)
    f.shoppingSteps.refreshing = nil
    UI.Place(f.shoppingSteps, box, 12, y + 8, W - 24, 18)
    f.shoppingSteps:Show()
    y = y + 44
  end

  if view == "jc" then
    section("Закупка для ювелирного дела")
    if bulk and db.shoppingSteps == nil then
      stepper(f.bulkLabel, f.bulkMinus, f.bulkEdit, f.bulkPlus, f.bulkMode)
      if tostring(f.bulkInfo:GetText() or "") ~= "" then text(f.bulkInfo, f.bulkInfo:GetText()) end
    end
    local target = VP.professions.jc.target or 450
    local expanded = false
    local key = "total"
    if bulk and VP.plan and VP.plan.bulk then
      target = VP.plan.bulk.target or target
      if VP.plan.bulk.plan then expanded = true; key = "bulk" end
    end
    if f.open and f.open[key] ~= nil then expanded = f.open[key] end
    f.materialsToggle:SetText((expanded and "Скрыть" or "Показать") .. " материалы до " .. tostring(target))
    -- 0.12.3: purchase buttons side by side.
    local first = db.shoppingSteps == nil and (bulk and f.bulkReauth or f.bulkMode) or nil
    local rowButtons = {}
    local purchaseButtons = first and { first, f.materialsToggle } or { f.materialsToggle }
    for _, b in ipairs(purchaseButtons) do
      setShown(b, true)
      if b:IsShown() then rowButtons[#rowButtons + 1] = b end
    end
    if #rowButtons > 0 then
      gap()
      local spacing = 6
      local available = W - spacing * (#rowButtons - 1)
      local total = 0
      for _, b in ipairs(rowButtons) do total = total + UI.ButtonWidth(b) end
      local x = 0
      for _, b in ipairs(rowButtons) do
        local w = UI.ButtonWidth(b)
        if total > available then w = math.floor(available / #rowButtons) end
        UI.Place(b, box, x, y, w, 22)
        x = x + w + spacing
      end
      y = y + 22
    end
    local jcLearned, jcSkill = VP.Planner.GetSkill(VP.professions.jc)
    if jcLearned and (jcSkill or 0) >= (VP.JCDaily and VP.JCDaily.skill or 375) and VP.Daily then
      section("Ежедневки ювелира")
      f.dailyToggle:SetChecked(VP.Daily.Enabled())
      if f.necklaceToggle and VP.Necklace then f.necklaceToggle:SetChecked(VP.Necklace.Enabled()) end
      checks({ f.dailyToggle, f.necklaceToggle })
      local list = {}
      for _, qid in ipairs(VP.Daily.QuestOrder or {}) do
        if f.dailyChecks and f.dailyChecks[qid] and f.dailyLabels and f.dailyLabels[qid] then
          list[#list + 1] = qid
        end
      end
      if #list > 0 then
        gap()
        local cols, spacing = 3, 8
        local colW = math.floor((W - spacing * (cols - 1)) / cols)
        for i, qid in ipairs(list) do
          local cb, lbl = f.dailyChecks[qid], f.dailyLabels[qid]
          local col = (i - 1) % cols
          local row = math.floor((i - 1) / cols)
          local x = col * (colW + spacing)
          local yy = y + row * 26
          local on = VP.Daily.QuestEnabled(qid)
          if cb.SetChecked then cb:SetChecked(on) end
          UI.Place(cb, box, x, yy, 22, 22)
          cb:Show()
          local short = lbl.compact or VP.Daily.ShortName(qid)
          local txt = on and short or ("|cff888888" .. short .. "|r")
          UI.Place(lbl, box, x + 26, yy + 4, colW - 26, 15)
          lbl:SetText(VP.Clean(txt))
          lbl:Show()
          -- Hovering or clicking the label acts like the checkbox.
          if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -(colW - 22), 0, 0) end
        end
        y = y + math.ceil(#list / cols) * 26 - 4
      end
    end
  elseif view == "earn" then
    section("Огранка")
    stepper(f.earnLimitLabel, f.earnMinus, nil, f.earnPlus)
    stepper(f.earnMaxLabel, f.earnMaxMinus, nil, f.earnMaxPlus)
    if f.liqToggle and VP.Earn and VP.Earn.LiquidityLines then
      f.liqToggle:SetChecked(VP.Earn.LiquidityOn())
      checks({ f.liqToggle })
      for _, line in ipairs(VP.Earn.LiquidityLines()) do extra(line) end
    end
    section("Способы заработка")
    local hasJC = VP.Planner.GetSkill(VP.professions.jc) and true or false
    local hasEnch = VP.professions.ench and VP.Planner.GetSkill(VP.professions.ench) and true or false
    f.cutToggle:SetChecked(VP.Earn.StrategyOn("cuts"))
    f.prospectToggle:SetChecked(VP.Earn.StrategyOn("prospect"))
    f.enchMatsToggle:SetChecked(VP.Earn.StrategyOn("enchmats"))
    f.emblemToggle:SetChecked(VP.Emblem.Enabled())
    checks({ hasJC and f.cutToggle or nil, hasJC and f.prospectToggle or nil, f.enchMatsToggle })
    if f.scrollToggle then
      f.scrollToggle:SetChecked(VP.ScrollEarn and VP.ScrollEarn.Enabled() or false)
      checks({ hasEnch and f.scrollToggle or nil })
    end
    if f.cookToggle then
      f.cookToggle:SetChecked(VP.Cook and VP.Cook.Enabled() or false)
      checks({ VP.Cook and VP.Cook.HasCooking() and f.cookToggle or nil })
    end
    checks({ f.emblemToggle })
    if VP.Emblem.Enabled() then
      f.emblemReserveLabel:SetText("Оставить без обмена: Эмблема триумфа - " .. VP.Emblem.Reserve())
      stepper(f.emblemReserveLabel, f.emblemMinus, nil, f.emblemPlus)
    end
    if VP.CookDaily and VP.CookDaily.Alliance() and VP.CookDaily.Skill() then
      local CD = VP.CookDaily
      section("Ежедневки кулинарии")
      f.cookDailyToggle:SetChecked(CD.Enabled())
      checks({ f.cookDailyToggle })
      gap()
      local cols, spacing = 3, 8
      local colW = math.floor((W - spacing * (cols - 1)) / cols)
      for i, qid in ipairs(CD.QuestOrder) do
        local cb, lbl = f.cookDailyChecks[qid], f.cookDailyLabels[qid]
        local x = ((i - 1) % cols) * (colW + spacing)
        local yy = y + math.floor((i - 1) / cols) * 26
        local on = CD.QuestEnabled(qid)
        if cb.SetChecked then cb:SetChecked(on) end
        UI.Place(cb, box, x, yy, 22, 22)
        cb:Show()
        local short = lbl.compact
        UI.Place(lbl, box, x + 26, yy + 4, colW - 26, 15)
        lbl:SetText(VP.Clean(on and short or ("|cff888888" .. short .. "|r")))
        lbl:Show()
        if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -(colW - 22), 0, 0) end
      end
      y = y + math.ceil(#CD.QuestOrder / cols) * 26 - 4
      local _, cookSkill = CD.Skill()
      if cookSkill < CD.skill then extra("Ежедневки кулинарии доступны с навыка " .. CD.skill .. ".") end
    end
  elseif view == "ench" then
    section("Прокачка")
    f.ownGearToggle:SetChecked(VP.Enchant.OwnGearOn())
    checks({ f.ownGearToggle })
    section("Распыление")
    f.deToggle:SetChecked(not db.enchDEOff)
    f.deBuyToggle:SetChecked(not db.enchBuyGreensOff)
    f.deBlueToggle:SetChecked(not db.enchDEBlueOff)
    f.deEpicToggle:SetChecked(not db.enchDEEpicOff)
    f.deConfirm:SetChecked(not db.enchDEConfirmed)
    buttons({ f.junkBtn, f.deClear })
    checks({ f.deToggle, f.deBuyToggle })
    checks({ f.deBlueToggle, f.deEpicToggle })
    checks({ f.deConfirm })
    local marked = 0
    for _ in pairs(db.enchJunk or {}) do marked = marked + 1 end
    extra("|cffaaaaaaПомечено видов вещей: " .. marked .. ". Надетые вещи и вещи с камнями или чарами не распыляются.|r")
  elseif view == "bs" then
    section("Прокачка")
    f.bsVendorOn:SetChecked(db.bsVendorOn ~= false)
    f.bsDesignAHOn:SetChecked(db.bsDesignAHOn ~= false)
    f.bsSocketsOn:SetChecked(db.bsSocketsOn ~= false)
    checks({ f.bsVendorOn })
    checks({ f.bsDesignAHOn })
    checks({ f.bsSocketsOn })
    extra("|cffaaaaaaПосле навыка 400: гнёзда кузнеца (наручи/перчатки) для сетов Outfitter 'Протовар' и 'Фури'.|r")
  elseif view == "general" then
    section("Покупки")
    stepper(f.optCap, f.capMinus, f.optEdit, f.capPlus, nil, f.optRaise)
    text(f.capInfo, "Потолок цены - единственный предел: лоты дороже потолка не покупаются.")

    section("Продажа и сумки")
    for _, o in ipairs(f.postOptions or {}) do
      o.update()
      stepper(o.label, o.minus, nil, o.plus)
    end
    checks({ f.sellFirstToggle })
    checks({ f.auction48hToggle })
    checks({ f.npcMapToggle })
    checks({ f.sellKeepToggle })
    checks({ f.sellToggle, f.sellPriceMode })
    checks({ f.bagToggle })
    buttons({ f.bagNow })
    checks({ f.bagEvictToggle })
    local rows = f.sellRows or {}
    local used = 0
    if #rows == 0 then
      text(f.sellPreview, "|cffaaaaaaНечего продавать|r")
    else
      gap()
      local function row(values)
        for c, spec in ipairs(UI.SELL_COLS) do
          used = used + 1
          local fs = f.sellCells[used]
          if not fs then
            fs = label(box, "", 0, 0, spec.w)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            f.sellCells[used] = fs
          end
          UI.Place(fs, box, spec.x + (c == 1 and 0 or 8), y, spec.w - (c == 1 and 0 or 8), 15)
          fs:SetJustifyH(spec.align)
          fs:SetText(VP.Clean(values[c] or ""))
          fs:Show()
        end
        y = y + 17
      end
      local head = {}
      for c, spec in ipairs(UI.SELL_COLS) do head[c] = "|cffffd100" .. spec.title .. "|r" end
      row(head)
      for _, r in ipairs(rows) do row(r) end
    end

    if VP.SellRules and VP.SellRules.IlliquidDecisions then
      local decided = VP.SellRules.IlliquidDecisions()
      if #decided > 0 then
        extra("Неликвид (общий список для персонажей этого мира):")
        f.illiquidRows = f.illiquidRows or {}
        for i, dec in ipairs(decided) do
          local b = f.illiquidRows[i]
          if not b then
            b = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
            b:SetScript("OnClick", function(self)
              if not VP.IsActive() then return end
              if self.itemID then VP.SellRules.DecideIlliquid(self.itemID, "undo") end
              UI.LayoutOptions(f)
            end)
            f.illiquidRows[i] = b
          end
          b.itemID = dec.id
          local category = dec.decision == "vendor" and "продавать торговцу" or "не выставлять"
          b:SetText(VP.Clean(dec.name .. " (" .. category .. ") - вернуть на аукцион"))
          gap()
          UI.Place(b, box, 0, y, math.min(W, 560), 22)
          b:Show()
          y = y + 22
        end
      end
    end

    section("Почта в пути")
    local transit = {}
    local plan = VP.plan
    for id, n in pairs(plan and plan.transit or {}) do
      if (tonumber(n) or 0) > 0 then transit[#transit + 1] = { id = id, n = n } end
    end
    table.sort(transit, function(a, b) return tostring(a.id) < tostring(b.id) end)
    local lines = {}
    for _, t in ipairs(transit) do
      local name = VP.Safe(GetItemInfo, t.id) or (VP.professions.jc.items and VP.professions.jc.items[t.id]) or ("item:" .. tostring(t.id))
      local left = VP.Mail and VP.Mail.TransitRemaining and VP.Mail.TransitRemaining(t.id)
      lines[#lines + 1] = tostring(name) .. " x" .. tostring(t.n) .. (left and (" - ждать ещё " .. VP.Mail.FormatRemaining(left)) or "")
    end
    for _, purchase in ipairs(db.mailPending or {}) do
      lines[#lines + 1] = tostring(purchase.name or purchase.id) .. " x" .. tostring(purchase.count or 1) .. " - покупка подтверждается"
    end
    extra(#lines > 0 and table.concat(lines, "\n") or "|cffaaaaaaНет покупок в пути|r")
    buttons({ f.clearTransit, f.rebuy, f.mailStop })

    section("Сводка")
    for i, lineText in ipairs(VP.Summary.Lines()) do
      if f.summaryLines[i] then text(f.summaryLines[i], lineText) end
    end

    section("Сервис")
    buttons(f.serviceButtons)
  end

  if box.GetChildren then
    for _, c in ipairs({ box:GetChildren() }) do
      if type(c) == "table" and not c.wheelForward and c.EnableMouseWheel and c.SetScript then
        c.wheelForward = true
        c:EnableMouseWheel(true)
        c:SetScript("OnMouseWheel", UI.WheelContent)
      end
    end
  end
  for i, sec in ipairs(f.sections) do
    if i < #f.sections then sec.bottom = f.sections[i + 1].top - 16
    else sec.bottom = y end
  end

  local changed = f.optionsHeight ~= y
  f.optionsHeight = y
  box:SetSize(W, math.max(1, y))
  if changed and not f.updatingWindow and f.lastPlan and f.lastDecision then
    UI.UpdateWindow(f.lastDecision, f.lastPlan)
  end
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
    f.earnLimitLabel:SetText("Покупать и гранить за раз: " .. VP.Earn.Batch() .. " (по умолчанию " .. VP.Earn.DEFAULT_LIMIT .. ")")
    if f.earnMaxLabel then f.earnMaxLabel:SetText("Максимум на аукционе: " .. VP.Earn.MaxStock() .. " (по умолчанию " .. VP.Earn.DEFAULT_MAX .. ")") end
  end
  if f.sellToggle then
    if f.sellToggle.SetChecked then f.sellToggle:SetChecked(VP.Sell.AHEnabled()) end
  end
  if f.sellFirstToggle then
    if f.sellKeepToggle then
      local st = VP.decision and VP.decision.sell
      if st and st.id and VP.SellRules.Kept(st.id) then
        f.sellKeepToggle:SetText("Снова продавать: " .. tostring(st.name or st.id))
        f.sellKeepToggle:SetChecked(true)
        f.sellKeepToggle:Enable()
      elseif st and st.id then
        f.sellKeepToggle:SetText("Не продавать: " .. tostring(st.name or st.id))
        f.sellKeepToggle:SetChecked(false)
        f.sellKeepToggle:Enable()
      else
        f.sellKeepToggle:SetText("Не продавать текущий предмет")
        f.sellKeepToggle:SetChecked(false)
        f.sellKeepToggle:Disable()
      end
    end
    if f.sellFirstToggle.SetChecked then f.sellFirstToggle:SetChecked(VP.Sell.SellFirst()) end
  end
  if f.npcMapToggle and f.npcMapToggle.SetChecked then
    f.npcMapToggle:SetChecked(VP.InitDB().npcMapPin ~= false)
  end
  if f.auction48hToggle and f.auction48hToggle.SetChecked then
    f.auction48hToggle:SetChecked(VP.AuctionDuration() == 3)
  end
  if f.sellPriceMode then
    if f.sellPriceMode.SetChecked then f.sellPriceMode:SetChecked(VP.Auction.SellPriceMode() ~= "high") end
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
    if f.bagToggle.SetChecked then f.bagToggle:SetChecked(VP.Bags.Enabled()) end
  end
  if f.bagEvictToggle and VP.Bags then
    if f.bagEvictToggle.SetChecked then f.bagEvictToggle:SetChecked(VP.Bags.EvictEnabled()) end
  end
  if f.bulkReauth then
    if VP.Planner.BulkOn() then f.bulkReauth:Show() else f.bulkReauth:Hide() end
  end
  if UI.LayoutOptions then UI.LayoutOptions(f) end
end
