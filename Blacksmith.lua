-- VibeAITools: кузнечное дело. Общие Planner/Craft/Auction/Mail/Sell обслуживают
-- партии, подтверждения и задержки; здесь только особенности профессии.
local VP = _G.VibeProf
local BS = { unavailable = {} }
VP.Blacksmith = BS
local function prof() return VP.professions.bs end
local function n(t, id) return tonumber(t and t[id]) or 0 end
local function name(id) return VP.Planner.ItemName(prof(), id) end
local function log(s) if VP.Debug then VP.Debug.Add("кузнечное дело: " .. s) end end
local function decision(text, click, fields)
  local d = fields or {}
  d.click, d.bs, d.label, d.todo = click or "window", true, text, text
  return d
end
function BS.On() return VP.Modes.Current() == "bs" end
function BS.CanAct()
  return VP.IsActive() and not VP.InGroupInstance()
    and (tonumber(VP.Safe(GetNumPartyMembers)) or 0) == 0
    and (tonumber(VP.Safe(GetNumRaidMembers)) or 0) == 0
end
function BS.Knows(spell)
  return VP.Planner.KnowsRecipe(prof(), spell) == true
    or (VP.Earn and VP.Earn.VibeExportKnows and VP.Earn.VibeExportKnows(prof(), spell)) == true
end

-- Цвет важнее цены; после распроданного чертежа остаётся обучаемый запасной
-- рецепт. Проверка цвета не меняет выбор рецептов других профессий.
function BS.ChooseOption(p, step, skill, owned)
  local best, score, price
  local choices = VP.InitDB().choices.bs or {}
  local forced = choices[step.id]
  local weights = { orange = 30, medium = 20, easy = 10, trivial = -1000 }
  for i, option in ipairs(step.options or {}) do
    local part = option.parts[1]
    local spell, to = part[1], part[2]
    local r = p.recipes[spell]
    if r and r.colours[1] <= skill and r.colours[4] >= to and not BS.unavailable[spell] then
      if option.id == forced then return option, i, "manual" end
      local _, current = VP.Planner.GetSkill(p)
      local colour = (current == skill and VP.Planner.LiveColour(p, spell)) or VP.Planner.ColourAt(r, skill)
      local value = weights[colour] or -1000
      if BS.Knows(spell) then value = value + 1 end
      local cost, priced = 0, true
      for _, rg in ipairs(r.reagents) do
        local unit = VP.Planner.Price(p, rg[1])
        if not unit then priced = false; break end
        cost = cost + unit * rg[2]
      end
      if not priced then cost = math.huge end
      if not best or value > score or (value == score and cost < price) then
        best, score, price = i, value, cost
      end
    end
  end
  best = best or 1
  return step.options[best], best, "colour"
end

function BS.Build()
  local p = prof()
  local full = VP.Planner.Build("bs")
  local to = full.current and full.current.step.to
  local selected = VP.Planner.ShoppingTarget(p, full.skill)
  local plan = to and VP.Planner.Build("bs", selected or to) or full
  plan.bsMode = true
  plan.buyNow, plan.vendorNeed = {}, {}
  -- Резерв продажи всегда учитывает оставшийся маршрут, а закупка — ползунок.
  plan.buyTotal, plan.leftover = full.buyTotal, full.leftover
  for id, count in pairs(plan.grossTotal or {}) do
    local need = math.max(0, count - n(plan.owned, id))
    if need > 0 then
      if p.vendorReagents[id] then plan.vendorNeed[id] = need
      else plan.buyNow[id] = need end
    end
  end
  -- Чертежи учатся последовательно, при переходе к соответствующему рецепту.
  for _, r in pairs(p.recipes) do plan.buyNow[r.design or 0] = nil end
  plan.shoppingTarget = selected or to
  return plan
end
function BS.Invalidate() BS.pending = nil end
function BS.Busy()
  if BS.pending and (GetTime() - BS.pending.at) < 3
      and n(VP.Planner.ScanBags(false), BS.pending.id) < BS.pending.expected then return "Дождись обновления сумок после покупки у торговца" end
  BS.pending = nil
