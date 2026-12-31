-- VibeProf - Tooltip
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
    local s = type(link) == "string" and (tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)")))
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

function T.MoneyLines(plan)
  local lines = {}
  local gold = tonumber(VP.Safe(GetMoney)) or 0
  lines[#lines + 1] = "|cffffd100Золото: " .. VP.MoneyFull(gold) .. "|r"
  if VP.Spend then
    local t = VP.Spend.Totals()
    local spent = VP.MoneyFull(t.net)
    if t.net < 0 then spent = "-" .. VP.MoneyFull(-t.net) end
    lines[#lines + 1] = "Потрачено на прокачку: " .. spent
  end
  if plan then
    local total, unknown = purchaseCost(plan, plan.buyTotal)
    local now, nowUnknown = purchaseCost(plan, plan.buyNow)
    lines[#lines + 1] = col(YELLOW, "Ещё нужно (оценка): " .. VP.MoneyFull(total)
      .. " до " .. tostring(plan.prof.target) .. " (текущий шаг: " .. VP.MoneyFull(now) .. ")"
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

function T.Build(d, plan)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  if not plan then
    add(col(YELLOW, UI.Instruction(d, plan)))
    for _, l in ipairs(T.MoneyLines(nil)) do add(l) end
    return lines
  end
  local summary = UI.Instruction(d, plan)
  add(col(UI.HasAction(d) and VP.IsActive() and GREEN or YELLOW, summary))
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
  add(col(HEAD, "VibeProf"))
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
        add(col(YELLOW, "Поднять потолок до " .. math.min(o.needPercent, 1000) .. "%: ПКМ по кнопке -> Опции"))
      elseif same and A.waiting then
        add(col(YELLOW, "Идёт поиск..."))
      else
        add(col(GREY, "Подходящий лот пока не выбран"))
      end
      local cap, ref = A.Cap(prof, buy.id)
      local pct = VP.InitDB().capPercent or 200
      if ref then
        add("Цена Аукционатора: " .. VP.Money(ref) .. "/шт")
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

-- Rendering -----------------------------------------------------------------

local TIP_WIDTH = 500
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
  local f = CreateFrame("Frame", "VibeProfLauncherTooltip", UIParent)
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
  if not btn or not VP.IsActive() then return end
  local f = createTooltip()
  local lines = T.Build(VP.decision, VP.plan)
  local signature = table.concat(lines, "\n")
  local sw = screenSize()
  local width = math.min(TIP_WIDTH, math.max(100, sw - 2 * TIP_MARGIN))

  if initial or signature ~= btn.tooltipSignature or f.tipWidth ~= width then
    btn.tooltipSignature = signature
    f.tipWidth = width
    f:SetWidth(width)
    local inner = width - 2 * TIP_PAD
    local y = TIP_PAD
    f.lines = {}
    for i, l in ipairs(lines) do
      local fs = f.fontStrings[i]
      if not fs then
        fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        f.fontStrings[i] = fs
      end
      local text = VP.Clean(l)
      fs:SetWidth(inner)
      fs:SetText(text)
      fs:SetTextColor(1, 1, 1)
      local h = fs:GetStringHeight()
      if type(h) ~= "number" or h <= 0 then
        local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        local count = #(plain:gsub("[\128-\191]", ""))
        h = math.max(1, math.ceil(count * 6 / inner)) * 12
      end
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", f, "TOPLEFT", TIP_PAD, -y)
      fs:Show()
      y = y + h + 2
      f.lines[i] = text
    end
    for i = #lines + 1, #f.fontStrings do
      f.fontStrings[i]:Hide()
    end
    f.contentHeight = y - 2 + TIP_PAD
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
  if not VP.IsActive() then return end
  local btn = UI.button
  if not btn then return end
  if not updater then
    updater = CreateFrame("Frame", "VibeProfTooltipUpdater")
    updater.elapsed = 0
    updater:SetScript("OnUpdate", function(self, elapsed)
      if not VP.IsActive() or not visible(UI.button) then
        self:Hide()
        if UI.button and not VP.IsActive() then UI.HideLauncherTooltip() end
        return
      end
      self.elapsed = self.elapsed + (elapsed or 0)
      if self.elapsed < 0.5 then return end
      self.elapsed = 0
      local ok, err = pcall(VP.Refresh)
      if not ok then
        self:Hide()
        VP.Print("|cffff4040Ошибка обновления подсказки:|r " .. tostring(err))
      end
    end)
  end
  btn.hovered = true
  updater.elapsed = 0
  UI.RenderLauncherTooltip(true)
  updater:Show()
end

function UI.RefreshLauncherTooltip()
  if visible(UI.button) then UI.RenderLauncherTooltip(false) end
end
