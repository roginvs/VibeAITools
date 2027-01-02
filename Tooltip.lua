-- VibeAITools - Tooltip
-- Live progress details for the launcher tooltip and shared material rows.

local VP = _G.VibeProf
local UI = VP.UI
local T = {}
VP.Tooltip = T

local GREEN = "|cff40ff40"
local YELLOW = "|cffffd100"
local RED = "|cffff4040"
local HEAD = "|cffffb347"
local GREY = "|cffaaaaaa"

local function col(c, s) return c .. tostring(s) .. "|r" end

-- Rows for a set of materials: total needed, owned in bags+bank, in mail, still to buy.
function T.MaterialRows(plan, total)
  local rows = {}
  if not plan then return rows end
  local gross, buy
  if total then
    gross = plan.grossTotal or {}
    buy = plan.buyTotal or {}
  elseif plan.current then
    gross = plan.current.gross or {}
    buy = plan.buyNow or {}
  else
    return rows
  end
  local ids = {}
  for id, n in pairs(gross) do if n > 0 then ids[id] = true end end
  for id, n in pairs(buy) do if n > 0 then ids[id] = true end end
  for id in pairs(ids) do
    local have = (plan.bags[id] or 0) + (plan.bank[id] or 0)
    local mail = plan.mail and plan.mail[id] or 0
    local transit = plan.transit and plan.transit[id] or 0
    local missing = buy[id] or 0
    local crafted = plan.prof.crafted[id] ~= nil
    if crafted then
      local extra = (plan.extraCrafts and plan.extraCrafts[id]) or 0
      missing = math.min(extra, math.max(0, (gross[id] or 0) - have - mail))
    end
    table.insert(rows, {
      id = id, name = VP.Planner.ItemName(plan.prof, id),
      need = gross[id] or missing, have = have, mail = mail, transit = transit, buy = missing,
      crafted = crafted, price = VP.Planner.Price(plan.prof, id),
      estimate = mail > 0 and VP.Mail and VP.Mail.IsEstimate(id) or false,
    })
  end
  table.sort(rows, function(a, b) return a.id < b.id end)
  return rows
end

function T.RowColor(r)
  if r.buy <= 0 then return GREEN end
  if r.have + r.mail > 0 then return YELLOW end
  return RED
end

function T.RowText(r, withPrice)
  local pending = 0
  for _, p in ipairs(VP.InitDB().mailPending or {}) do
    if p.id == r.id then pending = pending + (tonumber(p.count) or 0) end
  end
  local transitText = tostring((r.mail or 0) + (r.transit or 0) + pending)
  local eta = ""
  if (r.transit or 0) > 0 and VP.Mail and VP.Mail.TransitRemaining then
    local left = VP.Mail.TransitRemaining(r.id)
    if left then eta = " (в пути ещё ~" .. VP.Mail.FormatRemaining(left) .. ")" end
  end
  local missing = r.buy or 0
  if not r.crafted then missing = math.max(0, missing - pending) end
  local s = string.format("%s: нужно %d | есть (сумки + банк) %d | в пути %s | %s %d",
    r.name, r.need, r.have, transitText, r.crafted and "сделать" or "купить", missing)
  s = T.RowColor(r) .. s .. eta .. "|r"
  if r.estimate and r.buy <= 0 then
    s = s .. YELLOW .. " - проверь почтовый ящик|r"
  end
  if withPrice and r.buy > 0 and not r.crafted then
    s = s .. GREY .. " (" .. (r.price and (VP.Money(r.price) .. "/шт") or "цена ?") .. ")|r"
  end
  return s
end

local function sumLine(plan, rows, title)
  local kinds, units, cost, unknown = 0, 0, 0, false
  for _, r in ipairs(rows) do
    if r.buy > 0 and not r.crafted then
      kinds = kinds + 1
      units = units + r.buy
      if r.price then cost = cost + r.price * r.buy else unknown = true end
    end
  end
  if kinds == 0 then return col(GREEN, title .. ": всё есть") end
  return col(YELLOW, string.format("%s: купить %d шт., видов: %d, ~%s%s",
    title, units, kinds, VP.Money(cost), unknown and " + неизвестные цены" or ""))
end

-- Read-only lookup in the trade skill window.
local function tradeEntry(spell)
  local n = VP.Safe(GetNumTradeSkills) or 0
  for i = 1, n do
    local link = VP.Safe(GetTradeSkillRecipeLink, i)
    local s = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
    if s == spell then
      local _, kind, avail = VP.Safe(GetTradeSkillInfo, i)
      return true, tonumber(avail) or 0, kind
    end
  end
  return false, 0, nil
end

function T.ExpectedSkill(plan, recipe, crafts, live)
  local s = plan.skill
  for i = 1, crafts do
    local c = VP.Planner.ColourAt(recipe, math.floor(s + 1e-6))
    if i == 1 and live then c = live end
    s = s + (VP.Planner.GAIN[c] or 0)
    if plan.maxRank and plan.maxRank > 0 and s >= plan.maxRank then
      s = plan.maxRank
      break
    end
  end
  return math.floor(s + 1e-6)
end