end
local function merchantItem(id)
  if not VP.Sell.IsOpen() then return nil end
  for i = 1, tonumber(VP.Safe(GetMerchantNumItems)) or 0 do
    local link = VP.Safe(GetMerchantItemLink, i)
    if VP.Inventory.ItemID(link) == id then
      local _, _, price, quantity, available = VP.Safe(GetMerchantItemInfo, i)
      return i, tonumber(available) or -1, tonumber(quantity) or 1, tonumber(price) or 0
    end
  end
end
local function vendor(plan, id, count, where)
  local index, available = merchantItem(id)
  if index and available ~= 0 and VP.InitDB().bsVendorOn ~= false then
    return decision("У торговца: купить " .. name(id) .. " x" .. count .. " (ЛКМ)", "bsvendor",
      { itemID = id, count = count })
  end
  local off = VP.InitDB().bsVendorOn == false and "; покупка по ЛКМ выключена: включи её во вкладке «Кузнечное» или купи вручную" or ""
  return decision("Купи " .. name(id) .. " x" .. count .. ": " .. where .. off)
end
local function ah(plan, id, count)
  -- Тот же поиск/подтверждение/покупка лотов, что у чар; общие цены и потолок.
  local d = VP.Enchant.AhBuy(plan, id, count)
  d.ench, d.bs = nil, true
  return d
end
local function first(list)
  local best
  for id, count in pairs(list or {}) do if count > 0 and (not best or id < best) then best = id end end
  return best
end
local function recipeDecision(plan, spell)
  local r = prof().recipes[spell]
  if BS.Knows(spell) then return nil end
  if r.source ~= "design" then
    local click = VP.Craft.TrainerOpen() and VP.Craft.NextTrainerService(plan) and "bslearn" or "window"
    return decision("Иди " .. prof().trainerText .. ": выучи " .. r.name .. (click == "bslearn" and " (ЛКМ)" or ""), click)
  end
  if n(plan.bags, r.design) > 0 then
    return decision("Выучи " .. name(r.design) .. " x1 из сумки (ЛКМ)", "design", { useDesign = { id = r.design, spell = spell } })
  end
  if n(plan.bank, r.design) > 0 then return decision("Забери из банка " .. name(r.design) .. " x1 и выучи чертёж") end
  if n(plan.mail, r.design) + n(plan.transit, r.design) > 0 then
    return decision("Дождись доставки и забери на почте " .. name(r.design) .. " x1")
  end
  local index, available = merchantItem(r.design)
  local missingAH = VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(r.design)
  if VP.InitDB().bsDesignAHOn ~= false and not missingAH then return ah(plan, r.design, 1) end
  if index and available == 0 then
    BS.unavailable[spell] = true
    log("чертёж распродан: " .. name(r.design) .. "; запасной рецепт")
    return BS.Decide(BS.Build())
  end
  return vendor(plan, r.design, 1, r.designVendor)
end

