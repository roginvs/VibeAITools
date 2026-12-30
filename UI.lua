-- VibeProf - UI
-- Draggable launcher button with an action label, compact main window,
-- auction house and trade skill panels. Purchases, crafts and learning only happen
-- from hardware clicks on these buttons.

local VP = _G.VibeProf
local UI = {}
VP.UI = UI

local BUTTON_SIZE = 32
-- Default: just left of VibeExport's bottom-right button (-20, 40).
local DEFAULT_BUTTON = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -62, y = 40 }

local function applyPos(frame, saved, def)
  frame:ClearAllPoints()
  if type(saved) == "table" and saved.point and tonumber(saved.x) and tonumber(saved.y) then
    local ok = pcall(frame.SetPoint, frame, saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
    if ok then return end
    frame:ClearAllPoints()
  end
  frame:SetPoint(def.point, UIParent, def.relPoint, def.x, def.y)
end

local function savePos(frame, key)
  local db = VP.InitDB()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  if point and x and y then
    db[key] = { point = point, relPoint = relPoint or point, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

local function backdrop(f, alpha)
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0, 0, 0, alpha or 0.9)
end

-- Decision ------------------------------------------------------------------
-- Computes what the left click does now and what the label says.

local function buyListSorted(plan, list)
  local out = {}
  for id, n in pairs(list or {}) do
    if n > 0 then table.insert(out, { id = id, count = n }) end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end
UI.SortedList = buyListSorted

-- Next item to buy for the current step: first missing item (by list order).
function UI.NextBuy(plan)
  if not plan or not plan.current then return nil end
  local list = buyListSorted(plan, plan.buyNow)
  return list[1]
end

function UI.Decide(plan)
  local prof = plan.prof
  local P = VP.Planner
  local A = VP.Auction
  local C = VP.Craft
  local d = { click = "window" }

  if plan.state == "learn" then
    if C.TrainerOpen() then
      local i, label = C.NextTrainerService(plan)
      if i then
        d.click = "learn"; d.label = "ЛКМ: выучить " .. tostring(label)
      else
        d.label = "У тренера: выучить " .. prof.name
      end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. prof.name
    end
    d.todo = "Выучи " .. prof.name .. " " .. prof.trainerText .. "."
    return d
  end

  if plan.state == "done" then
    local f = prof.finish
    d.label = "Ювелирка " .. prof.target .. ": " .. (f and f.quest or "готово")
    d.todo = f and f.text or "Цель достигнута."
    return d
  end

  if plan.rankNeeded then
    local r = plan.rankNeeded
    if C.TrainerOpen() then
      local i = C.NextTrainerService(plan)
      if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. r.name
      else d.label = "У тренера: выучить " .. r.name end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. r.name
    end
    d.todo = "Навык " .. plan.skill .. "/" .. plan.maxRank .. ": выучи ранг «" .. r.name .. "» " .. prof.trainerText .. "."
    return d
  end

  local step = plan.current
  local part = plan.part
  local buy = UI.NextBuy(plan)

  if buy then
    local name = P.ItemName(prof, buy.id)
    if A.IsOpen() then
      local kind = A.NextClickKind(buy.id)
      if kind == "buy" then
        local lot = A.results[1]
        d.click = "buy"
        local prefix = A.confirm and "ЛКМ: подтвердить покупку " or "ЛКМ: купить "
        d.label = prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      else
        d.click = "search"
        d.label = "ЛКМ: найти " .. name .. " ×" .. buy.count
      end
    else
      d.label = "Иди к аукционеру: купить " .. name .. " ×" .. buy.count
    end
    d.todo = "Купи " .. name .. " ×" .. buy.count .. "."
    if part then d.todo = d.todo .. " Потом сделай «" .. part.recipe.name .. "» ×" .. part.crafts .. "." end
    return d
  end

  -- Nothing to buy: craft.
  local spell, needed = C.TargetRecipe(plan)
  local recipe = spell and prof.recipes[spell]
  if recipe then
    local known = P.KnowsRecipe(prof, spell)
    if known == nil and recipe.source ~= "auto" then
      if C.TrainerOpen() and recipe.source == "trainer" then
        local i = C.NextTrainerService(plan)
        if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. recipe.name
        else d.label = "Открой окно профессии: сделать " .. recipe.name end
      elseif recipe.source == "trainer" then
        d.label = "Иди " .. prof.trainerText .. ": выучить " .. recipe.name
      else
        d.label = "Нужен рецепт: " .. recipe.name
      end
      d.todo = "Рецепт «" .. recipe.name .. "»: " .. (recipe.designWhere or ("выучи " .. prof.trainerText)) .. "."
      if C.TradeSkillOpen(prof) then
        -- The window is open, so the recipe list is authoritative.
        local idx = C.FindRecipe(spell)
        if idx then
          d.click = "craft"
          d.label = "ЛКМ: сделать " .. recipe.name .. " ×" .. tostring(needed)
          d.todo = "Сделай «" .. recipe.name .. "» ×" .. tostring(needed) .. " (до навыка " .. tostring(part and part.to or step.step.to) .. ")."
        end
      end
      return d
    end
    if C.TradeSkillOpen(prof) then
      d.click = "craft"
      d.label = "ЛКМ: сделать " .. recipe.name .. " ×" .. tostring(needed)
    else
      d.label = "Открой окно профессии: сделать " .. recipe.name .. " ×" .. tostring(needed)
    end
    d.todo = "Сделай «" .. recipe.name .. "» ×" .. tostring(needed) .. " (до навыка " .. tostring(step.step.to) .. ")."
    return d
  end

  d.label = "VibeProf"
  d.todo = ""
  return d
end

-- Refresh -------------------------------------------------------------------

local function fmtHave(plan, id)
  local b = plan.bags[id] or 0
  local k = plan.bank[id] or 0
  if k > 0 then return b .. "+" .. k .. "б" end
  return tostring(b)
end

function VP.Refresh()
  if not VP.IsActive() then return end
  local db = VP.InitDB()
  local prof = VP.professions[db.prof] or VP.professions.jc
  if VP.Craft.TradeSkillOpen(prof) then VP.Planner.CacheTradeSkill(prof) end
  local plan = VP.Planner.Build(prof.key)
  VP.plan = plan

  -- AH results
  local buy = UI.NextBuy(plan)
  if buy and VP.Auction.IsOpen() then
    if VP.Auction.itemID ~= buy.id then
      VP.Auction.results = nil
    end
    VP.Auction.CollectResults(prof, buy.count)
  end

  local d = UI.Decide(plan)
  -- At a vendor: left click sells finished leveling products.
  plan.sellList, plan.sellItems, plan.sellValue, plan.sellStacks = VP.Sell.BuildList(plan)
  if VP.Sell.IsOpen() and plan.sellStacks > 0 then
    d = { click = "sell", todo = d.todo,
      label = "ЛКМ: продать " .. plan.sellItems .. " вещей от прокачки (~" .. VP.Money(plan.sellValue) .. ")" }
    if plan.sellStacks > VP.Sell.MAX_PER_CLICK then
      d.label = d.label .. ", за раз до " .. VP.Sell.MAX_PER_CLICK .. " стопок"
    end
  end
  VP.decision = d
  UI.UpdateLauncher(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  UI.UpdatePanels(d, plan)
end

-- Perform the decided action. Only called from OnClick handlers.
function UI.Perform(d)
  if not VP.IsActive() then return end
  local plan = VP.plan
  if not d or not plan then UI.ToggleWindow(); return end
  local prof = plan.prof
  local msg
  if d.click == "search" then
    local buy = UI.NextBuy(plan)
    if buy then VP.Auction.Search(prof, buy.id) end
  elseif d.click == "buy" then
    local buy = UI.NextBuy(plan)
    VP.Auction.Buy(prof, buy and buy.count or nil)
  elseif d.click == "craft" then
    msg = VP.Craft.DoCraft(plan)
  elseif d.click == "learn" then
    msg = VP.Craft.Learn(plan)
  elseif d.click == "sell" then
    msg = VP.Sell.Sell(plan)
  else
    UI.ToggleWindow()
  end
  if msg then VP.Print(msg) end
  VP.RequestUpdate()
end

-- Launcher ------------------------------------------------------------------

function UI.CreateButton()
  if UI.button then return UI.button end
  local db = VP.InitDB()
  local btn = CreateFrame("Button", "VibeProfButton", UIParent)
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_02")
  icon:SetSize(BUTTON_SIZE - 8, BUTTON_SIZE - 8)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(BUTTON_SIZE + 20, BUTTON_SIZE + 20)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  -- Action label above the button
  local lab = CreateFrame("Frame", "VibeProfLabel", btn)
  lab:SetFrameStrata("MEDIUM")
  lab:SetSize(60, 18)
  lab:SetPoint("BOTTOM", btn, "TOP", 0, 2)
  backdrop(lab, 0.75)
  local fs = lab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER", lab, "CENTER", 0, 0)
  fs:SetText("")
  lab.text = fs
  btn.label = lab

  btn:SetScript("OnDragStart", function(self) self:StartMoving() end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePos(self, "button")
    self.justDragged = true
  end)
  btn:SetScript("OnClick", function(self, mouseButton)
    if self.justDragged then self.justDragged = nil; return end
    if mouseButton == "RightButton" then
      UI.ToggleWindow()
    else
      UI.Perform(VP.decision)
    end
  end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("VibeProf", 1, 0.7, 0.28)
    local plan, d = VP.plan, VP.decision
    if plan then
      if plan.learned then
        GameTooltip:AddLine(plan.prof.name .. ": " .. plan.skill .. "/" .. plan.maxRank, 1, 1, 1)
      else
        GameTooltip:AddLine(plan.prof.name .. " не изучено", 1, 1, 1)
      end
      if d and d.todo and d.todo ~= "" then GameTooltip:AddLine(d.todo, 1, 1, 1, true) end
      if VP.Auction.status then GameTooltip:AddLine(VP.Auction.status, 1, 0.82, 0) end
    end
    GameTooltip:AddLine("ПКМ: открыть окно. Перетащить: переместить.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  applyPos(btn, db.button, DEFAULT_BUTTON)
  UI.button = btn
  return btn
end

function UI.UpdateLauncher(d, plan)
  local btn = UI.button
  if not btn then return end
  local text = d and d.label or "VibeProf"
  btn.label.text:SetText(text)
  local w = btn.label.text:GetStringWidth() or 60
  btn.label:SetWidth(math.max(40, w + 14))
end

-- Main window ---------------------------------------------------------------

local function makeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(text)
  return b
end

function UI.CreateWindow()
  if UI.window then return UI.window end
  local db = VP.InitDB()
  local f = CreateFrame("Frame", "VibeProfFrame", UIParent)
  f:SetSize(420, 540)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, "window") end)
  backdrop(f, 0.95)
  applyPos(f, db.window, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 })

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
  title:SetText("|cffffb347VibeProf|r")
  f.title = title

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

  local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  body:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -30)
  body:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  body:SetJustifyH("LEFT")
  body:SetJustifyV("TOP")
  f.body = body

  local act = makeButton(f, "Действие", 150, 22)
  act:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 10)
  act:SetScript("OnClick", function() UI.Perform(VP.decision) end)
  f.act = act

  local alt = makeButton(f, "Другой рецепт", 120, 22)
  alt:SetPoint("LEFT", act, "RIGHT", 6, 0)
  alt:SetScript("OnClick", function()
    local plan = VP.plan
    if plan and plan.current and #plan.current.step.options > 1 then
      VP.Planner.CycleOption(plan.prof, plan.current.step.id)
      VP.Refresh()
    end
  end)
  f.alt = alt

  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "VibeProfFrame") end
  UI.window = f
  return f
