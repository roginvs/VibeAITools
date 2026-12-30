-- VibeProf - Auction
-- Auction house helper. Every query and every purchase happens only inside a hardware click.
-- Lots are sorted by buyout per unit; lots without buyout or above the price cap are skipped.

local VP = _G.VibeProf
local A = {}
VP.Auction = A

A.spent = 0
A.bought = {}     -- [itemID] = count bought in this session
A.results = nil   -- scanned lots for A.itemID
A.itemID = nil
A.itemName = nil
A.pendingQuery = nil
A.confirm = nil   -- lot waiting for confirmation (no reference price)
A.QUERY_TIMEOUT = 5

function A.IsOpen()
  return AuctionFrame and AuctionFrame.IsShown and AuctionFrame:IsShown() and true or false
end

local function lotFromIndex(i)
  local name, _, count, _, _, _, _, _, buyout = VP.Safe(GetAuctionItemInfo, "list", i)
  if not name then return nil end
  local link = VP.Safe(GetAuctionItemLink, "list", i)
  local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
  return { index = i, name = name, itemID = id, count = tonumber(count) or 0, buyout = tonumber(buyout) or 0 }
end

-- Reference price per unit (copper) and cap.
function A.Cap(prof, itemID)
  local ref = VP.Planner.Price(prof, itemID)
  if not ref then return nil, nil end
  local pct = VP.InitDB().capPercent or 200
  return ref * pct / 100, ref
end

-- Scan current auction list for itemID. Returns sorted list of valid lots and skipped info.
function A.Scan(prof, itemID, needed)
  local name = VP.Planner.ItemName(prof, itemID)
  local cap = A.Cap(prof, itemID)
  local lots, skippedExpensive, skippedNoBuyout = {}, 0, 0
  local cheapestOver = nil
  local n = VP.Safe(GetNumAuctionItems, "list") or 0
  for i = 1, n do
    local lot = lotFromIndex(i)
    if lot and (lot.itemID == itemID or (lot.itemID == nil and lot.name == name)) and lot.count > 0 then
      lot.unit = lot.buyout / lot.count
      if lot.buyout <= 0 then
        skippedNoBuyout = skippedNoBuyout + 1
      elseif cap and lot.unit > cap then
        skippedExpensive = skippedExpensive + 1
        if not cheapestOver or lot.unit < cheapestOver.unit then cheapestOver = lot end
      else
        table.insert(lots, lot)
      end
    end
  end
  table.sort(lots, function(a, b)
    if math.abs(a.unit - b.unit) > 0.5 then return a.unit < b.unit end
    -- Same unit price: prefer a lot that does not overshoot the needed count.
    if needed then
      local ao, bo = a.count > needed, b.count > needed
      if ao ~= bo then return bo end
    end
    return a.count < b.count
  end)
  local over = nil
  if #lots == 0 and cheapestOver and cap and cap > 0 then
    local _, ref = A.Cap(prof, itemID)
    over = {
      lot = cheapestOver,
      unit = cheapestOver.unit,
      excess = cheapestOver.unit - cap,
      excessPercent = math.max(1, math.ceil((cheapestOver.unit / cap - 1) * 100 - 1e-6)),
      needPercent = ref and math.max(100, math.ceil(cheapestOver.unit / ref * 100 - 1e-6)) or 1000,
    }
  end
  return lots, { expensive = skippedExpensive, noBuyout = skippedNoBuyout, cap = cap, over = over }
end

-- Start a search for itemID (call only from a click handler).
-- 3.3.5: QueryAuctionItems(name, minLevel, maxLevel, invTypeIndex, classIndex, subclassIndex, page, isUsable, qualityIndex, getAll)
-- page is 0-based. isUsable must not be true: reagents such as Нефрит are not "usable".
A.PAGE_SIZE = 50
A.MAX_PAGES = 40

local function canQuery()
  if not CanSendAuctionQuery then return true end
  local cq = CanSendAuctionQuery()
  return cq and true or false
end
A.CanQuery = canQuery

local function log(msg)
  if VP.Debug and VP.Debug.Add then VP.Debug.Add(msg) end
end