function BS.Decide(plan)
  if not BS.CanAct() then return decision("Кузнечное дело: пауза в бою, группе, рейде или подземелье") end
  local busy = BS.Busy()
  if busy then return decision(busy, "wait") end
  if VP.Mail.IsOpen() then return decision("На почте: забери письма левым кликом", "mail") end
  if VP.Mail.HasPending() then return decision("Жду подтверждения покупки на аукционе", "wait") end
  if not plan.learned or plan.rankNeeded then
    local rank = plan.rankNeeded and plan.rankNeeded.name or prof().name
    local click = VP.Craft.TrainerOpen() and VP.Craft.NextTrainerService(plan) and "bslearn" or "window"
    return decision("Иди " .. prof().trainerText .. ": выучи " .. rank .. (click == "bslearn" and " (ЛКМ)" or ""), click)
  end
  if plan.state == "done" then
    return decision("Хватит: кузнечное дело 450/450. " .. BS.SocketHint(plan), "window", { done = true })
  end
  -- У открытого торговца сначала продаём готовое; инструменты и материалы
  -- маршрута защищают общие Sell/SellRules.
  if VP.Sell.IsOpen() then
    plan.sellList, plan.sellItems, plan.sellValue, plan.sellStacks = VP.Sell.VendorList(plan)
    if plan.sellStacks > 0 then return decision("У торговца: продай готовые изделия x" .. plan.sellItems .. " (ЛКМ)", "sell") end
  end
  if n(plan.bags, prof().tool) == 0 then return vendor(plan, prof().tool, 1, prof().toolVendor) end
  local part = plan.part
  if not part then return decision("Открой кузнечное дело и проверь навык и рецепты") end
  local rd = recipeDecision(plan, part.spell)
  if rd then return rd end
  -- На аукционе заканчиваем закупку на весь выбранный отрезок перед почтой.
  local id = first(plan.buyNow)
  if VP.Auction.IsOpen() and id then return ah(plan, id, plan.buyNow[id]) end
  local vid = first(plan.vendorNeed)
  if VP.Sell.IsOpen() and vid then return vendor(plan, vid, plan.vendorNeed[vid], prof().vendorReagents[vid]) end
  if id then return ah(plan, id, plan.buyNow[id]) end
  if vid then return vendor(plan, vid, plan.vendorNeed[vid], prof().vendorReagents[vid]) end
  -- Не начинаем крафт из кэша банка/почты: материалы нужны именно в сумках.
  for _, rg in ipairs(part.recipe.reagents) do
    if n(plan.bags, rg[1]) < rg[2] then
      if n(plan.bank, rg[1]) > 0 then return decision("Забери из банка " .. name(rg[1]) .. " x" .. n(plan.bank, rg[1])) end
      if n(plan.mail, rg[1]) + n(plan.transit, rg[1]) > 0 then
        return decision("Дождись доставки и забери на почте " .. name(rg[1]) .. " x" .. (n(plan.mail, rg[1]) + n(plan.transit, rg[1])))
      end
    end
  end
  local text = "Сделай " .. part.recipe.name .. " x" .. part.crafts .. " до навыка " .. part.to
  if not VP.Craft.TradeSkillOpen(prof()) then
    return decision("Открой окно кузнечного дела у наковальни: " .. text, "window", { openJC = true })
  end
  if not VP.Craft.FindRecipe(part.spell) then return decision("Сбрось фильтры в окне кузнечного дела: найди " .. part.recipe.name) end
  return decision("У наковальни: " .. text .. " (ЛКМ)", "bscraft")
end

function BS.Perform(d)
  if not BS.CanAct() then return "Кузнечное дело: пауза" end
  local busy = BS.Busy()
  if busy then return busy end
  local plan = BS.Build()
  if d.click == "bscraft" then
    if VP.UI.craftBusyUntil and GetTime() < VP.UI.craftBusyUntil then return "Дождись завершения изготовления" end
    local message = VP.Craft.DoCraft(plan)
    if message:find("^Делаю") then log(message) end
    return message:gsub("ювелирного дела", "кузнечного дела")
  elseif d.click == "bslearn" then
    local message = VP.Craft.Learn(plan)
    log(message)
    return message:gsub("тренера ювелиров", "учителя кузнечного дела"):gsub("ювелирное дело", "кузнечное дело")
  elseif d.click == "bsvendor" then
    -- Пересчитываем количество перед каждым кликом, даже если tooltip устарел.
    local id = d.itemID
    local count = prof().vendorReagents[id] and n(plan.vendorNeed, id)
      or (id == prof().tool and math.max(0, 1 - n(plan.bags, id)))
      or math.max(0, 1 - n(plan.owned, id))
    if not count or count <= 0 then return "Покупка уже получена" end
    if VP.InitDB().bsVendorOn == false then return "Включи покупку у торговца во вкладке «Кузнечное»" end
    local index, available, quantity, price = merchantItem(id)
    if not index then return "У этого торговца нет " .. name(id) .. ". Открой указанного торговца" end
    if available == 0 then return "Товар распродан: обнови подсказку и выбери запасной рецепт" end
    local amount = math.ceil(count / quantity) * quantity
    if available > 0 then amount = math.min(amount, available) end
    if math.ceil(amount / quantity) * price > (tonumber(VP.Safe(GetMoney)) or 0) then return "Не хватает золота на " .. name(id) .. " x" .. amount end
    -- API принимает число предметов, а не число пачек; не шлём сотни вызовов.
    local stack = GetMerchantItemMaxStack and tonumber(VP.Safe(GetMerchantItemMaxStack, index)) or 20
    amount = math.min(amount, stack or 20)
    BuyMerchantItem(index, amount)
    BS.pending = { at = GetTime(), id = id, expected = n(plan.bags, id) + amount }
    log("торговец: " .. name(id) .. " x" .. amount)
    return "Покупаю " .. name(id) .. " x" .. amount
  end