end

local function stepName(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

local function listText(plan, list, title)
  local rows = buyListSorted(plan, list)
  if #rows == 0 then return title .. ": ничего\n" end
  local s = title .. ":\n"
  local sum = 0
  local unknown = false
  for _, r in ipairs(rows) do
    local price = VP.Planner.Price(plan.prof, r.id)
    local ptxt
    if price then
      sum = sum + price * r.count
      ptxt = VP.Money(price) .. "/шт"
    else
      unknown = true
      ptxt = "цена ?"
    end
    s = s .. "  " .. VP.Planner.ItemName(plan.prof, r.id) .. ": докупить " .. r.count .. " (есть " .. fmtHave(plan, r.id) .. "), " .. ptxt .. "\n"
  end
  s = s .. "  Примерно: " .. VP.Money(sum) .. (unknown and " + ?" or "") .. "\n"
  return s
end

function UI.UpdateWindow(d, plan)
  local f = UI.window
  if not f then return end
  local prof = plan.prof
  local s = ""
  if plan.learned then
    s = s .. prof.name .. ": |cffffffff" .. plan.skill .. "/" .. plan.maxRank .. "|r\n"
  else
    s = s .. prof.name .. ": |cffffffffне изучено|r\n"
  end
  if plan.current then
    local st = plan.current
    s = s .. "Шаг " .. st.index .. ": навык " .. st.step.from .. "–" .. st.step.to .. ", " .. stepName(st)
    if #st.step.options > 1 then
      s = s .. "  |cffaaaaaa(вариант " .. st.optionIndex .. "/" .. #st.step.options .. (st.reason == "manual" and ", выбран" or ", авто") .. ")|r"
    end
    s = s .. "\n"
  end
  s = s .. "\n|cffffd100Сейчас:|r " .. (d.todo or "") .. "\n"
  if VP.Auction.status then s = s .. "|cffffd100Аукцион:|r " .. VP.Auction.status .. "\n" end
  s = s .. "\n" .. listText(plan, plan.buyNow, "|cffffd100Купить для этого шага|r ")
  s = s .. "\n" .. listText(plan, plan.buyTotal, "|cffffd100Купить до " .. prof.target .. "|r")
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then s = s .. "Дополнительно сделать: " .. VP.Planner.ItemName(prof, id) .. " ×" .. n .. "\n" end
    end
  end
  if plan.next then
    s = s .. "\n|cffffd100Дальше:|r шаг " .. plan.next.index .. " (" .. plan.next.step.from .. "–" .. plan.next.step.to .. "): " .. stepName(plan.next) .. "\n"
  end
  if (prof.tool) and (plan.owned[prof.tool] or 0) == 0 then
    s = s .. "\n|cffff4040Нет предмета:|r " .. VP.Planner.ItemName(prof, prof.tool) .. " (продаёт торговец товаров для ювелиров)\n"
  end
  if plan.bankCachedAt then
    s = s .. "\n|cff888888Банк учтён по последнему открытию (+Nб).|r"
  else
    s = s .. "\n|cff888888Банк ещё не открывался: вещи в банке не учтены.|r"
  end
  s = s .. "\n|cffffd100Можно продать торговцу|r (готовые вещи от прокачки):\n"
  if plan.sellList and #plan.sellList > 0 then
    for _, e in ipairs(plan.sellList) do
      s = s .. "  " .. e.name .. " ×" .. e.count .. "  " .. VP.Money(e.total) .. "\n"
    end
    s = s .. "  Всего: " .. plan.sellItems .. " шт. примерно за " .. VP.Money(plan.sellValue) .. "\n"
  else
    s = s .. "  ничего\n"
  end
  if VP.Auction.spent > 0 then
    s = s .. "\n|cff888888Потрачено на аукционе: " .. VP.Money(VP.Auction.spent) .. "|r"
  end
  f.body:SetText(s)
  f.act:SetText(d.click == "window" and "Обновить" or (d.label:gsub("^ЛКМ: ", ""):sub(1, 40)))
  if plan.current and #plan.current.step.options > 1 then f.alt:Show() else f.alt:Hide() end
end

function UI.ShowWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  VP.Refresh()
end

function UI.ToggleWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  if f:IsShown() then f:Hide() else UI.ShowWindow() end
end

-- Side panels ---------------------------------------------------------------

local function makePanel(name, anchor, title)
  local p = CreateFrame("Frame", name, UIParent)
  p:SetSize(250, 92)
  p:SetFrameStrata("HIGH")
  backdrop(p, 0.92)
  p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, -10)
  local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -6)
  t:SetText(title)
  local info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -4)
  info:SetPoint("RIGHT", p, "RIGHT", -8, 0)
  info:SetJustifyH("LEFT")
  p.info = info
  local b = makeButton(p, "Действие", 110, 22)
  b:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 8)
  b:SetScript("OnClick", function() UI.Perform(VP.decision) end)
  p.btn = b
  p:Hide()
  return p