local function ensurePoll()
  if A.poll then A.poll:Show(); return end
  if not CreateFrame then return end
  local f = CreateFrame("Frame", "VibeProfAuctionPoll")
  f:SetScript("OnUpdate", function()
    A.Poll()
  end)
  A.poll = f
end

function A.SendPage(page)
  page = tonumber(page) or 0
  A.page = page
  A.queued = nil
  A.queuedPage = nil
  A.waiting = true
  A.resultsReady = nil
  A.queryAt = GetTime and GetTime() or 0
  A.status = "Ищу: " .. tostring(A.itemName) .. ", стр. " .. tostring(page + 1)
  log("QueryAuctionItems " .. tostring(A.itemName) .. " page=" .. tostring(page))
  QueryAuctionItems(A.itemName, nil, nil, nil, nil, nil, page, nil, nil)
  ensurePoll()
  return true
end

function A.QueuePage(page)
  A.queued = true
  A.queuedPage = tonumber(page) or 0
  A.waiting = false
  A.status = "Жди: аукцион ещё не готов к поиску"
  log("queued page " .. tostring(A.queuedPage) .. " (throttled)")
  ensurePoll()
end

function A.Search(prof, itemID)
  if (A.waiting or A.queued) and A.itemID == itemID then
    log("search click ignored: already scanning " .. tostring(A.itemName))
    return true
  end
  A.prof = prof
  A.itemID = itemID
  A.itemName = VP.Planner.ItemName(prof, itemID)
  A.results = nil
  A.confirm = nil
  A.scanInfo = nil
  A.collected = {}
  A.skippedExpensive = 0
  A.skippedNoBuyout = 0
  A.cheapestOver = nil
  A.pagesSeen = 0
  A.mode = "scan"
  log("search " .. tostring(A.itemName) .. " id=" .. tostring(itemID))
  if not canQuery() then
    A.QueuePage(0)
    return false
  end
  return A.SendPage(0)
end

function A.WaitState()
  if not A.IsOpen() then return nil end
  if A.queued then
    return { left = 1, why = "аукцион ещё не готов к поиску" }
  end
  if A.waiting then
    local t = GetTime and GetTime() or 0
    local age = t - (A.queryAt or t)
    local left = math.max(0, math.ceil((A.QUERY_TIMEOUT or 5) - age))
    local page = (A.page or 0) + 1
    return { left = left, why = "идёт поиск на аукционе, стр. " .. page }
  end
  if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
    return { left = 10, why = "покупка ещё подтверждается" }
  end
  return nil
end

function A.CheckTimeout()
  if not A.waiting then return false end
  local t = GetTime and GetTime() or 0
  local age = t - (A.queryAt or t)
  if age >= A.QUERY_TIMEOUT or age < 0 then
    A.waiting = false
    A.resultsReady = nil
    log("query timeout page " .. tostring(A.page))
    A.retries = (A.retries or 0) + 1
    if A.retries <= 2 and A.itemID then
      if canQuery() then
        A.SendPage(A.page or 0)
      else
        A.QueuePage(A.page or 0)
      end
      A.status = "Аукцион не ответил, повторяю поиск"
      return true
    end
    A.retries = 0
    A.results = nil
    A.scanInfo = nil
    A.confirm = nil
    A.status = "Аукцион не ответил. Нажми ЛКМ, чтобы искать заново."
    return true
  end
  return false
end

function A.Poll()
  if not A.IsOpen() then
    if A.poll then A.poll:Hide() end
    return
  end
  A.CheckTimeout()
  if A.queued and A.itemID and canQuery() then
    local page = A.queuedPage or 0
    log("throttle ended, sending queued page " .. tostring(page))
    A.SendPage(page)
  end
  if VP.IsActive() then VP.RequestUpdate() end
  if not A.waiting and not A.queued and A.poll then A.poll:Hide() end
end

VP.On("AUCTION_ITEM_LIST_UPDATE", function()
  if not VP.IsActive() then return end
  if A.waiting and A.itemID then
    A.waiting = false
    A.resultsReady = true
    A.retries = 0
    log("AUCTION_ITEM_LIST_UPDATE page " .. tostring(A.page))
  end
  VP.RequestUpdate()
end)