end

function BS.SocketHint(plan)
  if VP.InitDB().bsSocketsOn == false or (plan.skill or 0) < 400 then return "" end
  return "Гнёзда кузнеца: выучи у Аларда Шмида «Гнездо в наручах» и «Гнездо в перчатках». "
    .. "По очереди надень сеты Outfitter «Протовар» и «Фури» и примени гнёзда к наручам и перчаткам каждого сета. "
    .. "На одну пару: Слиток саронита x8, Извечная земля x1, Извечная тьма x1. "
    .. "Если предмет общий для сетов, гнездо добавляется один раз. Вставь камни через окно гнёзд."
end
function BS.CacheTooltip(plan, d)
  local lines = {}
  local function add(s) if s and s ~= "" then lines[#lines + 1] = s end end
  if plan.current then
    local step = plan.current.step
    add("Текущий шаг: " .. step.from .. "–" .. step.to)
    if plan.part then
      local part = plan.part
      local colours = { orange = "оранжевый", medium = "жёлтый", easy = "зелёный", trivial = "серый" }
      local colour = VP.Planner.LiveColour(prof(), part.spell) or VP.Planner.ColourAt(part.recipe, plan.skill)
      add("Рецепт: " .. part.recipe.name .. " x" .. part.crafts .. " — " .. (colours[colour] or colour))
      add("Источник: " .. (part.recipe.source == "design" and ("чертёж: аукцион, затем " .. part.recipe.designVendor) or prof().trainerText))
    end
    add("Материалы для закупки до навыка " .. tostring(plan.shoppingTarget))
    local ids = {}
    for id in pairs(plan.grossTotal or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      add(name(id) .. ": нужно " .. n(plan.grossTotal, id) .. " | сумки " .. n(plan.bags, id)
        .. " | банк " .. n(plan.bank, id) .. " | почта " .. n(plan.mail, id) .. " | в пути " .. n(plan.transit, id)
        .. (prof().vendorReagents[id] and (" | торговец: " .. prof().vendorReagents[id]) or " | аукцион"))
    end
    add("Дальше по маршруту")
    for i, sp in ipairs(plan.steps or {}) do
      if i > 3 then add("Остальные шаги: " .. (#plan.steps - 3)); break end
      for _, part in ipairs(sp.parts) do add(part.recipe.name .. " x" .. part.crafts .. " (" .. part.from .. "–" .. part.to .. ")") end
    end
  end
  local totals = VP.Spend.Totals()
  add("Золото: " .. VP.MoneyFull(VP.Safe(GetMoney)))
  add("Потрачено: покупки " .. VP.MoneyFull(totals.purchases) .. ", обучение " .. VP.MoneyFull(totals.training)
    .. "; продажи " .. VP.MoneyFull(totals.sales))
  add(BS.SocketHint(plan))
  plan.bsTooltip = lines
end
function BS.TooltipLines(plan) return plan.bsTooltip or {} end