end

function UI.UpdatePanels(d, plan)
  if VP.Auction.IsOpen() and AuctionFrame then
    if not UI.ahPanel then UI.ahPanel = makePanel("VibeProfAHPanel", AuctionFrame, "|cffffb347VibeProf|r - аукцион") end
    local p = UI.ahPanel
    local txt = d.label or ""
    if VP.Auction.status then txt = txt .. "\n" .. VP.Auction.status end
    txt = txt .. "\nПотрачено: " .. VP.Money(VP.Auction.spent)
    p.info:SetText(txt)
    if d.click == "search" then p.btn:SetText("Найти")
    elseif d.click == "buy" then p.btn:SetText(VP.Auction.confirm and "Подтвердить" or "Купить")
    else p.btn:SetText("Окно") end
    p:Show()
  elseif UI.ahPanel then
    UI.ahPanel:Hide()
  end

  if VP.Craft.TradeSkillOpen(plan.prof) and TradeSkillFrame then
    if not UI.tsPanel then UI.tsPanel = makePanel("VibeProfTSPanel", TradeSkillFrame, "|cffffb347VibeProf|r - профессия") end
    local p = UI.tsPanel
    p.info:SetText(d.todo or "")
    p.btn:SetText(d.click == "craft" and "Сделать" or "Окно")
    p:Show()
  elseif UI.tsPanel then
    UI.tsPanel:Hide()
  end

  if VP.Craft.TrainerOpen() and ClassTrainerFrame then
    if not UI.trPanel then UI.trPanel = makePanel("VibeProfTrainerPanel", ClassTrainerFrame, "|cffffb347VibeProf|r - тренер") end
    local p = UI.trPanel
    p.info:SetText(d.todo or "")
    p.btn:SetText(d.click == "learn" and "Выучить нужное" or "Окно")
    p:Show()
  elseif UI.trPanel then
    UI.trPanel:Hide()
  end

  if VP.Sell.IsOpen() and MerchantFrame then
    if not UI.mPanel then UI.mPanel = makePanel("VibeProfMerchantPanel", MerchantFrame, "|cffffb347VibeProf|r - торговец") end
    local p = UI.mPanel
    local txt = ""
    if plan.sellList and #plan.sellList > 0 then
      for i, e in ipairs(plan.sellList) do
        if i <= 4 then txt = txt .. e.name .. " ×" .. e.count .. "\n" end
      end
      if #plan.sellList > 4 then txt = txt .. "…\n" end
      txt = txt .. "Всего " .. plan.sellItems .. " шт., ~" .. VP.Money(plan.sellValue)
    else
      txt = "Нечего продавать из вещей от прокачки."
    end
    p.info:SetText(txt)
    p.btn:SetText(d.click == "sell" and "Продать" or "Окно")
    p:Show()
  elseif UI.mPanel then
    UI.mPanel:Hide()
  end
end

-- State ---------------------------------------------------------------------

function UI.ApplyState()
  local db = VP.InitDB()
  local active = VP.IsActive()
  if not active then
    if UI.button then UI.button:Hide() end
    if UI.window then UI.window:Hide() end
    if UI.ahPanel then UI.ahPanel:Hide() end
    if UI.tsPanel then UI.tsPanel:Hide() end
    if UI.trPanel then UI.trPanel:Hide() end
    if UI.mPanel then UI.mPanel:Hide() end
    return
  end
  if not UI.button then
    if VP.InCombat() then return end
    UI.CreateButton()
  end
  if db.hidden then UI.button:Hide() else UI.button:Show() end
  VP.RequestUpdate()
end

function UI.ResetPositions()
  local db = VP.InitDB()
  db.button = nil
  db.window = nil
  db.hidden = false
  if UI.button then applyPos(UI.button, nil, DEFAULT_BUTTON) end
  if UI.window then applyPos(UI.window, nil, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }) end
end

function UI.Init()
  if VP.InCombat() then return end
  UI.CreateButton()
  UI.CreateWindow()
  UI.ApplyState()
  VP.RequestUpdate()
end