local function recipesText(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

function T.Context(d, plan)
  local C, A, S, M = VP.Craft, VP.Auction, VP.Sell, VP.Mail
  if d and d.click == "sell" then return "vendor" end
  if d and (d.click == "mail") then return "mail" end
  if C.TrainerOpen() then return "trainer" end
  if A.IsOpen() then return "ah" end
  if S.IsOpen() then return "vendor" end
  if M and M.IsOpen() then return "mail" end
  if C.TradeSkillOpen(plan.prof) then return "craft" end
  return "other"
end

local function purchaseCost(plan, list)
  local cost, unknown = 0, 0
  for id, n in pairs(list or {}) do
    if n > 0 then
      local price = VP.Planner.Price(plan.prof, id)
      if price then cost = cost + price * n else unknown = unknown + 1 end
    end
  end
  return cost, unknown
end

-- Shared leveling tooltip formatting for jewelcrafting and enchanting.
function T.PurchaseText(r)
  if r.price then
    return r.name .. " x" .. r.buy .. ": " .. r.buy .. " x " .. VP.Money(r.price) .. " = " .. VP.Money(r.price * r.buy)
  end
  return r.name .. " x" .. r.buy .. ": цена ? - проверь на аукционе"
end

local function moneyReport(gold, spend, total, unknown, estimate)
  local lines = {}
  lines[#lines + 1] = "|cffffd100Золото: " .. VP.MoneyFull(gold) .. "|r"
  if spend then
    local spent = VP.MoneyFull(spend.net)
    if spend.net < 0 then spent = "-" .. VP.MoneyFull(-spend.net) end
    lines[#lines + 1] = "Потрачено на прокачку: " .. spent
  end
  if estimate then
    lines[#lines + 1] = col(YELLOW, estimate
      .. (unknown > 0 and (" + нет цены для " .. unknown .. " " .. VP.Plural(unknown, "товара", "товаров", "товаров")) or ""))
    if gold < total then
      lines[#lines + 1] = col(RED, "Не хватит: недостаёт " .. VP.MoneyFull(total - gold)
        .. (unknown > 0 and " и стоимость товаров без цены" or "") .. ". Возьми деньги из банка или заработай золото")
    elseif unknown > 0 then
      lines[#lines + 1] = col(YELLOW, "Хватит на товары с известной ценой, но проверь на аукционе цены ещё " .. unknown .. " " .. VP.Plural(unknown, "товара", "товаров", "товаров"))
    else
      lines[#lines + 1] = col(GREEN, "Хватит: после покупок останется " .. VP.MoneyFull(gold - total))
    end
  end
  return lines
end

function T.MoneyLines(plan)
  local gold = tonumber((VP.Safe(GetMoney))) or 0
  local spend = VP.Spend and VP.Spend.Totals() or nil
  if plan then
    local total, unknown = purchaseCost(plan, plan.buyTotal)
    local now = purchaseCost(plan, plan.buyNow)
    return moneyReport(gold, spend, total, unknown, "Ещё нужно (оценка): " .. VP.MoneyFull(total)
      .. " до " .. tostring(plan.prof.target) .. " (текущий шаг: " .. VP.MoneyFull(now) .. ")")
  end
  return moneyReport(gold, spend, 0, 0, nil)
end

function T.Build(d, plan)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  if not plan then
    add(col(YELLOW, UI.Instruction(d, plan)))
    for _, l in ipairs(T.MoneyLines(nil)) do add(l) end
    return lines
  end
  local summary = UI.Instruction(d, plan)
  local first = true
  for line in tostring(summary):gmatch("[^\n]+") do
    local color = YELLOW
    if first and UI.HasAction(d) and VP.IsActive() then color = GREEN end
    add(col(color, line))
    first = false
  end
  for _, l in ipairs(T.MoneyLines(plan)) do add(l) end
  local reminder = UI.RankReminder(plan)
  if reminder then add(col(YELLOW, reminder)) end
  local milestone = UI.Milestone and UI.Milestone(plan)
  if milestone then add(col(GREEN, milestone)) end
  if plan.bulk then
    local b = plan.bulk
    add(col(HEAD, "Закупка всего до " .. b.target))
    local ids = {}
    for id in pairs(b.gross or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local left = 0
    for _, id in ipairs(ids) do
      local need = b.gross[id] or 0
      local buy = b.buy[id] or 0
      if need > 0 then
        if buy > 0 then left = left + 1 end
        local have = math.max(0, need - buy)
        add(col(buy > 0 and YELLOW or GREEN, VP.Planner.ItemName(plan.prof, id) .. ": нужно " .. need
          .. " | есть " .. have .. " | купить " .. buy))
      end
    end
    if left == 0 then add(col(GREEN, "Все реагенты до " .. b.target .. " есть или в пути")) end
  end
  local design = d and d.designRecipe
  if not design and plan.part and plan.part.recipe.design
      and not VP.Planner.KnowsRecipe(plan.prof, plan.part.spell) then
    design = plan.part.recipe
  end
  if design and design.designVendor then add(col(YELLOW, design.designVendor)) end
  add(col(HEAD, "VibeAITools"))
  local prof, P, A, C = plan.prof, VP.Planner, VP.Auction, VP.Craft
  local ctx = T.Context(d, plan)

  if plan.learned then
    add(col(plan.skill >= prof.target and GREEN or YELLOW,
      prof.name .. ": " .. plan.skill .. "/" .. plan.maxRank))
  else
    add(col(RED, prof.name .. ": не изучено"))
  end
  if plan.current then
    local st = plan.current
    add(col(YELLOW, "Шаг " .. st.index .. " (" .. st.step.from .. "-" .. st.step.to .. "): " .. recipesText(st)))
    if st.crafts > 0 then
      add(col(YELLOW, "Осталось сделать: ~" .. st.crafts .. " шт."))
    else
      add(col(GREEN, "Осталось сделать: 0"))
    end
  elseif plan.state == "done" then
    add(col(GREEN, prof.milestone and (prof.name .. " прокачано до " .. prof.target) or ("Прокачка до " .. prof.target .. " завершена")))
  end
  if plan.next then
    add(col(GREY, "Дальше (" .. plan.next.step.from .. "-" .. plan.next.step.to .. "): " .. recipesText(plan.next)))
  elseif plan.current then
    add(col(GREY, "Дальше: это последний шаг до " .. prof.target))
  end

  if ctx == "ah" then
    add(" ")
    add(col(HEAD, "Аукцион"))
    local buy = UI.NextBuy(plan)
    local rows = T.MaterialRows(plan, false)
    if buy then
      local name = P.ItemName(prof, buy.id)
      local bought = A.bought[buy.id] or 0
      add(col(YELLOW, name))
      add(col(bought > 0 and YELLOW or RED,
        string.format("Куплено %d из %d, осталось %d", bought, bought + buy.count, buy.count)))
      for _, r in ipairs(rows) do
        if r.id == buy.id then add(T.RowText(r, false)) end
      end
      local same = A.itemID == buy.id
      if same and A.results and A.results[1] then
        local lot = A.results[1]
        add(col(GREEN, string.format("Самый дешёвый лот: %d шт. за %s (%s/шт)",
          lot.count, VP.Money(lot.buyout), VP.Money(lot.unit))))
      elseif same and A.scanInfo and A.scanInfo.over then
        local o = A.scanInfo.over
        add(col(RED, string.format("Самый дешёвый лот дороже потолка: %d шт. за %s (%s/шт)",
          o.lot.count, VP.Money(o.lot.buyout), VP.Money(o.unit))))
        add(col(RED, "На " .. VP.Money(o.excess) .. " выше потолка (+" .. o.excessPercent .. "%)"))
        add(col(YELLOW, "Поднять потолок до " .. math.min(o.needPercent, 1000) .. "%: ПКМ по кнопке -> Общие"))
      elseif same and A.waiting then
        add(col(YELLOW, "Идёт поиск..."))
      else
        add(col(GREY, "Подходящий лот пока не выбран"))
      end
      local cap, ref = A.Cap(prof, buy.id)
      local pct = VP.InitDB().capPercent or 200
      if ref then
        add((A.ReferenceText and A.ReferenceText(prof, buy.id)) or ("Цена Аукционатора: " .. VP.Money(ref) .. "/шт"))
        add("Потолок (" .. pct .. "%): " .. VP.Money(cap) .. "/шт")
      else
        add(col(YELLOW, "Цены Аукционатора нет: покупка с подтверждением"))
      end
      if same and A.scanInfo then
        add(col(GREY, string.format("Пропущено лотов: дороже потолка %d, без выкупа %d",
          A.scanInfo.expensive or 0, A.scanInfo.noBuyout or 0)))
      end
      if same and A.confirm then add(col(YELLOW, "Подтверди покупку ещё одним кликом")) end
      if same and A.status and not (A.scanInfo and A.scanInfo.over) then
        add(col(GREY, A.status))
      end
      local shown = false
      for _, r in ipairs(rows) do
        if r.id ~= buy.id then
          if not shown then add(col(HEAD, "Другие материалы шага")); shown = true end
          add(T.RowText(r, false))
        end
      end
    else
      add(col(GREEN, "Для этого шага покупать больше ничего не нужно"))
      for _, r in ipairs(rows) do add(T.RowText(r, false)) end
    end
    add("Потрачено на аукционе за сессию: " .. VP.Money(A.spent))

  elseif ctx == "craft" then
    add(" ")
    add(col(HEAD, "Изготовление"))
    local spell, needed, extraId = C.TargetRecipe(plan)
    local recipe = spell and prof.recipes[spell]
    if recipe then
      add(col(YELLOW, recipe.name .. (extraId and " (дополнительно)" or "")))
      local found, avail, kind = tradeEntry(spell)
      local live = ({ optimal = "orange", medium = "medium", easy = "easy", trivial = "trivial" })[kind or ""]
      local reserve = prof.reserve or {}
      local fromBags = nil
      for _, rg in ipairs(recipe.reagents) do
        local have = math.max(0, (plan.bags[rg[1]] or 0) - (reserve[rg[1]] or 0))
        local n = math.floor(have / rg[2])
        if not fromBags or n < fromBags then fromBags = n end
      end
      local can = found and avail or 0
      if not found then can = 0 end
      needed = needed or 0
      local n = math.min(can, needed)
      add(col(can > 0 and GREEN or RED, "Можно сделать сейчас: " .. can)
        .. col(needed > 0 and YELLOW or GREEN, " | нужно для шага: " .. needed))
      if not found then
        if recipe.source == "design" then
          add(col(RED, recipe.designWhere or "Нужен эскиз"))
        else
          add(col(RED, "Рецепт не найден в окне профессии: выучи у тренера или проверь фильтры"))
        end
      end
      local material = {}
      for _, r in ipairs(T.MaterialRows(plan, false)) do material[r.id] = r end
      for _, rg in ipairs(recipe.reagents) do
        local id, per = rg[1], rg[2]
        local r = material[id]
        if not r then
          local have = (plan.bags[id] or 0) + (plan.bank[id] or 0)
          local mail = plan.mail and plan.mail[id] or 0
          r = { id = id, name = P.ItemName(prof, id), need = per * needed,
            have = have, mail = mail, transit = (plan.transit and plan.transit[id]) or 0,
            buy = (plan.buyNow and plan.buyNow[id]) or 0,
            crafted = prof.crafted[id] ~= nil }
        end
        add(T.RowText(r, false))
        if (plan.bank[id] or 0) > 0 then
          add(col(GREY, "  в сумках " .. (plan.bags[id] or 0) .. ", в банке " .. plan.bank[id]))
        end
      end
      local expected = T.ExpectedSkill(plan, recipe, n, live)
      add(col(n > 0 and YELLOW or GREY,
        string.format("За этот клик: %d шт., навык станет ~%d", n, expected)))
      if not found and (fromBags or 0) > 0 then
        add(col(GREY, "В сумках материалов на " .. fromBags .. " шт."))
      end
    else
      add(col(GREEN, "Сейчас крафтить нечего"))
    end

  elseif ctx == "trainer" then
    add(" ")
    add(col(HEAD, "Тренер"))
    local idx, nextLabel = C.NextTrainerService(plan)
    if idx then
      local cost = VP.Safe(GetTrainerServiceCost, idx)
      add(col(YELLOW, "Следующее: " .. tostring(nextLabel)
        .. ((type(cost) == "number" and cost > 0) and (" (" .. VP.Money(cost) .. ")") or "")))
    else
      add(col(GREEN, "У этого тренера для текущего шага учить нечего"))
    end

    local services = {}
    for i = 1, (VP.Safe(GetNumTrainerServices) or 0) do
      local name, sub, category = VP.Safe(GetTrainerServiceInfo, i)
      if name and category ~= "header" then
        services[name] = services[name] or category
        if prof.skillNames[name] and sub and sub ~= "" then services[name .. "|" .. sub] = category end
      end
    end

    local rest, seen = {}, {}
    local function addLearn(key, text, skill, category)
      if seen[key] then return end
      seen[key] = true
      if idx and nextLabel and (text == nextLabel or key == nextLabel) then return end
      rest[#rest + 1] = { text = text, skill = skill, category = category }
    end
    if plan.learned then
      for _, r in ipairs(prof.ranks) do
        if r.max > (plan.maxRank or 0) and r.req < prof.target then
          addLearn(r.name, "Ранг " .. r.name, r.req, services[prof.name .. "|" .. r.name])
        end
      end
    end
    for _, sp in ipairs(plan.steps or {}) do
      for _, p in ipairs(sp.parts) do
        local r = p.recipe
        if p.crafts > 0 and not P.KnowsRecipe(prof, p.spell) then
          local category = services[r.name]
          if category ~= "used" then
            local where = r.source == "design" and " (эскиз)" or ""
            addLearn(p.spell, r.name .. where, r.colours[1], category)
          end
        end
      end
    end
    -- Skip the next item if it was added under a spell key.
    if idx and nextLabel then
      for i = #rest, 1, -1 do
        if rest[i].text == nextLabel then table.remove(rest, i) end
      end
    end
    if #rest > 0 then
      add(col(HEAD, "Ещё предстоит выучить: " .. #rest))
      for i, e in ipairs(rest) do
        if i > 6 then
          add(col(GREY, "и ещё " .. (#rest - 6)))
          break
        end
        local available = e.category == "available"
        local status = available and "можно выучить" or ("с навыка " .. tostring(e.skill))
        add(col(available and YELLOW or RED, e.text .. " - " .. status))
      end
    else
      add(col(GREEN, "Других рецептов по маршруту учить не нужно"))
    end

  elseif ctx == "vendor" then
    add(" ")
    add(col(HEAD, "Продажа торговцу"))
    if plan.sellList and #plan.sellList > 0 then
      for _, e in ipairs(plan.sellList) do
        add(col(YELLOW, e.name .. " x" .. e.count .. " - " .. VP.Money(e.total)))
      end
      add(col(GREEN, "Всего: " .. plan.sellItems .. " шт., ~" .. VP.Money(plan.sellValue)))
    else
      add(col(GREEN, "Нечего продавать из вещей от прокачки"))
    end
    if (VP.Sell.earned or 0) > 0 then
      add(col(GREY, "Получено за сессию: ~" .. VP.Money(VP.Sell.earned)))
    end

  elseif ctx == "mail" then
    add(" ")
    add(col(HEAD, "Почта"))
    local rows = T.MaterialRows(plan, false)
    for _, r in ipairs(rows) do add(T.RowText(r, true)) end

  else
    add(" ")
    local rows = T.MaterialRows(plan, false)
    add(col(HEAD, "Материалы для текущего шага"))
    if #rows == 0 then add(col(GREEN, "Покупать нечего")) end
    for _, r in ipairs(rows) do add(T.RowText(r, true)) end
    if #rows > 0 then
      add(sumLine(plan, rows, "Этот шаг"))
    end
    if plan.current then
      add(sumLine(plan, T.MaterialRows(plan, true), "До " .. prof.target))
    end
  end

  if plan.current and (ctx == "trainer" or ctx == "vendor") then
    add(col(HEAD, "Материалы для текущего шага"))
    for _, r in ipairs(T.MaterialRows(plan, false)) do add(T.RowText(r, false)) end
  elseif plan.current and ctx == "craft" then
    local spell = C.TargetRecipe(plan)
    local recipe = spell and prof.recipes[spell]
    local shown = {}
    if recipe then for _, rg in ipairs(recipe.reagents) do shown[rg[1]] = true end end
    local started = false
    for _, r in ipairs(T.MaterialRows(plan, false)) do
      if not shown[r.id] then
        if not started then add(col(HEAD, "Материалы для текущего шага")); started = true end
        add(T.RowText(r, false))
      end
    end
  end
  if plan.bankCachedAt and time and time() - plan.bankCachedAt > 7 * 86400 then
    add(col(YELLOW, "банк: давно не открывали"))
  elseif plan.current and not plan.bankCachedAt then
    add(col(YELLOW, "Банк ещё не сохранён: открой банк, чтобы аддон учёл его содержимое"))
  end
  if VP.lastError then
    add(col(RED, "Последняя ошибка: " .. tostring(VP.lastError)))
  end

  if (plan.mailTotal or 0) > 0 and ctx ~= "other" then
    local ids = {}
    for id in pairs(plan.mail) do ids[#ids + 1] = id end
    table.sort(ids)
    add(col(HEAD, "На почте: " .. plan.mailTotal .. " шт."))
    for i, id in ipairs(ids) do
      if i > 6 then add(col(GREY, "и ещё " .. (#ids - 6) .. " видов")); break end
      add(col(YELLOW, P.ItemName(prof, id) .. " x" .. plan.mail[id]))
    end
  end

  local nxt = d and d.nextActions
  if nxt and #nxt > 0 then
    add(" ")
    add(col(HEAD, "Дальше:"))
    local parts = {}
    for i, s2 in ipairs(nxt) do parts[#parts + 1] = i .. ") " .. s2 end
    add(col(YELLOW, table.concat(parts, "  ")))
  end
  if d and d.space and plan.sellList and #plan.sellList > 0 then
    for _, e in ipairs(plan.sellList) do
      add(col(YELLOW, "Продать: " .. e.name .. " x" .. e.count .. " - " .. VP.Money(e.total)))
    end
  end

  if VP.Spend then
    local t = VP.Spend.Totals()
    add(col(HEAD, "Расходы на прокачку"))
    add("Потрачено на покупки: " .. VP.MoneyFull(t.purchases))
    add("Потрачено на обучение: " .. VP.MoneyFull(t.training))
    add("Получено от продаж: " .. VP.MoneyFull(t.sales))
    add(col(YELLOW, "Итого на прокачку: " .. VP.MoneyFull(t.net)))
  end

  add(col(GREY, "ПКМ: окно. Перетащить: переместить."))
  return lines
end

-- Stable launcher layout ----------------------------------------------------
-- Every section owns fixed slots. Refreshes replace text without moving sections.
do
local EMPTY = "|cff777777-|r"
local BLANK = " "

local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function tokenize(s)
  local out, i = {}, 1
  while i <= #s do
    local two = s:sub(i, i + 1)
    local ten = s:sub(i, i + 9)
    if ten:match("^|c%x%x%x%x%x%x%x%x$") then
      out[#out + 1] = { s = ten, kind = "color" }
      i = i + 10
    elseif two == "|r" or two == "|R" then
      out[#out + 1] = { s = two, kind = "reset" }
      i = i + 2
    elseif two == "||" then
      out[#out + 1] = { s = two, kind = "char" }
      i = i + 2
    else
      local b = s:byte(i)
      local len = 1
      if b >= 240 then len = 4 elseif b >= 224 then len = 3 elseif b >= 192 then len = 2 end
      out[#out + 1] = { s = s:sub(i, i + len - 1), kind = "char" }
      i = i + len
    end
  end
  return out
end

function T.EstimateWidth(s)
  local w = 0
  for _, t in ipairs(tokenize(tostring(s or ""))) do
    if t.kind == "char" then
      local c = t.s
      if c == " " then w = w + 3
      elseif #c == 1 and c:find("[iljtfrI.,:;!|'/ ]") then w = w + 3.5
      elseif #c == 2 and (c:byte(1) == 208 and c:byte(2) >= 144 and c:byte(2) <= 175) then w = w + 7
      elseif #c == 1 and c:find("[A-Z]") then w = w + 7
      else w = w + 5.5 end
    end
  end
  return w
end

-- Wrap into at most limit lines; the last visible line ends in ... if text remains.
function T.Wrap(text, limit, width, measure)
  measure = measure or T.EstimateWidth
  text = VP.Clean(text):gsub("[\r\n]+", " "):gsub("|n", " ")
  if measure(text) <= width then return { text }, false end
  local tokens = tokenize(text)
  local out = {}
  local pos, color = 1, ""
  local n = #tokens

  local function render(a, b, suffix)
    while b >= a and tokens[b].s == " " do b = b - 1 end
    local parts, c = {}, color
    if c ~= "" then parts[#parts + 1] = c end
    for k = a, b do
      local t = tokens[k]
      parts[#parts + 1] = t.s
      if t.kind == "color" then c = t.s elseif t.kind == "reset" then c = "" end
    end
    if c ~= "" then parts[#parts + 1] = "|r" end
    if suffix then parts[#parts + 1] = suffix end
    return table.concat(parts), c
  end

  while pos <= n do
    while pos <= n and tokens[pos].s == " " do pos = pos + 1 end
    if pos > n then break end
    local rest = render(pos, n)
    if limit > #out and measure(rest) <= width then
      out[#out + 1] = rest
      return out, false
    end
    local last = #out == limit - 1
    local suffix = last and "..." or nil
    -- Binary search assumes that adding characters does not reduce width.
    local lo, hi = pos - 1, n
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if measure((render(pos, mid, suffix))) <= width then lo = mid else hi = mid - 1 end
    end
    local cut = math.max(pos, lo)
    if not last and cut < n and tokens[cut + 1].s ~= " " then
      for k = cut, pos + 1, -1 do
        if tokens[k].s == " " then cut = k - 1; break end
      end
    end
    -- Do not leave a color code on the wrong side; it is carried by render().
    local line, nextColor = render(pos, cut, suffix)
    out[#out + 1] = line
    color = nextColor
    pos = cut + 1
    if last then return out, true end
  end
  return out, false
end

local capacities = setmetatable({}, { __mode = "k" })

function T.MaterialCapacity(plan)
  if not plan or not plan.current then return 1 end
  local step = plan.current.step
  if capacities[step] then return capacities[step] end
  local prof, max = plan.prof, 1
  for _, o in ipairs(step.options or {}) do
    local seen, n = {}, 0
    local function visit(id)
      if seen[id] then return end
      seen[id] = true
      n = n + 1
      local spell = prof.crafted and prof.crafted[id]
      local recipe = spell and prof.recipes[spell]
      if recipe then
        for _, rg in ipairs(recipe.reagents or {}) do visit(rg[1]) end
      end
    end
    for _, p in ipairs(o.parts or {}) do
      local recipe = prof.recipes[p[1]]
      if recipe then
        for _, rg in ipairs(recipe.reagents or {}) do visit(rg[1]) end
        if recipe.design then visit(recipe.design) end
      end
    end
    if n > max then max = n end
  end
  capacities[step] = max
  return max
end

function T.StepKey(plan)
  if not plan then return "none" end
  local prof = plan.prof or {}
  local key = tostring(prof.key or prof.name or "")
  if plan.enchMode and plan.step then
    return key .. ":ench:" .. tostring(plan.step.from)
  end
  if plan.current then
    local c = plan.current
    return key .. ":step:" .. tostring(c.step.id or c.index) .. ":" .. tostring(c.index)
  end
  return key .. ":" .. tostring(plan.state)
end

local function idsOf(t)
  local ids = {}
  for id, n in pairs(t or {}) do
    if (tonumber(n) or 0) > 0 then ids[#ids + 1] = id end
  end
  table.sort(ids, function(a, b)
    if type(a) == type(b) then return a < b end
    return tostring(a) < tostring(b)
  end)
  return ids
end

function T.BuildStable(d, plan, width, measure)
  width = width or 480
  measure = measure or T.EstimateWidth
  if plan and plan.earnMode and VP.Earn then
    local out = { sections = {} }
    local text = UI.Instruction(d, plan)
    for line in tostring(text):gmatch("[^\n]+") do
      for _, w in ipairs(T.Wrap(line, 3, width or 480, measure or T.EstimateWidth)) do out[#out + 1] = w end
    end
    if VP.Earn.StatusLines then
      for _, line in ipairs(VP.Earn.StatusLines(plan, d)) do
        for _, w in ipairs(T.Wrap(line, 2, width or 480, measure or T.EstimateWidth)) do out[#out + 1] = w end
      end
    end
    for _, line in ipairs(VP.Earn.TooltipLines(plan)) do
      for _, w in ipairs(T.Wrap(line, 2, width or 480, measure or T.EstimateWidth)) do out[#out + 1] = w end
    end
    return out
  end
  local lines = { sections = {} }

  local function put(text, count, empty)
    count = count or 1
    if text == nil or text == false or text == "" then
      lines[#lines + 1] = empty or EMPTY
      for _ = 2, count do lines[#lines + 1] = BLANK end
      return
    end
    local wrapped = T.Wrap(text, count, width, measure)
    for i = 1, count do lines[#lines + 1] = wrapped[i] or BLANK end
  end

  local function begin(name) lines.sections[name] = #lines + 1 end

  -- 1. Action / instruction
  begin("action")
  local instruction = UI.Instruction(d, plan)
  local ench = plan and plan.enchMode and VP.Enchant
  local enchAction = ench and d and type(d.click) == "string" and d.click:sub(1, 4) == "ench"
  local bs = plan and plan.bsMode and VP.Blacksmith
  local bsAction = bs and d and type(d.click) == "string" and d.click:sub(1, 2) == "bs"
  local color = plan and (UI.HasAction(d) or enchAction or bsAction) and VP.IsActive() and GREEN or YELLOW
  -- Keep the main task and the optional tasks on separate lines.
  local parts = {}
  for line in tostring(instruction):gmatch("[^\n]+") do parts[#parts + 1] = line end
  local first = parts[1] or ""
  local structured = first:find("^Главное") or first:find("^Хватит:") or first:find("^На аукционе всё")
  local blocked = d and plan and (d.space or d.mailFull or d.splitBlocked)
  if structured or blocked then
    local chunks = T.Wrap(col(color, first), 3, width, measure)
    for _, line in ipairs(chunks) do lines[#lines + 1] = line end
    local used = #chunks
    local function append(text, limit)
      if not text or text == "" then return end
      for _, line in ipairs(T.Wrap(col(YELLOW, text), limit, width, measure)) do
        lines[#lines + 1] = line
        used = used + 1
      end
    end
    local here = nil
    if d and plan and not ench and UI.TaskView and not UI.PausedInstruction() and not UI.BusyStatus(d) then
      local view = UI.TaskView(d, plan)
      here = view.here
    end
    local shownHere = false
    for i = 2, #parts do
      if not parts[i]:find("^Можно заодно: ") then
        append(parts[i], 2)
        if parts[i] == here then shownHere = true end
      end
    end
    -- Errors remain the primary message; don't add unrelated click details to them.
    local expected = nil
    if d and plan and not ench and UI.TaskView and here and not shownHere then
      local view = UI.TaskView(d, plan)
      expected = view.main
      local matches = first == expected
        or (view.done and first:find(expected, 1, true) ~= nil)
      if matches then append(here, 2) end
    end
    for i = 2, #parts do
      if parts[i]:find("^Можно заодно: ") then append(parts[i], 2) end
    end
    for _ = used + 1, 3 do lines[#lines + 1] = BLANK end
  else
    put(col(color, instruction), 3)
  end

  -- 2. Wait countdown: always present
  begin("wait")
  local wait = UI.WaitState and UI.WaitState(d)
  if wait then
    local left = tonumber(wait.left)
    local countdown
    if left then countdown = math.ceil(left) .. " сек."
    elseif wait.left ~= nil then countdown = tostring(wait.left) end
    put(col(YELLOW, "Ожидание: " .. tostring(wait.why or "жди")
      .. (countdown and (" (" .. countdown .. ")") or "")))
  else
    put(col("|cff777777", "Ожидание: -"))
  end

  -- 3. Current step and skill
  begin("step")
  if plan then
    local prof = plan.prof
    if plan.learned then
      put(col(plan.skill >= prof.target and GREEN or YELLOW, prof.name .. ": " .. plan.skill .. "/" .. plan.maxRank))
    else
      put(col(RED, prof.name .. ": не изучено"))
    end
    if ench and plan.enchTip and plan.state == "level" and plan.step then
      local c = plan.enchTip
      local function line(text)
        for _, w in ipairs(T.Wrap(text, 2, width, measure)) do lines[#lines + 1] = w end
      end
      line(col(YELLOW, "Шаг " .. c.index .. " (" .. plan.step.from .. "-" .. plan.step.to .. "): " .. plan.recipe.name)
        .. " (" .. c.colorCode .. c.color .. "|r)")
      local text
      if c.rodStep then
        text = "Осталось сделать: 1 шт. (жезл), до навыка " .. c.curEnd
      else
        text = "Осталось сделать: ~" .. plan.crafts .. " шт. до навыка " .. c.curEnd
      if plan.scrollBatch then text = "Осталось сделать в текущей партии: " .. plan.crafts .. " шт." end
      end
      if plan.maxRank and plan.skill >= plan.maxRank and plan.maxRank < prof.target then
        text = "Достигнут предел ранга " .. plan.maxRank .. ": сначала выучи следующий ранг у тренера наложения чар"
      elseif plan.maxRank and c.curEnd >= plan.maxRank and plan.maxRank < prof.target then
        text = text .. " (затем тренер)"
      end
      line(col(plan.skill >= (plan.maxRank or 0) and RED or YELLOW, text))
      if c.formulaNote then line(col(GREY, c.formulaNote)) end
      if c.nextColorAt then
        local t = c.colorCode .. "С навыка " .. c.nextColorAt .. "|r" .. " станет " .. c.nextColorCode .. c.nextColor .. "|r"
        line(t .. " (~" .. c.nextColorCrafts .. " шт.)"
          .. (c.endSkill > c.curEnd and (" | отрезок закупки: " .. plan.skill .. "-" .. c.endSkill) or ""))
      elseif c.endSkill ~= c.curEnd and c.endSkill > plan.skill then
        line(col(YELLOW, "Отрезок закупки: " .. plan.skill .. "-" .. c.endSkill))
      end
    elseif plan.current then
      local st = plan.current
      put(col(YELLOW, "Шаг " .. st.index .. " (" .. st.step.from .. "-" .. st.step.to .. "): " .. recipesText(st)))
      put(col(st.crafts > 0 and YELLOW or GREEN,
        st.crafts > 0 and ("Осталось сделать: ~" .. st.crafts .. " шт.") or "Осталось сделать: 0"))
    else
      put(nil)
      if plan.state == "done" then
        put(col(GREEN, prof.milestone and (prof.name .. " прокачано до " .. prof.target)
          or ("Прокачка до " .. prof.target .. " завершена")))
      else put(nil) end
    end
  else
    put(nil); put(EMPTY); put(EMPTY)
  end

  -- 4. Materials for the current step
  begin("materials")
  if bs then
    for _, text in ipairs(bs.TooltipLines(plan)) do
      for _, line in ipairs(T.Wrap(text, math.huge, width, measure)) do lines[#lines + 1] = line end
    end
    return lines
  end
  if ench then
    local c = plan.enchTip
    if not c then return lines end
    local function flow(text, limit)
      if not text or text == "" then return end
      for _, w in ipairs(T.Wrap(text, limit or 2, width, measure)) do lines[#lines + 1] = w end
    end
    if plan.state ~= "level" then
      if #c.learn > 0 then
        begin("learn")
        put(col(HEAD, "Обучение"))
        for _, l in ipairs(c.learn) do flow(col(YELLOW, l)) end
      end
      begin("money")
      for _, l in ipairs(moneyReport(c.gold, c.spend, 0, 0, nil)) do flow(l) end
    else
      put(col(HEAD, "Материалы для прокачки до навыка " .. tostring(c.endSkill)))
      for _, r in ipairs(c.rows) do
        local name = r.name
        if r.kind == "свитки" then name = name .. " (для свитков)"
        elseif r.kind == "жезл" then name = name .. " (жезл)"
        elseif r.kind == "формула" then name = name .. " (формула)" end
        flow(string.format("%s%s: нужно %d | сумки %d | банк %d | почта %d | в пути %d|r",
          T.RowColor(r), name, r.need, r.bags, r.bank, r.mail, r.transit))
      end
      if #c.rows == 0 then put(col(GREY, "Для этого отрезка материалы не нужны")) end
      if plan.step and ((plan.step.rod or 0) > 0 or c.rod or c.missingRod) then
        if c.missingRod then
          flow(col(RED, "Жезл: нет " .. c.missingRod .. " - " .. (c.missingRodKnown and "сделай " or "выучи и сделай ")
            .. c.missingRodRecipe .. " x1"))
        elseif c.rod then
          put(col(HEAD, "Жезл: ") .. col(GREEN, c.rod))
        end
      end

      begin("buy")
      local buys = 0
      for _, r in ipairs(c.rows) do
        if r.buy > 0 then
          if buys == 0 then put(col(HEAD, "Купить")) end
          buys = buys + 1
          local kind = r.kind and (" [" .. r.kind .. "]") or ""
          flow(col(YELLOW, T.PurchaseText(r) .. kind))
        end
      end
      if buys > 0 then
        put(sumLine(plan, c.rows, "До " .. tostring(c.endSkill)))
      else
        put(col(GREEN, "Купить: нечего, все материалы есть, на почте или в пути"))
      end

      begin("money")
      local total, unknown = 0, 0
      for _, r in ipairs(c.rows) do
        if r.buy > 0 then
          if r.price then total = total + r.price * r.buy else unknown = unknown + 1 end
        end
      end
      local ml = moneyReport(c.gold, c.spend, total, unknown,
        "Ещё нужно (оценка): " .. VP.MoneyFull(total) .. " до " .. tostring(c.endSkill))
      for _, l in ipairs(ml) do flow(l) end
      if plan.goldCapped or c.availableCost < total then
        local parts = {}
        for _, r in ipairs(c.rows) do
          if r.now < r.buy then
            parts[#parts + 1] = r.name .. " x" .. r.now .. " из " .. r.buy
          end
        end
        if #parts > 0 then
          flow(col(YELLOW, "Лимит по золоту, сейчас купит: " .. table.concat(parts, ", ")
            .. " (~" .. VP.Money(c.availableCost) .. ")"), 3)
        end
      end
      if c.spend then
        local t = c.spend
        flow("Потрачено на покупки: " .. VP.MoneyFull(t.purchases) .. " | Потрачено на обучение: "
          .. VP.MoneyFull(t.training))
        flow("Получено от продаж: " .. VP.MoneyFull(t.sales) .. " | Итого на прокачку: " .. VP.MoneyFull(t.net))
      end

      begin("details")
      local mail, transit, pending = {}, {}, {}
      for _, r in ipairs(c.rows) do
        if r.mail > 0 then mail[#mail + 1] = r.name .. " x" .. r.mail end
        if r.transit > 0 then
          transit[#transit + 1] = r.name .. " x" .. r.transit .. (r.eta and (" (ещё ~" .. r.eta .. ")") or "")
        end
        if r.pending > 0 then pending[#pending + 1] = r.name .. " x" .. r.pending end
      end
      flow(col(HEAD, "На почте: ") .. (#mail > 0 and col(YELLOW, table.concat(mail, ", ") .. " - забери письма") or col(GREY, "-")), 2)
      flow(col(HEAD, "Письма в пути: ") .. (#transit > 0 and col(YELLOW, table.concat(transit, ", ")) or col(GREY, "-")), 2)
      if #pending > 0 then flow(col(HEAD, "Покупка подтверждается: ") .. col(YELLOW, table.concat(pending, ", "))) end

      begin("craft")
      put(col(HEAD, "Что делать дальше"))
      if c.missingRod then
        flow(col(YELLOW, "Сначала: " .. (c.missingRodKnown and "" or "выучи и ") .. "сделай " .. c.missingRodRecipe
          .. " x1" .. (c.missingRodBags and " (материалы в сумках есть)" or " (сначала собери материалы)")))
      end
      for i, q in ipairs(c.craft) do
        if i > 3 then
          put(col(GREY, "... и ещё шагов в этом отрезке: " .. (#c.craft - 3)))
          break
        end
        local verb = q.kind == "enchant" and "Наложить чары: " or "Сделать: "
        local text = verb .. q.name .. " x" .. q.count .. " (" .. q.from .. "-" .. q.to .. ")"
        if q.target then text = text .. " -> " .. q.target end
        if i == 1 then
          if plan.maxRank and plan.skill >= plan.maxRank and plan.maxRank < plan.prof.target then text = text .. " | сначала выучи следующий ранг"
          elseif not q.known then text = text .. " | сначала выучи рецепт"
          elseif c.missingRod then text = text .. " | сначала нужен жезл"
          else text = text .. " | из сумок сейчас: " .. q.can .. " шт." end
        end
        flow(col(i == 1 and YELLOW or GREY, text))
      end
      if #c.craft == 0 then
        put(col(YELLOW, "Сначала выучи следующий ранг у тренера наложения чар"))
      end
      if c.own then flow(col(HEAD, c.own)) end

      begin("learn")
      if #c.learn > 0 then
        put(col(HEAD, "Предстоит выучить / купить рецепты"))
        for _, l in ipairs(c.learn) do flow(col(YELLOW, l)) end
      end

      begin("next")
      flow(col(HEAD, "Дальше: ") .. col(GREY, c.next or ("прокачка до " .. plan.prof.target)))
    end

    begin("warnings")
    if VP.lastError then flow(col(RED, "Последняя ошибка: " .. tostring(VP.lastError))) end
    if VP.Bags and VP.Bags.full then flow(col(RED, VP.Sell.FullBagsText(plan, true))) end
    for _, w in ipairs(c.warnings) do flow(col(YELLOW, w)) end
    flow(col(GREY, [[Распыление: ненужные зелёные, синие и эпические вещи. Надетые вещи, комплекты Outfitter и отмеченные "не продавать" остаются.]]))
    put(col(GREY, "ПКМ: окно. Перетащить: переместить."))
    return lines
  end
  put(col(HEAD, "Материалы для текущего шага"))
  local capacity = T.MaterialCapacity(plan)
  local rows = plan and T.MaterialRows(plan, false) or {}
  local function materialText(r)
    local full = VP.Clean(T.RowText(r, true))
    if measure(full) <= width then return full end
    local short = VP.Clean(T.RowText(r, false))
    if measure(short) <= width then return short end
    -- Preserve quantities by shortening only the item name.
    local chars = tokenize(VP.Clean(r.name))
    local function candidate(k)
      local parts = {}
      for i = 1, k do parts[#parts + 1] = chars[i].s end
      local copy = {}
      for key, value in pairs(r) do copy[key] = value end
      copy.name = table.concat(parts) .. "..."
      return VP.Clean(T.RowText(copy, false))
    end
    local lo, hi = 0, #chars
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if measure(candidate(mid)) <= width then lo = mid else hi = mid - 1 end
    end
    if lo >= 3 then return candidate(lo) end
    return short
  end
  for i = 1, capacity do
    if #rows > capacity and i == capacity then
      put(col(GREY, "... и ещё " .. (#rows - capacity + 1) .. " (ПКМ по кнопке: окно)"))
    elseif rows[i] then
      put(materialText(rows[i]))
    else
      put(nil)
    end
  end
  if plan and plan.current then
    put(#rows > 0 and sumLine(plan, rows, "Этот шаг") or col(GREEN, "Покупать нечего"))
  else put(nil) end
  if plan and plan.bulk then
    local b = plan.bulk
    local parts = {}
    for _, id in ipairs(idsOf(b.buy)) do
      parts[#parts + 1] = VP.Planner.ItemName(plan.prof, id) .. " x" .. b.buy[id]
    end
    if #parts > 0 then
      put(col(YELLOW, "Закупка всего до " .. b.target .. ": " .. table.concat(parts, ", ")))
    else
      put(col(GREEN, "Все реагенты до " .. b.target .. " есть или в пути"))
    end
  elseif plan and plan.current then
    put(sumLine(plan, T.MaterialRows(plan, true), "До " .. plan.prof.target))
  else put(nil) end

  -- 5. Details of the open game window, with fixed slots
  begin("details")
  local detail, warnings = {}, {}
  local function warn(c, s) if s then warnings[#warnings + 1] = col(c, s) end end
  if VP.lastError then warn(RED, "Последняя ошибка: " .. tostring(VP.lastError)) end
  if VP.Bags and VP.Bags.full then
    warn(RED, VP.Sell.FullBagsText(plan, true))
  end

  if plan then
    local prof, P, A, C = plan.prof, VP.Planner, VP.Auction, VP.Craft
    local ctx = T.Context(d, plan)
    if ctx == "ah" then
      local buy = UI.NextBuy(plan)
      if buy then
        local bought = A.bought[buy.id] or 0
        detail[1] = col(HEAD, "Аукцион: ") .. col(YELLOW, P.ItemName(prof, buy.id))
          .. col(bought > 0 and YELLOW or RED,
            string.format(" | куплено %d из %d, осталось %d", bought, bought + buy.count, buy.count))
        local same = A.itemID == buy.id
        if same and A.results and A.results[1] then
          local lot = A.results[1]
          detail[2] = col(GREEN, string.format("Самый дешёвый лот: %d шт. за %s (%s/шт)",
            lot.count, VP.Money(lot.buyout), VP.Money(lot.unit)))
        elseif same and A.scanInfo and A.scanInfo.over then
          local o = A.scanInfo.over
          detail[2] = col(RED, string.format("Самый дешёвый лот дороже потолка: %d шт. за %s (%s/шт)",
            o.lot.count, VP.Money(o.lot.buyout), VP.Money(o.unit)))
          detail[3] = col(RED, "На " .. VP.Money(o.excess) .. " выше потолка (+" .. o.excessPercent .. "%)")
          warn(YELLOW, "Поднять потолок до " .. math.min(o.needPercent, 1000) .. "%: ПКМ по кнопке -> Общие")
        elseif same and A.waiting then
          detail[2] = col(YELLOW, "Идёт поиск...")
        else
          detail[2] = col(GREY, "Подходящий лот пока не выбран")
        end
        if same and A.scanInfo and not A.scanInfo.over then
          detail[3] = col(GREY, string.format("Пропущено лотов: дороже потолка %d, без выкупа %d",
            A.scanInfo.expensive or 0, A.scanInfo.noBuyout or 0))
        end
        local cap, ref = A.Cap(prof, buy.id)
        local pct = VP.InitDB().capPercent or 200
        if ref then
          detail[4] = ((A.ReferenceText and A.ReferenceText(prof, buy.id)) or ("Цена Аукционатора: " .. VP.Money(ref) .. "/шт"))
            .. " | Потолок (" .. pct .. "%): " .. VP.Money(cap) .. "/шт"
        else
          detail[4] = col(YELLOW, "Цены Аукционатора нет: покупка с подтверждением")
        end
        local extra = ""
        if same and A.confirm then extra = " | " .. col(YELLOW, "Подтверди покупку ещё одним кликом")
        elseif same and A.status and not (A.scanInfo and A.scanInfo.over) then
          extra = " | " .. col(GREY, A.status)
        end
        detail[5] = "Потрачено на аукционе за сессию: " .. VP.Money(A.spent) .. extra
      else
        detail[1] = col(HEAD, "Аукцион: ") .. col(GREEN, "Для этого шага покупать больше ничего не нужно")
        detail[5] = "Потрачено на аукционе за сессию: " .. VP.Money(A.spent)
      end

    elseif ctx == "craft" then
      local spell, needed, extraId = C.TargetRecipe(plan)
      local recipe = spell and prof.recipes[spell]
      if recipe then
        detail[1] = col(HEAD, "Изготовление: ") .. col(YELLOW, recipe.name .. (extraId and " (дополнительно)" or ""))
        local found, avail, kind = tradeEntry(spell)
        local live = ({ optimal = "orange", medium = "medium", easy = "easy", trivial = "trivial" })[kind or ""]
        local can = found and avail or 0
        needed = needed or 0
        local n = math.min(can, needed)
        detail[2] = col(can > 0 and GREEN or RED, "Можно сделать сейчас: " .. can)
          .. col(needed > 0 and YELLOW or GREEN, " | нужно для шага: " .. needed)
        detail[3] = col(n > 0 and YELLOW or GREY,
          string.format("За этот клик: %d шт., навык станет ~%d", n, T.ExpectedSkill(plan, recipe, n, live)))
        local bank = {}
        local reserve = prof.reserve or {}
        local fromBags
        for _, rg in ipairs(recipe.reagents) do
          local id = rg[1]
          if (plan.bank[id] or 0) > 0 then
            bank[#bank + 1] = P.ItemName(prof, id) .. ": в сумках " .. (plan.bags[id] or 0) .. ", в банке " .. plan.bank[id]
          end
          local have = math.max(0, (plan.bags[id] or 0) - (reserve[id] or 0))
          local k = math.floor(have / rg[2])
          if not fromBags or k < fromBags then fromBags = k end
        end
        if #bank > 0 then detail[4] = col(GREY, table.concat(bank, " | ")) end
        if not found then
          detail[5] = col(RED, (recipe.source == "design" and (recipe.designWhere or "Нужен эскиз"))
            or "Рецепт не найден в окне профессии: выучи у тренера или проверь фильтры")
          if (fromBags or 0) > 0 then
            detail[5] = detail[5] .. col(GREY, " | В сумках материалов на " .. fromBags .. " шт.")
          end
        end
      else
        detail[1] = col(HEAD, "Изготовление: ") .. col(GREEN, "Сейчас крафтить нечего")
      end

    elseif ctx == "trainer" then
      local idx, nextLabel = C.NextTrainerService(plan)
      if idx then
        local cost = VP.Safe(GetTrainerServiceCost, idx)
        detail[1] = col(HEAD, "Тренер: ") .. col(YELLOW, "Следующее: " .. tostring(nextLabel)
          .. ((type(cost) == "number" and cost > 0) and (" (" .. VP.Money(cost) .. ")") or ""))
      else
        detail[1] = col(HEAD, "Тренер: ") .. col(GREEN, "У этого тренера для текущего шага учить нечего")
      end
      local rest = {}
      for _, r in ipairs(prof.ranks or {}) do
        if plan.learned and r.max > (plan.maxRank or 0) and r.req < prof.target and r.name ~= nextLabel then
          rest[#rest + 1] = col(YELLOW, "Ранг " .. r.name .. " - с навыка " .. tostring(r.req))
        end
      end
      local seen = {}
      for _, sp in ipairs(plan.steps or {}) do
        for _, p in ipairs(sp.parts) do
          local r = p.recipe
          if p.crafts > 0 and not seen[p.spell] and r.name ~= nextLabel and not P.KnowsRecipe(prof, p.spell) then
            seen[p.spell] = true
            rest[#rest + 1] = col(YELLOW, r.name .. (r.source == "design" and " (эскиз)" or "")
              .. " - с навыка " .. tostring(r.colours[1]))
          end
        end
      end
      for i = 1, 4 do
        if i == 4 and #rest > 4 then
          detail[i + 1] = col(GREY, "ещё предстоит выучить: " .. (#rest - 3) .. "...")
        elseif rest[i] then
          detail[i + 1] = rest[i]
        end
      end
      if #rest == 0 then detail[2] = col(GREEN, "Других рецептов по маршруту учить не нужно") end

    elseif ctx == "vendor" then
      local list = plan.sellList or {}
      if #list > 0 then
        detail[1] = col(HEAD, "Продажа торговцу: ") .. col(GREEN,
          "Всего: " .. tostring(plan.sellItems or 0) .. " шт., ~" .. VP.Money(plan.sellValue or 0))
        for i = 1, 4 do
          local e = list[i]
          if i == 4 and #list > 4 then
            detail[i + 1] = col(GREY, "... и ещё " .. (#list - 3))
          elseif e then
            detail[i + 1] = col(YELLOW, e.name .. " x" .. e.count .. " - " .. VP.Money(e.total))
          end
        end
      else
        detail[1] = col(HEAD, "Продажа торговцу: ") .. col(GREEN, "Нечего продавать из вещей от прокачки")
      end

    else
      local parts = {}
      for _, id in ipairs(idsOf(plan.mail)) do
        parts[#parts + 1] = P.ItemName(prof, id) .. " x" .. plan.mail[id]
      end
      local transit = {}
      for _, id in ipairs(idsOf(plan.transit)) do
        local left = VP.Mail and VP.Mail.TransitRemaining and VP.Mail.TransitRemaining(id)
        transit[#transit + 1] = P.ItemName(prof, id) .. " x" .. plan.transit[id]
          .. (left and (" (ещё ~" .. VP.Mail.FormatRemaining(left) .. ")") or "")
      end
      detail[1] = col(HEAD, "Почта: ") .. ((plan.mailTotal or 0) > 0
        and col(YELLOW, "На почте: " .. plan.mailTotal .. " шт. - " .. table.concat(parts, ", "))
        or col(GREY, "-"))
      detail[2] = col(HEAD, "Письма в пути: ") .. (#transit > 0 and col(YELLOW, table.concat(transit, ", ")) or col(GREY, "-"))
      local design = d and d.designRecipe
      if not design and plan.part and plan.part.recipe.design
          and not P.KnowsRecipe(prof, plan.part.spell) then
        design = plan.part.recipe
      end
      if design then
        detail[3] = col(YELLOW, design.designVendor or design.designWhere or ("Нужен эскиз: " .. P.ItemName(prof, design.design)))
      end
      local milestone = UI.Milestone and UI.Milestone(plan)
      if milestone then detail[4] = col(GREEN, milestone) end
      if (VP.Sell.earned or 0) > 0 then
        detail[5] = col(GREY, "Получено от продажи торговцу за сессию: ~" .. VP.Money(VP.Sell.earned))
      end
    end

    if plan.bankCachedAt and time and time() - plan.bankCachedAt > 7 * 86400 then
      warn(YELLOW, "банк: давно не открывали - открой банк, чтобы обновить данные")
    elseif plan.current and not plan.bankCachedAt then
      warn(YELLOW, "Банк ещё не сохранён: открой банк, чтобы аддон учёл его содержимое")
    end
    warn(YELLOW, UI.RankReminder(plan))
    if ctx ~= "other" and ctx ~= "mail" and (plan.mailTotal or 0) > 0 then
      warn(YELLOW, "На почте: " .. plan.mailTotal .. " шт. - забери письма")
    end
    if ctx ~= "other" and ctx ~= "mail" then
      local design = d and d.designRecipe
      if not design and plan.part and plan.part.recipe.design
          and not P.KnowsRecipe(prof, plan.part.spell) then
        design = plan.part.recipe
      end
      if design and design.designVendor then warn(YELLOW, design.designVendor) end
    end
    if d and (d.space or d.mailFull or (VP.Mail and VP.Mail.bagsFull)) then
      if not (VP.Bags and VP.Bags.full) then
        warn(YELLOW, (d.space and d.instruction) or VP.Sell.FullBagsText(plan))
      end
    end
  end
  for i = 1, 5 do put(detail[i]) end

  -- 6. Gold / spent
  begin("money")
  local gold, spent, estimate, enough
  for _, l in ipairs(T.MoneyLines(plan)) do
    local p = plain(l)
    if p:find("Золото:", 1, true) == 1 then gold = l
    elseif p:find("Потрачено на прокачку:", 1, true) == 1 then spent = l
    elseif p:find("Ещё нужно", 1, true) == 1 then estimate = l
    else enough = l end
  end
  put(gold); put(spent); put(estimate); put(enough)
  if VP.Spend then
    local t = VP.Spend.Totals()
    put("Потрачено на покупки: " .. VP.MoneyFull(t.purchases) .. " | Потрачено на обучение: " .. VP.MoneyFull(t.training))
    put("Получено от продаж: " .. VP.MoneyFull(t.sales) .. " | Итого на прокачку: " .. VP.MoneyFull(t.net))
  else put(nil); put(nil) end

  -- 7. Next actions
  begin("next")
  if plan and plan.next then
    put(col(GREY, "Дальше (" .. plan.next.step.from .. "-" .. plan.next.step.to .. "): " .. recipesText(plan.next)))
  elseif plan and plan.current then
    put(col(GREY, "Дальше: это последний шаг до " .. plan.prof.target))
  else put(nil) end
  local nxt = d and d.nextActions
  if nxt and #nxt > 0 then
    local parts = {}
    for i, s in ipairs(nxt) do parts[#parts + 1] = i .. ") " .. s end
    put(col(HEAD, "Дальше: ") .. col(YELLOW, table.concat(parts, "  ")), 2)
  else put(nil, 2) end

  -- Sell destinations: always present
  begin("sell")
  if plan and VP.Sell and VP.Sell.Surplus then
    local ah, vendor = VP.Sell.Surplus(plan)
    local parts = {}
    local function collect(list, dest)
      local seen = {}
      for _, st in ipairs(list) do
        if not seen[st.id] and st.where ~= "keep" then
          seen[st.id] = true
          local n = 0
          for _, o in ipairs(list) do if o.id == st.id and o.where ~= "keep" then n = n + (o.sell or o.count or 0) end end
          parts[#parts + 1] = st.name .. " x" .. n .. " - " .. dest
        end
      end
    end
    collect(ah, "аукцион")
    collect(vendor, "торговец")
    if #parts == 0 then
      put(col(HEAD, "Продать: ") .. col(GREY, "нечего"), 2)
    else
      put(col(HEAD, "Продать: ") .. col(YELLOW, table.concat(parts, "; ")), 2)
    end
  else
    put(col(HEAD, "Продать: ") .. col(GREY, "нечего"), 2)
  end

  -- 8. Warnings
  begin("warnings")
  local warningSlots = 3
  if #warnings == 0 then
    put(col("|cff777777", "Предупреждения: -"), warningSlots)
  else
    for i = 1, warningSlots do
      if i == warningSlots and #warnings > warningSlots then
        local tail = " ... (ещё " .. (#warnings - warningSlots + 1) .. ", ПКМ по кнопке)"
        local room = math.max(20, width - measure(tail))
        local first = T.Wrap(warnings[i], 1, room, measure)[1] or ""
        put(first .. col(GREY, tail))
      else
        put(warnings[i])
      end
    end
  end
  put(col(GREY, "ПКМ: окно. Перетащить: переместить."))
  return lines
end
end

-- Rendering -----------------------------------------------------------------

local TIP_WIDTH = 600
local TIP_PAD = 10
local TIP_MARGIN = 4

local function num(v, fallback)
  if type(v) == "number" then return v end
  return fallback
end

local function clamp(v, lo, hi)
  if hi < lo then return lo end
  return math.max(lo, math.min(v, hi))
end

local function createTooltip()
  if UI.launcherTooltip then return UI.launcherTooltip end
  -- A dedicated frame keeps a fixed width; GameTooltip sizes itself to its content.
  local f = CreateFrame("Frame", "VibeAIToolsLauncherTooltip", UIParent)
  f:SetFrameStrata("TOOLTIP")
  f:EnableMouse(false)
  f:SetClampedToScreen(true)
  f:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0.05, 0.05, 0.1, 0.95)
  f:SetWidth(TIP_WIDTH)
  f.fontStrings = {}
  f.lines = {}
  f:Hide()
  UI.launcherTooltip = f
  return f
end

local function visible(btn)
  if not btn or not btn.hovered or not btn:IsShown() then return false end
  return UI.launcherTooltip ~= nil and UI.launcherTooltip:IsShown()
end

local updater

local function stopUpdater()
  if updater then updater:Hide() end
end

function UI.HideLauncherTooltip()
  if UI.launcherTooltip then UI.launcherTooltip:Hide() end
  local btn = UI.button
  if btn then
    if GameTooltip.IsOwned and GameTooltip:IsOwned(btn) then GameTooltip:Hide() end
    btn.hovered = false
  end
  stopUpdater()
end

local function screenSize()
  local w = num(UIParent:GetWidth(), 0)
  local h = num(UIParent:GetHeight(), 0)
  if w <= 0 then w = 1024 end
  if h <= 0 then h = 768 end
  return w, h
end

local function positionTooltip(f, btn)
  local sw, sh = screenSize()
  local bs = num(btn:GetEffectiveScale(), 1)
  local us = num(UIParent:GetEffectiveScale(), 1)
  if us <= 0 then us = 1 end
  local ratio = bs / us
  local cx, cy = btn:GetCenter()
  local hasCenter = type(cx) == "number" and type(cy) == "number"
  if hasCenter then
    cx, cy = cx * ratio, cy * ratio
  else
    cx, cy = sw - 20, 40
    local saved = VP.InitDB().button
    if type(saved) == "table" and type(saved.point) == "string" and saved.point:find("LEFT", 1, true) then
      cx = 20
    end
  end
  local bw = num(btn:GetWidth(), 32) * ratio
  local bh = num(btn:GetHeight(), 32) * ratio

  -- If the content is taller than the screen, scale the whole tooltip to fit.
  local contentH = f.contentHeight or 30
  local scale = 1
  if contentH > sh - 2 * TIP_MARGIN then
    scale = (sh - 2 * TIP_MARGIN) / contentH
  end
  if f.tipScale ~= scale then
    f:SetScale(scale)
    f.tipScale = scale
  end

  local w = (f.tipWidth or TIP_WIDTH) * scale
  local h = contentH * scale
  local leftSide = cx < sw / 2
  local x
  if leftSide then
    x = cx + bw / 2 + 6
  else
    x = cx - bw / 2 - 6 - w
  end
  local y
  -- Grow upward near the bottom of the screen and downward near the top.
  if cy < sh / 2 then
    y = cy - bh / 2
  else
    y = cy + bh / 2 - h
  end
  x = clamp(x, TIP_MARGIN, sw - w - TIP_MARGIN)
  y = clamp(y, TIP_MARGIN, sh - h - TIP_MARGIN)

  local pos = f.position
  if not pos or pos.x ~= x or pos.y ~= y or pos.scale ~= scale or pos.leftSide ~= leftSide then
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    f.position = { x = x, y = y, scale = scale, leftSide = leftSide }
  end
  f.side = leftSide and "RIGHT" or "LEFT"
end

function UI.RenderLauncherTooltip(initial)
  local btn = UI.button
  if not btn or not (VP.IsActive() or VP.IsPassive()) then return end
  local f = createTooltip()
  local sw = screenSize()
  local width = math.min(TIP_WIDTH, math.max(100, sw - 2 * TIP_MARGIN))
  local seq = VP.refreshSeq or 0
  local wait = UI.WaitState and UI.WaitState(VP.decision)
  -- 0.13.2: O(1) fast path when the cached tooltip already matches current decision/plan/width.
  if f.renderedSeq == seq and f.renderedDecision == VP.decision and f.renderedPlan == VP.plan
      and f.tipWidth == width and f.fullText ~= nil and not wait then
    positionTooltip(f, btn)
    if GameTooltip:IsShown() and GameTooltip.IsOwned and GameTooltip:IsOwned(btn) then
      GameTooltip:Hide()
    end
    f:Show()
    return
  end
  local inner = width - 2 * TIP_PAD
  if not f.measureFont then
    f.measureFont = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.measureFont:SetWidth(0)
    f.measureFont:Hide()
  end
  local cache = {}
  local function measure(text)
    if cache[text] then return cache[text] end
    local m = f.measureFont
    m:SetText(text)
    local w = m:GetStringWidth()
    if type(w) ~= "number" or w <= 0 then w = T.EstimateWidth(text) end
    cache[text] = w
    return w
  end

  local lines = T.BuildStable(VP.decision, VP.plan, inner, measure)
  local key = T.StepKey(VP.plan)
  -- Never shrink between recent states: a different step can only enlarge the tooltip.
  local count = math.max(#lines, f.stableCount or 0)
  if not initial and f.stableKey == key and f.stableCount then
    count = f.stableCount
  end
  local signature = key .. "\n" .. count .. "\n" .. table.concat(lines, "\n")

  f.renderedSeq = seq
  f.renderedDecision = VP.decision
  f.renderedPlan = VP.plan
  if signature ~= btn.tooltipSignature or f.tipWidth ~= width or f.fullText == nil then
    btn.tooltipSignature = signature
    f.tipWidth = width
    f:SetWidth(width)
    f.stableKey = key
    f.stableCount = count
    f.sections = lines.sections
    f.lines = {}
    for i = 1, count do
      local fs = f.fontStrings[i]
      if not fs then
        fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        f.fontStrings[i] = fs
      end
      if not f.lineHeight then
        local size
        if fs.GetFont then
          local _, fontSize = fs:GetFont()
          size = tonumber(fontSize)
        end
        f.lineHeight = math.max(14, math.ceil((size or 10) + 3))
      end
      local text = VP.Clean(lines[i] or " ")
      fs:SetWidth(inner)
      fs:SetText(text)
      fs:SetTextColor(1, 1, 1)
      f.lines[i] = text
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", f, "TOPLEFT", TIP_PAD, -(TIP_PAD + (i - 1) * f.lineHeight))
      fs:Show()
    end
    for i = count + 1, #f.fontStrings do
      f.fontStrings[i]:Hide()
    end
    f.contentHeight = TIP_PAD * 2 + count * f.lineHeight - 2
    f:SetHeight(f.contentHeight)
    f.fullText = table.concat(f.lines, "\n")
  end
  positionTooltip(f, btn)
  if GameTooltip:IsShown() and GameTooltip.IsOwned and GameTooltip:IsOwned(btn) then
    GameTooltip:Hide()
  end
  f:Show()
end

function UI.ShowLauncherTooltip()
  if not (VP.IsActive() or VP.IsPassive()) then return end
  local btn = UI.button
  if not btn then return end
  if VP.IsPassive() and not VP.IsActive() then
    btn.hovered = true
    if updater then updater:Hide() end
    UI.RenderLauncherTooltip(true)
    return
  end
  if not updater then
    updater = CreateFrame("Frame", "VibeAIToolsTooltipUpdater")
    updater.elapsed = 0
    updater:SetScript("OnUpdate", function(self, elapsed)
      local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
      if not VP.IsActive() or not visible(UI.button) then
        self:Hide()
        if UI.button and not VP.IsActive() then UI.HideLauncherTooltip() end
        return
      end
      -- 0.13.2: only tick while a wait countdown is active; never call VP.Refresh() on hover timer.
      if not (UI.WaitState and UI.WaitState(VP.decision)) then
        self:Hide()
        return
      end
      self.elapsed = self.elapsed + (elapsed or 0)
      if self.elapsed < 0.5 then return end
      self.elapsed = 0
      local ok, err = pcall(UI.RenderLauncherTooltip, false)
      if not ok then
        self:Hide()
        VP.Print("|cffff4040Ошибка обновления подсказки:|r " .. tostring(err))
      end
      if t0 and VP.Debug and VP.Debug.NoteSlow then
        VP.Debug.NoteSlow("Tooltip.OnUpdate", VP.Debug.NowMs() - t0)
      end
    end)
  end
  btn.hovered = true
  updater.elapsed = 0
  UI.RenderLauncherTooltip(true)
  if UI.WaitState and UI.WaitState(VP.decision) then
    updater:Show()
  else
    updater:Hide()
  end
end

function UI.RefreshLauncherTooltip()
  if visible(UI.button) then
    UI.RenderLauncherTooltip(false)
    if updater then
      if UI.WaitState and UI.WaitState(VP.decision) then updater:Show() else updater:Hide() end
    end
  end
end
