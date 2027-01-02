-- VibeAITools - texts: one explicit instruction for the tooltip line and the hint
local VP = _G.VibeProf
local UI = VP.UI

-- Perform the decided action. Only called from OnClick handlers.
-- Temporary on-screen hint. Left-click never opens the main window.
-- One explicit instruction shared by the first tooltip line and the on-screen hint.
function UI.PausedInstruction()
  local state = VP.State and VP.State() or "active"
  if state == "instance" then
    if VP.IsActive() then return nil end
    if VP.InCombat() then
      return "Выйди из подземелья или рейда, затем нажми ЛКМ по VibeAITools, чтобы продолжить прокачку ювелирного дела"
    end
    return "Нажми ЛКМ по VibeAITools, чтобы обновить и выполнить действие; ПКМ — открыть окно"
  elseif state == "combat" then
    return "Дождись окончания боя, затем нажми ЛКМ по VibeAITools, чтобы продолжить прокачку ювелирного дела"
  end
end

local function auctionInstruction(d, plan)
  local A, P = VP.Auction, VP.Planner
  local buy = d.buy or UI.NextBuy(plan)
  if not buy then
    return "Закрой аукцион и открой окно ювелирного дела: проверь следующий рецепт"
  end
  local prof = plan.prof
  local name = P.ItemName(prof, buy.id)
  local item = name .. " x" .. buy.count
  local design
  for _, r in pairs(prof.recipes) do
    if r.design == buy.id then design = r; break end
  end
  local alternative = design and design.designVendorBuy
  if A.itemID == buy.id then
    local over = A.scanInfo and A.scanInfo.over
    if not (A.results and #A.results > 0) and over then
      local base = "Не покупай " .. item .. " на аукционе (дороже потолка, дешевле всего "
        .. VP.Money(over.unit) .. "/шт): "
      if alternative then return base .. alternative end
      if over.needPercent <= 1000 then
        return base .. "нажми ЛКМ позже, чтобы найти дешевле, или подними потолок до " .. over.needPercent .. "%: ПКМ по кнопке -> Общие"
      end
      return base .. "нажми ЛКМ позже, чтобы найти другой лот"
    end
    local wait = A.WaitState and A.WaitState()
    if wait then
      local page = (VP.Auction.page or 0) + 1
      if VP.Auction.queued then
        return "Ищу " .. tostring(VP.Auction.itemName or item) .. " на аукционе: жду, пока аукцион будет готов"
      end
      if VP.Auction.waiting then
        return "Ищу " .. tostring(VP.Auction.itemName or item) .. " на аукционе, стр. " .. page
      end
      return tostring(wait.why or "Покупка подтверждается")
    end
    if d.click == "buy" and A.results and A.results[1] then
      local lot = A.results[1]
      local money = VP.Safe(GetMoney)
      if type(money) == "number" and money < lot.buyout then
        if alternative then return "Не хватает денег: " .. alternative end
        return "Возьми из банка или заработай ещё " .. VP.Money(lot.buyout - money)
          .. ", затем купи на аукционе " .. lot.name .. " x" .. lot.count
      end
      if A.confirm then
        return "Подтверди покупку — я куплю на аукционе " .. (design and ("эскиз: " .. design.name) or lot.name)
          .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
      end
      return "Я куплю " .. (design and ("эскиз: " .. design.name) or lot.name)
        .. " x" .. lot.count .. " на аукционе за " .. VP.Money(lot.buyout)
    end
    if A.status and not A.lastSearchOK then
      if A.lastSearchOK == false and A.scanInfo then
        if alternative then return "На аукционе нет лотов: " .. item .. ". " .. alternative end
        return (A.status or ("На аукционе нет лотов с ценой выкупа: " .. name)) .. ". Нажми ЛКМ позже, чтобы искать снова"
      end
      if design then
        return "Я найду на аукционе эскиз: " .. design.name .. " x1"
      end
      return "Я найду на аукционе " .. item .. " ещё раз"
    end
  end
  if design then
    return "Я найду на аукционе эскиз: " .. design.name .. " x1, чтобы купить его"
  end
  return "Я найду на аукционе " .. item .. ", чтобы купить"
end

function UI._baseInstruction(d, plan)
  local paused = UI.PausedInstruction()
  if paused then return paused end
  if not plan then return "Введи /reload, чтобы перезагрузить VibeAITools и построить план ювелирного дела" end
  local prof, P, C = plan.prof, VP.Planner, VP.Craft
  if not d then
    return "Открой окно ювелирного дела: проверь текущий навык и рецепты"
  end

  if d.click == "design" and d.useDesign then
    return "я выучу " .. VP.Planner.ItemName(prof, d.useDesign.id) .. " x1 из сумок"
  end
  if d.click == "unavailable" then
    local u = d.unavailable or (d.buy and VP.Auction.UnavailableInfo and VP.Auction.UnavailableInfo(d.buy.id))
    return (u and u.status) or d.instruction or d.label or "На аукционе нет подходящих лотов"
  end
  if d.space then
    return d.instruction or VP.Sell.FullBagsText(plan)
  end
  if d.click == "sell" then
    if d.splitText then return d.splitText end
    return "Я продам торговцу " .. tostring(plan.sellItems or 0) .. " шт. изделий от прокачки"
  end
  if d.click == "mail" then
    if VP.Mail and VP.Mail.autoTake then return "Забираю почту..." end
    if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
      local done, total = VP.Mail.OpenAllProgress()
      return "Забираю почту: " .. tostring(done) .. "/" .. tostring(total)
    end
    local n, hidden = 0, 0
    if VP.Mail and VP.Mail.OpenAllCount then n, hidden = VP.Mail.OpenAllCount() end
    if (n or 0) + (hidden or 0) <= 0 then return "я заберу всю почту" end
    return "я заберу всю почту (" .. tostring((n or 0) + (hidden or 0)) .. " " .. VP.Plural((n or 0) + (hidden or 0), "письмо", "письма", "писем") .. ")"
  end
  if d.click == "wait" then
    if d.waitSell or d.waitPost then
      return d.label or "Жди: идёт поиск цены продажи"
    end
    local left = VP.Mail and VP.Mail.PendingRemaining and VP.Mail.PendingRemaining() or 0
    left = math.max(0, math.ceil(left))
    return "Покупка подтверждается" .. (left > 0 and (" (" .. left .. " с)") or "")
  end
  if d.click == "estimate" and d.buy then
    for _, recipe in pairs(prof.recipes) do
      if recipe.design == d.buy.id then
        local name = P.ItemName(prof, d.buy.id)
        if UI._count(plan.mail, d.buy.id) > UI._count(plan.transit, d.buy.id) then
          return "Открой почтовый ящик — я заберу " .. name .. " x1"
        end
        return "Дождись письма в пути: " .. name .. " x1, затем открой почтовый ящик — я заберу " .. name
          .. " x1. Если письма нет, нажми ЛКМ ещё раз, чтобы купить снова"
      end
    end
    return "Иди к почтовому ящику: проверь, пришёл ли " .. P.ItemName(prof, d.buy.id) .. " x" .. d.buy.count
      .. ". Если письма нет, нажми ЛКМ ещё раз, чтобы купить на аукционе"
  end
  if (d.click == "search" or d.click == "buy") and VP.Auction.IsOpen() then
    return auctionInstruction(d, plan)
  end
  if d.instruction then return d.instruction end

  if plan.state == "learn" then
    if d.click == "learn" then return "Я выучу " .. prof.name end
    if C.TrainerOpen() then return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. prof.name end
    return "Иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. prof.name
  end
  if plan.state == "done" then
    return UI._finishDecision({ click = "window" }, plan).instruction
  end

  if d.mailItems then
    return d.todo or ("Открой почтовый ящик — я заберу предметы x" .. d.mailItems)
  end

  if plan.rankNeeded and d.click ~= "learn" then
    if C.TrainerOpen() then
      return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. plan.rankNeeded.name
    end
    return "Иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. plan.rankNeeded.name .. " (навык " .. plan.skill .. "/" .. plan.maxRank .. ")"
  end
  if d.click == "learn" then
    local i, label = C.NextTrainerService(plan)
    if i then return "Я выучу " .. tostring(label) end
    return "Иди " .. prof.trainerText .. ": выучи следующий рецепт ювелирного дела"
  end

  local buy = UI.NextBuy(plan)
  if buy and not d.verifyRecipe and not d.needsRecipe then
    local design
    for _, r in pairs(prof.recipes) do if r.design == buy.id then design = r; break end end
    if design then return "Иди к аукционеру и открой аукцион. Я найду и куплю эскиз: " .. design.name .. " x1" end
    return "Иди к аукционеру и открой аукцион. Я найду и куплю " .. P.ItemName(prof, buy.id) .. " x" .. buy.count
  end

  local spell, needed = C.TargetRecipe(plan)
  local recipe = spell and prof.recipes[spell]
  if recipe then
    local known = P.KnowsRecipe(prof, spell)
    if known == nil and d.click ~= "craft" then
      if C.TradeSkillOpen(prof) then
        return "В окне ювелирного дела: сбрось фильтры и поиск, чтобы проверить, изучен ли " .. recipe.name
      end
      return "Открой окно ювелирного дела: проверь, изучен ли рецепт " .. recipe.name
    end
    if known == false and d.click ~= "craft" then
      if recipe.source == "design" then
        return UI._designDecision({ click = "window" }, plan, spell, recipe).instruction
      end
      if C.TrainerOpen() then
        return "Закрой окно этого тренера и иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. recipe.name
      end
      return "Иди " .. prof.trainerText .. ": открой окно учителя. Я выучу " .. recipe.name
    end
    if d.click == "craft" then
      return "Я изготовлю " .. recipe.name .. " x" .. tostring(needed or 1)
    end
    return "Открой ювелирное дело — я изготовлю " .. recipe.name .. " x" .. tostring(needed or 1)
  end
  return "Открой окно ювелирного дела: проверь навык " .. tostring(plan.skill or 0) .. " и выбери следующий рецепт"
end

local function recentGameError()
  if not VP.lastGameError or not VP.lastGameErrorAt then return nil end
  local age = (GetTime and GetTime() or 0) - VP.lastGameErrorAt
  if age < 0 or age > 8 then return nil end
  local msg = VP.lastGameError
  if msg == "Инвентарь полон." or msg == "Inventory is full." or msg == _G.ERR_INV_FULL then
    return VP.Sell.FullBagsText(VP.plan, true)
  end
  local relevant = {
    ["Предмет не найден."] = true,
    ["Item not found."] = true,
    ["Нельзя сделать это сейчас."] = true,
    ["Can't do that right now."] = true,
  }
  if not relevant[msg] and not msg:find("аукцион", 1, true) and not msg:find("Auction", 1, true) then
    return nil
  end
  return "Не получилось: " .. msg
end

local function locationOpen(plan)
  if VP.Auction and VP.Auction.IsOpen() then return "auction" end
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then return "mail" end
  if VP.Sell and VP.Sell.IsOpen and VP.Sell.IsOpen() then return "merchant" end
  if plan and plan.prof and VP.Craft.TradeSkillOpen(plan.prof) then return "jc" end
  if VP.Craft.TrainerOpen and VP.Craft.TrainerOpen() then return "trainer" end
  return nil
end

local function travelText(text)
  if type(text) ~= "string" then return false end
  return text:find("^Хватит:", 1) ~= nil
    or text:find("^Иди ", 1) ~= nil or text:find("^Закрой ", 1) ~= nil
    or text:find("иди к ", 1, true) ~= nil or text:find("иди на ", 1, true) ~= nil
end

function UI.DoneHere(d, plan, text)
  if not d or not plan then return false end
  if d.click ~= "window" then return false end
  if not locationOpen(plan) then return false end
  return travelText(text)
end

function UI.TaskView(d, plan)
  local P = VP.Planner
  local tasks = P.Tasks(plan, d)
  local view = { tasks = tasks }
  local original = UI._baseInstruction(d, plan)
  local main = {}
  for i, t in ipairs(tasks.required) do
    if i <= 4 then main[#main + 1] = P.TaskText(t) end
  end
  local blocked = d and (d.space or d.mailFull or d.splitBlocked)
  if blocked then
    -- Keep the full-bag and splitting instructions unchanged.
    view.main = tostring(d.instruction or d.label or VP.Sell.FullBagsText(plan))
  elseif d and (d.click == "post" or d.click == "sellscan") and VP.Auction.IsOpen() and VP.Sell and VP.Sell.SellFirst() then
    view.main = "Главное: " .. tostring(d.label or original or "")
  elseif plan.state == "done" then
    view.main = "Главное: " .. tostring(original)
  elseif #main > 1 then
    view.main = "Главное (на выбор): " .. table.concat(main, " или ")
  elseif #main == 1 then
    view.main = "Главное: " .. main[1]
  else
    view.main = "Главное: " .. tostring(original or "")
  end

  -- Preserve purchase prices, confirmations and other details of the current click.
  if d and not blocked then
    if d.click == "search" or d.click == "buy" or d.click == "unavailable" then
      if VP.Auction.IsOpen() then view.here = original end
    elseif d.click == "post" or d.click == "sellscan" then
      view.here = d.label
    elseif d.click == "sell" or d.click == "mail" then
      view.here = original
    elseif d.click == "estimate" or d.click == "wait" or d.designLocked then
      view.here = original
    elseif d.click == "craft" or d.click == "learn" or d.click == "design" then
      view.here = original
    elseif d.click == "window" and original and original:find("^Закрой окно этого тренера") then
      view.here = original
    end
    if view.here and (view.here == view.main or view.main == "Главное: " .. tostring(view.here)) then
      view.here = nil
    end
  end

  local optional = {}
  for _, t in ipairs(tasks.optional) do
    if #optional < 3 then optional[#optional + 1] = t.action end
  end
  if #optional > 0 then view.optional = "Можно заодно: " .. table.concat(optional, "; ") end

  if UI.DoneHere(d, plan, original) then
    view.done = "Хватит: здесь всё сделано"
    -- Do not say everything here is done if an optional task can still be done here.
    local here = P.OpenPlace(plan)
    for _, t in ipairs(tasks.optional) do
      if here and t.place == here then view.done = nil; break end
    end
  end
  if VP.Auction.IsOpen() and d and not blocked
      and d.click ~= "buy" and d.click ~= "search" and d.click ~= "post"
      and d.click ~= "sellscan" and d.click ~= "wait" and d.click ~= "sell" then
    for _, t in ipairs(tasks.optional) do
      if t.kind == "vendor" then view.done = "На аукционе всё"; break end
    end
  end
  return view
end

local function instruction(d, plan)
  local err = recentGameError()
  if err then return err end
  local busy = UI.BusyStatus and UI.BusyStatus(d)
  if busy then return busy end
  if not plan or not d or UI.PausedInstruction() then return UI._baseInstruction(d, plan) end
  if d.noGold then
    local t = "Главное: " .. tostring(d.label or d.todo or "")
    if d.optionalEmblem then t = t .. "\nМожно заодно: " .. tostring(d.optionalEmblem.label or "") end
    if d.optionalDaily then t = t .. "\nМожно заодно: " .. tostring(d.optionalDaily.dailyAction or d.optionalDaily.label or "") end
    return t
  end
  if d.activeDaily and d.dailyAction then
    local t = "Главное: " .. (d.cookDaily and "ежедневка кулинарии" or "ежедневка ювелира") .. " - " .. d.dailyAction .. "\n" .. d.dailyReagents
    if plan.tasks and plan.tasks.optional then
      local optional = {}
      for _, task in ipairs(plan.tasks.optional) do
        if #optional < 2 then optional[#optional + 1] = task.action end
      end
      if #optional > 0 then t = t .. "\nМожно заодно: " .. table.concat(optional, "; ") end
    end
    return t
  end
  local mode = VP.Modes.ForDecision(d)
  if mode and mode.managed then
    local t = tostring(d.label or d.todo or "")
    if not (t:find("^Главное") or t:find("^Хватит")) then t = "Главное: " .. t end
    if d.optionalDaily and d.optionalDaily.label then
      t = t .. "\nМожно заодно: " .. ((d.optionalDaily.dailyAction and (d.optionalDaily.dailyAction .. ". " .. d.optionalDaily.dailyReagents)) or d.optionalDaily.label)
    end
    return t
  end
  if d.earn then
    local lines = { "Главное: " .. tostring(d.label or d.todo or "") }
    if d.optionalEmblem then lines[#lines + 1] = "Можно заодно: " .. tostring(d.optionalEmblem.label or "") end
    if d.optionalDaily then lines[#lines + 1] = "Можно заодно: " .. tostring(d.optionalDaily.dailyAction or d.optionalDaily.label or "") end
    return table.concat(lines, "\n")
  end
  local view = UI.TaskView(d, plan)
  local main = view.main
  if view.done then
    if view.done == "На аукционе всё" then
      main = "На аукционе всё. Теперь: " .. main
    else
      main = view.done .. " - теперь " .. main
    end
  end
  local lines = { main }
  local original = UI._baseInstruction(d, plan)
  if view.here and ((d.click == "search" or d.click == "buy" or d.click == "unavailable") or d.click == "estimate"
      or d.click == "wait" or d.designLocked
      or (d.click == "window" and original and original:find("^Закрой окно этого тренера"))) then
    lines[#lines + 1] = view.here
  end
  if d.optionalDaily and d.optionalDaily.dailyAction and plan.tasks and plan.tasks.optional and plan.tasks.optional[1] then
    lines[#lines + 1] = "Можно заодно: " .. plan.tasks.optional[1].action
  elseif view.optional then lines[#lines + 1] = view.optional end
  return table.concat(lines, "\n")
end

function UI.InstructionBase1323(d, plan)
  if d and d.necklaceShop and not UI.PausedInstruction() and not (UI.BusyStatus and UI.BusyStatus(d)) then
    return d.label
  end
  local t = instruction(d, plan)
  if VP.Earn and VP.Earn.On() and VP.EarnRotation and d and d.earn and d.click~="wait"
    and not d.space and not UI.PausedInstruction() then
    local notice=VP.EarnRotation.Notice(plan)
    if notice then t=notice.."\n"..t end
  end
  if d and (d.illiquidVendor or d.rawCut) and not UI.PausedInstruction() and not (UI.BusyStatus and UI.BusyStatus(d)) then
    t = tostring(d.label or d.todo or t)
  end
  if d and d.illiquidAsk and VP.SellRules and type(t) == "string" and not UI.PausedInstruction() then
    local q = VP.SellRules.IlliquidText(d.illiquidAsk)
    if not t:find(q, 1, true) then t = q .. ". Выбери действие в окне рядом с VibeAITools.\n" .. t end
  end
  local hint = d and d.optionalEmblem and d.optionalEmblem.emblemHint and d.optionalEmblem.label
  if hint and type(t) == "string" and plan and not (UI.BusyStatus and UI.BusyStatus(d)) and not UI.PausedInstruction()
      and not t:find(hint, 1, true) then
    t = t .. "\nМожно заодно: " .. hint
  end
  if VP.NPCMap and VP.NPCMap.Apply then
    local ok, r = pcall(VP.NPCMap.Apply, t)
    if ok and type(r) == "string" then t = r end
  end
  return t
end


function UI.Instruction(d, plan)
  local t = UI.InstructionBase1323(d, plan)
  if d and type(t) == "string" and (d.ahNoBuy or d.ahLater) and not UI.PausedInstruction()
      and not (UI.BusyStatus and UI.BusyStatus(d)) then
    if d.ahLater and not t:find(d.ahLater, 1, true) then t = t .. string.char(10) .. "Затем: " .. d.ahLater end
    if d.ahNoBuy and not t:find(d.ahNoBuy, 1, true) then t = t .. string.char(10) .. d.ahNoBuy end
  end
  return t
end
-- Confirmation popups sit next to the launcher, never under it, so spam clicks
-- on the launcher cannot press the confirm button. The original position is restored on hide.
function UI.AnchorPopup(dialog)
  local btn = UI.button
  if not dialog or not btn or type(dialog.SetPoint) ~= "function" or type(btn.GetCenter) ~= "function" then return end
  local cx = btn:GetCenter()
  if not cx then return end
  if not dialog._vpSaved and type(dialog.GetPoint) == "function" then
    local n = 1
    if type(dialog.GetNumPoints) == "function" then n = dialog:GetNumPoints() or 1 end
    local pts = {}
    for i = 1, n do pts[i] = { dialog:GetPoint(i) } end
    dialog._vpSaved = pts
  end
  local screenW = 1920
  if UIParent and type(UIParent.GetWidth) == "function" then screenW = UIParent:GetWidth() or screenW end
  dialog:ClearAllPoints()
  if (screenW - cx) >= cx then
    dialog:SetPoint("LEFT", btn, "RIGHT", 18, 0)
  else
    dialog:SetPoint("RIGHT", btn, "LEFT", -18, 0)
  end
  if type(dialog.SetClampedToScreen) == "function" then dialog:SetClampedToScreen(true) end
end

function UI.RestorePopup(dialog)
  if not dialog or not dialog._vpSaved or type(dialog.SetPoint) ~= "function" then return end
  dialog:ClearAllPoints()
  for _, pt in ipairs(dialog._vpSaved) do
    if pt[1] then dialog:SetPoint(unpack(pt)) end
  end
  dialog._vpSaved = nil
end

function UI.ShowConfirmPopup(which, text)
  if not StaticPopup_Show then return nil end
  if VP.InGroupInstance() and not VP.IsActive() and not VP.InCombat() then return nil end
  local info = StaticPopupDialogs and StaticPopupDialogs[which]
  if info and info.OnAccept and info.OnAccept ~= info._vpClickAccept then
    local accept = info.OnAccept
    info._vpClickAccept = function(...) return VP.WithClick(accept, ...) end
    info.OnAccept = info._vpClickAccept
  end
  local dialog = StaticPopup_Show(which, text)
  if info and not info._vpRestore then
    info._vpRestore = true
    local prev = info.OnHide
    info.OnHide = function(self, ...)
      UI.RestorePopup(self or dialog)
      if prev then return prev(self, ...) end
    end
  end
  UI.AnchorPopup(dialog)
  return dialog
end

function UI.ShowHint(text)
  if VP.InGroupInstance() and not VP.IsActive() and not VP.InCombat() then return end
  text = VP.Clean(text or "VibeAITools")
  if not UI.hint then
    local f = CreateFrame("Frame", "VibeAIToolsHint", UIParent)
    f:SetSize(600, 80)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("CENTER", f, "CENTER", 0, 0)
    fs:SetWidth(600)
    fs:SetJustifyH("CENTER")
    fs:SetTextColor(1, 0.82, 0)
    f.text = fs
    f:SetScript("OnUpdate", function(self, elapsed)
      self.remaining = (self.remaining or 0) - (elapsed or 0)
      if self.remaining <= 0 or (not VP.IsActive() and not VP.IsPassive() and not self.paused) then self:Hide() end
    end)
    UI.hint = f
  end
  local f = UI.hint
  f.text:SetText(text)
  f.remaining = math.min(15, 6 + string.len(text) / 40)
  f.paused = not VP.IsActive()
  f:Show()
end
