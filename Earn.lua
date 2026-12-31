-- VibeProf - Earn
-- Earning mode: buy raw gems, cut them, post the cuts, sell enchanting materials.
-- Every action happens only inside a hardware click, like the leveling mode.

local VP = _G.VibeProf
local E = {}
VP.Earn = E

E.MIN_PROFIT = 50000     -- 5 gold per craft
E.MIN_MARGIN = 0.10      -- and 10% of the reagent cost
E.DEFAULT_LIMIT = 3      -- crafts per cut
E.TOP = 3                -- crafts planned at once

-- Enchanting reagents (dusts, essences, shards, crystals). Names checked on ru.wowhead WotLK.
E.Enchanting = {
  [10940] = "Странная пыль", [10938] = "Простая Магическая субстанция", [10939] = "Большая магическая субстанция",
  [10978] = "Малый мерцающий осколок", [11084] = "Большой мерцающий осколок",
  [10998] = "Простая Астральная субстанция", [11082] = "Большая Астральная субстанция", [11083] = "Пыль духа",
  [11134] = "Простая таинственная субстанция", [11135] = "Великая таинственная субстанция", [11137] = "Пыль провидения",
  [11138] = "Малый светящийся осколок", [11139] = "Большой светящийся осколок",
  [11174] = "Простая субстанция Хаоса", [11175] = "Великая субстанция Пустоты", [11176] = "Сонная пыль",
  [11177] = "Малый светозарный осколок", [11178] = "Большой светозарный осколок",
  [14343] = "Малый сверкающий осколок", [14344] = "Большой сверкающий осколок",
  [16202] = "Простая вечная субстанция", [16203] = "Великая вечная субстанция", [16204] = "Пыль иллюзий",
  [20725] = "Кристалл-источник",
  [22445] = "Чародейская пыль", [22447] = "Простая планарная субстанция", [22446] = "Великая планарная субстанция",
  [22448] = "Малый радужный осколок", [22449] = "Большой радужный осколок", [22450] = "Кристалл Бездны",
  [34053] = "Маленький осколок грез", [34052] = "Осколок грез",
  [34056] = "Малая космическая субстанция", [34055] = "Великая космическая субстанция",
  [34054] = "Абсолютная пыль", [34057] = "Кристалл пропасти",
}

local function db() return VP.InitDB() end

function E.On()
  return db().workMode == "earn"
end

function E.Limit()
  local n = tonumber(db().earnLimit)
  if not n or n < 1 then return E.DEFAULT_LIMIT end
  return math.min(20, math.floor(n))
end

function E.Stats()
  local d = db()
  if type(d.earnStats) ~= "table" then d.earnStats = { spent = 0, earned = 0 } end
  return d.earnStats
end

local function vendorPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end

-- Item name for Auctionator lookup: client name, otherwise our data.
function E.ItemName(prof, id)
  local name = VP.Safe(GetItemInfo, id)
  if type(name) == "string" and name ~= "" then return name end
  if E.Enchanting[id] then return E.Enchanting[id] end
  if VP.EarnGemNames and VP.EarnGemNames[id] then return VP.EarnGemNames[id] end
  for _, c in ipairs(VP.EarnCuts or {}) do
    if c.item == id then return c.name end
  end
  return VP.Planner.ItemName(prof, id)
end

local function priceByName(name)
  local pdb = _G.AUCTIONATOR_PRICE_DATABASE
  if type(pdb) ~= "table" then return nil end
  local realm = VP.Safe(GetRealmName) or ""
  local faction = VP.Safe(UnitFactionGroup, "player") or ""
  for _, k in ipairs({ realm .. "_" .. faction, realm }) do
    local t = pdb[k]
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  for _, t in pairs(pdb) do
    if type(t) == "table" and type(t[name]) == "number" and t[name] > 0 then return t[name] end
  end
  return nil
end

local function median(values)
  if #values == 0 then return nil end
  table.sort(values)
  local n = #values
  if n % 2 == 1 then return values[(n + 1) / 2] end
  return (values[n / 2] + values[n / 2 + 1]) / 2
