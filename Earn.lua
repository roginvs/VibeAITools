-- VibeProf - Earn
-- Earning mode: buy raw gems, cut them, post the cuts, sell enchanting materials.
-- Every action happens only inside a hardware click, like the leveling mode.

local VP = _G.VibeProf
local E = {}
VP.Earn = E

E.MIN_PROFIT = 50000     -- 5 gold per craft
E.MIN_MARGIN = 0.10      -- and 10% of the reagent cost
E.DEFAULT_LIMIT = 10      -- one product batch per rotation round
E.DEFAULT_MAX = 30        -- 0.13.7: max stock per cut
E.MAX_LIMIT = 50          -- highest value selectable in the options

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

function E.Batch()
  local n = tonumber(db().earnBatch)
  if not n or n < 1 then return E.DEFAULT_LIMIT end
  return math.min(E.MAX_LIMIT, math.floor(n))
end

function E.MaxStock()
  local n = tonumber(db().earnMax)
  if not n or n < 1 then return E.DEFAULT_MAX end
  return math.min(E.MAX_LIMIT, math.floor(n))
end

function E.StrategyOn(id)
  local s = db().earnStrategies
  return not (type(s) == "table" and s[id] == false)
end

function E.On()
  if VP.Modes then return VP.Modes.Current() == "earn" end
  return db().workMode == "earn"
end

function E.Limit()
  return E.Batch()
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
  for _, c in ipairs(E.AllCuts()) do
    if c.item == id then return c.name end
  end
  return VP.Planner.ItemName(prof, id)
end

local function priceByName(name)
  return VP.Prices.ByName(name)
end