function A.ClearSession()
  A.results = nil
  A.resultsReady = nil
  A.waiting = false
  A.confirm = nil
  A.pendingQuery = nil
  A.queued = nil
  A.queuedPage = nil
  A.scanInfo = nil
  A.itemID = nil
  A.itemName = nil
  A.queryAt = nil
  A.lastSearchOK = nil
  A.collected = nil
  A.mode = nil
  A.page = nil
  A.loadedPage = nil
  A.retries = 0
  if A.poll then A.poll:Hide() end
end

VP.On("AUCTION_HOUSE_CLOSED", function()
  A.ClearSession()
end)
VP.On("AUCTION_HOUSE_SHOW", function()
  A.ClearSession()
end)

local function sortLots(lots, needed)
  table.sort(lots, function(a, b)
    if math.abs(a.unit - b.unit) > 0.5 then return a.unit < b.unit end
    if needed then
      local ao, bo = a.count > needed, b.count > needed
      if ao ~= bo then return bo end
    end
    return a.count < b.count
  end)
end

local function finishScan(prof, needed)
  local lots = A.collected or {}
  sortLots(lots, needed)
  local info = {
    expensive = A.skippedExpensive or 0,
    noBuyout = A.skippedNoBuyout or 0,
    pages = A.pagesSeen or 1,
  }
  local cap = A.Cap(prof, A.itemID)
  info.cap = cap
  if #lots == 0 and A.cheapestOver and cap and cap > 0 then
    local _, ref = A.Cap(prof, A.itemID)
    local cheapestOver = A.cheapestOver
    info.over = {
      lot = cheapestOver,
      unit = cheapestOver.unit,
      excess = cheapestOver.unit - cap,
      excessPercent = math.max(1, math.ceil((cheapestOver.unit / cap - 1) * 100 - 1e-6)),
      needPercent = ref and math.max(100, math.ceil(cheapestOver.unit / ref * 100 - 1e-6)) or 1000,
    }
  end
  A.scanInfo = info
  A.found = lots
  local best = lots[1]
  if best and best.page and A.loadedPage and best.page ~= A.loadedPage then
    A.mode = "buyPage"
    A.results = nil
    log("best lot is on page " .. tostring(best.page) .. ", loading it")
    if canQuery() then A.SendPage(best.page) else A.QueuePage(best.page) end
    return
  end
  A.results = lots
  A.mode = nil
  if #lots == 0 then
    A.lastSearchOK = false
    if info.over then
      local o = info.over
      A.status = "Все лоты дороже потолка (" .. info.expensive .. " шт.), не покупаю. Дешевле всего: "
        .. VP.Money(o.unit) .. "/шт, на " .. VP.Money(o.excess) .. " выше потолка. Поднять потолок: /vibeprof cap " .. math.min(o.needPercent, 1000)
    else
      A.status = "На аукционе нет " .. tostring(A.itemName) .. " с ценой выкупа (просмотрено " .. tostring(info.pages) .. " стр.)"
    end
  else
    A.lastSearchOK = true
    A.status = nil
  end
  log("scan done pages=" .. tostring(info.pages) .. " lots=" .. tostring(#lots))
end

function A.CollectResults(prof, needed)
  if not (A.resultsReady and A.itemID) then return end
  A.resultsReady = nil
  A.loadedPage = A.page or 0
  local batch, total = VP.Safe(GetNumAuctionItems, "list")
  batch = tonumber(batch) or 0
  total = tonumber(total) or batch
  local lots, info = A.Scan(prof, A.itemID, needed)
  if A.mode == "buyPage" then
    for _, lot in ipairs(lots) do lot.page = A.loadedPage end
    A.results = lots
    A.mode = nil
    if #lots == 0 then
      A.lastSearchOK = false
      A.status = "На аукционе нет " .. tostring(A.itemName) .. " с ценой выкупа (просмотрено " .. tostring(A.pagesSeen or 1) .. " стр.)"
    else
      A.lastSearchOK = true
      A.status = nil
    end
    log("buy page loaded, lots=" .. tostring(#lots))
    return
  end
  for _, lot in ipairs(lots) do
    lot.page = A.loadedPage
    A.collected = A.collected or {}
    table.insert(A.collected, lot)
  end
  A.skippedExpensive = (A.skippedExpensive or 0) + (info.expensive or 0)
  A.skippedNoBuyout = (A.skippedNoBuyout or 0) + (info.noBuyout or 0)
  if info.over and info.over.lot then
    if not A.cheapestOver or info.over.unit < A.cheapestOver.unit then
      A.cheapestOver = info.over.lot
      A.cheapestOver.unit = info.over.unit
    end
  end
  A.pagesSeen = (A.pagesSeen or 0) + 1
  local pages = math.max(1, math.ceil((total > 0 and total or batch) / A.PAGE_SIZE))
  local nextPage = (A.page or 0) + 1
  log("page " .. tostring(A.loadedPage) .. " batch=" .. tostring(batch) .. " total=" .. tostring(total) .. " matched=" .. tostring(#lots))
  if nextPage < pages and nextPage < A.MAX_PAGES then
    if canQuery() then A.SendPage(nextPage) else A.QueuePage(nextPage) end
    return
  end
  finishScan(prof, needed)
end

-- Buy the cheapest valid lot (call only from a click handler).
-- Returns true if a purchase was placed.
function A.Buy(prof, needed)
  if VP.Mail and VP.Mail.HasPending() then
    A.status = "Жду подтверждения предыдущей покупки."
    return false
  end
  if not A.results or #A.results == 0 then return false end
  if A.waiting or A.queued then
    A.status = "Жди: поиск на аукционе ещё идёт"
    return false
  end
  -- Re-scan the page that is currently loaded.
  local lots = A.Scan(prof, A.itemID, needed)
  A.results = lots
  local lot = lots[1]
  if not lot then
    A.status = "Подходящих лотов больше нет, нажми Найти."
    return false
  end
  -- Verify the lot at that index is still the same item, count and buyout.
  local now = lotFromIndex(lot.index)
  if not now or now.name ~= lot.name or now.count ~= lot.count or now.buyout ~= lot.buyout
      or (now.itemID and now.itemID ~= A.itemID) then
    -- The list changed under us. Re-scan what is on screen now.
    local fresh = A.Scan(prof, A.itemID, needed)
    A.results = fresh
    if #fresh > 0 then
      A.status = "Список лотов изменился, проверь новый лот и нажми ещё раз."
    else
      A.results = nil
      A.status = "Лот изменился, нажми ещё раз, чтобы искать заново."
    end
    A.confirm = nil
    return false
  end
  local cap, ref = A.Cap(prof, A.itemID)
  if not ref then
    -- No reference price: require a second click to confirm.
    local c = A.confirm
    if not (c and c.index == lot.index and c.buyout == lot.buyout and c.count == lot.count) then
      A.confirm = { index = lot.index, buyout = lot.buyout, count = lot.count }
      A.status = "Нет цены Аукционатора для сравнения. Нажми ещё раз, чтобы подтвердить покупку за " .. VP.Money(lot.buyout) .. "."
      return false
    end
  end
  if cap and lot.unit > cap then return false end
  if GetMoney and GetMoney() < lot.buyout then
    A.status = "Не хватает денег на этот лот."
    return false
  end
  A.confirm = nil
  if VP.Mail then VP.Mail.BeginPurchase(A.itemID, lot) end
  PlaceAuctionBid("list", lot.index, lot.buyout)
  A.spent = A.spent + lot.buyout
  A.bought[A.itemID] = (A.bought[A.itemID] or 0) + lot.count
  A.lastBuy = { name = lot.name, count = lot.count, buyout = lot.buyout }
  A.status = "Куплено: " .. lot.name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
  -- The list is stale after a purchase: next click searches again.
  A.results = nil
  A.requery = true
  return true
end

-- What the AH left-click should do for the current target item.
-- Returns "search" or "buy"
function A.NextClickKind(itemID)
  if A.itemID ~= itemID then return "search" end
  if A.results and #A.results > 0 then return "buy" end
  return "search"
end