end

local function historyByName(name)
  local hdb = _G.AUCTIONATOR_MEAN_PRICE_DATABASE
  if type(hdb) ~= "table" then return nil end
  local realm = VP.Safe(GetRealmName) or ""
  local faction = VP.Safe(UnitFactionGroup, "player") or ""
  local samples
  for _, k in ipairs({ realm .. "_" .. faction, realm }) do
    local t = hdb[k]
    if type(t) == "table" and type(t[name]) == "table" then samples = t[name]; break end
  end
  if not samples then
    for _, t in pairs(hdb) do
      if type(t) == "table" and type(t[name]) == "table" then samples = t[name]; break end
    end
  end
  if not samples then return nil end
  local values = {}
  for _, v in ipairs(samples) do
    v = tonumber(v)
    if v and v > 0 then values[#values + 1] = v end
  end
  return median(values)
end

-- Market reference per unit: Auctionator median of recent scans, else current Auctionator price.
function E.Reference(prof, id)
  local name = E.ItemName(prof, id)
  local hist, cur = historyByName(name), priceByName(name)
  -- Conservative market value: the lower of the median and the latest Auctionator price.
  -- Old expensive samples must not make a cut look profitable.
  if hist and cur then return math.min(hist, cur) end
  return hist or cur
end

-- Conservative buy price of a reagent: the higher of the median and the latest price.
function E.BuyPrice(prof, id)
  local name = E.ItemName(prof, id)
  local hist, cur = historyByName(name), priceByName(name)
  if hist and cur then return math.max(hist, cur) end
  return hist or cur
end

-- Expected posting price per unit with the 0.7.1 "быстро продать" logic, without a live scan:
-- 95% of the reference. Returns nil when no price is known.
function E.SellUnit(prof, id)
  local ref = E.Reference(prof, id)
  if not ref then return nil end
  local unit = math.floor(ref * (VP.Auction.SELL_UNDERCUT or 0.95))
  local floor = VP.Auction.SellFloor(id, vendorPrice(id), 1)
  if unit < floor then unit = floor end
  return unit
end

-- Net money from selling one item on the auction: price * 0.95 - 24h deposit.
function E.NetSale(id, unit)
  if not unit then return nil end
  return unit * VP.Sell.AH_CUT - VP.Sell.Deposit(id, 1, vendorPrice(id))
end

local function count(t, id) return tonumber(t and t[id]) or 0 end

-- Profit of one craft. owned = raw gems available for free (bags + bank + mail).
-- Returns profit, cost, info.
function E.CraftProfit(prof, cut, ownedGems, bagsGems)
  local sell = E.SellUnit(prof, cut.item)
  if not sell then return nil end
  local net = E.NetSale(cut.item, sell)
  local owned = (ownedGems or 0) > 0
  local gemPrice = E.BuyPrice(prof, cut.gem)
  local cost
  if owned then
    cost = 0
  elseif gemPrice then
    cost = gemPrice
  else
    return nil
  end
  local profit = net - cost
  -- Owned raw gem: cutting must beat selling the raw gem itself.
  if owned and gemPrice then
    local rawNet = E.NetSale(cut.gem, E.SellUnit(prof, cut.gem)) or (vendorPrice(cut.gem))
    if net <= rawNet then profit = net - rawNet end
  end
  return profit, cost, { sell = sell, net = net, gemPrice = gemPrice, owned = owned }
end

function E.Profitable(profit, cost)
  if not profit then return false end
  if profit < E.MIN_PROFIT then return false end
  if cost and cost > 0 and profit < cost * E.MIN_MARGIN then return false end
  return true
end

-- Known recipes: spell known, cached from the profession window, or listed by VibeExport.
function E.Knows(prof, spell)
  if VP.Planner.KnowsRecipe(prof, spell) == true then return true end
  local d = db()
  if d.recipesUnknown and d.recipesUnknown[prof.key] and d.recipesUnknown[prof.key][spell] then return false end
  return false
end

-- Own active auctions per item, from the "Аукционы" tab if the client has it loaded.
E.posted = {}
function E.ScanOwnAuctions()
  if not GetNumAuctionItems or not GetAuctionItemInfo then return end
  local n = tonumber((VP.Safe(GetNumAuctionItems, "owner"))) or 0
  if n <= 0 then return end
  local posted = {}
  for i = 1, n do
    local name, _, count, _, _, _, _, _, _, _, _, _, _, _, _, _, _, sold = VP.Safe(GetAuctionItemInfo, "owner", i)
    local link = VP.Safe(GetAuctionItemLink, "owner", i)
    local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
    if id and not (sold and sold == 1) then posted[id] = (posted[id] or 0) + (tonumber(count) or 0) end
  end
  E.posted = posted
  E.postedAt = time and time() or 0
end

function E.RequestOwnAuctions()
  if not VP.Auction.IsOpen() then return end
  if GetOwnerAuctionItems then VP.Safe(GetOwnerAuctionItems) end
  E.ScanOwnAuctions()
end

-- Build the earning plan.
function E.Plan(plan)
  local prof = plan.prof
  local bags, bank, total, mail = plan.bags or {}, plan.bank or {}, plan.owned or {}, plan.mail or {}
  local skill = plan.skill or 0
  local limit = E.Limit()
  local known, designs = {}, {}
  for _, cut in ipairs(VP.EarnCuts or {}) do
    local have = count(total, cut.gem)
    local profit, cost, info = E.CraftProfit(prof, cut, have)
    local row = { cut = cut, profit = profit, cost = cost, info = info, gems = have }
    if E.Knows(prof, cut.spell) then
      if profit and E.Profitable(profit, cost) and skill >= cut.req then
        local posted = E.posted[cut.item] or 0
        local inBags = count(bags, cut.item)
        local room = limit - posted - inBags
        row.posted = posted
        row.qty = math.max(0, math.min(room, limit))
        -- Buying is limited by nothing else; owned gems limit crafts from stock.
        known[#known + 1] = row
      end
    elseif profit and E.Profitable(profit, cost) then
      designs[#designs + 1] = row
    end
  end
  local function byProfit(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.cut.spell < b.cut.spell
  end
  table.sort(known, byProfit)
  table.sort(designs, byProfit)
  -- Planned crafts: top few with quantity left.
  local planned = {}
  for _, row in ipairs(known) do
    if #planned >= E.TOP then break end
    if row.qty > 0 then planned[#planned + 1] = row end
  end
  return { known = known, planned = planned, designs = designs, limit = limit }
end

-- Enchanting materials in bags.
function E.EnchantingStacks()
  local out = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and E.Enchanting[id] then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        out[#out + 1] = { id = id, bag = bag, slot = slot, count = tonumber(count) or 1, sell = tonumber(count) or 1,
          partial = false, locked = (locked and locked ~= 0) and true or false, enchanting = true,
          name = E.Enchanting[id] }
      end
    end
  end
  return out
end

-- Crafted cuts in bags that belong to earning.
function E.CutStacks(prof)
  local cuts = {}
  for _, c in ipairs(VP.EarnCuts or {}) do cuts[c.item] = c end
  local out = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and cuts[id] then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        out[#out + 1] = { id = id, bag = bag, slot = slot, count = tonumber(count) or 1, sell = tonumber(count) or 1,
          partial = false, locked = (locked and locked ~= 0) and true or false, earnCut = true,
          name = cuts[id].name, vendor = vendorPrice(id) }
      end
    end
  end
  return out
end

function E.IsEarnSale(id)
  if not E.On() then return false end
  if E.Enchanting[id] then return true end
  for _, c in ipairs(VP.EarnCuts or {}) do if c.item == id then return true end end
  return false
end

-- Reagents still needed for planned crafts.
function E.Need(prof, itemID)
  local plan = VP.plan
  if not plan then return 0 end
  local ep = E.Plan(plan)
  local need = 0
  for _, row in ipairs(ep.planned) do
    if row.cut.gem == itemID then
      local have = count(plan.bags, itemID) + count(plan.mail, itemID)
      need = math.max(need, row.qty - have)
    end
  end
  return math.max(0, need)
end

local function findTradeIndex(spell)
  local n = tonumber((VP.Safe(GetNumTradeSkills))) or 0
  for i = 1, n do
    local _, kind = VP.Safe(GetTradeSkillInfo, i)
    if kind ~= "header" then
      local link = VP.Safe(GetTradeSkillRecipeLink, i)
      local s = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
      if s == spell then
        local _, _, available = VP.Safe(GetTradeSkillInfo, i)
        return i, tonumber(available) or 0
      end
    end
  end
  return nil
end

-- Craft one planned cut. Called from the click handler.
function E.Craft(plan, row)
  local prof = plan.prof
  if not VP.Craft.TradeSkillOpen(prof) then return "Открой окно ювелирного дела" end
  local i, available = findTradeIndex(row.cut.spell)
  if not i then return "Открой раздел или сбрось фильтры в окне ювелирного дела: там скрыт рецепт " .. row.cut.name end
  local n = math.min(available, row.qty)
  if n <= 0 then return "Нет материалов для " .. row.cut.name end
  if SelectTradeSkill and VP.Safe(GetTradeSkillSelectionIndex) ~= i then pcall(SelectTradeSkill, i) end
  DoTradeSkill(i, n)
  VP.UI.craftBusyUntil = (GetTime and GetTime() or 0) + math.max(4, n * 4)
  VP.UI.craftBusyName = row.cut.name .. " x" .. n
  return "Делаю " .. row.cut.name .. " x" .. n .. "."
end

local function designWhere(cut)
  if cut.source == "trainer" then
    return "у тренера ювелиров"
  elseif cut.source == "token" then
    local who = cut.req >= 450 and "Тимоти Джонс (Даларан) или Инессера (Шаттрат)" or "Тиффани Картье (Даларан)"
    return who .. ", " .. tostring(cut.tokens or "?") .. " " .. VP.Plural(cut.tokens or 0, "Даларанский знак ювелира", "Даларанских знака ювелира", "Даларанских знаков ювелира")
  elseif cut.source == "vendor" then
    return "у торговца эскизами (репутация)"
  end
  return "добыча с существ, персональный при поднятии"
end
E.DesignWhere = designWhere

-- Decision for the earning mode.
function E.Decide(plan)
  local prof = plan.prof
  local A = VP.Auction
  local ep = E.Plan(plan)
  plan.earn = ep
  local M = VP.Mail

  if M and M.IsOpen and M.IsOpen() then
    return nil -- existing mail decision handles the mailbox
  end

  -- Cuts and enchanting materials to sell.
  local sales = {}
  for _, s in ipairs(E.CutStacks(prof)) do sales[#sales + 1] = s end
  for _, s in ipairs(E.EnchantingStacks()) do
    local unit = E.SellUnit(prof, s.id)
    local floor = A.SellFloor(s.id, vendorPrice(s.id), s.count)
    s.vendor = vendorPrice(s.id)
    if unit and not (floor > (E.Reference(prof, s.id) or 0) and vendorPrice(s.id) > 0) then
      sales[#sales + 1] = s
    else
      s.toVendor = true
    end
  end
  plan.earnSales = sales

  -- Bought reagents waiting in the mailbox.
  local mailWaiting = {}
  for _, row in ipairs(ep.planned) do
    local m = count(plan.mail, row.cut.gem)
    if m > 0 and count(plan.bags, row.cut.gem) < row.qty then
      mailWaiting[#mailWaiting + 1] = E.ItemName(prof, row.cut.gem) .. " x" .. m
    end
  end

  local ahOpen = A.IsOpen()
  if ahOpen then
    if A.CheckPosting and A.CheckPosting() then
      return { click = "wait", waitPost = true, earn = true, label = "Выставляю лот", todo = "Выставляю лот." }
    end
    -- 1. Post sales first.
    for _, s in ipairs(sales) do
      if not s.locked then
        local scan = A.sell
        if scan and scan.id == s.id and scan.scanned and A.SellScanFresh and not A.SellScanFresh(scan) then
          scan = nil
          A.sell = nil
        end
        if (not scan or scan.id ~= s.id) and A.CachedSellScan(s.id) then
          local c = A.CachedSellScan(s.id)
          scan = { id = s.id, scanned = true, lowestUnit = c.lowestUnit, scannedAt = c.at }
        end
        if scan and scan.id == s.id and (scan.waiting or scan.queued) then
          A.sell = scan
          return { click = "wait", waitSell = true, earn = true, label = "Ищу цену продажи: " .. tostring(s.name), todo = "Ищу цену продажи." }
        end
        if scan and scan.id == s.id and scan.scanned then
          A.sell = scan
          local unit, reason = A.ChooseSellUnit(prof, s)
          local text = "ЛКМ: выставить " .. s.name .. " x" .. s.count .. " за " .. VP.Money(unit * s.count)
            .. " (" .. VP.Money(unit) .. "/шт, " .. tostring(reason) .. ")"
          return { click = "post", sell = s, earn = true, label = text, todo = text }
        end
        local text = "ЛКМ: узнать цену для продажи " .. s.name .. " x" .. s.count
        return { click = "sellscan", sell = s, earn = true, label = text, todo = text }
      end
    end
  end

  -- 2. Craft when reagents are in bags.
  for _, row in ipairs(ep.planned) do
    if row.qty > 0 and count(plan.bags, row.cut.gem) >= 1 then
      local n = math.min(row.qty, count(plan.bags, row.cut.gem))
      if VP.Craft.TradeSkillOpen(prof) then
        local text = "ЛКМ: сделать " .. row.cut.name .. " x" .. n .. " (прибыль ~" .. VP.Money(row.profit) .. " за шт.)"
        return { click = "craft", earn = true, earnRow = row, label = text, todo = text }
      end
      local text = "Открой окно ювелирного дела: сделать " .. row.cut.name .. " x" .. n
      return { click = "window", openJC = true, earn = true, earnRow = row, label = text, todo = text }
    end
  end

  -- 3. Mail with bought reagents.
  if #mailWaiting > 0 then
    local text = "Иди на почту / забери покупки: " .. table.concat(mailWaiting, ", ")
    return { click = "window", earn = true, label = text, todo = text }
  end

  -- 4. Buy raw gems.
  for _, row in ipairs(ep.planned) do
    local have = count(plan.bags, row.cut.gem) + count(plan.mail, row.cut.gem)
    local need = row.qty - have
    if need > 0 and not row.info.owned then
      local gemName = E.ItemName(prof, row.cut.gem)
      if ahOpen then
        if M and M.HasPending and M.HasPending() then
          return { click = "wait", earn = true, label = "Покупка подтверждается", todo = "Покупка подтверждается." }
        end
        local kind = A.NextClickKind(row.cut.gem)
        local text
        if kind == "buy" and A.results and A.results[1] then
          local lot = A.results[1]
          text = "ЛКМ: купить " .. gemName .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
        else
          text = "ЛКМ: найти на аукционе " .. gemName .. " x" .. need .. " для " .. row.cut.name
        end
        return { click = kind == "buy" and "buy" or "search", buy = { id = row.cut.gem, count = need }, earn = true,
          label = text, todo = text }
      end
      local text = "Иди к аукционеру: купить " .. gemName .. " x" .. need .. " для " .. row.cut.name
        .. " (прибыль ~" .. VP.Money(row.profit) .. " за шт.)"
      return { click = "window", earn = true, label = text, todo = text }
    end
  end

  -- Sales waiting outside the AH.
  local saleCount = 0
  for _, s in ipairs(sales) do saleCount = saleCount + s.count end
  if saleCount > 0 then
    local text = "Иди к аукционеру: выставить на продажу " .. saleCount .. " " .. VP.Plural(saleCount, "предмет", "предмета", "предметов")
    if not ahOpen then return { click = "window", earn = true, label = text, todo = text } end
  end
  local vendorCount = 0
  for _, s in ipairs(E.EnchantingStacks()) do vendorCount = vendorCount + 1 end

  local text = "Хватит: прибыльных огранок сейчас нет"
  if #ep.designs > 0 then text = text .. ". Посмотри «Стоит купить эскизы» в подсказке" end
  return { click = "window", earn = true, done = true, label = text, todo = text }
end

-- Tooltip lines for the earning mode.
function E.TooltipLines(plan)
  local prof = plan.prof
  local ep = plan.earn or E.Plan(plan)
  local lines = {}
  lines[#lines + 1] = "|cffffb347Режим: зарабатывание|r"
  if #ep.planned == 0 then
    lines[#lines + 1] = "Прибыльных огранок из известных рецептов сейчас нет"
  else
    lines[#lines + 1] = "Выгодные огранки (прибыль за шт., план):"
    for i, row in ipairs(ep.planned) do
      local src = row.info.owned and "камни свои" or ("камень ~" .. VP.Money(row.cost))
      lines[#lines + 1] = i .. ". " .. row.cut.name .. ": +" .. VP.Money(row.profit) .. ", сделать " .. row.qty
        .. " (продажа ~" .. VP.Money(row.info.sell) .. ", " .. src .. ")"
    end
  end
  local sales = plan.earnSales or {}
  if #sales > 0 then
    local parts = {}
    local totals = {}
    local order = {}
    for _, s in ipairs(sales) do
      if not totals[s.id] then order[#order + 1] = s.id end
      totals[s.id] = (totals[s.id] or 0) + s.count
    end
    for _, id in ipairs(order) do
      local unit = E.SellUnit(prof, id)
      parts[#parts + 1] = E.ItemName(prof, id) .. " x" .. totals[id] .. (unit and (" ~" .. VP.Money(unit) .. "/шт") or "")
    end
    lines[#lines + 1] = "На продажу: " .. table.concat(parts, ", ")
  end
  if #ep.designs > 0 then
    lines[#lines + 1] = "|cffffb347Стоит купить эскизы:|r"
    for i, row in ipairs(ep.designs) do
      if i > 5 then break end
      local c = row.cut
      local dname = c.design and ("Эскиз: " .. c.name:lower()) or c.name
      if c.design then
        local dn = VP.Safe(GetItemInfo, c.design)
        if type(dn) == "string" and dn ~= "" then dname = dn end
      end
      local skillNote = (plan.skill or 0) < c.req and (", нужен навык " .. c.req) or ""
      lines[#lines + 1] = i .. ". " .. dname .. " - " .. designWhere(c) .. skillNote .. ", прибыль ~" .. VP.Money(row.profit) .. " за шт."
    end
  end
  local st = E.Stats()
  lines[#lines + 1] = "В этом режиме: потрачено " .. VP.MoneyFull(st.spent or 0) .. ", получено " .. VP.MoneyFull(st.earned or 0)
  return lines
end

-- Surplus stacks for posting: in earning mode add cuts and enchanting materials.
function E.SaleStacks(plan, ah)
  ah = ah or {}
  local seen = {}
  for _, o in ipairs(ah) do seen[o.bag .. ":" .. o.slot] = true end
  local extra = {}
  for _, s in ipairs(E.CutStacks(plan.prof)) do extra[#extra + 1] = s end
  for _, s in ipairs(E.EnchantingStacks()) do
    local floor = VP.Auction.SellFloor(s.id, vendorPrice(s.id), s.count)
    local ref = E.Reference(plan.prof, s.id)
    if not (ref and floor > ref) then extra[#extra + 1] = s end
  end
  for _, s in ipairs(extra) do
    if not seen[s.bag .. ":" .. s.slot] then
      ah[#ah + 1] = s
      seen[s.bag .. ":" .. s.slot] = true
    end
  end
  return ah
end