local function historyByName(name)
  local samples = VP.Prices.MeanSamples(name)
  if not samples then return nil end
  local values = {}
  for _, v in ipairs(samples) do
    v = tonumber(v)
    if v and v > 0 then values[#values + 1] = v end
  end
  return VP.Prices.Median(values)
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

-- Profit of one craft. Owned raw gems (bags + bank + mail) still cost their market value.
-- Returns profit, cost, info.
function E.CraftProfit(prof, cut, ownedGems, bagsGems)
  local sell = E.SellUnit(prof, cut.item)
  if not sell then return nil end
  local net = E.NetSale(cut.item, sell)
  local owned = (ownedGems or 0) > 0
  local gemPrice = E.BuyPrice(prof, cut.gem)
  if not gemPrice then return nil end
  local cost = gemPrice
  return net - cost, cost, { sell = sell, net = net, gemPrice = gemPrice, owned = owned }
end

function E.OldPriceNote()
  local scanned = tonumber(_G.AUCTIONATOR_LAST_SCAN_TIME)
  if scanned and scanned > 0 and time and time() - scanned > 3 * 86400 then
    local formatDate = _G.date or (os and os.date)
    if formatDate then return " (цены старые: " .. formatDate("%d.%m.%Y", scanned) .. ")" end
  end
  return ""
end

function E.DesignPayback(cut, profit)
  if cut.source ~= "token" or not tonumber(cut.tokens) or cut.tokens <= 0 or not profit or profit <= 0 then return "" end
  local name = VP.Safe(GetItemInfo, 42225)
  local value = type(name) == "string" and name ~= "" and VP.Prices.ByName(name) or nil
  value = value or VP.Prices.ByName("Око дракона")
  if not value then return "" end
  return ", окупится за ~" .. math.ceil(cut.tokens * value / profit) .. " огранок"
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
  if E.VibeExportKnows(prof, spell) then return true end
  return false
end

-- Fallback before the profession window was opened: VibeExport snapshots learned recipes
-- into VibeExportDB.recipes[professionName]. Only positive knowledge is used.
local exportKnowsCache, exportKnowsRef
function E.VibeExportKnows(prof, spell)
  local ext = VibeAIToolsExportDB
  if type(ext) ~= "table" or type(ext.recipes) ~= "table" then return false end
  if exportKnowsRef ~= ext.recipes then
    exportKnowsRef = ext.recipes
    exportKnowsCache = {}
  end
  local pkey = prof and prof.key or "?"
  local set = exportKnowsCache[pkey]
  if not set then
    set = {}
    for name in pairs(prof and prof.skillNames or {}) do
      local entry = ext.recipes[name]
      if type(entry) == "table" and type(entry.recipes) == "table" then
        for _, r in ipairs(entry.recipes) do
          local sid = type(r) == "table" and tonumber(r.spellID) or nil
          if sid then set[sid] = true end
        end
      end
    end
    exportKnowsCache[pkey] = set
  end
  return set[spell] and true or false
end

-- Own active auctions per item, from the "Аукционы" tab if the client has it loaded.
E.posted = {}
function E.ScanOwnAuctions(allowEmpty)
  if not GetNumAuctionItems or not GetAuctionItemInfo then return end
  local n = tonumber((VP.Safe(GetNumAuctionItems, "owner"))) or 0
  if n <= 0 and not allowEmpty then return end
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

E.OWN_REQUEST_THROTTLE = 30
function E.RequestOwnAuctions(force)
  if not VP.Auction.IsOpen() then return end
  local now = GetTime and GetTime() or 0
  local visit = VP.Auction.visit or 0
  if force or E._ownReqVisit ~= visit or not E._ownReqAt or (now - E._ownReqAt) >= E.OWN_REQUEST_THROTTLE or now < E._ownReqAt then
    E._ownReqVisit = visit
    E._ownReqAt = now
    if GetOwnerAuctionItems then VP.Safe(GetOwnerAuctionItems) end
  end
  E.ScanOwnAuctions()
end

-- Build the earning plan.
local wallNow, liq, cutIndex, itemEvents, rawOfCut
-- 0.13.7: adaptive per-cut maximum from liquidity stats of the last 24 hours.
-- Sold out (>= 80% of recently posted lots sold, few left): raise by +50% per step, up to 3x base.
-- Many lots unsold/expired: only replace what sold (active + sold recently), not above base.
-- If several cuts sold out, every cut is raised by one step.
E.ADAPT_HOURS = 24
local function recent(id)
  local r = liq()
  local it = itemEvents(r, id)
  local out = { posted = 0, sold = 0, expired = 0 }
  if not it then return out end
  local cutoff = wallNow() - E.ADAPT_HOURS * 3600
  for _, e in ipairs(it.ev) do
    if (tonumber(e.t) or 0) >= cutoff then
      if e.k == "p" then out.posted = out.posted + (tonumber(e.n) or 0)
      elseif e.k == "s" then out.sold = out.sold + (tonumber(e.n) or 0)
      elseif e.k == "e" then out.expired = out.expired + (tonumber(e.n) or 0) end
    end
  end
  return out
end

local function soldOut(id)
  local c = recent(id)
  if c.posted < 2 then return false end
  local active = E.LiquidityActive(id)
  return c.sold >= 0.8 * c.posted and active <= math.max(1, 0.2 * c.posted)
end

local soldOutCache
local function soldOutCount()
  local now = GetTime and GetTime() or 0
  if soldOutCache and now - soldOutCache.at < 5 and now >= soldOutCache.at then return soldOutCache.n end
  local n = 0
  cutIndex()
  for item in pairs(rawOfCut) do if soldOut(item) then n = n + 1 end end
  soldOutCache = { at = now, n = n }
  return n
end

function E.EffectiveMax(id)
  local base = E.MaxStock()
  if not E.LiquidityOn() then return base, "base" end
  local steps = 0
  local why = "base"
  local so = soldOut(id)
  local many = soldOutCount()
  if so then steps = 1 + math.max(0, many - 1) elseif many >= 2 then steps = 1 end
  if steps > 0 then
    local m = math.min(3, 1 + 0.5 * steps)
    return math.floor(base * m), "raised"
  end
  local c = recent(id)
  local active = E.LiquidityActive(id)
  if (c.posted > 0 or c.expired > 0) and (c.expired > 0 or active > c.sold) and c.sold < 0.8 * math.max(c.posted, 1) then
    return math.min(base, active + c.sold), "slow"
  end
  return base, why
end

-- 0.13.7: estimated sales per day of a cut from liquidity stats (sold over the tracked days).
-- Unknown (no posted lots recorded): modest prior of 1 per day.
E.SALES_PRIOR = 1
function E.SalesPerDay(id)
  if not E.LiquidityOn() then return E.SALES_PRIOR end
  local c = E.LiquidityCounts(id)
  if (c.posted or 0) <= 0 and (c.sold or 0) <= 0 then return E.SALES_PRIOR end
  local days = E.LIQ_DAYS or 14
  return math.max(0.1, (c.sold or 0) / days)
end

function E.Plan(plan)
  local prof = plan.prof
  local inventory=VP.EarnRotation.Inventory(plan)
  plan.owned,plan.mail=inventory.owned,inventory.mail
  local bags, bank, total, mail = plan.bags or {}, plan.bank or {}, plan.owned or {}, plan.mail or {}
  local skill = plan.skill or 0
  local limit = E.Batch()
  local known, designs = {}, {}
  local hasJC = VP.Planner.GetSkill(VP.professions.jc) and true or false
  for _, cut in ipairs(hasJC and E.StrategyOn("cuts") and E.AllCuts() or {}) do
    local have = count(total, cut.gem)
    local profit, cost, info = E.CraftProfit(prof, cut, have)
    local row = { cut = cut, profit = profit, cost = cost, info = info, gems = have }
    if E.Knows(prof, cut.spell) then
      if profit and E.Profitable(profit, cost) and skill >= cut.req then
        local posted = math.max(E.posted[cut.item] or 0, (E.LiquidityActive and E.LiquidityActive(cut.item)) or 0)
        local inBags = count(bags, cut.item)
        local rawHave = count(total, cut.gem)
        -- 0.13.7: stock = our active auctions + cuts in bags + raw gems owned (bags/mail/transit).
        local emax = E.EffectiveMax and E.EffectiveMax(cut.item) or E.MaxStock()
        local stock = posted + inBags + rawHave
        local room = math.max(0, emax - stock)
        row.posted = posted
        row.emax = emax
        row.stock = stock
        row.rawHave = rawHave
        -- buyQty: raw gems to buy now = min(batch, room); craft target row.qty = raw already owned + buyQty.
        row.buyQty = math.min(limit, room)
        row.qty = math.min(limit, rawHave + row.buyQty)
        -- Buying is limited by nothing else; owned gems limit crafts from stock.
        known[#known + 1] = row
      end
    elseif profit and profit > 0 and E.Profitable(profit, cost) then
      designs[#designs + 1] = row
    end
  end
  -- 0.13.7: rank by expected profit per day = profit per gem x sales per day.
  for _, row in ipairs(known) do row.rate = E.SalesPerDay(row.cut.item); row.dayProfit = row.profit * row.rate end
  for _, row in ipairs(designs) do row.rate = E.SalesPerDay(row.cut.item); row.dayProfit = row.profit * row.rate end
  local function byProfit(a, b)
    if a.dayProfit ~= b.dayProfit then return a.dayProfit > b.dayProfit end
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.cut.spell < b.cut.spell
  end
  table.sort(known, byProfit)
  table.sort(designs, byProfit)
  -- Planned crafts: top few with quantity left.
  local planned = {}
  for _, row in ipairs(known) do
    if #planned >= E.TOP then break end
    planned[#planned + 1] = row
  end
  -- 0.12.13: rotate raw gems and prefer cuts that actually sell.
  if E.ApplyLiquidity then planned = E.ApplyLiquidity(known, planned, limit, plan) end
  local candidates = {}
  local ranked={}
  for _,row in ipairs(planned) do ranked[#ranked+1]=row end
  for _,row in ipairs(known) do ranked[#ranked+1]=row end
  for _,row in ipairs(ranked) do
    candidates[#candidates+1] = {item=row.cut.item,name=row.cut.name,group=row.cut.gem,
      materials={{row.cut.gem,1}},profit=row.profit,cost=row.cost,source=row}
  end
  local rotation = VP.EarnRotation.Plan(prof,candidates,plan)
  planned = {}
  for _,r in ipairs(rotation.rows) do
    local row=r.source
    row.emax,row.stock = r.max,r.finished+row.rawHave
    row.buyQty = rotation.buy==r and count(rotation.need,row.cut.gem) or 0
    row.qty = math.min(limit,math.max(0,r.max-r.finished),row.rawHave+row.buyQty)
    planned[#planned+1]=row
  end
  plan.earnRotation = rotation
  return { known = known, planned = planned, designs = designs, limit = limit, rotation=rotation }
end

-- Enchanting materials in bags.
-- Whole stacks only, and only as many as exceed what enchanting still needs:
-- this character's own enchanting route plus other characters' recorded needs.
function E.EnchantingStacks()
  local out = {}
  if not E.StrategyOn("enchmats") then return out end
  local byId = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and E.Enchanting[id] then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        count = tonumber(count) or 1
        byId[id] = byId[id] or { total = 0, stacks = {} }
        byId[id].total = byId[id].total + count
        byId[id].stacks[#byId[id].stacks + 1] = { id = id, bag = bag, slot = slot, count = count, sell = count,
          partial = false, locked = (locked and locked ~= 0) and true or false, enchanting = true,
          name = E.Enchanting[id] }
      end
    end
  end
  for id, g in pairs(byId) do
    local reserved = (VP.Account and VP.Account.ReservedCount) and VP.Account.ReservedCount(id) or 0
    local budget = g.total - reserved
    -- Largest stacks first, so as much surplus as possible is sold in whole stacks.
    table.sort(g.stacks, function(a, b)
      if a.count ~= b.count then return a.count > b.count end
      if a.bag ~= b.bag then return a.bag < b.bag end
      return a.slot < b.slot
    end)
    for _, st in ipairs(g.stacks) do
      if st.count <= budget then
        budget = budget - st.count
        out[#out + 1] = st
      end
    end
  end
  table.sort(out, function(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end)
  return out
end

-- Crafted cuts in bags that belong to earning.
function E.CutStacks(prof)
  local cuts = {}
  for _, c in ipairs(E.AllCuts()) do cuts[c.item] = c end
  if VP.EarnRotation then
    for id,name in pairs(VP.EarnRotation.products) do cuts[id]=cuts[id] or {name=name} end
  end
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
  if VP.EarnRotation and VP.EarnRotation.products[id] then return true end
  for _, c in ipairs(E.AllCuts()) do if c.item == id then return true end end
  return false
end

-- Reagents still needed for planned crafts.
function E.Need(prof, itemID)
  local plan = VP.plan
  if not plan then return 0 end
  -- The server can confirm a lot before the UI refreshes. Rotation must see it
  -- immediately, otherwise an automatic purchase series would keep buying A.
  local current={}
  for k,v in pairs(plan) do current[k]=v end
  local inventory=VP.Planner.InventoryPlan()
  for _,field in ipairs({"bags","bank","owned","mail","transit"}) do current[field]=inventory[field] end
  plan=current
  local ep = E.Plan(plan)
  local need = 0
  for _, row in ipairs(ep.planned) do
    if row.cut.gem == itemID then
      local have = count(plan.bags, itemID) + count(plan.mail, itemID) + count(plan.transit, itemID)
      -- buyQty is already net of stock, bags and confirmed deliveries.
      -- Subtracting have a second time stopped real AH purchases halfway.
      local missing = row.buyQty
      if missing == nil then missing = row.qty - have end
      need = math.max(need, missing)
    end
  end
  if need <= 0 and VP.ScrollEarn and VP.ScrollEarn.Enabled and VP.ScrollEarn.Enabled() then
    local sb = VP.ScrollEarn.Best and VP.ScrollEarn.Best()
    if sb and sb.missing then
      for _, m in ipairs(sb.missing) do
        if m.id == itemID then need = math.max(need, m.count or 0) end
      end
    end
  end
  if need <= 0 and VP.Cook and VP.Cook.Enabled and VP.Cook.Enabled() then
    local cb = VP.Cook.Best and VP.Cook.Best(plan)
    if cb and cb.missing then
      for _, m in ipairs(cb.missing) do
        if m.id == itemID then need = math.max(need, m.count or 0) end
      end
    end
  end
  if need <= 0 and not VP.EarnRotation.Full(plan) and E.StrategyOn("prospect") and VP.Prospect and VP.Prospect.Best then
    local best = VP.Prospect.Best(plan)
    if best and best.row and best.row.ore == itemID then
      local limit = math.max(5, E.Limit() * 5)
      local rem = limit - count(plan.bags, itemID) - count(plan.mail, itemID)
      if rem >= 5 then need = math.floor(rem / 5) * 5 end
    end
  end
  for _, pending in ipairs(VP.InitDB().mailPending or {}) do
    if pending.id == itemID then need = need - (tonumber(pending.count) or 0) end
  end
  return math.max(0, need)
end

local function findTradeIndex(spell)
  local i, _, available = VP.Trade.FindSpell(spell)
  if not i then return nil end
  return i, available or 0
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

-- 0.13.7: a cut of this row is crafted and still unposted in bags (kept items excluded).
local function unpostedCutOf(plan, row)
  return count(plan.bags, row.cut.item) > 0
    and not (VP.SellRules and VP.SellRules.Kept and VP.SellRules.Kept(row.cut.item))
end

-- How many raw gems of this row the current gold can buy (including the deposit
-- for posting the cuts). Unknown price: no reduction.
function E.AffordableCount(prof, row, need)
  local m = GetMoney and tonumber((VP.Safe(GetMoney)))
  if not m then return need end
  local price = E.BuyPrice(prof, row.cut.gem)
  if not price or price <= 0 then return need end
  local dep = 0
  if VP.Sell and VP.Sell.Deposit then dep = tonumber(VP.Sell.Deposit(row.cut.item, 1)) or 0 end
  local each = price + dep
  local can = math.floor(m / each)
  if can >= need then return need end
  if can < 1 then return need end -- funds check explains the missing gold
  return can
end

-- 0.13.23: AH purchase candidate, independent of crafting or travel hints.
function E.AHBuy(plan)
  local prof, A = plan.prof, VP.Auction
  local ep = plan.earn or E.Plan(plan)
  local unfunded
  for _, row in ipairs(ep.planned or {}) do
    local need = row.buyQty or math.max(0, row.qty - count(plan.bags, row.cut.gem) - count(plan.mail, row.cut.gem) - count(plan.transit, row.cut.gem))
    if need > 0 and not unpostedCutOf(plan, row) and not (A.IsUnavailable and A.IsUnavailable(row.cut.gem)) then
      need = E.AffordableCount(prof, row, need)
      if need > 0 then
        if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
          return { click = "wait", earn = true, label = "Покупка подтверждается", todo = "Покупка подтверждается." }
        end
        local name = E.ItemName(prof, row.cut.gem)
        local kind = A.NextClickKind(row.cut.gem)
        local text
        if kind == "buy" and A.results and A.results[1] then
          local lot = A.results[1]
          text = "я куплю " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
        else
          text = "я найду на аукционе " .. name .. " x" .. need .. " для " .. row.cut.name
        end
        local d = { click = kind == "buy" and "buy" or "search", buy = { id = row.cut.gem, count = need },
          earn = true, label = text, todo = text }
        local funds = VP.CheckFunds and VP.CheckFunds(d, plan)
        if not funds then return d end
        unfunded = unfunded or funds
      end
    end
  end
  return nil, unfunded
end

function E.NoBuyReason(plan, d)
  local prof, A = plan.prof, VP.Auction
  if d and (d.noGold or d.depositBlocked) then return "не хватает золота" end
  if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then return "подтверждается предыдущая покупка" end
  local ep = plan.earn
  if not ep or (plan.earnUnderlying == nil and not ep.known) then ep = E.Plan(plan) end
  local reasons, seen = {}, {}
  local function add(s) if not seen[s] then seen[s] = true; reasons[#reasons + 1] = s end end
  local known = ep.known or {}
  if #known == 0 then return "нет прибыльных огранок" end
  local rows = (#(ep.planned or {}) > 0) and ep.planned or known
  for _, row in ipairs(rows) do
    local need = row.buyQty or 0
    if need <= 0 then
      add("достигнут лимит запаса")
    elseif unpostedCutOf(plan, row) then
      add("сначала нужно выставить готовую огранку " .. tostring(row.cut.name))
    elseif A.IsUnavailable and A.IsUnavailable(row.cut.gem) then
      add("на аукционе нет подходящих лотов: " .. tostring(E.ItemName(prof, row.cut.gem)))
    else
      local m = tonumber((VP.Safe(GetMoney)))
      local price = tonumber(E.BuyPrice(prof, row.cut.gem)) or 0
      local dep = VP.Sell and VP.Sell.Deposit and tonumber(VP.Sell.Deposit(row.cut.item, 1)) or 0
      if m and (m <= 0 or (price > 0 and m < price + dep)) then
        add("не хватает золота")
      else
        add("сейчас выбран другой шаг")
      end
    end
  end
  local waiting = false
  for _, t in ipairs({ plan.mail or {}, plan.transit or {} }) do
    for _, n in pairs(t) do if (tonumber(n) or 0) > 0 then waiting = true end end
  end
  if waiting then
    if #reasons == 0 or (#reasons == 1 and reasons[1] == "сейчас выбран другой шаг") then
      return "ожидание или получение покупок с почты"
    end
    add("часть покупок на почте или в пути")
  end
  if d and (d.click == "post" or d.click == "sellscan" or d.waitPost) and #reasons > 0 then
    local clean = {}
    for _, s in ipairs(reasons) do
      if s == "сейчас выбран другой шаг" then s = "сначала выставляю товары на продажу" end
      clean[#clean + 1] = s
    end
    reasons = clean
  end
  local out = {}
  for i = 1, math.min(3, #reasons) do out[#out + 1] = reasons[i] end
  return #out > 0 and table.concat(out, "; ") or "нет прибыльных огранок"
end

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
  if E.On() and E.RawPlan then
    for _, s in ipairs(E.RawPlan(plan).sales) do sales[#sales + 1] = s end
  end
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
  -- 0.11.4: offer only stacks that the post check (Auction.PostOne) will accept.
  -- PostOne validates against Sell.AllAHStacks when sell-first is on, otherwise Earn.SaleStacks.
  do
    local allowed
    if VP.Sell and VP.Sell.SellFirst and VP.Sell.SellFirst() and VP.Sell.AllAHStacks then
      allowed = VP.Sell.AllAHStacks(plan)
    elseif VP.Sell and E.SaleStacks then
      allowed = E.SaleStacks(plan, VP.Sell.Surplus and VP.Sell.Surplus(plan) or {})
    end
    if allowed then
      local ok = {}
      for _, o in ipairs(allowed) do ok[tostring(o.bag) .. ':' .. tostring(o.slot)] = true end
      local kept = {}
      for _, s in ipairs(sales) do
        if ok[tostring(s.bag) .. ':' .. tostring(s.slot)] then kept[#kept + 1] = s end
      end
      sales = kept
    end
  end
  if VP.SellRules and VP.SellRules.Postable then sales = VP.SellRules.Postable(sales) end
  plan.earnSales = sales

  -- Bought reagents waiting in the mailbox.
  local mailWaiting, transitWaiting = {}, {}
  local seenGem = {}
  for _, row in ipairs(ep.planned) do
    local g = row.cut.gem
    if not seenGem[g] then
      seenGem[g] = true
      local m = count(plan.mail, g)
      local t = count(plan.transit, g)
      if m > 0 and count(plan.bags, g) < row.qty then
        mailWaiting[#mailWaiting + 1] = E.ItemName(prof, g) .. " x" .. m
      elseif t > 0 and count(plan.bags, g) < row.qty then
        transitWaiting[#transitWaiting + 1] = E.ItemName(prof, g) .. " x" .. t
      end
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
          local text = "я выставлю " .. s.name .. " x" .. s.count .. " за " .. VP.Money(unit * s.count)
            .. " (" .. VP.Money(unit) .. "/шт, " .. tostring(reason) .. ")"
          return { click = "post", sell = s, earn = true, label = text, todo = text }
        end
        local text = "я узнаю цену для продажи " .. s.name .. " x" .. s.count
        return { click = "sellscan", sell = s, earn = true, label = text, todo = text }
      end
    end
  end

  -- 2. Craft when reagents are in bags.
  local rawCut = E.RawCutDecision and E.RawCutDecision(plan)
  if rawCut then return rawCut end
  local rawHandled = E.RawPlan and E.On() and E.RawPlan(plan).handled or {}
  for _, row in ipairs(ep.planned) do
    if row.qty > 0 and count(plan.bags, row.cut.gem) >= 1 and rawHandled[row.cut.gem] ~= "sell" then
      local n = math.min(row.qty, count(plan.bags, row.cut.gem))
      if VP.Craft.TradeSkillOpen(prof) then
        local text = "я изготовлю " .. row.cut.name .. " x" .. n .. " (прибыль ~" .. VP.Money(row.profit) .. " за шт.)"
        return { click = "craft", earn = true, earnRow = row, label = text, todo = text }
      end
      local text = "Открой окно ювелирного дела: сделать " .. row.cut.name .. " x" .. n
      return { click = "window", openJC = true, earn = true, earnRow = row, label = text, todo = text }
    end
  end

  -- 3. Mail with bought reagents. Buying more comes first while the AH is open
  -- and some planned raw gems are still missing (0.13.7).
  local buyMore = false
  if ahOpen then
    for _, row in ipairs(ep.planned) do
      if (row.buyQty or 0) > 0 and not unpostedCutOf(plan, row) then buyMore = true; break end
    end
  end
  if #mailWaiting > 0 and not buyMore then
    local text = "Открой почтовый ящик — я заберу покупки: " .. table.concat(mailWaiting, ", ")
    return { click = "window", earn = true, label = text, todo = text }
  end

  -- 3b. Bought reagents still on the way / in the mailbox.
  local function mailStep()
    if #mailWaiting > 0 then
      local text = "Открой почтовый ящик — я заберу покупки: " .. table.concat(mailWaiting, ", ")
      return { click = "window", earn = true, label = text, todo = text }
    end
    if #transitWaiting > 0 then
      local text = "Дождись доставки на почту: " .. table.concat(transitWaiting, ", ") .. ", затем открой почтовый ящик: я заберу письма"
      return { click = "window", earn = true, mailItems = 1, label = text, todo = text }
    end
    return nil
  end

  -- 4. Buy raw gems (skip gems already found unavailable during this AH visit,
  -- and never buy raw gems for a cut while unposted cuts of that gem are still in bags).
  local firstUnavail = nil
  for _, row in ipairs(ep.planned) do
    local need = row.buyQty or math.max(0, row.qty - count(plan.bags, row.cut.gem) - count(plan.mail, row.cut.gem) - count(plan.transit, row.cut.gem))
    local unpostedCut = unpostedCutOf(plan, row)
    if need > 0 and not unpostedCut then
      need = E.AffordableCount(prof, row, need)
    end
    if need > 0 and not unpostedCut then
      local gemName = E.ItemName(prof, row.cut.gem)
      if ahOpen then
        if A.IsUnavailable and A.IsUnavailable(row.cut.gem) then
          firstUnavail = firstUnavail or { id = row.cut.gem, count = need, info = A.UnavailableInfo(row.cut.gem) }
        else
          if M and M.HasPending and M.HasPending() then
            return { click = "wait", earn = true, label = "Покупка подтверждается", todo = "Покупка подтверждается." }
          end
          local kind = A.NextClickKind(row.cut.gem)
          local text
          if kind == "buy" and A.results and A.results[1] then
            local lot = A.results[1]
            text = "я куплю " .. gemName .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
          else
            text = "я найду на аукционе " .. gemName .. " x" .. need .. " для " .. row.cut.name
          end
          return { click = kind == "buy" and "buy" or "search", buy = { id = row.cut.gem, count = need }, earn = true,
            label = text, todo = text }
        end
      else
        local text = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. gemName .. " x" .. need .. " для " .. row.cut.name
          .. " (прибыль ~" .. VP.Money(row.profit) .. " за шт.)"
        return { click = "window", earn = true, plannedBuy = { id = row.cut.gem, count = need, product = row.cut.item }, label = text, todo = text }
      end
    end
  end

  local ms = mailStep()
  if ms then return ms end

  -- Sales waiting outside the AH.
  local saleCount = 0
  for _, s in ipairs(sales) do saleCount = saleCount + s.count end
  if saleCount > 0 then
    local text = "Иди к аукционеру и открой аукцион. Я выставлю на продажу " .. saleCount .. " " .. VP.Plural(saleCount, "предмет", "предмета", "предметов")
    if not ahOpen then return { click = "window", earn = true, label = text, todo = text } end
  end
  local vendorStacks = E.VendorStacks(prof)
  if #vendorStacks > 0 then
    local names, total = {}, 0
    for _, s in ipairs(vendorStacks) do
      names[#names + 1] = s.name .. " x" .. s.count
      total = total + s.count * (s.vendor or 0)
    end
    if VP.Sell.IsOpen() then
      local text = "я продам торговцу " .. table.concat(names, ", ") .. " (~" .. VP.Money(total) .. ")"
      return { click = "earnvendor", earn = true, vendorStacks = vendorStacks, label = text, todo = text }
    end
    if not ahOpen then
      local text = "Иди к любому торговцу и открой его окно. Я продам " .. table.concat(names, ", ")
        .. " (на аукционе за них дадут меньше, чем торговец)"
      return { click = "window", earn = true, label = text, todo = text }
    end
  end

  if firstUnavail then
    local u = firstUnavail.info
    local text = (u and u.status) or "На аукционе нет подходящих лотов"
    return { click = "unavailable", earn = true, buy = { id = firstUnavail.id, count = firstUnavail.count }, unavailable = u, label = text, todo = text }
  end
  local text = "Хватит: прибыльных огранок сейчас нет"
  if ep.rotation and #ep.rotation.rows>0 and not ep.rotation.complete and not ep.rotation.buy then
    text="Закупка приостановлена: для следующей партии нет подходящих лотов. Подготовленные материалы можно пустить в крафт."
  end
  if ep.rotation and ep.rotation.complete and #ep.rotation.rows>0 then
    text="Лимит запаса "..E.MaxStock().." обеспечен для товаров ротации. Новые материалы не покупаю."
  end
  if not (VP.Planner.GetSkill(VP.professions.jc)) then
    text = "Хватит: сейчас нечего продать"
  elseif #ep.designs > 0 then text = text .. ". Посмотри «Стоит купить эскизы» в подсказке" end
  return { click = "window", earn = true, done = true, label = text, todo = text }
end

-- Tooltip lines for the earning mode.
function E.TooltipLines(plan)
  local prof = plan.prof
  local ep = plan.earn or E.Plan(plan)
  local lines = {}
  lines[#lines + 1] = "|cffffb347Режим: зарабатывание|r"
  if not VP.Planner.GetSkill(VP.professions.jc) then
    lines[#lines + 1] = "У персонажа нет ювелирного дела: огранка не предлагается"
  elseif #ep.planned == 0 then
    lines[#lines + 1] = "Прибыльных огранок из известных рецептов сейчас нет"
  else
    lines[#lines + 1] = "Выгодные огранки (прибыль за шт., план):"
    for i, row in ipairs(ep.planned) do
      local src = (row.info.owned and "свой камень по цене АХ ~" or "камень ~") .. VP.Money(row.cost)
      lines[#lines + 1] = i .. ". " .. row.cut.name .. ": +" .. VP.Money(row.profit) .. ", сделать " .. row.qty
        .. " (продажа ~" .. VP.Money(row.info.sell) .. ", " .. src .. ")" .. (row.rate and string.format(", ~%.1f продаж/день", row.rate) or "") .. E.OldPriceNote()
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
          .. E.DesignPayback(c, row.profit) .. E.OldPriceNote()
    end
  end
  local dh = E.DesignHint and E.DesignHint(plan)
  if dh then lines[#lines + 1] = "|cffffb347" .. dh .. "|r" end
  local st = E.Stats()
  lines[#lines + 1] = "В этом режиме: потрачено " .. VP.MoneyFull(st.spent or 0) .. ", получено " .. VP.MoneyFull(st.earned or 0)
  local net = (st.earned or 0) - (st.spent or 0)
  lines[#lines + 1] = "Итого: " .. (net < 0 and "-" or "+") .. VP.MoneyFull(math.abs(net))
  return lines
end

-- 0.13.7: in earn mode, collecting mail (bought gems, auction gold) is the main hint
-- unless the auction house is open and still has a buy/post/sale action to do here.
function E.MailFirst(d, plan)
  if not d or not plan then return nil end
  local M = VP.Mail
  if M and M.IsOpen and M.IsOpen() then return nil end
  local c = d.click
  if c == "mail" or c == "wait" or c == "craft" or c == "post" or c == "sellscan" or c == "earnvendor" then return nil end
  local ahOpen = VP.Auction.IsOpen()
  if ahOpen and (c == "buy" or c == "search") then return nil end
  if ahOpen and (c == "sell" or c == "repost" or c == "repostpost") then return nil end
  if ahOpen and plan.earn and plan.earn.planned then
    local A = VP.Auction
    for _, row in ipairs(plan.earn.planned) do
      local need = row.buyQty or 0
      if need > 0 and not unpostedCutOf(plan, row) and E.AffordableCount(plan.prof, row, need) > 0
          and not (A and A.IsUnavailable and A.IsUnavailable(row.cut.gem)) then
        return nil
      end
    end
  end
  if d.daily and d.activeDaily and (c == "dailyaccept" or c == "dailyturnin" or c == "dailycombine") then return nil end
  local prof = plan.prof
  local parts = {}
  local ids = {}
  for id, n in pairs(plan.mail or {}) do if (tonumber(n) or 0) > 0 then ids[#ids + 1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do parts[#parts + 1] = E.ItemName(prof, id) .. " x" .. plan.mail[id] end
  local tids = {}
  for id, n in pairs(plan.transit or {}) do
    if (tonumber(n) or 0) > 0 and (tonumber((plan.mail or {})[id]) or 0) == 0 then tids[#tids + 1] = id end
  end
  table.sort(tids)
  for _, id in ipairs(tids) do parts[#parts + 1] = E.ItemName(prof, id) .. " x" .. plan.transit[id] .. " (покупка, ждём письмо)" end
  local money = M and M.MoneyMail and M.MoneyMail() or 0
  if money > 0 then parts[#parts + 1] = "деньги с аукциона " .. VP.Money(money) end
  if #parts == 0 then return nil end
  local text = "Открой почтовый ящик — я заберу: " .. table.concat(parts, ", ")
  return { click = "window", earn = true, mailFirst = true, mailItems = #parts, label = text, todo = text }
end

-- 0.13.7: compact earn status for the launcher tooltip (reads cached plan only).
local function joinList(parts, maxn)
  if #parts <= maxn then return table.concat(parts, ", ") end
  local t = {}
  for i = 1, maxn do t[i] = parts[i] end
  return table.concat(t, ", ") .. " и ещё " .. (#parts - maxn)
end

function E.StatusLines(plan, d)
  local prof = plan.prof
  local ep = plan.earn or E.Plan(plan)
  local out = {}
  for _,rotation in ipairs({ep.rotation or {}, VP.ScrollEarn and VP.ScrollEarn.rotation or {}, VP.Cook and VP.Cook.rotation or {}}) do
    for _,line in ipairs(VP.EarnRotation.Lines(rotation)) do out[#out+1]=line end
  end
  -- Plan at the auction house.
  local todo = {}
  local sales = plan.earnSales or {}
  local totals, order = {}, {}
  for _, s in ipairs(sales) do
    if not totals[s.id] then order[#order + 1] = s.id end
    totals[s.id] = (totals[s.id] or 0) + (s.sell or s.count or 1)
  end
  for _, id in ipairs(order) do todo[#todo + 1] = "выставить " .. E.ItemName(prof, id) .. " x" .. totals[id] end
  local buys, seen = {}, {}
  for _, row in ipairs(ep.planned or {}) do
    local g = row.cut.gem
    local n = row.buyQty or 0
    if n > 0 and not seen[g] and not unpostedCutOf(plan, row) then
      seen[g] = true
      buys[#buys + 1] = "купить " .. E.ItemName(prof, g) .. " x" .. n .. " (для " .. row.cut.name .. ")"
    end
  end
  for _, b in ipairs(buys) do todo[#todo + 1] = b end
  if d and d.necklaceShop and d.buy then
    todo[#todo + 1] = "купить " .. E.ItemName(prof, d.buy.id) .. " x" .. tostring(d.buy.count)
  end
  out[#out + 1] = "|cffffb347На аукционе:|r " .. (#todo > 0 and joinList(todo, 5) or "ничего не планируется")

  local mx = {}
  for _, row in ipairs(ep.planned or {}) do
    local _, why = E.EffectiveMax(row.cut.item)
    mx[#mx + 1] = row.cut.name .. " " .. tostring(row.emax or E.MaxStock())
      .. (why == "raised" and " (продаётся)" or why == "slow" and " (плохо продаётся)" or "")
      .. ", в наличии " .. tostring(row.stock or 0)
  end
  if #mx > 0 then out[#out + 1] = "|cffffb347Максимум на аукционе (партия " .. E.Batch() .. ", база " .. E.MaxStock() .. "):|r " .. joinList(mx, 3) end

  -- Bought this session.
  local bought = {}
  local A = VP.Auction
  local ids = {}
  for id, n in pairs(A and A.bought or {}) do if (tonumber(n) or 0) > 0 then ids[#ids + 1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do bought[#bought + 1] = E.ItemName(prof, id) .. " x" .. A.bought[id] end
  out[#out + 1] = "|cffffb347Куплено за сессию:|r " .. (#bought > 0 and joinList(bought, 6) or "-")

  -- Waiting in the mailbox.
  local wait = {}
  local mids = {}
  for id, n in pairs(plan.mail or {}) do if (tonumber(n) or 0) > 0 then mids[#mids + 1] = id end end
  table.sort(mids)
  for _, id in ipairs(mids) do wait[#wait + 1] = E.ItemName(prof, id) .. " x" .. plan.mail[id] end
  local tids = {}
  for id, n in pairs(plan.transit or {}) do if (tonumber(n) or 0) > 0 then tids[#tids + 1] = id end end
  table.sort(tids)
  for _, id in ipairs(tids) do wait[#wait + 1] = E.ItemName(prof, id) .. " x" .. plan.transit[id] .. " (в пути)" end
  local money = VP.Mail and VP.Mail.MoneyMail and VP.Mail.MoneyMail() or 0
  if money > 0 then wait[#wait + 1] = "деньги " .. VP.Money(money) end
  out[#out + 1] = "|cffffb347Ждём на почте:|r " .. (#wait > 0 and joinList(wait, 6) or "-")

  -- Received from the mail this session.
  local got = {}
  local M = VP.Mail
  if M and M.sessionGotOrder then
    for _, name in ipairs(M.sessionGotOrder) do got[#got + 1] = name .. " x" .. tostring(M.sessionGot[name]) end
  end
  if M and (M.sessionGotMoney or 0) > 0 then got[#got + 1] = "деньги " .. VP.Money(M.sessionGotMoney) end
  out[#out + 1] = "|cffffb347Получено с почты:|r " .. (#got > 0 and joinList(got, 6) or "-")

  -- Next steps.
  local nxt = {}
  local raw = E.RawPlan and E.On() and E.RawPlan(plan) or nil
  if raw then
    for _, row in ipairs(raw.cuts) do
      nxt[#nxt + 1] = "огранить " .. E.ItemName(prof, row.cut.gem) .. " x" .. row.qty .. " -> " .. row.cut.name
    end
  end
  for _, id in ipairs(order) do nxt[#nxt + 1] = "выставить " .. E.ItemName(prof, id) .. " x" .. totals[id] end
  if #mids > 0 or #tids > 0 or money > 0 then nxt[#nxt + 1] = "забрать почту" end
  if d and d.necklace and not d.necklaceShop then nxt[#nxt + 1] = "сдать задание на ожерелье" end
  if #nxt > 0 then out[#out + 1] = "|cffffb347Дальше:|r " .. joinList(nxt, 4) end
  return out
end

-- Enchanting materials whose auction price is below what the vendor pays.
function E.VendorStacks(prof)
  local out = {}
  for _, s in ipairs(E.EnchantingStacks()) do
    local vendor = vendorPrice(s.id)
    local floor = VP.Auction.SellFloor(s.id, vendor, s.count)
    local ref = E.Reference(prof, s.id)
    if vendor > 0 and ref and floor > ref and not s.locked then
      s.vendor = vendor
      out[#out + 1] = s
    end
  end
  return out
end

function E.SellVendor(stacks)
  if not VP.IsActive() then return "Дождись окончания боя, затем продай материалы торговцу." end
  for _, s in ipairs(stacks or {}) do
    if s.earnFallback then
      local plan = VP.Sell.FreshPlan(VP.plan) or VP.plan
      local ah = plan and VP.Sell.AllAHStacks(plan) or {}
      local found = false
      for _, o in ipairs(ah) do
        if o.id == s.id and o.bag == s.bag and o.slot == s.slot and not o.partial and o.count == s.count then found = true end
      end
      if not found then return "Предмет для продажи изменился. Посмотри новую подсказку." end
    end
  end
  if not VP.Sell.IsOpen() then return "Иди к любому торговцу и открой его окно." end
  local sold, value, n = 0, 0, 0
  for _, s in ipairs(stacks or {}) do
    if n >= (VP.Sell.MAX_PER_CLICK or 10) then break end
    local link = VP.Safe(GetContainerItemLink, s.bag, s.slot)
    local id = VP.Inventory.ItemID(link)
    if id == s.id then
      UseContainerItem(s.bag, s.slot)
      n = n + 1
      sold = sold + s.count
      value = value + s.count * (s.vendor or 0)
    end
  end
  local st = E.Stats()
  st.earned = (st.earned or 0) + value
  VP.Sell.earned = (VP.Sell.earned or 0) + value
  if n == 0 then return "Материалы уже проданы. Нажми ЛКМ ещё раз." end
  return "Продано торговцу: " .. sold .. " шт. примерно за " .. VP.Money(value) .. "."
end

-- Surplus stacks for posting: in earning mode add cuts and enchanting materials.
function E.SaleStacks(plan, ah)
  ah = ah or {}
  local seen = {}
  for _, o in ipairs(ah) do seen[o.bag .. ":" .. o.slot] = true end
  local extra = {}
  for _, s in ipairs(E.CutStacks(plan.prof)) do extra[#extra + 1] = s end
  if E.On() and E.RawPlan then
    for _, s in ipairs(E.RawPlan(plan).sales) do extra[#extra + 1] = s end
  end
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
  if VP.SellRules and VP.SellRules.Filter then ah = VP.SellRules.Filter(ah) end
  return ah
end

-- Pluggable earning strategies ---------------------------------------------
-- A strategy: { id, title, Cuts() -> list of cut rows (same shape as VP.EarnCuts),
--   Candidates(plan) -> optional list of generic candidates:
--   { strategy, spell, name, reagents = {{id, n}}, products = {{id, n, chance}}, cost, profit, source } }
-- Buying, mail, crafting and selling stay shared; a strategy only supplies what to make.
E.Strategies = {}
function E.RegisterStrategy(s)
  for _, x in ipairs(E.Strategies) do if x.id == s.id then return end end
  E.Strategies[#E.Strategies + 1] = s
end

-- All cuts from all strategies (gem cuts today).
local allCutsCache
function E.AllCuts()
  -- 0.12.17: cached; the list is static after load.
  if allCutsCache then return allCutsCache end
  local out = {}
  for _, s in ipairs(E.Strategies) do
    for _, c in ipairs(s.Cuts and s.Cuts() or {}) do out[#out + 1] = c end
  end
  allCutsCache = out
  return out
end

E.RegisterStrategy({ id = "cuts", title = "Огранка камней", Cuts = function() return VP.EarnCuts or {} end })

-- VibeProf 0.12.0: cooking in earning mode.
-- Recipes are learned from the cooking window itself (GetTradeSkillInfo, reagents,
-- created item), so names come from the client. Nothing is hardcoded.
local CK = {}
VP.Cook = CK

CK.skillNames = { ["Кулинария"] = true, ["Cooking"] = true }

function CK.HasCooking()
  local n = VP.Safe(GetNumSkillLines) or 0
  for i = 1, n do
    local sname, isHeader = VP.Safe(GetSkillLineInfo, i)
    if sname and not isHeader and CK.skillNames[sname] then return true end
  end
  return false
end

function CK.Enabled()
  if not CK.HasCooking() then return false end
  return db().earnCooking ~= false
end
function CK.SetEnabled(v) db().earnCooking = v and true or false end

local function windowOpen()
  if not TradeSkillFrame or not TradeSkillFrame:IsShown() then return false end
  if VP.Safe(IsTradeSkillLinked) then return false end
  local line = VP.Safe(GetTradeSkillLine)
  return line ~= nil and CK.skillNames[line] == true
end
CK.WindowOpen = windowOpen

local function idFromLink(link)
  return type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
end

function CK.Scan()
  if not windowOpen() then return end
  local d = db()
  local list = {}
  for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
    local rname, kind = VP.Safe(GetTradeSkillInfo, i)
    if rname and kind ~= "header" and kind ~= "subheader" then
      local item = idFromLink(VP.Safe(GetTradeSkillItemLink, i))
      local madeMin, madeMax = VP.Safe(GetTradeSkillNumMade, i)
      local reagents = {}
      for j = 1, (VP.Safe(GetTradeSkillNumReagents, i) or 0) do
        local rn, _, need = VP.Safe(GetTradeSkillReagentInfo, i, j)
        local rid = idFromLink(VP.Safe(GetTradeSkillReagentItemLink, i, j))
        if rid then reagents[#reagents + 1] = { id = rid, count = tonumber(need) or 1, name = rn } end
      end
      if item and #reagents > 0 then
        list[#list + 1] = { name = rname, item = item, made = math.max(1, tonumber(madeMin) or 1), reagents = reagents }
      end
    end
  end
  if #list > 0 then d.cookRecipes = list end
end
VP.On("TRADE_SKILL_SHOW", function() pcall(CK.Scan) end)
VP.On("TRADE_SKILL_UPDATE", function() pcall(CK.Scan) end)

local function bagCount(id)
  local c = VP.Safe(GetItemCount, id, false)
  return type(c) == "number" and c or 0
end

local function vendorSell(id)
  local _, _, _, _, _, _, _, _, _, _, v = VP.Safe(GetItemInfo, id)
  return tonumber(v) or 0
end

-- Reagent cost: Auctionator price, otherwise vendor price if the item has one
-- (spices and the like are bought from vendors). Unknown price -> recipe skipped.
local function reagentPrice(id)
  local p = VP.Prices.ByID(VP.professions.jc, id)
  if p and p > 0 then return p end
  local v = vendorSell(id)
  if v > 0 then return v * 4 end
  return nil
end

function CK.Best(plan)
  local d = db()
  local candidates={}
  for _, r in ipairs(d.cookRecipes or {}) do
    local sell = E.SellUnit(plan.prof, r.item)
    if sell then
      local net = (E.NetSale(r.item, sell) or 0) * r.made
      local cost, ok, missing = 0, true, {}
      for _, rg in ipairs(r.reagents) do
        local p = reagentPrice(rg.id)
        if not p then ok = false break end
        cost = cost + p * rg.count
        local have = bagCount(rg.id)
        if have < rg.count then missing[#missing + 1] = { id = rg.id, count = rg.count - have, name = rg.name } end
      end
      if ok then
        local profit = net - cost
        if E.Profitable(profit, cost) then
          local materials={}
          for _,rg in ipairs(r.reagents) do materials[#materials+1]={rg.id,rg.count} end
          candidates[#candidates+1]={recipe=r,item=r.item,name=r.name,made=r.made,materials=materials,
            profit=profit,cost=cost}
        end
      end
    end
  end
  table.sort(candidates,function(a,b) if a.profit~=b.profit then return a.profit>b.profit end return a.item<b.item end)
  CK.rotation=VP.EarnRotation.Plan({name="Кулинария"},candidates)
  local rotation=CK.rotation
  local best=(VP.Auction.IsOpen() and rotation.buy) or rotation.ready or rotation.buy
  if best then
    local preparing=(VP.Auction.IsOpen() and rotation.buy) or (not rotation.ready and rotation.buy)
    best.missing=preparing and VP.EarnRotation.Missing(rotation) or {}
    best.count=best.ready
  end
  return best
end

function CK.Craft(best)
  if not windowOpen() then return "Открой окно кулинарии" end
  for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
    local rname = VP.Safe(GetTradeSkillInfo, i)
    if rname == best.recipe.name then
      VP.Safe(DoTradeSkill, i, math.max(1,best.count or 1))
      return "Готовлю: " .. tostring(rname)
    end
  end
  return "Рецепт не найден в окне кулинарии: " .. tostring(best.recipe.name)
end

function CK.Decide(plan)
  if not E.On() or not CK.Enabled() then return nil end
  CK.Scan()
  local d = db()
  if not d.cookRecipes then
    if VP.Debug then VP.Debug.Add("кулинария: рецепты ещё не прочитаны, открой окно кулинарии") end
    return { click = "window", earn = true, done = true, cook = true,
      label = "Открой окно кулинарии один раз: аддон прочитает известные рецепты", todo = "Открой окно кулинарии." }
  end
  local best = CK.Best(plan)
  plan.cookBest = best
  if not best then
    if CK.rotation.complete and #CK.rotation.rows>0 then
      return {click="window",earn=true,cook=true,done=true,label="Кулинария: лимит запаса товаров ротации достигнут. Новые материалы не покупаю."}
    end
    return nil
  end
  local r = best.recipe
  if #best.missing == 0 then
    if not windowOpen() then
      return { click = "window", earn = true, cook = true, label = "Открой окно кулинарии: приготовить " .. r.name, todo = "Открой окно кулинарии." }
    end
    return { click = "cook", earn = true, cookBest = best, label = "я приготовлю " .. r.name .. " x"..(best.count*(r.made or 1)).." (прибыль ~" .. VP.Money(best.profit) .. ")", todo = "Приготовь " .. r.name .. "." }
  end
  local m = best.missing[1]
  local mname = m.name or VP.Safe(GetItemInfo, m.id) or ("item:" .. m.id)
  local A = VP.Auction
  -- Vendor-only reagent: no auction price.
  if not VP.Prices.ByID(plan.prof, m.id) and vendorSell(m.id) > 0 then
    return { click = "window", earn = true, cook = true, label = "Купи вручную у торговца " .. mname .. " x" .. m.count .. " для " .. r.name, todo = "Купи вручную у торговца " .. mname .. "." }
  end
  if A.IsOpen() then
    local kind = A.NextClickKind(m.id)
    if kind == "unavailable" then return nil end
    local text = "я найду на аукционе " .. mname .. " x" .. m.count .. " для " .. r.name
    if kind == "buy" and A.results and A.results[1] then
      local lot = A.results[1]
      text = "я куплю " .. mname .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout) .. " для " .. r.name
    end
    return { click = kind == "buy" and "buy" or "search", buy = { id = m.id, count = m.count }, earn = true, label = text, todo = text }
  end
  return { click = "window", earn = true, cook = true, plannedBuy = { id = m.id, count = m.count }, label = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. mname .. " x" .. m.count .. " для " .. r.name, todo = "Купи " .. mname .. "." }
end

-- VibeProf 0.12.13: liquidity of cuts. Tracks posted / sold / returned lots per cut item,
-- rotates raw epic gem purchases and prefers cuts that actually sell.
-- Stored in the account DB per realm: the auction house is shared by the account's characters.
-- Sources: own auctions list (posted lots), mailbox auction invoices and subjects
-- (ruRU 3.3.5: "Аукцион состоялся: %s" sold, "Аукцион не состоялся: %s" expired,
-- "Аукцион отменен: %s" cancelled by the seller).

E.LIQ_DAYS = 14
E.LIQ_RETEST = 4         -- a cut that does not sell is tried again every 4th gem purchase
E.EpicRaw = { 36928, 36922, 36919, 36931, 36934, 36925 }  -- Страхолит, Царский янтарь, Багровый рубин, Аметрин, Око Зула, Величественный циркон

wallNow = function() return time and time() or 0 end

function E.LiquidityOn()
  return db().earnLiquidity ~= false
end

function E.SetLiquidity(v) db().earnLiquidity = v and true or false end

liq = function()
  if type(VibeAIToolsAccountDB) ~= "table" then VibeAIToolsAccountDB = {} end
  local a = VibeAIToolsAccountDB
  if type(a.liquidity) ~= "table" then a.liquidity = {} end
  local realm = VP.Safe(GetRealmName)
  if type(realm) ~= "string" or realm == "" then realm = "?" end
  local r = a.liquidity[realm]
  if type(r) ~= "table" then r = {}; a.liquidity[realm] = r end
  if type(r.items) ~= "table" then r.items = {} end
  if type(r.lots) ~= "table" then r.lots = {} end
  if type(r.mail) ~= "table" then r.mail = {} end
  if type(r.rot) ~= "table" then r.rot = { buys = 0 } end
  return r
end
E.LiquidityDB = liq

local cutByItem
cutIndex = function()
  if not cutByItem then
    cutByItem, rawOfCut = {}, {}
    for _, c in ipairs(E.AllCuts()) do
      cutByItem[c.name] = c.item
      rawOfCut[c.item] = c.gem
    end
  end
  for id,name in pairs(VP.EarnRotation and VP.EarnRotation.products or {}) do cutByItem[name]=id end
end

function E.IsCutItem(id)
  cutIndex()
  return rawOfCut[id] ~= nil
end

itemEvents = function(r, id, create)
  local it = r.items[id]
  if not it and create then it = { ev = {} }; r.items[id] = it end
  if it and type(it.ev) ~= "table" then it.ev = {} end
  return it
end

-- 0.12.14: expired lots since the last sale or the last user decision, all items.
local function illiq(r)
  if type(r.illiquid) ~= "table" then
    r.illiquid = {}
    for id, it in pairs(r.items) do
      local failed = 0
      for _, e in ipairs(type(it) == "table" and type(it.ev) == "table" and it.ev or {}) do
        if e.k == "e" then failed = failed + (tonumber(e.n) or 0)
        elseif e.k == "s" then failed = 0 end
      end
      if failed > 0 then r.illiquid[id] = { failed = failed } end
    end
  end
  return r.illiquid
end

local function addEvent(id, kind, n, t)
  if not id or not n or n <= 0 then return end
  local r = liq()
  local states = illiq(r)
  local it = itemEvents(r, id, true)
  it.ev[#it.ev + 1] = { t = t or wallNow(), k = kind, n = n }
  if kind == "e" then
    local st = states[id]
    if type(st) ~= "table" then st = { failed = 0 }; states[id] = st end
    st.failed = (tonumber(st.failed) or 0) + n
  elseif kind == "s" and type(states[id]) == "table" then
    states[id].failed = 0
  end
end
E.AddLiquidityEvent = addEvent

function E.IlliquidStates()
  local r = liq()
  return illiq(r)
end

function E.TrackPosted(id, link)
  if not id then return end
  local r = liq()
  if type(r.tracked) ~= "table" then r.tracked = {} end
  local name = VP.Safe(GetItemInfo, link or id)
  if type(name) ~= "string" or name == "" then name = VP.Planner and VP.Planner.ItemName(nil, id) or nil end
  if type(name) == "string" and name ~= "" then r.tracked[name] = id end
end

-- Whether there is any recorded illiquid state; avoids work in the common case.
function E.HasIlliquid()
  local a = VibeAIToolsAccountDB
  if type(a) ~= "table" or type(a.liquidity) ~= "table" then return false end
  local realm = VP.Safe(GetRealmName)
  if type(realm) ~= "string" or realm == "" then realm = "?" end
  local r = a.liquidity[realm]
  if type(r) ~= "table" then return false end
  if type(r.illiquid) == "table" and next(r.illiquid) == nil then return false end
  r = liq()
  for _, st in pairs(illiq(r)) do
    if type(st) == "table" and (st.decision or (tonumber(st.failed) or 0) >= 3) then return true end
  end
  return false
end

-- Counts within the last E.LIQ_DAYS days. Also trims old events.
function E.LiquidityCounts(id)
  local r = liq()
  local it = itemEvents(r, id)
  local out = { posted = 0, sold = 0, expired = 0, cancelled = 0 }
  if not it then return out end
  local cutoff = wallNow() - E.LIQ_DAYS * 86400
  local keep = {}
  for _, e in ipairs(it.ev) do
    if (tonumber(e.t) or 0) >= cutoff then
      keep[#keep + 1] = e
      local key = ({ p = "posted", s = "sold", e = "expired", c = "cancelled" })[e.k]
      if key then out[key] = out[key] + (tonumber(e.n) or 0) end
    end
  end
  it.ev = keep
  return out
end

-- Lots of this cut still listed by us: owner list if known, otherwise posted minus resolved.
function E.LiquidityActive(id)
  local r = liq()
  local a = tonumber(r.lots[id])
  if a then return a end
  local c = E.LiquidityCounts(id)
  return math.max(0, c.posted - c.sold - c.expired - c.cancelled)
end

-- Liquidity factor for a cut, 0.1 .. 1.0, and a state: "unknown", "good", "mid", "bad", "waiting".
function E.LiquidityFactor(id)
  local c = E.LiquidityCounts(id)
  local active = E.LiquidityActive(id)
  local resolved = c.sold + c.expired
  if resolved == 0 then
    if active >= 3 then return 0.5, "waiting", c, active end
    return 1, "unknown", c, active
  end
  local rate = (c.sold + 0.5) / (resolved + 1)
  if c.sold == 0 and c.expired >= 2 then return 0.1, "bad", c, active end
  if rate < 0.3 then return 0.3, "bad", c, active end
  if rate < 0.55 then return 0.6, "mid", c, active end
  return 1, "good", c, active
end

-- Own auctions: count lots per cut. Posting is credited when the listed lots grow.
function E.LiquidityOwnScan(emptyOK)
  if not GetNumAuctionItems or not GetAuctionItemInfo then return end
  local n = tonumber((VP.Safe(GetNumAuctionItems, "owner"))) or 0
  -- An empty list outside the owned-list event may just mean the list is not loaded.
  if n <= 0 and not emptyOK then return end
  cutIndex()
  local lots = {}
  for i = 1, n do
    local _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, sold = VP.Safe(GetAuctionItemInfo, "owner", i)
    local link = VP.Safe(GetAuctionItemLink, "owner", i)
    local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
    if id and rawOfCut[id] and not (sold and sold == 1) then lots[id] = (lots[id] or 0) + 1 end
    if id and not rawOfCut[id] then E.TrackPosted(id, link) end
  end
  local r = liq()
  local ids = {}
  for id in pairs(lots) do ids[id] = true end
  for id in pairs(r.lots) do ids[tonumber(id) or id] = true end
  for id in pairs(rawOfCut) do if r.lots[id] ~= nil or lots[id] then ids[id] = true end end
  for id in pairs(ids) do
    if rawOfCut[id] then
      local prev = tonumber(r.lots[id]) or 0
      local cur = lots[id] or 0
      if cur > prev then
        addEvent(id, "p", cur - prev)
        if VP.Debug then VP.Debug.Add("ликвидность: выставлено " .. E.ItemName(nil, id) .. " x" .. (cur - prev)) end
      end
      r.lots[id] = cur
    end
  end
end

local function prefixes(key, fallbacks)
  local out = {}
  local fmt = _G[key]
  if type(fmt) == "string" then
    local p = fmt:match("^(.-)%%s")
    if p and p ~= "" then out[#out + 1] = p end
  end
  for _, f in ipairs(fallbacks) do out[#out + 1] = f end
  return out
end

local function subjectItem(subject, list)
  for _, p in ipairs(list) do
    if subject:sub(1, #p) == p then
      local rest = subject:sub(#p + 1):gsub("^%s+", ""):gsub("%s+$", "")
      rest = rest:gsub("%s*%(%d+%)$", "")
      return rest
    end
  end
  return nil
end

-- Mailbox: sold / expired / cancelled auction mails about cuts. Each mail is counted once.
function E.LiquidityMailScan()
  if not GetInboxNumItems or not GetInboxHeaderInfo then return end
  local shown, total = GetInboxNumItems()
  shown = tonumber(shown) or 0
  total = tonumber(total) or shown
  if shown < total then return end
  cutIndex()
  local soldP = prefixes("AUCTION_SOLD_MAIL_SUBJECT", { "Аукцион состоялся:", "Auction successful:", "Аукцион успешно проведен:" })
  local expP = prefixes("AUCTION_EXPIRED_MAIL_SUBJECT", { "Аукцион не состоялся:", "Auction expired:" })
  local cancP = prefixes("AUCTION_REMOVED_MAIL_SUBJECT", { "Аукцион отменен:", "Auction cancelled:" })
  local r = liq()
  local now = wallNow()
  local current = {}
  local knownNames
  local function otherItem(itemName)
    if not itemName then return nil end
    if type(r.tracked) == "table" and r.tracked[itemName] then return r.tracked[itemName] end
    if not knownNames then
      knownNames = {}
      local function remember(id)
        id = tonumber(id)
        if id then
          local n = VP.Safe(GetItemInfo, id)
          if type(n) == "string" and n ~= "" then knownNames[n] = id end
        end
      end
      for _, prof in pairs(VP.professions or {}) do
        for id, n in pairs(prof.items or {}) do
          if type(n) == "string" then knownNames[n] = id end
          remember(id)
        end
        for _, recipe in pairs(prof.recipes or {}) do
          if type(recipe) == "table" and recipe.item then remember(recipe.item) end
        end
      end
      for id in pairs(E.Enchanting) do remember(id) end
      for id in pairs(VP.EarnGemNames or {}) do remember(id) end
      for _, p in ipairs(VP.InitDB().ahPosted or {}) do remember(p.id) end
      VP.Inventory.EachSlot(function(_, _, id) remember(id) end)
    end
    return knownNames[itemName]
  end
  for i = 1, shown do
    local _, _, sender, subject, money, _, daysLeft = VP.Safe(GetInboxHeaderInfo, i)
    subject = tostring(subject or "")
    local kind, name
    local invType, invName
    if GetInboxInvoiceInfo then invType, invName = VP.Safe(GetInboxInvoiceInfo, i) end
    name = subjectItem(subject, soldP)
    if name then kind = "s" end
    if not kind and invType == "seller" and type(invName) == "string" then kind, name = "s", invName end
    if not kind then name = subjectItem(subject, expP); if name then kind = "e" end end
    if not kind then name = subjectItem(subject, cancP); if name then kind = "c" end end
    local id = name and cutByItem[name] or nil
    if not id and kind and kind ~= "s" then
      local link = VP.Safe(GetInboxItemLink, i, 1)
      local lid = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if lid then
        id = lid
        E.TrackPosted(lid, link)
      end
    end
    if not id and kind and name then id = otherItem(name) end
    if kind and id then
      local units = 1
      if kind ~= "s" then
        local _, _, cnt = VP.Safe(GetInboxItem, i, 1)
        units = 1  -- one mail = one lot, same as posted lots
      end
      -- Arrival time distinguishes a later mail with the same subject and money.
      local arrived = math.floor(now + (tonumber(daysLeft) or 0) * 86400 + 0.5)
      arrived = math.floor(arrived / 600) * 600
      local fp = kind .. "|" .. subject .. "|" .. tostring(money or 0) .. "|" .. arrived
      current[fp] = (current[fp] or 0) + 1
      local before = tonumber(r.mail[fp] and r.mail[fp].n) or 0
      if current[fp] > before then
        addEvent(id, kind, current[fp] - before)
        local word = ({ s = "продано", e = "не продано, вернулось", c = "снято продавцом" })[kind]
        if VP.Debug then VP.Debug.Add("ликвидность: " .. word .. " " .. E.ItemName(nil, id) .. " x" .. (current[fp] - before)) end
      end
      r.mail[fp] = { n = math.max(before, current[fp]), at = now }
    end
  end
  -- Forget mails no longer in the inbox (taken), and very old fingerprints.
  for fp, m in pairs(r.mail) do
    if not current[fp] or (now - (tonumber(m.at) or 0)) > 40 * 86400 then r.mail[fp] = nil end
  end
end

VP.On("AUCTION_OWNED_LIST_UPDATE", function() pcall(E.LiquidityOwnScan, true) end)
VP.On("MAIL_SHOW", function() pcall(E.LiquidityMailScan) end)
VP.On("MAIL_INBOX_UPDATE", function() pcall(E.LiquidityMailScan) end)

-- Raw gem bought: remember it so the next purchase moves to the next gem.
local function noteBuy(id)
  if not E.On() or not E.LiquidityOn() then return end
  local r = liq()
  r.rot.lastGem = id
  r.rot.buys = (tonumber(r.rot.buys) or 0) + 1
  if VP.Debug then VP.Debug.Add("ликвидность: куплен " .. E.ItemName(nil, id) .. ", покупок камней " .. r.rot.buys) end
end

if VP.Mail and VP.Mail.BeginPurchase then
  local origBegin = VP.Mail.BeginPurchase
  VP.Mail.BeginPurchase = function(id, lot)
    local raw = false
    for _, c in ipairs(E.AllCuts()) do if c.gem == id then raw = true; break end end
    if raw then pcall(noteBuy, id) end
    return origBegin(id, lot)
  end
end

-- Reorder planned cuts: one best cut per raw gem, gems in rotation after the last bought one,
-- cuts that do not sell are skipped except a rare re-test.
function E.ApplyLiquidity(known, planned, limit, plan)
  local pmail = plan and plan.mail or {}
  local ptransit = plan and plan.transit or {}
  local pbags = plan and plan.bags or {}
  if not E.LiquidityOn() then return planned end
  cutIndex()
  local r = liq()
  local gems, byGem = {}, {}
  for _, row in ipairs(known) do
    if row.qty >= 0 then
      local f, state, c, active = E.LiquidityFactor(row.cut.item)
      row.liq, row.liqState, row.liqCounts, row.active = f, state, c, active
      row.score = row.profit * f
      -- Many of our own lots of this cut are still up and nothing sold yet: do not add more.
      if active >= limit and c.sold == 0 then row.score = row.score * 0.5; row.overposted = true end
      local g = row.cut.gem
      if not byGem[g] then byGem[g] = {}; gems[#gems + 1] = g end
      table.insert(byGem[g], row)
    end
  end
  if #gems == 0 then return planned end
  -- 0.13.7: most profitable cut first (known is sorted by profit); no rotation.
  local order, seen = {}, {}
  for _, row in ipairs(known) do
    local g = row.cut.gem
    if byGem[g] and not seen[g] then order[#order + 1] = g; seen[g] = true end
  end
  for _, g in ipairs(order) do
    table.sort(byGem[g], function(a, b)
      if a.score ~= b.score then return a.score > b.score end
      return a.cut.spell < b.cut.spell
    end)
  end
  local start = 1
  local rotated = {}
  for k = 0, #order - 1 do rotated[#rotated + 1] = order[(start + k - 1) % #order + 1] end
  local buys = tonumber(r.rot.buys) or 0
  local retest = (buys % E.LIQ_RETEST) == (E.LIQ_RETEST - 1)
  local good, bad = {}, {}
  for _, g in ipairs(rotated) do
    local best = byGem[g][1]
    if best.liqState == "bad" or best.overposted then bad[#bad + 1] = g else good[#good + 1] = g end
  end
  local out, used = {}, {}
  local function push(row)
    if row and not used[row] and #out < E.TOP then used[row] = true; out[#out + 1] = row end
  end
  -- Owned raw gems first: cutting what is already bought does not spend gold.
  for _, row in ipairs(planned) do
    if row.gems and row.gems > 0 and row.liqState ~= "bad" then push(row) end
  end
  if #good == 0 then
    for _, g in ipairs(bad) do push(byGem[g][1]) end
  else
    if retest and #bad > 0 then push(byGem[bad[1]][1]) end
    for _, g in ipairs(good) do push(byGem[g][1]) end
    if not retest then for _, g in ipairs(bad) do push(byGem[bad[1]][1]); break end end
  end
  for _, row in ipairs(planned) do push(row) end
  local sig = {}
  for _, row in ipairs(out) do sig[#sig + 1] = row.cut.name .. "(" .. tostring(row.liqState or "-") .. ")" end
  sig = table.concat(sig, ", ")
  if sig ~= E.liqLogSig and VP.Debug then
    E.liqLogSig = sig
    VP.Debug.Add("ликвидность: план огранки " .. sig .. ", покупок " .. buys .. (retest and ", проверка непродающихся" or ""))
  end
  return out
end

local STATE_TEXT = { unknown = "нет данных", good = "продаётся", mid = "средне", bad = "не продаётся", waiting = "ждём продаж" }

-- Short lines for the earning tab.
function E.LiquidityLines()
  cutIndex()
  local r = liq()
  local lines = {}
  local gems, byGem = {}, {}
  for id, raw in pairs(rawOfCut) do
    local c = E.LiquidityCounts(id)
    local active = E.LiquidityActive(id)
    if c.posted + c.sold + c.expired > 0 or active > 0 then
      if not byGem[raw] then byGem[raw] = { posted = 0, sold = 0, expired = 0, active = 0 }; gems[#gems + 1] = raw end
      local g = byGem[raw]
      g.posted, g.sold, g.expired, g.active = g.posted + c.posted, g.sold + c.sold, g.expired + c.expired, g.active + active
    end
  end
  local order = {}
  for _, g in ipairs(E.EpicRaw) do for _, x in ipairs(gems) do if x == g then order[#order + 1] = g end end end
  for _, x in ipairs(gems) do
    local found = false
    for _, g in ipairs(order) do if g == x then found = true end end
    if not found then order[#order + 1] = x end
  end
  for _, g in ipairs(order) do
    local s = byGem[g]
    lines[#lines + 1] = E.ItemName(nil, g) .. ": выставлено " .. s.posted .. ", продано " .. s.sold
      .. ", вернулось " .. s.expired .. ", сейчас на аукционе " .. s.active
  end
  if #lines == 0 then lines[1] = "Данных пока нет: они появятся после выставления огранок и проверки почты." end
  if r.rot.lastGem then lines[#lines + 1] = "Последний купленный камень: " .. E.ItemName(nil, r.rot.lastGem) end
  return lines
end

-- VibeProf 0.12.14: raw gems already in bags (also bought for emblems).
-- Cut them if a known cut nets more, otherwise post the raw gem.
local rawIndex
local function rawGems()
  if not rawIndex then
    rawIndex = {}
    for _, c in ipairs(E.AllCuts()) do
      if c.gem then
        rawIndex[c.gem] = rawIndex[c.gem] or {}
        table.insert(rawIndex[c.gem], c)
      end
    end
    for _, g in ipairs(VP.EmblemGems or {}) do
      rawIndex[g.id] = rawIndex[g.id] or {}
    end
  end
  return rawIndex
end

function E.IsRawGem(id)
  return id ~= nil and rawGems()[id] ~= nil
end

local function activeDailyReserve(id, bags)
  local DL = VP.Daily
  if not DL or not DL.Enabled or not DL.Enabled() or not DL.ActiveQuest or not VP.JCDaily then return 0 end
  local qid, complete = DL.ActiveQuest()
  local q = qid and not complete and VP.JCDaily.quests[qid]
  if not q then return 0 end
  if DL.QuestEnabled and not DL.QuestEnabled(qid) then return 0 end
  if (tonumber(bags[q.product]) or 0) > 0 then return 0 end
  local first
  for _, g in ipairs(q.gems or {}) do
    if (tonumber(bags[g]) or 0) > 0 then first = g; break end
  end
  return first == id and 1 or 0
end

local function weightedSale(prof, id)
  local unit = E.SellUnit(prof, id)
  local c = VP.Auction.CachedSellScan and VP.Auction.CachedSellScan(id)
  if c and c.lowestUnit and c.lowestUnit > 0 then
    unit = tonumber((VP.Auction.ChooseSellUnit(prof, { id = id, count = 1, vendor = vendorPrice(id) }))) or unit
  end
  if not unit then return nil, nil end
  local net = E.NetSale(id, unit)
  local factor = 1
  if E.LiquidityOn() then factor = E.LiquidityFactor(id) or 1 end
  return net, net * factor
end

-- Returns cuts to craft and raw stacks to sell/vendor for the current earn plan.
function E.RawPlan(plan)
  local res = { cuts = {}, sales = {}, vendor = {}, handled = {} }
  if not plan or not E.On() then return res end
  local jc = VP.professions.jc
  local hasJC, skill = false, 0
  if jc then
    hasJC, skill = VP.Planner.GetSkill(jc)
  end
  local prof = jc or plan.prof
  local index = rawGems()
  local groups, order = {}, {}
  VP.Inventory.EachSlot(function(bag, slot, id, n, locked)
    if index[id] then
      if not groups[id] then groups[id] = { total = 0, stacks = {} }; order[#order + 1] = id end
      groups[id].total = groups[id].total + n
      table.insert(groups[id].stacks, { bag = bag, slot = slot, count = n, locked = locked and locked ~= 0 })
    end
  end)
  if #order == 0 then return res end
  local prot = VP.Sell.Protected(prof)
  local bags = VP.Inventory.BagCounts()
  local SR = VP.SellRules

  for _, id in ipairs(order) do
    local g = groups[id]
    if not prot[id] and not (SR and SR.Kept(id)) then
      local reserved = activeDailyReserve(id, bags)
      if VP.Necklace and VP.Necklace.Status then
        local ns = VP.Necklace.Status(plan)
        if ns and id == VP.Necklace.gem and ns.repairs > 0 then reserved = reserved + ns.repairs end
      end
      -- Route materials still needed by a jeweler who has not finished leveling stay reserved.
      if hasJC then
        local leveling = plan
        if leveling and leveling.state == "level" and leveling.grossTotal then
          local need = tonumber(leveling.grossTotal[id]) or 0
          if need > reserved then reserved = need end
        end
      end
      local avail = math.max(0, g.total - reserved)
      local rawNet, rawScore = weightedSale(prof, id)
      local vprice = vendorPrice(id)
      local best, bestScore, bestNet
      if hasJC and E.StrategyOn("cuts") then
        for _, c in ipairs(index[id]) do
          if (tonumber(skill) or 0) >= (c.req or 0) and E.Knows(jc, c.spell) then
            local blocked = SR and SR.IlliquidBlock and SR.IlliquidBlock(c.item)
            if blocked ~= "vendor" and blocked ~= "hold" then
              local net, score = weightedSale(prof, c.item)
              if blocked == "ask" and score then score = score * 0.1 end
              if net and net > 0 and (not bestScore or score > bestScore) then
                best, bestScore, bestNet = c, score, net
              end
            end
          end
        end
      end
      local rawBlocked = SR and SR.IlliquidBlock and SR.IlliquidBlock(id)
      local cut = false
      if avail > 0 and best then
        local market = E.BuyPrice(prof, id)
        if rawScore then
          cut = bestScore > rawScore
        else
          cut = bestNet > vprice
        end
        if market and bestNet - market <= 0 then cut = false end
        -- The user decided to vendor or keep the raw gem itself: respect that decision.
        if rawBlocked == "vendor" or rawBlocked == "hold" then cut = false end
      end
      res.handled[id] = cut and "cut" or "sell"
      if avail > 0 and cut then
        res.cuts[#res.cuts + 1] = { cut = best, qty = math.min(avail, E.Batch()), profit = bestNet - (E.BuyPrice(prof, id) or rawNet or 0), cost = E.BuyPrice(prof, id) or 0,
          info = { sell = E.SellUnit(prof, best.item), net = bestNet, owned = true }, gems = avail, rawOwned = true }
      elseif avail > 0 then
        local toVendor = false
        if rawBlocked == "vendor" and vprice > 0 then toVendor = true
        elseif not VP.Sell.AHEnabled() and vprice > 0 then toVendor = true
        elseif vprice > 0 and rawNet and rawNet <= vprice then toVendor = true end
        local left = avail
        -- Whole stacks that fit the available quantity first; split only if needed.
        local stacks = {}
        for _, s in ipairs(g.stacks) do stacks[#stacks + 1] = s end
        if reserved > 0 then
          table.sort(stacks, function(a, b)
            if a.count ~= b.count then return a.count < b.count end
            if a.bag ~= b.bag then return a.bag < b.bag end
            return a.slot < b.slot
          end)
        end
        for _, s in ipairs(stacks) do
          if left > 0 and not s.locked then
            local n = math.min(left, s.count)
            left = left - n
            local st = { id = id, bag = s.bag, slot = s.slot, count = s.count, sell = n,
              partial = n < s.count, rawEarn = true, name = E.ItemName(prof, id), vendor = vprice,
              where = toVendor and "vendor" or "ah", ref = E.Reference(prof, id),
              auctionator = VP.Planner.Price(prof, id), ahNet = rawNet and rawNet * n or nil,
              sellWhy = best and "сырой камень выгоднее, чем огранка" or "сырой камень: известной выгодной огранки нет" }
            if toVendor then res.vendor[#res.vendor + 1] = st else res.sales[#res.sales + 1] = st end
          elseif left > 0 and s.locked then
            left = math.max(0, left - s.count)
          end
        end
      end
    end
  end
  return res
end

-- VibeProf 0.12.15: raw epic gem in bags (or planned to buy) but no known cut for it:
-- suggest buying a cut design. All epic cut designs (skill 450) are sold by
-- Тимоти Джонс (Даларан) and Инессера (Шаттрат) for 4 Даларанских знака ювелира
-- (ru.wowhead wotlk, sold-by lists).
local DESIGN_GEMS = { 36928, 36922, 36919, 36931, 36934, 36925 }
function E.DesignHint(plan)
  if not plan or not E.On() then return nil end
  local jc = VP.professions.jc
  if not jc then return nil end
  local hasJC, skill = VP.Planner.GetSkill(jc)
  if not hasJC or not E.StrategyOn("cuts") then return nil end
  local index = rawGems()
  local bags = VP.Inventory.BagCounts()
  local ep = plan.earn
  local hints = {}
  for _, gid in ipairs(DESIGN_GEMS) do
    local cuts = index[gid] or {}
    local knows, present = false, count(bags, gid) > 0
    for _, c in ipairs(cuts) do if E.Knows(jc, c.spell) then knows = true end end
    if not present and ep then
      for _, row in ipairs(ep.planned or {}) do if row.cut.gem == gid then present = true end end
    end
    if not knows and present and #cuts > 0 then
      local best, bestDiff
      for _, c in ipairs(cuts) do
        if c.design and c.source == "token" then
          local diff = E.CraftProfit(jc, c, count(bags, gid))
          if diff and diff > 0 and (not bestDiff or diff > bestDiff) then best, bestDiff = c, diff end
        end
      end
      if best then
        local dn = VP.Safe(GetItemInfo, best.design)
        if type(dn) ~= "string" or dn == "" then dn = "Эскиз: " .. best.name:lower() end
        local t = "Можно купить «" .. dn .. "» за " .. tostring(best.tokens or 4) .. " "
          .. VP.Plural(best.tokens or 4, "Даларанский знак ювелира", "Даларанских знака ювелира", "Даларанских знаков ювелира")
          .. " у Тимоти Джонса (Даларан) или Инессеры (Шаттрат)"
        t = t .. ": огранка " .. best.name .. ", прибыль ~" .. VP.Money(bestDiff) .. " за шт. с учётом цены "
          .. E.ItemName(jc, gid) .. E.DesignPayback(best, bestDiff) .. E.OldPriceNote()
        if (tonumber(skill) or 0) < (best.req or 0) then t = t .. " (нужен навык " .. best.req .. ")" end
        hints[#hints + 1] = t
      end
    end
  end
  if #hints == 0 then return nil end
  return table.concat(hints, ". ")
end

function E.RawCutDecision(plan)
  if not plan or not E.On() then return nil end
  local rp = E.RawPlan(plan)
  local row = rp.cuts[1]
  local ready = plan.earnRotation and plan.earnRotation.ready
  if ready then
    for _,candidate in ipairs(rp.cuts) do
      if ready.source and candidate.cut.gem == ready.source.cut.gem then
        row = {}
        for k,v in pairs(candidate) do row[k]=v end
        row.cut = ready.source.cut
        row.qty = math.min(row.qty,ready.ready)
        break
      end
    end
  end
  if not row then return nil end
  local jc = VP.professions.jc
  local text
  if VP.Craft.TradeSkillOpen(jc) then
    text = "я ограню " .. E.ItemName(jc, row.cut.gem) .. " x" .. row.qty .. " -> " .. row.cut.name
    return { click = "craft", earn = true, earnRow = row, rawCut = true, label = text, todo = text }
  end
  text = "Открой ювелирное дело — я ограню " .. E.ItemName(jc, row.cut.gem) .. " x" .. row.qty .. " -> " .. row.cut.name
  return { click = "window", openJC = true, earn = true, earnRow = row, rawCut = true, label = text, todo = text }
end
