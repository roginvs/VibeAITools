-- VibeAITools - Auction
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
  -- 3.3.5: name, texture, count, quality, canUse, level, minBid, minIncrement,
  -- buyoutPrice, bidAmount, highBidder, owner
  local name, _, count, _, _, _, _, _, buyout, _, _, owner = VP.Safe(GetAuctionItemInfo, "list", i)
  if not name then return nil end
  local link = VP.Safe(GetAuctionItemLink, "list", i)
  local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
  return { index = i, name = name, itemID = id, count = tonumber(count) or 0, buyout = tonumber(buyout) or 0,
    owner = owner }
end

function A.OwnLot(lot)
  if not lot or not lot.owner or not UnitName then return false end
  local me = UnitName("player")
  return me ~= nil and lot.owner == me
end

-- Accept a result page regardless of price: expensive lots must still be reported as over the cap.
local function fold(s)
  s = tostring(s or ""):lower()
  return (s:gsub("[\208\209][\128-\191]", function(c)
    local a, b = c:byte(1, 2)
    local cp = (a - 192) * 64 + (b - 128)
    if cp >= 0x410 and cp <= 0x42F then cp = cp + 32
    elseif cp == 0x401 then cp = 0x451
    else return c end
    return string.char(192 + math.floor(cp / 64), 128 + cp % 64)
  end))
end

function A.RelevantBatch(itemID, itemName)
  local n = tonumber((VP.Safe(GetNumAuctionItems, "list"))) or 0
  if n == 0 then return true end
  local targetID = itemID or A.itemID
  local query = fold(itemName or A.itemName)
  if query == "" then return true end
  for i = 1, n do
    local lot = lotFromIndex(i)
    if lot then
      if lot.itemID and targetID and lot.itemID == targetID then return true end
      if fold(lot.name):find(query, 1, true) then return true end
    end
  end
  return false
end

-- Reference price per unit (copper) and cap.
-- The Auctionator price is its latest scan minimum, which random ultra-cheap
-- lots can pull down. Use the median of Auctionator's stored scan samples,
-- and the current scan's market price, whichever is higher.
A.market = {} -- [itemID] = { lots = {...}, needed = n }

local function median(values)
  if #values == 0 then return nil end
  table.sort(values)
  local n = #values
  if n % 2 == 1 then return values[(n + 1) / 2] end
  return (values[n / 2] + values[n / 2 + 1]) / 2
end

local function realmKeys()
  return VP.Prices.RealmKeys()
end

-- Median of Auctionator mean-price samples (up to 15 recent full scans).
function A.HistoryMedian(prof, itemID)
  local name = VP.Planner.ItemName(prof, itemID)
  local samples = VP.Prices.MeanSamples(name)
  if not samples then return nil, 0 end
  local values = {}
  for _, v in ipairs(samples) do
    v = tonumber(v)
    if v and v > 0 then values[#values + 1] = v end
  end
  return VP.Prices.Median(values), #values
end

-- Unit price at which the needed quantity (or 25% of listed quantity) can be bought.
function A.ScanMarket(itemID, needed)
  local m = A.market[itemID]
  if not m or #m.lots == 0 then return nil end
  local lots = {}
  local total = 0
  for _, lot in ipairs(m.lots) do
    if lot.unit and lot.unit > 0 and lot.count > 0 then
      lots[#lots + 1] = lot
      total = total + lot.count
    end
  end
  if #lots == 0 then return nil end
  table.sort(lots, function(a, b) return a.unit < b.unit end)
  -- Quantity-weighted 25th percentile: cheap outliers below a quarter of the
  -- listed quantity do not set the reference, and expensive lots above it do not either.
  local target = math.ceil(total * 0.25)
  if target < 1 then target = 1 end
  local seen = 0
  for _, lot in ipairs(lots) do
    seen = seen + lot.count
    if seen >= target then return lot.unit end
  end
  return lots[#lots].unit
end

function A.Reference(prof, itemID, needed)
  local current = VP.Planner.Price(prof, itemID)
  local hist, n = A.HistoryMedian(prof, itemID)
  local robust = hist or current
  local market = A.ScanMarket(itemID, needed)
  local ref, source, days = robust, hist and "history" or "current", n
  if market and (not ref or market > ref) then
    ref, source = market, "scan"
  end
  return ref, source, days, current
end

function A.Cap(prof, itemID, needed)
  local ref, source, days = A.Reference(prof, itemID, needed)
  if not ref then return nil, nil end
  local pct = VP.InitDB().capPercent or 200
  return ref * pct / 100, ref, source, days
end

function A.ReferenceText(prof, itemID)
  local ref, source, days = A.Reference(prof, itemID)
  if not ref then return nil end
  local src
  if source == "history" then
    src = "медиана по " .. tostring(days) .. " " .. VP.Plural(days, "скану", "сканам", "сканам") .. " Аукционатора"
  elseif source == "scan" then
    src = "по текущему поиску"
  else
    src = "цена Аукционатора"
  end
  return "обычная цена ~" .. VP.Money(ref) .. " (" .. src .. ")"
end

-- Scan current auction list for itemID. Returns sorted list of valid lots and skipped info.
function A.Scan(prof, itemID, needed)
  local name = VP.Planner.ItemName(prof, itemID)
  local lots, skippedExpensive, skippedNoBuyout = {}, 0, 0
  local cheapestOver = nil
  local matched, overLots = {}, {}
  local n = VP.Safe(GetNumAuctionItems, "list") or 0
  for i = 1, n do
    local lot = lotFromIndex(i)
    if lot and not A.OwnLot(lot) and (lot.itemID == itemID or (lot.itemID == nil and lot.name == name)) and lot.count > 0 then
      lot.unit = lot.buyout / lot.count
      if lot.buyout <= 0 then
        skippedNoBuyout = skippedNoBuyout + 1
      else
        matched[#matched + 1] = lot
      end
    end
  end
  if A.marketFor ~= itemID or not A.market[itemID] then
    A.marketFor = itemID
    A.market[itemID] = { lots = {}, needed = needed }
  end
  local store = A.market[itemID]
  store.needed = needed or store.needed
  if not A.scanAccum then store.lots = {} end
  for _, lot in ipairs(matched) do
    store.lots[#store.lots + 1] = { unit = lot.unit, count = lot.count }
  end
  local cap = A.Cap(prof, itemID, needed)
  for _, lot in ipairs(matched) do
    if cap and lot.unit > cap then
      skippedExpensive = skippedExpensive + 1
      overLots[#overLots + 1] = lot
      if not cheapestOver or lot.unit < cheapestOver.unit then cheapestOver = lot end
    else
      table.insert(lots, lot)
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
  return lots, { expensive = skippedExpensive, noBuyout = skippedNoBuyout, cap = cap, over = over, overLots = overLots }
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
  if VP.InGroupInstance() then
    if A.poll then A.poll:Hide() end
    return
  end
  if A.poll then A.poll.elapsed = 0; A.poll:Show(); return end
  if not CreateFrame then return end
  local f = CreateFrame("Frame", "VibeAIToolsAuctionPoll")
  f.elapsed = 0
  f:SetScript("OnUpdate", function(self, elapsed)
    if VP.InGroupInstance() then self:Hide(); return end
    self.elapsed = (self.elapsed or 0) + (elapsed or 0)
    if self.elapsed < 0.25 then return end
    self.elapsed = 0
    A.Poll()
  end)
  A.poll = f
end

function A.SendPage(page)
  page = tonumber(page) or 0
  A.page = page
  A.queued = nil
  A.queuedPage = nil
  A.waiting = false
  A.resultsReady = nil
  A.rejectedBatch = nil
  A.queryAt = GetTime and GetTime() or 0
  A.status = "Ищу: " .. tostring(A.itemName) .. ", стр. " .. tostring(page + 1)
  -- 3.3.5 has no unitprice sort column; buyout ascending puts cheapest first.
  -- Sort only on page 0 (or if not yet sorted) to avoid extra server work on every page.
  if page == 0 or not A.sortedByUnit then
    A.sortedByUnit = false
    A.sorting = true
    if SortAuctionClearSort and SortAuctionSetSort then
      local ok = pcall(function()
        SortAuctionClearSort("list")
        SortAuctionSetSort("list", "buyout", false)
        if SortAuctionApplySort then SortAuctionApplySort("list") end
      end)
      A.sortedByUnit = ok and true or false
    elseif SortAuctionItems then
      local ok = pcall(SortAuctionItems, "list", "buyout")
      A.sortedByUnit = ok and true or false
    end
    A.sorting = nil
  end
  A.visitQueries = (A.visitQueries or 0) + 1
  A.visitPages = (A.visitPages or 0) + 1
  local f = A.filter or {}
  log("QueryAuctionItems " .. tostring(A.itemName) .. " page=" .. tostring(page) .. (A.sortedByUnit and " sorted=buyout" or "")
    .. (f.classIndex and (" class=" .. tostring(f.classIndex) .. " sub=" .. tostring(f.subclassIndex) .. " quality=" .. tostring(f.quality)) or "")
    .. " | визит: запросов " .. tostring(A.visitQueries) .. ", повторов из кэша " .. tostring(A.visitReused or 0))
  A.waiting = true
  QueryAuctionItems(A.itemName, nil, nil, nil, f.classIndex, f.subclassIndex, page, nil, f.quality)
  ensurePoll()
  return true
end

function A.QueuePage(page)
  A.queued = true
  A.queuedPage = tonumber(page) or 0
  A.queuedAt = GetTime and GetTime() or 0
  A.waiting = false
  A.status = "Жди: аукцион ещё не готов к поиску"
  log("queued page " .. tostring(A.queuedPage) .. " (throttled)")
  ensurePoll()
end

-- Narrow the query with the item's own auction category and quality, looked up by localized
-- name at runtime (GetAuctionItemClasses / GetAuctionItemSubClasses). Raw and cut gems of the
-- same colour share class, subclass and quality, so this does not separate them; it removes
-- unrelated substring matches. Unknown item info: no filter (same query as before).
function A.QueryFilter(itemID)
  if not itemID or not GetItemInfo or not GetAuctionItemClasses then return nil end
  local name, _, quality, _, _, itemType, itemSubType = GetItemInfo(itemID)
  if not name or not itemType then return nil end
  local classIndex
  local classes = { GetAuctionItemClasses() }
  for i, nm in ipairs(classes) do
    if nm == itemType then classIndex = i; break end
  end
  if not classIndex then return nil end
  local subclassIndex
  if itemSubType and GetAuctionItemSubClasses then
    local subs = { GetAuctionItemSubClasses(classIndex) }
    for i, nm in ipairs(subs) do
      if nm == itemSubType then subclassIndex = i; break end
    end
  end
  quality = tonumber(quality)
  if quality and (quality < 0 or quality > 7) then quality = nil end
  return { classIndex = classIndex, subclassIndex = subclassIndex, quality = quality }
end

-- Completed buy scans of this AH visit, reused for A.CACHE_SECONDS.
A.CACHE_SECONDS = 180
A.buyCache = A.buyCache or {}

local function cacheNow() return time and time() or 0 end

function A.RememberScan()
  local id = A.itemID
  if not id or A.waiting or A.queued or A.resultsReady or A.mode then return end
  local done = (A.results ~= nil and A.scanInfo ~= nil) or (A.unavailable and A.unavailable[id] ~= nil)
  if not done then return end
  A.buyCache = A.buyCache or {}
  A.buyCache[id] = {
    at = cacheNow(),
    results = A.results,
    found = A.found,
    scanInfo = A.scanInfo,
    status = A.status,
    lastSearchOK = A.lastSearchOK,
    loadedPage = A.loadedPage,
    itemName = A.itemName,
    prof = A.prof,
    capPercent = VP.InitDB and VP.InitDB().capPercent or nil,
  }
end

function A.ForgetScan(itemID)
  if not A.buyCache then return end
  if itemID then A.buyCache[itemID] = nil else A.buyCache = {} end
end

local function freshCache(itemID)
  local c = A.buyCache and A.buyCache[itemID]
  if not c then return nil end
  local age = cacheNow() - (c.at or 0)
  if age < 0 or age > A.CACHE_SECONDS then A.buyCache[itemID] = nil; return nil end
  local cap = VP.InitDB and VP.InitDB().capPercent or nil
  if cap ~= c.capPercent then A.buyCache[itemID] = nil; return nil end
  return c
end

local function restoreCache(prof, itemID, c)
  A.prof = prof or c.prof
  A.itemID = itemID
  A.itemName = c.itemName or VP.Planner.ItemName(prof, itemID)
  A.results = c.results
  A.found = c.found
  A.scanInfo = c.scanInfo
  A.status = c.status
  A.lastSearchOK = c.lastSearchOK
  A.loadedPage = c.loadedPage
  A.waiting = false
  A.queued = nil
  A.resultsReady = nil
  A.mode = nil
  A.confirm = nil
  A.visitReused = (A.visitReused or 0) + 1
  log("search reused recent scan " .. tostring(A.itemName) .. " id=" .. tostring(itemID)
    .. " lots=" .. tostring(A.results and #A.results or 0)
    .. " | визит: запросов " .. tostring(A.visitQueries or 0) .. ", повторов из кэша " .. tostring(A.visitReused))
end

-- Switch the current AH target to itemID using a recent scan of this visit, without a query.
function A.UseCached(prof, itemID)
  if not itemID then return false end
  if A.waiting or A.queued or A.resultsReady then return false end
  -- Same item with a finished scan: keep it while the cached scan is fresh.
  if A.itemID == itemID and A.results ~= nil and A.mode == nil then
    if freshCache(itemID) or not (A.buyCache and A.buyCache[itemID]) then
      log("search skipped: recent scan of " .. tostring(A.itemName) .. " is still current")
      return true
    end
  end
  A.RememberScan()
  local c = freshCache(itemID)
  if not c then return false end
  restoreCache(prof, itemID, c)
  return true
end

function A.Search(prof, itemID, force)
  A.CheckTimeout()
  if (A.waiting or A.queued or A.resultsReady) and A.itemID == itemID then
    log("search click ignored: already scanning " .. tostring(A.itemName))
    return true
  end
  if not force and A.UseCached(prof, itemID) then return true end
  A.RememberScan()
  A.filter = A.QueryFilter(itemID)
  A.filterFallback = nil
  A.prof = prof
  A.itemID = itemID
  A.itemName = VP.Planner.ItemName(prof, itemID)
  A.results = nil
  A.confirm = nil
  A.scanInfo = nil
  A.collected = {}
  A.collectedOver = {}
  A.marketFor = nil
  A.scanAccum = nil
  A.skippedExpensive = 0
  A.skippedNoBuyout = 0
  A.cheapestOver = nil
  A.pagesSeen = 0
  A.firstMatchPage = nil
  A.lastPageSig = nil
  A.mode = "scan"
  log("search " .. tostring(A.itemName) .. " id=" .. tostring(itemID) .. (force and " (rescan)" or ""))
  if not canQuery() then
    A.QueuePage(0)
    return false
  end
  return A.SendPage(0)
end

-- Follow an auction posting until the items actually leave the bags.
-- If the client posts only part of a multi-stack request, continue with one lot per click.
function A.CheckPosting()
  local p = A.posting
  if not p then return nil end
  local t = GetTime and GetTime() or 0
  local age = t - (p.at or t)
  local Sell = VP.Sell
  if not p.before or not p.expected or not (Sell and Sell.TotalInBags) then
    if age >= 0 and age < 15 then return p end
    A.posting = nil
    return nil
  end
  local removed = p.before - Sell.TotalInBags(p.id)
  local function finish()
    A.posting = nil
    local r = Sell.removing and Sell.removing[p.id]
    if r and r.where == "ah" and r.before == p.before then Sell.removing[p.id] = nil end
  end
  if removed >= p.expected then
    finish()
    return nil
  end
  if removed ~= p.removed then
    p.removed = removed
    p.progressAt = t
  end
  local idle = t - (p.progressAt or p.at or t)
  local limit = p.ended and 1 or 3
  if age < 0 or age >= 15 or idle >= limit then
    finish()
    log("post incomplete id=" .. tostring(p.id) .. " requested=" .. tostring(p.expected)
      .. " removed=" .. tostring(removed))
    if (p.stacks or 1) > 1 then
      A.singleOnly = A.singleOnly or {}
      A.singleOnly[p.id] = true
    end
    if removed <= 0 then
      -- 0.12.17: nothing left the bags: back off and explain.
      local f = A.postFails[p.id] or { n = 0 }
      f.n = f.n + 1
      local now2 = GetTime and GetTime() or 0
      f.until_ = now2 + math.min(60, 10 * f.n)
      local dep = CalculateAuctionDeposit and tonumber((VP.Safe(CalculateAuctionDeposit, p.duration or VP.AuctionDuration(), p.stackSize or 1))) or nil
      local money = GetMoney and GetMoney() or nil
      local name = p.name or tostring(p.id)
      if dep and money and dep > money then
        f.reason = "Не выставилось " .. name .. ": на залог нужно " .. VP.Money(dep) .. ", есть " .. VP.Money(money) .. ". Добудь золото и попробуй снова."
      else
        f.reason = "Не выставилось " .. name .. " (предмет не ушёл из сумки). Подожди немного; если повторится, выстави его вручную на вкладке аукциона."
      end
      f.reason = f.reason .. " Повтор через " .. math.min(60, 10 * f.n) .. " с."
      A.postFails[p.id] = f
      log("post failed id=" .. tostring(p.id) .. " fails=" .. f.n .. " deposit=" .. tostring(dep) .. " money=" .. tostring(money))
    end
    return nil
  end
  return p
end

function A.WaitState()
  if not A.IsOpen() then return nil end
  if A.CheckPosting() then
    local t = GetTime and GetTime() or 0
    local age = t - (A.posting.at or t)
    return { left = math.max(1, math.ceil(15 - age)), why = "выставляю " .. tostring(A.posting.stacks or 1) .. " лот(ов)" }
  end
  if A.sell and (A.sell.waiting or A.sell.queued) then
    return { left = 1, why = "ищу цену продажи: " .. tostring(A.sell.name or A.itemName or "") }
  end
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
    local rem = VP.Mail.PendingRemaining and VP.Mail.PendingRemaining() or 10
    return { left = math.max(1, math.ceil(rem)), why = "покупка ещё подтверждается" }
  end
  return nil
end

function A.CheckTimeout()
  local t = GetTime and GetTime() or 0
  local healed = false
  if A.queued and A.queuedAt then
    local qage = t - A.queuedAt
    if qage >= 15 or qage < 0 then
      A.queued = nil
      A.queuedPage = nil
      A.queuedAt = nil
      A.mode = nil
      A.status = "Аукцион долго не отвечает на очередь поиска. Нажми ЛКМ, чтобы искать заново."
      log("queued query timeout, state reset")
      healed = true
    end
  end
  if A.resultsReady and not A.waiting and A.queryAt then
    local rage = t - A.queryAt
    if rage >= (A.QUERY_TIMEOUT or 5) * 3 or rage < 0 then
      A.resultsReady = nil
      A.mode = nil
      log("stale resultsReady reset")
      healed = true
    end
  end
  if A.sell and (A.sell.waiting or A.sell.queued) and A.sell.at then
    local sage = t - A.sell.at
    local limit = A.sell.queued and 15 or (A.QUERY_TIMEOUT or 5)
    if sage >= limit or sage < 0 then
      A.sell.waiting = false
      A.sell.queued = false
      A.sell.scanned = true
      A.status = "Аукцион не ответил на поиск цены продажи. Цена по Аукционатору."
      log("sell scan timeout, state reset")
      healed = true
    end
  end
  if not A.waiting then return healed end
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
    A.mode = nil
    A.results = nil
    A.scanInfo = nil
    A.confirm = nil
    A.status = "Аукцион не ответил. Нажми ЛКМ, чтобы искать заново."
    return true
  end
  return healed
end

-- Cancel automatic auction work when this item is no longer needed.
function A.StopScan()
  A.waiting = false
  A.resultsReady = nil
  A.queued = nil
  A.queuedPage = nil
  A.rejectedBatch = nil
  A.mode = nil
  A.retries = 0
  A.results = nil
  A.found = nil
  A.collected = nil
  A.confirm = nil
  A.scanInfo = nil
  if A.poll then A.poll:Hide() end
end

function A.Poll()
  if not A.IsOpen() then
    if A.poll then A.poll:Hide() end
    return
  end
  local changed = false
  if A.posting and A.posting.before then
    if not A.CheckPosting() then changed = true end
  end
  if A.CheckTimeout() then changed = true end
  if A.waiting and A.rejectedBatch and A.RelevantBatch() then
    A.waiting = false
    A.resultsReady = true
    A.retries = 0
    A.rejectedBatch = nil
    changed = true
    log("auction list became relevant page " .. tostring(A.page))
  end
  if A.sell and A.sell.waiting and A.sell.at then
    local age = (GetTime and GetTime() or 0) - A.sell.at
    if age >= (A.QUERY_TIMEOUT or 5) or age < 0 then
      A.sell.waiting = false
      A.sell.scanned = true
      A.status = "Аукцион не ответил на поиск цены продажи. Цена по Аукционатору."
      log("sell scan timeout")
      changed = true
    end
  end
  if A.sell and A.sell.queued and A.sell.id and canQuery() then
    A.sell.queued = false
    A.sell.waiting = true
    A.sell.at = GetTime and GetTime() or 0
    A.visitQueries = (A.visitQueries or 0) + 1
    QueryAuctionItems(A.sell.name or A.itemName, nil, nil, nil, nil, nil, 0, nil, nil)
    changed = true
  elseif A.queued and A.itemID and canQuery() then
    local page = A.queuedPage or 0
    log("throttle ended, sending queued page " .. tostring(page))
    A.SendPage(page)
    changed = true
  end
  if changed and VP.IsActive() then VP.RequestUpdate() end
  if not A.waiting and not A.queued and not (A.sell and (A.sell.waiting or A.sell.queued))
      and not (A.posting and A.posting.before) and A.poll then A.poll:Hide() end
end

local function pageSignature(page, batch, total)
  local first, last = "", ""
  if batch > 0 then
    local n1, _, c1, _, _, _, _, _, b1 = VP.Safe(GetAuctionItemInfo, "list", 1)
    first = tostring(n1) .. ":" .. tostring(c1) .. ":" .. tostring(b1)
    if batch > 1 then
      local n2, _, c2, _, _, _, _, _, b2 = VP.Safe(GetAuctionItemInfo, "list", batch)
      last = tostring(n2) .. ":" .. tostring(c2) .. ":" .. tostring(b2)
    end
  end
  return tostring(page) .. ":" .. tostring(batch) .. ":" .. tostring(total) .. ":" .. first .. ":" .. last
end

VP.On("AUCTION_ITEM_LIST_UPDATE", function()
  if not VP.IsActive() then return end
  if A.waiting and A.itemID and not A.sorting then
    if A.RelevantBatch() then
      A.waiting = false
      A.resultsReady = true
      A.retries = 0
      A.rejectedBatch = nil
      log("AUCTION_ITEM_LIST_UPDATE page " .. tostring(A.page))
    else
      A.rejectedBatch = true
      log("ignored unrelated AUCTION_ITEM_LIST_UPDATE page " .. tostring(A.page))
    end
    VP.RequestUpdate()
    return
  end
  if A.sell and A.sell.waiting then
    VP.RequestUpdate()
    return
  end
  local b, t = VP.Safe(GetNumAuctionItems, "list")
  local sig = pageSignature(A.loadedPage or 0, tonumber(b) or 0, tonumber(t) or 0)
  if sig == A.lastIdleSig then return end
  A.lastIdleSig = sig
  VP.RequestUpdate()
end)

function A.ClearSession()
  A.rejectedBatch = nil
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
  A.sortedByUnit = nil
  A.needed = nil
  A.found = nil
  A.pagesSeen = nil
  A.skippedExpensive = nil
  A.skippedNoBuyout = nil
  A.cheapestOver = nil
  A.sell = nil
  A.pendingPost = nil
  A.sellRequested = nil
  A.posting = nil
  A.singleOnly = nil
  A.unavailable = {}
  A.buyCache = {}
  A.filter = nil
  A.filterFallback = nil
  A.firstMatchPage = nil
  A.lastPageSig = nil
  A.lastIdleSig = nil
  if A.poll then A.poll:Hide() end
end

A.unavailable = A.unavailable or {}

function A.UnavailableInfo(itemID)
  if not itemID or not A.unavailable then return nil end
  local u = A.unavailable[itemID]
  if not u then return nil end
  if u.reason == "overCap" then
    local cap = VP.InitDB and VP.InitDB().capPercent
    if cap and u.capPercent and cap ~= u.capPercent then
      A.unavailable[itemID] = nil
      return nil
    end
  end
  return u
end

function A.IsUnavailable(itemID)
  return A.UnavailableInfo(itemID) ~= nil
end

function A.ClearUnavailable(itemID)
  if not A.unavailable then A.unavailable = {} end
  if itemID then A.unavailable[itemID] = nil else A.unavailable = {} end
end

VP.On("AUCTION_HOUSE_CLOSED", function()
  if (A.visitQueries or 0) > 0 or (A.visitReused or 0) > 0 then
    log("AH visit end: запросов " .. tostring(A.visitQueries or 0) .. ", повторов из кэша " .. tostring(A.visitReused or 0))
  end
  A.visitQueries, A.visitPages, A.visitReused = 0, 0, 0
  A.ResetVisit()
  A.ClearSession()
end)
VP.On("AUCTION_HOUSE_SHOW", function()
  A.visitQueries, A.visitPages, A.visitReused = 0, 0, 0
  A.ResetVisit()
  A.ClearSession()
  if VP.Earn and VP.Earn.On() then VP.Earn.RequestOwnAuctions(true) end
end)
VP.On("AUCTION_OWNED_LIST_UPDATE", function()
  if VP.Earn and VP.Earn.On() then VP.Earn.ScanOwnAuctions() end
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
  -- The market reference is known only after all scanned pages are collected.
  -- Restore lots skipped as expensive if they are within the final cap.
  local cap = A.Cap(prof, A.itemID, needed)
  local kept, expensive, cheapestOver = {}, 0, nil
  for _, lot in ipairs(lots) do
    if not cap or lot.unit <= cap then kept[#kept + 1] = lot end
  end
  for _, lot in ipairs(A.collectedOver or {}) do
    if not cap or lot.unit <= cap then
      kept[#kept + 1] = lot
    else
      expensive = expensive + 1
      if not cheapestOver or lot.unit < cheapestOver.unit then cheapestOver = lot end
    end
  end
  lots = kept
  A.collected = lots
  A.skippedExpensive = expensive
  A.cheapestOver = cheapestOver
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
    local reason = "empty"
    if info.over then
      reason = "overCap"
      local o = info.over
      A.status = "Все лоты дороже потолка (" .. info.expensive .. " шт.), не покупаю. Дешевле всего: "
        .. VP.Money(o.unit) .. "/шт, на " .. VP.Money(o.excess) .. " выше потолка. Поднять потолок до " .. math.min(o.needPercent, 1000) .. "%: ПКМ по кнопке -> Общие"
    else
      reason = (info.noBuyout or 0) > 0 and "noBuyout" or "empty"
      A.status = "На аукционе нет лотов с ценой выкупа: " .. tostring(A.itemName) .. " (просмотрено " .. tostring(info.pages) .. " стр.)"
    end
    A.unavailable = A.unavailable or {}
    if A.itemID then
      A.unavailable[A.itemID] = {
        reason = reason,
        status = A.status,
        info = info,
        name = A.itemName,
        capPercent = VP.InitDB and VP.InitDB().capPercent or nil,
      }
      log("unavailable " .. tostring(A.itemName) .. " id=" .. tostring(A.itemID) .. " reason=" .. reason)
    end
    if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(A.status) end
  else
    A.lastSearchOK = true
    A.status = nil
    if A.unavailable and A.itemID then A.unavailable[A.itemID] = nil end
  end
  if VP.Enchant and VP.Enchant.Formulas and A.itemID then
    VP.Enchant.Formulas.recordAH(A.itemID, #lots > 0)
  end
  A.RememberScan()
  log("scan done pages=" .. tostring(info.pages) .. " lots=" .. tostring(#lots)
    .. " | визит: запросов " .. tostring(A.visitQueries or 0) .. ", повторов из кэша " .. tostring(A.visitReused or 0))
end

-- With results sorted by unit price, later pages cannot be cheaper.
-- Stop once matching lots under the cap cover the needed count.
function A.EnoughCollected(needed)
  if not A.sortedByUnit then return false end
  local lots = A.collected or {}
  if #lots == 0 then return false end
  local sum = 0
  for _, lot in ipairs(lots) do sum = sum + (lot.count or 0) end
  needed = tonumber(needed) or 1
  return sum >= needed
end

local function sameLot(a, b)
  return a and b and a.count == b.count and a.buyout == b.buyout
    and (a.name == nil or b.name == nil or a.name == b.name)
end

-- A single page was reloaded. Update indices of cached lots on that page
-- from what is on screen now, and drop cached lots of that page that are gone.
function A.RemapPage(fresh)
  local page = A.loadedPage or 0
  local cache = A.found or A.results or {}
  local used = {}
  local kept = {}
  for _, lot in ipairs(cache) do
    if lot.page ~= page then
      kept[#kept + 1] = lot
    else
      local hit
      for _, f in ipairs(fresh) do
        if not used[f.index] and sameLot(lot, f) and f.index == lot.index then hit = f; break end
      end
      if not hit then
        for _, f in ipairs(fresh) do
          if not used[f.index] and sameLot(lot, f) then hit = f; break end
        end
      end
      if hit then
        used[hit.index] = true
        lot.index = hit.index
        kept[#kept + 1] = lot
      end
    end
  end
  -- Lots on this page that were not cached (for example appeared later) are added if valid.
  for _, f in ipairs(fresh) do
    if not used[f.index] then
      f.page = page
      kept[#kept + 1] = f
    end
  end
  sortLots(kept, A.needed)
  A.found = kept
  A.results = kept
  if #kept > 0 then A.lastSearchOK = true; A.status = nil end
end

function A.LoadPage(page, mode)
  A.mode = mode
  if canQuery() then A.SendPage(page) else A.QueuePage(page) end
end

-- Cache is empty or invalid: scan again from page 0 without waiting for a click.
function A.RestartScan(prof)
  local id = A.itemID
  if not id then return end
  log("cache empty, full rescan")
  A.waiting = false
  A.queued = nil
  A.ForgetScan(id)
  A.Search(prof or A.prof, id, true)
end

function A.CollectResults(prof, needed)
  if not (A.resultsReady and A.itemID) then return end
  A.resultsReady = nil
  if tonumber(needed) and tonumber(needed) <= 0 then
    A.StopScan()
    return
  end
  A.loadedPage = A.page or 0
  local batch, total = VP.Safe(GetNumAuctionItems, "list")
  batch = tonumber(batch) or 0
  total = tonumber(total) or batch
  local sig = pageSignature(A.loadedPage, batch, total)
  if A.mode == "scan" and A.lastPageSig and sig == A.lastPageSig then
    log("page " .. tostring(A.loadedPage) .. " unchanged, skipped")
    return
  end
  A.lastPageSig = sig
  -- Safety: a filtered query that returns nothing at all may mean a wrong filter.
  -- Repeat once without filters before concluding the item is absent.
  if A.filter and not A.filterFallback and A.mode == "scan" and (A.page or 0) == 0 and batch == 0 and total == 0 then
    A.filterFallback = true
    A.filter = nil
    log("filtered query returned nothing, retrying without filters")
    if canQuery() then A.SendPage(0) else A.QueuePage(0) end
    return
  end
  A.scanAccum = true
  local lots, info = A.Scan(prof, A.itemID, needed)
  A.scanAccum = nil
  if A.mode == "buyPage" or A.mode == "refreshPage" then
    A.RemapPage(lots)
    A.mode = nil
    log("page " .. tostring(A.loadedPage) .. " reloaded, cached lots=" .. tostring(A.results and #A.results or 0))
    if not A.results or #A.results == 0 then
      A.RestartScan(prof)
    end
    return
  end
  A.collected = A.collected or {}
  A.collectedOver = A.collectedOver or {}
  for _, lot in ipairs(lots) do
    lot.page = A.loadedPage
    table.insert(A.collected, lot)
  end
  for _, lot in ipairs(info.overLots or {}) do
    lot.page = A.loadedPage
    table.insert(A.collectedOver, lot)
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
  log("page " .. tostring(A.loadedPage) .. " batch=" .. tostring(batch) .. " total=" .. tostring(total)
    .. " matched=" .. tostring(#lots) .. " overCap=" .. tostring(info.expensive or 0)
    .. " noBuyout=" .. tostring(info.noBuyout or 0)
    .. (info.over and (" cheapestOver=" .. tostring(info.over.unit)) or ""))
  if #lots > 0 and A.firstMatchPage == nil then
    A.firstMatchPage = A.loadedPage
  end
  -- With buyout ascending, once matches appear, at most one more page is needed.
  local enoughAfterMatch = A.sortedByUnit and A.firstMatchPage ~= nil and A.loadedPage >= (A.firstMatchPage + 1)
  -- Every matching lot found so far is above the cap: report the price immediately.
  local allOver = #(A.collected or {}) == 0 and A.cheapestOver ~= nil and (info.expensive or 0) > 0
  if nextPage < pages and nextPage < A.MAX_PAGES and not A.EnoughCollected(needed) and not enoughAfterMatch and not allOver then
    if canQuery() then A.SendPage(nextPage) else A.QueuePage(nextPage) end
    return
  end
  finishScan(prof, needed)
end

A.visit = 1

-- Remaining quantity for the current step, recomputed from live inventory,
-- cached bank, mail, in-transit purchases and bids not yet confirmed.
function A.RemainingNeed(prof, itemID)
  if not prof or not itemID then return 0 end
  if VP.Necklace and VP.Necklace.ShopNeed then
    local want = VP.Necklace.ShopNeed(itemID)
    if want and want > 0 then return want end
  end
  if prof.key == "bs" and VP.Blacksmith and VP.Blacksmith.On() then
    local p = VP.Blacksmith.Build()
    local want = tonumber(p.buyNow[itemID]) or 0
    local part = p.part
    if part and part.recipe.design == itemID and not VP.Blacksmith.Knows(part.spell) then
      want = math.max(0, 1 - (tonumber(p.owned[itemID]) or 0))
    end
    if VP.Mail.Expire then VP.Mail.Expire() end
    for _, pending in ipairs(VP.InitDB().mailPending or {}) do
      if pending.id == itemID then want = want - (tonumber(pending.count) or 0) end
    end
    return math.max(0, want)
  end
  if VP.Enchant and VP.Enchant.On() and VP.plan and VP.plan.enchMode then
    local p = VP.plan
    local function c(t) return tonumber(t and t[itemID]) or 0 end
    local want = c(p.need)
    -- Rods and formulas bought as single items are listed in buyNow.
    if want <= 0 then want = c(p.buyNow) end
    local db = VP.InitDB()
    if VP.Mail and VP.Mail.Expire then VP.Mail.Expire() end
    for _, pending in ipairs(db.mailPending or {}) do
      if pending.id == itemID then
        want = want - (tonumber(pending.count) or 0)
      end
    end
    return math.max(0, want)
  end
  if VP.Daily and VP.Daily.Need then
    local dneed = VP.Daily.Need(itemID)
    if dneed > 0 then return dneed end
  end
  if VP.CookDaily then
    local cneed = VP.CookDaily.Need(itemID)
    if cneed > 0 then return cneed end
  end
  if VP.Earn and VP.Earn.On() then return VP.Earn.Need(prof, itemID) end
  local plan = VP.Planner.Build(prof.key)
  if not plan or not plan.current then return 0 end
  local remaining = tonumber(plan.buyNow and plan.buyNow[itemID]) or 0
  if VP.Planner.BulkOn() and plan.learned and plan.state == "level" then
    local bulk = VP.Planner.BulkPlan(plan)
    if (plan.skill or 0) < bulk.target then
      local shopping = false
      for _, n in pairs(bulk.buy) do if n > 0 then shopping = true end end
      if shopping then remaining = tonumber(bulk.buy[itemID]) or 0 end
    end
  end
  -- Rare fallback shown by the UI: the current recipe's design is missing.
  local part = plan.part
  local design = part and part.recipe and part.recipe.design
  if remaining <= 0 and design == itemID and VP.Planner.KnowsRecipe(prof, part.spell) ~= true
      and ((plan.owned and plan.owned[design]) or 0) == 0
      and ((plan.current.gross and plan.current.gross[design]) or 0) == 0 then
    remaining = 1
  end
  local db = VP.InitDB()
  if VP.Mail and VP.Mail.Expire then VP.Mail.Expire() end
  for _, pending in ipairs(db.mailPending or {}) do
    if pending.id == itemID then
      remaining = remaining - (tonumber(pending.count) or 0)
    end
  end
  return math.max(0, remaining)
end

local function lotKey(itemID, lot)
  return tostring(itemID) .. ":" .. tostring(lot.page or 0) .. ":" .. tostring(lot.index)
    .. ":" .. tostring(lot.count) .. ":" .. tostring(lot.buyout)
end

function A.ResetVisit()
  A.visit = (A.visit or 0) + 1
  A.safetyRequest = nil
  A.safetyApproval = nil
  A.unavailable = {}
  if StaticPopup_Hide then StaticPopup_Hide("VIBEPROF_CONFIRM_PURCHASE") end
end

-- Lots of the current item that fill the remaining need, cheapest first.
local function remainingPlan(lot)
  local prof = A.prof or VP.professions.jc
  local need = A.RemainingNeed(prof, A.itemID)
  if not need or need < 1 then need = lot.count or 1 end
  local lots = {}
  for _, l in ipairs(A.results or {}) do lots[#lots + 1] = l end
  if #lots == 0 then lots[1] = lot end
  sortLots(lots, need)
  local count, total, maxUnit, n = 0, 0, 0, 0
  for _, l in ipairs(lots) do
    if count >= need then break end
    local c = tonumber(l.count) or 0
    local b = tonumber(l.buyout) or 0
    if c > 0 and b > 0 then
      count = count + c
      total = total + b
      n = n + 1
      local u = b / c
      if u > maxUnit then maxUnit = u end
    end
  end
  local unit = (lot.count and lot.count > 0) and (lot.buyout / lot.count) or 0
  if count < need then maxUnit = math.max(maxUnit, unit * 1.25) end
  if maxUnit <= 0 then maxUnit = unit * 1.25 end
  if total <= 0 then total = lot.buyout or 0 end
  if n == 0 then n = 1 end
  return need, count, total, maxUnit, n
end

local function requestSafety(prof, lot, reasons)
  if A.safetyRequest and A.safetyRequest.itemID == A.itemID and A.safetyRequest.visit == A.visit then
    A.status = "Подтверди покупку кнопкой в окне рядом с VibeAITools"
    return
  end
  if not StaticPopupDialogs or not StaticPopup_Show then
    A.status = "Покупка отменена: не удалось показать окно подтверждения."
    return
  end
  local need, planned, total, maxUnit, nLots = remainingPlan(lot)
  local request = { key = lotKey(A.itemID, lot), prof = prof, visit = A.visit,
    itemID = A.itemID, maxUnit = maxUnit, total = total, need = need }
  A.safetyRequest = request
  StaticPopupDialogs["VIBEPROF_CONFIRM_PURCHASE"] = {
    text = "%s",
    button1 = "Купить",
    button2 = "Отмена",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
      if A.safetyRequest ~= request then return end
      A.safetyRequest = nil
      if not VP.IsActive() or not A.IsOpen() or request.visit ~= A.visit then return end
      A.safetyApproval = request
      local ok, err = pcall(A.Buy, request.prof, A.RemainingNeed(request.prof, A.itemID))
      A.safetyApproval = nil
      if not ok then VP.RecordError("покупка", err) end
      VP.RequestUpdate()
    end,
    OnCancel = function()
      if A.safetyRequest == request then A.safetyRequest = nil end
      VP.RequestUpdate()
    end,
    OnHide = function()
      if A.safetyRequest == request then A.safetyRequest = nil end
    end,
  }
  local text = tostring(lot.name) .. " x" .. tostring(need)
    .. "\nЛотов: " .. tostring(nLots) .. ", всего " .. tostring(planned) .. " шт."
    .. "\nИтого за всё нужное: " .. VP.MoneyFull(total)
    .. " (до " .. VP.Money(maxUnit) .. " за шт.)"
    .. "\nИтого за лот: " .. VP.MoneyFull(lot.buyout)
    .. " (" .. VP.Money(lot.buyout / lot.count) .. " за шт.)"
    .. "\n" .. table.concat(reasons, "\n")
    .. "\nПодтверждение действует на всё оставшееся количество этого предмета до конца визита."
  A.status = "Подтверди покупку в окне: " .. tostring(lot.name) .. " x" .. tostring(lot.count)
    .. ", итого " .. VP.MoneyFull(lot.buyout)
  local dialog = VP.UI.ShowConfirmPopup("VIBEPROF_CONFIRM_PURCHASE", text)
  if not dialog then
    A.safetyRequest = nil
    A.status = "Покупка отменена: не удалось показать окно подтверждения."
  end
end

local function refuseNoNeed(name)
  A.StopScan()
  A.status = "Покупка отменена: " .. tostring(name or "") .. " уже достаточно (учтены сумки, банк и почта)."
  log("purchase refused: remaining need is 0")
  return false
end

-- Buy the cheapest valid lot (call only from a click handler).
-- Returns true if a purchase was placed.
local function buyOne(prof, needed)
  if tonumber(needed) and tonumber(needed) <= 0 then
    A.StopScan()
    log("nothing left to buy, no scan")
    return false
  end
  if VP.Mail and VP.Mail.HasPending() then
    A.status = "Жду подтверждения предыдущей покупки."
    return false
  end
  if A.waiting or A.queued then
    A.status = "Жди: поиск на аукционе ещё идёт"
    return false
  end
  if A.safetyRequest then
    A.status = "Сначала ответь в окне подтверждения покупки."
    return false
  end
  local freshNeed = A.RemainingNeed(prof, A.itemID)
  if freshNeed <= 0 then return refuseNoNeed(A.itemName) end
  needed = math.min(tonumber(needed) or freshNeed, freshNeed)
  A.safetyBlocked = nil
  A.needed = needed
  local shop = VP.Necklace and VP.Necklace.ShopNeed and VP.Necklace.ShopNeed(A.itemID)
  if shop and shop > 0 then
    A.results = VP.Necklace.FilterShopLots(A.itemID, A.results)
    if #A.results == 0 then
      VP.Necklace.StopShop("Подходящие лоты закончились")
      A.status = "Покупка отменена: нет подходящих лотов дешевле стоимости знака ювелира."
      return false
    end
  else
    shop = nil
  end
  local guard = 0
  while A.results and #A.results > 0 and guard < 60 do
    guard = guard + 1
    sortLots(A.results, needed)
    local lot = A.results[1]
    local page = lot.page or 0
    if page ~= (A.loadedPage or 0) then
      -- Next cached lot is on another page: load only that page.
      log("next cached lot is on page " .. tostring(page) .. ", loading it")
      A.LoadPage(page, "refreshPage")
      return false
    end
    local now = lotFromIndex(lot.index)
    local ok = now and now.name == lot.name and now.count == lot.count and now.buyout == lot.buyout
      and (now.itemID == nil or now.itemID == A.itemID)
    if not ok then
      -- Index shifted: look for the same lot elsewhere on the current page.
      local n = VP.Safe(GetNumAuctionItems, "list") or 0
      local found
      for i = 1, n do
        local cand = lotFromIndex(i)
        if cand and cand.name == lot.name and cand.count == lot.count and cand.buyout == lot.buyout
            and (cand.itemID == nil or cand.itemID == A.itemID) then
          local taken = false
          for _, other in ipairs(A.results) do
            if other ~= lot and other.page == page and other.index == i and sameLot(other, cand) then taken = true end
          end
          if not taken then found = i; break end
        end
      end
      if found then
        lot.index = found
        ok = true
      else
        -- Lot is gone. Drop it and try the next cached lot.
        log("cached lot gone: " .. tostring(lot.name) .. " x" .. tostring(lot.count))
        table.remove(A.results, 1)
        A.confirm = nil
      end
    end
    if ok then
      local cap, ref = A.Cap(prof, A.itemID)
      if not ref and not (A.safetyApproval and A.safetyApproval.visit == A.visit) then
        -- Spam clicks must not confirm a purchase: only the popup button can.
        requestSafety(prof, lot, { "Нет цены Аукционатора для сравнения." })
        return false
      end
      if cap and lot.unit and lot.unit > cap then
        table.remove(A.results, 1)
      else
        if GetMoney and GetMoney() < lot.buyout then
          A.status = "Не хватает денег на этот лот."
          return false
        end
        -- Final check immediately before sending money to the auction house.
        local remaining = A.RemainingNeed(prof, A.itemID)
        if remaining <= 0 then return refuseNoNeed(lot.name) end
        needed = math.min(tonumber(needed) or remaining, remaining)
        if A.purchaseSent or not lot.count or lot.count <= 0 or not lot.buyout or lot.buyout <= 0 then
          A.status = "Покупка отменена: недопустимый лот или повторная покупка за один клик."
          return false
        end
        local current = lotFromIndex(lot.index)
        if not current or current.name ~= lot.name or current.count ~= lot.count or current.buyout ~= lot.buyout
            or (current.itemID ~= nil and current.itemID ~= A.itemID) then
          A.status = "Лот изменился. Проверь аукцион и нажми ещё раз."
          A.purchaseAborted = true
          return false
        end
        if VP.Necklace and VP.Necklace.ShopNeed and VP.Necklace.ShopNeed(A.itemID)
            and not VP.Necklace.ShopLotOK(A.itemID, lot) then
          VP.Necklace.StopShop("Цена или количество изменились")
          A.status = "Покупка отменена: проверь цены на аукционе."
          return false
        end
        local nowCap, nowRef = A.Cap(prof, A.itemID)
        if nowCap and lot.buyout / lot.count > nowCap then
          A.status = "Цена лота выше потолка. Покупка отменена."
          return false
        end

        local approval = A.safetyApproval
        A.safetyApproval = nil
        local approved = approval and approval.visit == A.visit
          and (approval.itemID == nil or approval.itemID == A.itemID)
        if approval and not approved then
          A.status = "Лот изменился после подтверждения. Покупка отменена."
          return false
        end

        local finalDepositBlock = A.DailyDepositBlock(A.itemID, lot.buyout, VP.plan)
        if finalDepositBlock then
          A.status = finalDepositBlock
          return false
        end

        -- Price limit is only the cap percent. Lots above the cap were already skipped.
        if not nowRef and not approved then
          -- No Auctionator price and no scan reference: ask once in the popup.
          requestSafety(prof, lot, { "Нет цены для сравнения." })
          return false
        end

        A.confirm = nil
        A.purchaseSent = true
        local pending
        if VP.Mail then pending = VP.Mail.BeginPurchase(A.itemID, lot) end
        if shop then
          if pending then pending.necklaceShop = true end
          VP.Necklace.RecordShopBuy(A.itemID, lot)
        end
        if VP.Planner.BulkOn() and bulkPlan and VP.UI.BulkShopping(bulkPlan) then
          bulkState.spent = (bulkState.spent or 0) + lot.buyout
          if pending then pending.bulk = true end
        end
        PlaceAuctionBid("list", lot.index, lot.buyout)
        A.spent = A.spent + lot.buyout
        A.bought[A.itemID] = (A.bought[A.itemID] or 0) + lot.count
        A.lastBuy = { name = lot.name, count = lot.count, buyout = lot.buyout }
        A.status = "Куплено: " .. lot.name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
        local boughtIndex, boughtPage = lot.index, page
        table.remove(A.results, 1)
        -- Lots below the bought one on the same page move up by one.
        for _, other in ipairs(A.results) do
          if other.page == boughtPage and other.index and other.index > boughtIndex then
            other.index = other.index - 1
          end
        end
        A.found = A.results
        A.requery = nil
        A.lastPageSig = nil
        A.lastIdleSig = nil
        log("bought " .. tostring(lot.name) .. " x" .. tostring(lot.count) .. " needed=" .. tostring(needed)
          .. " cached=" .. tostring(#A.results))
        if tonumber(needed) and lot.count >= tonumber(needed) then
          -- The whole stack counts. Do not scan or load another page for an item already bought.
          A.StopScan()
          A.status = "Куплено: " .. lot.name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
          log("enough " .. tostring(lot.name) .. ", no further scan")
          return true
        end
        if #A.results == 0 then
          -- Nothing cached left: rescan automatically.
          A.results = nil
          A.RestartScan(prof)
        else
          local nxt = A.results[1]
          if (nxt.page or 0) ~= (A.loadedPage or 0) then
            A.LoadPage(nxt.page or 0, "refreshPage")
          end
        end
        return true
      end
    end
  end
  -- Cache ran out or every cached lot became invalid: rescan automatically.
  A.results = nil
  A.RestartScan(prof)
  A.status = "Подходящих лотов в списке больше нет, ищу заново."
  return false
end

-- One call, one lot at most. Re-entrant calls cannot place another bid.
function A.Buy(prof, needed)
  if A.buying then return false end
  A.buying = true
  A.purchaseSent = false
  local ok, result = pcall(buyOne, prof, needed)
  A.buying = false
  if not ok then error(result, 0) end
  return result
end

-- What the AH left-click should do for the current target item.
-- Returns "search" or "buy"
function A.NextClickKind(itemID)
  if A.itemID == itemID and A.results and #A.results > 0 then return "buy" end
  if A.IsUnavailable(itemID) then return "unavailable" end
  return "search"
end

-- Selling on the auction house ----------------------------------------------
-- One click performs one auction action: either a price search or posting one stack.

A.sell = nil -- { id, lowestUnit, scanned, waiting, queued }

local function sellSlot()
  if not GetAuctionSellItemInfo then return nil end
  local name, _, count = VP.Safe(GetAuctionSellItemInfo)
  if not name then return nil end
  return { name = name, count = tonumber(count) or 0 }
end

function A.CachedSellScan(id)
  local c = A.sellCache and A.sellCache[id]
  if not c then return nil end
  local now = time and time() or 0
  if now - (c.at or 0) > 60 or now < (c.at or 0) then return nil end
  return c
end

-- A finished sell-price scan is usable for 60 seconds, same as the cache.
function A.SellScanFresh(scan)
  if not scan or not scan.scanned then return false end
  local now = time and time() or 0
  local at = tonumber(scan.scannedAt)
  if not at then return true end
  local age = now - at
  return age >= 0 and age <= 60
end

function A.PostRequested(id)
  if not id or not A.sellRequested or not A.sellRequested[id] or not A.IsOpen() then return false end
  return (VP.Earn and VP.Earn.On()) or (VP.Sell and VP.Sell.SellFirst())
end

function A.SellScan(prof, id)
  A.sellRequested = A.sellRequested or {}
  A.sellRequested[id] = true
  A.pendingPost = id
  local name = VP.Planner.ItemName(prof, id)
  local cached = A.CachedSellScan(id)
  if cached then
    A.sell = { id = id, name = name, prof = prof, waiting = false, queued = false, scanned = true,
      lowestUnit = cached.lowestUnit, scannedAt = cached.at }
    A.status = "Цена продажи взята из недавнего поиска"
    log("sell scan reused " .. tostring(name))
    VP.RequestUpdate()
    return true
  end
  A.sell = { id = id, name = name, prof = prof, waiting = false, queued = false }
  local S = A.sell
  if not canQuery() then
    S.queued = true
    ensurePoll()
    A.status = "Ищу цену для продажи: " .. tostring(name)
    return false
  end
  S.waiting = true
  S.at = GetTime and GetTime() or 0
  ensurePoll()
  QueryAuctionItems(name, nil, nil, nil, nil, nil, 0, nil, nil)
  A.status = "Ищу цену для продажи: " .. tostring(name)
  A.visitQueries = (A.visitQueries or 0) + 1
  log("sell scan " .. tostring(name) .. " | визит: запросов " .. tostring(A.visitQueries))
  return true
end

VP.On("AUCTION_ITEM_LIST_UPDATE", function()
  if not VP.IsActive() or A.sorting then return end
  local S = A.sell
  if not S or not S.waiting then return end
  local name = S.name or VP.Planner.ItemName(S.prof or A.prof or VP.professions.jc, S.id)
  if not A.RelevantBatch(S.id, name) then return end
  local lowest
  local n = tonumber((VP.Safe(GetNumAuctionItems, "list"))) or 0
  for i = 1, n do
    local lot = lotFromIndex(i)
    if lot and lot.count > 0 and lot.buyout > 0 and not A.OwnLot(lot)
        and (lot.itemID == S.id or (lot.itemID == nil and lot.name == name)) then
      local unit = lot.buyout / lot.count
      if not lowest or unit < lowest then lowest = unit end
      -- 0.12.17: remember how buyers see this item offered (lot sizes).
      A.lotSizes = A.lotSizes or {}
      local ls = A.lotSizes[S.id] or {}
      A.lotSizes[S.id] = ls
      ls[lot.count] = (ls[lot.count] or 0) + 1
    end
  end
  S.waiting = false
  S.scanned = true
  S.lowestUnit = lowest
  S.scannedAt = time and time() or 0
  A.sellCache = A.sellCache or {}
  A.sellCache[S.id] = { lowestUnit = lowest, at = S.scannedAt }
  A.status = lowest and ("Минимальная цена выкупа: " .. VP.Money(lowest) .. "/шт") or "Других лотов нет, цена по Аукционатору"
  log("sell scan done lowest=" .. tostring(lowest))
  do
    local unit, reason, info = A.ChooseSellUnit(S.prof or A.prof or VP.professions.jc,
      { id = S.id, count = 1 })
    log("sell price " .. tostring(name) .. " mode=" .. tostring(info.mode)
      .. " lowest=" .. tostring(lowest) .. " ref=" .. tostring(info.ref)
      .. " floor=" .. tostring(info.floor) .. " -> " .. tostring(unit) .. "/шт: " .. tostring(reason)
      .. (info.vendorInstead and " (порог выше рынка: торговцу)" or ""))
  end
  VP.RequestUpdate()
end)

-- Price for one stack. Returns buyout for the stack, unit price.
--
-- Sell price modes (option "Цена продажи" in the right-click options window):
--   "fast" (default): sell quickly. Post at the lower of (lowest current unit price - 1c)
--     and the robust Auctionator reference (median of recent scans). If the cheapest
--     current lots are far above the reference, post slightly below the reference.
--   "high": old behaviour, lowest current unit price - 1c.
-- Never below the floor where the net after the 5% AH cut and the 24h deposit
-- equals 1.2x the vendor price. If that floor is above the market, the item goes to the vendor.
A.SELL_FAR = 1.10        -- cheapest lot is "far above" the reference when above 110%
A.SELL_UNDERCUT = 0.95   -- then post at 95% of the reference
A.SELL_DUMP = 0.5        -- cheapest lot below 50% of the reference is a dump: ignore it

function A.SellPriceMode()
  local db = VP.InitDB()
  return db.sellPriceMode == "high" and "high" or "fast"
end

-- Robust market reference per unit for selling: Auctionator median of recent scans,
-- otherwise the current Auctionator price. Never raised by the current scan.
function A.SellReference(prof, id)
  local hist, n = A.HistoryMedian(prof, id)
  if hist and hist > 0 then return hist, "медиана Аукционатора" end
  local cur = VP.Planner.Price(prof, id)
  if cur and cur > 0 then return cur, "цена Аукционатора" end
  return nil, nil
end

-- Lowest unit price whose net (after 5% cut and 24h deposit) is at least 1.2x vendor.
function A.SellFloor(id, vendor, count)
  vendor = tonumber(vendor) or 0
  if vendor <= 0 then return 1 end
  local Sell = VP.Sell
  count = math.max(1, tonumber(count) or 1)
  local depositPerUnit = Sell.Deposit(id, count, vendor) / count
  local floor = math.ceil((vendor * Sell.AH_FLOOR + depositPerUnit) / Sell.AH_CUT)
  if floor < 1 then floor = 1 end
  return floor
end

local function sellScanLowest(st)
  local S = A.sell
  if S and S.id == st.id and S.scanned then
    if S.lowestUnit and S.lowestUnit > 0 then return S.lowestUnit end
    return nil
  end
  local c = A.CachedSellScan and A.CachedSellScan(st.id)
  if c and c.lowestUnit and c.lowestUnit > 0 then return c.lowestUnit end
  return nil
end

-- Single helper. Returns unit price, reason text, info table.
function A.ChooseSellUnit(prof, st)
  local vendor = st.vendor or (VP.Sell.VendorPrice and VP.Sell.VendorPrice(st.id)) or 0
  local floor = A.SellFloor(st.id, vendor, st.count)
  local lowest = sellScanLowest(st)
  local ref, refName = A.SellReference(prof, st.id)
  local mode = A.SellPriceMode()
  local unit, reason, market
  if mode == "high" then
    if lowest then
      unit, market = math.floor(lowest) - 1, lowest
      reason = "дороже: на 1м ниже минимальной цены"
    elseif ref then
      unit, market = math.floor(ref), ref
      reason = "дороже: " .. refName .. ", других лотов нет"
    else
      unit, market = floor, nil
      reason = "нет цены рынка"
    end
  elseif lowest and ref then
    if lowest < ref * A.SELL_DUMP then
      unit, market = math.floor(ref * A.SELL_UNDERCUT), ref
      reason = "самый дешёвый лот выставлен почти даром, не опускаюсь до него: ниже рынка Аукционатора"
    elseif lowest > ref * A.SELL_FAR then
      unit, market = math.floor(ref * A.SELL_UNDERCUT), ref
      reason = "ниже рынка Аукционатора: дешёвые лоты сильно дороже рынка"
    else
      local under = math.floor(lowest) - 1
      if under <= ref then
        unit, reason = under, "на 1м ниже минимальной цены"
      else
        unit, reason = math.floor(ref), "по рынку Аукционатора"
      end
      market = math.min(lowest, ref)
    end
  elseif lowest then
    unit, market = math.floor(lowest) - 1, lowest
    reason = "на 1м ниже минимальной цены"
  elseif ref then
    unit, market = math.floor(ref * A.SELL_UNDERCUT), ref
    reason = "ниже рынка Аукционатора, других лотов нет"
  else
    unit, market = floor, nil
    reason = "нет цены рынка"
  end
  if unit < 1 then unit = 1 end
  local vendorInstead = false
  if vendor > 0 and market and floor > market then
    vendorInstead = true
  end
  if unit < floor then
    unit = floor
    reason = reason .. ", но не ниже цены торговца с комиссией и залогом"
  end
  return unit, reason, { lowest = lowest, ref = ref, refName = refName, floor = floor,
    market = market, mode = mode, vendorInstead = vendorInstead }
end

function A.SellPrice(prof, st)
  local unit = A.ChooseSellUnit(prof, st)
  return unit * st.count, unit
end

-- After a sell scan: should this item go to the vendor because the floor is above the market?
function A.SellFloorAboveMarket(prof, st)
  local _, _, info = A.ChooseSellUnit(prof, st)
  return info.vendorInstead
end

-- Post one stack from bags. Call only from a click handler.
-- Largest uniform lot arrangement that fits the available gold.
function A.FitDeposit(total, stackSize, maxStack, have, depositFn, single)
  local lo, hi = 0, math.max(0, total)
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if depositFn(mid) <= have then lo = mid else hi = mid - 1 end
  end
  if lo < 1 then return 0, 0, 0 end
  if single then
    local n = math.min(lo, math.max(1, stackSize))
    return n, 1, n
  end
  maxStack = math.max(1, maxStack or stackSize or 1)
  if stackSize > 0 and lo % stackSize == 0 then
    return stackSize, lo / stackSize, lo
  end
  -- Keep posting full stacks while at least one fits; otherwise post one smaller stack.
  if lo < math.max(1, stackSize) then
    return lo, 1, lo
  end
  -- Find equally sized lots that use as many of the affordable units as possible.
  local bestSize, bestNum = stackSize, math.floor(lo / stackSize)
  for size = math.min(maxStack, lo), 2, -1 do
    local num = math.floor(lo / size)
    if size * num > bestSize * bestNum then
      bestSize, bestNum = size, num
      if bestSize * bestNum == lo then break end
    end
  end
  return bestSize, bestNum, bestSize * bestNum
end

-- Deposits still needed for items whose sale price has already been checked.
function A.PendingDeposit(plan)
  local Sell = VP.Sell
  plan = plan or VP.plan
  if not plan or not A.IsOpen() or not Sell or not Sell.AHEnabled() then return 0 end
  if not ((VP.Earn and VP.Earn.On()) or Sell.SellFirst()) then return 0 end
  if not A.pendingPost and not A.sellRequested and not (A.sell and A.sell.scanned) then return 0 end
  local ah = Sell.SellFirst() and Sell.AllAHStacks(plan) or Sell.Surplus(plan)
  if not Sell.SellFirst() and VP.Earn and VP.Earn.On() and VP.Earn.SaleStacks then
    ah = VP.Earn.SaleStacks(plan, ah)
  end
  local totals = {}
  if VP.SellRules and VP.SellRules.Postable then ah = VP.SellRules.Postable(ah or {}) end
  for _, o in ipairs(ah or {}) do
    local active = A.sell and A.sell.id == o.id and A.sell.scanned
    local scanned = A.pendingPost == o.id or (A.sellRequested and A.sellRequested[o.id]) or active
    if scanned then
      local e = totals[o.id] or { n = 0, vendor = o.vendor }
      e.n = e.n + (o.sell or o.count or 0)
      totals[o.id] = e
    end
  end
  local deposit = 0
  for id, e in pairs(totals) do
    local c = A.CachedSellScan(id)
    local market = c and c.lowestUnit
    if not market and A.sell and A.sell.id == id then market = A.sell.lowestUnit end
    if not market or market <= 0 or Sell.Where(plan.prof, id, e.n, e.vendor, market) == "ah" then
      deposit = deposit + Sell.Deposit(id, e.n, e.vendor)
    end
  end
  return deposit
end

function A.DailyDepositBlock(itemID, cost, plan, forceDaily)
  if not itemID or not cost or not GetMoney then return nil end
  local daily = forceDaily or (VP.Daily and VP.Daily.Need and VP.Daily.Need(itemID) > 0)
    or (VP.CookDaily and VP.CookDaily.Need and VP.CookDaily.Need(itemID) > 0)
  if not daily then return nil end
  local deposit = A.PendingDeposit(plan)
  if deposit > 0 and GetMoney() - cost < deposit then
    return "Нужно оставить " .. VP.Money(deposit) .. " на залог. У аукционера сначала выставь предметы на продажу, затем купи реагенты для ежедневки"
  end
  return nil
end

function A.NecklaceSaleBlock(id, amount)
  local N = VP.Necklace
  if not N or not VP.plan then return nil end
  if id ~= N.gem and id ~= N.damaged and id ~= N.product then return nil end
  local s = N.Status(VP.plan)
  local incoming = N.IncomingNecklaces and id == N.gem and N.IncomingNecklaces() or 0
  if incoming > 0 then
    local bags = tonumber(VP.plan.bags and VP.plan.bags[id]) or 0
    local keep = incoming + (s and s.repairs or 0)
    if bags - (tonumber(amount) or 0) < keep then
      return "Не выставляю: предмет нужен для задания Починка ожерелья."
    end
  end
  if not s then return nil end
  if id ~= N.gem or (s.repairs > 0 and (tonumber(amount) or 0) > math.max(0, s.bags - s.repairs - s.other)) then
    return "Не выставляю: предмет нужен для задания Починка ожерелья."
  end
  return nil
end


-- 0.12.17: lot size by how buyers buy the item.
-- Observed AH lot sizes from sell scans (most common), otherwise category defaults:
-- epic/rare gems and gear: 1; other gems 1; potions/flasks/elixirs 5;
-- trade goods (dust, essence, ore, bars, herbs, cloth) 20 or full stack.
local function itemQualityClass(id)
  local _, _, q, _, _, class, sub = VP.Safe(GetItemInfo, id)
  return tonumber(q), class, sub
end

function A.PreferredLotSize(id, maxStack)
  maxStack = math.max(1, tonumber(maxStack) or 1)
  local sizes = A.lotSizes and A.lotSizes[id]
  if sizes then
    local best, bestN = nil, 0
    for size, n in pairs(sizes) do
      size = tonumber(size)
      if size and size >= 1 and (n > bestN or (n == bestN and best and size < best)) then best, bestN = size, n end
    end
    if best then
      -- If observed buyers/listings use stacks, increase the lot to the configured maximum.
      if best > 1 and A.Option then
        local cap = A.Option("ahMaxLot")
        if cap > best then
          return math.min(cap, maxStack), "покупают пачками; максимум в лоте " .. cap
        end
      end
      return math.min(best, maxStack), "как чаще всего выставлено на аукционе (" .. bestN .. ")"
    end
  end
  local q, class, sub = itemQualityClass(id)
  local gem = class == "Самоцветы" or class == "Gem"
  if gem then
    return 1, "самоцветы продаются поштучно"
  end
  if class == "Оружие" or class == "Weapon" or class == "Доспехи" or class == "Armor" then
    return 1, "экипировка продаётся поштучно"
  end
  if q and q >= 3 then return 1, "редкий предмет продаётся поштучно" end
  local isPotion = sub and (sub:find("Зель", 1, true) or sub:find("Настой", 1, true) or sub:find("Эликсир", 1, true)
    or sub:find("Potion", 1, true) or sub:find("Flask", 1, true) or sub:find("Elixir", 1, true))
  if isPotion then return math.min(5, maxStack), "зелья/настои обычно по 5" end
  if class == "Хозяйственные товары" or class == "Trade Goods" or class == "Расходуемые" or class == "Consumable" then
    return math.min(20, maxStack), "ходовые товары обычно пачками по 20"
  end
  return math.min(maxStack, 20), "по умолчанию"
end

-- Failed posts: back off instead of retrying the same post.
A.postFails = A.postFails or {}
function A.PostBlocked(id)
  local f = A.postFails[id]
  if not f then return nil end
  local now = GetTime and GetTime() or 0
  if now < (f.until_ or 0) then return f.reason end
  return nil
end

function A.PostOne(prof, st)
  if not VP.IsActive() or not A.IsOpen() then return false, "Открой аукцион" end
  local necklaceBlock = st and A.NecklaceSaleBlock(st.id, st.sell or st.count)
  if necklaceBlock then return false, necklaceBlock end
  local illiquid = st and VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(st.id)
  if illiquid then
    if A.pendingPost == st.id then A.pendingPost = nil end
    return false, VP.SellRules.IlliquidText(st.id)
  end
  local blocked = st and A.PostBlocked(st.id)
  if blocked then return false, blocked end
  if A.CheckPosting() then
    return false, "Выставляю " .. tostring(A.posting.stacks or 1) .. " лот(ов)"
  end
  local Sell = VP.Sell
  local splitBusy = Sell and Sell.SplitStatus and Sell.SplitStatus()
  if splitBusy then return false, splitBusy end
  if not PickupContainerItem or not ClickAuctionSellItemButton or not StartAuction then
    return false, "Аукцион не поддерживает выставление предметов"
  end
  local link = VP.Safe(GetContainerItemLink, st.bag, st.slot)
  local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
  local _, count, locked = VP.Safe(GetContainerItemInfo, st.bag, st.slot)
  if id ~= st.id or (tonumber(count) or 0) ~= st.count or (locked and locked ~= 0) then
    -- 0.11.4: the stack may have moved or been split since the offer was built. Find it again by item id.
    local found
    for bag = 0, (NUM_BAG_SLOTS or 4) do
      local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
      for slot = 1, slots do
        local l2 = VP.Safe(GetContainerItemLink, bag, slot)
        local id2 = type(l2) == "string" and tonumber((l2:match("item:(%d+)"))) or nil
        local _, c2, lk2 = VP.Safe(GetContainerItemInfo, bag, slot)
        if id2 == st.id and not (lk2 and lk2 ~= 0) then
          local c = tonumber(c2) or 0
          if c == st.count and not (found and found.same) then
            found = { bag = bag, slot = slot, count = c, same = true }
          elseif not found then
            found = { bag = bag, slot = slot, count = c, same = false }
          end
        end
      end
    end
    if not found then
      if VP.Debug then VP.Debug.Add("post: " .. tostring(st.name or st.id) .. " больше нет в сумке, пропускаю") end
      return false, "skip"
    end
    if VP.Debug then
      VP.Debug.Add("post: " .. tostring(st.name or st.id) .. " переложен, новый слот " .. found.bag .. ":" .. found.slot)
    end
    st.bag, st.slot = found.bag, found.slot
    if not found.same and found.count and found.count > 0 then
      st.count = found.count
      st.sell = found.count
    end
  end
  if CursorHasItem and CursorHasItem() then
    return false, "Сначала положи предмет из курсора в сумку"
  end
  local before = sellSlot()
  if before then
    -- Something is already in the sell slot: do not replace it silently.
    return false, "В ячейке продажи аукциона уже лежит предмет. Забери его, затем нажми ЛКМ"
  end
  -- Capture the allowed surplus before the item is locked in the auction sell slot.
  local preAllowed, beforeTotal, isMaterial
  if VP.plan and Sell and Sell.Surplus then
    local fresh = Sell.FreshPlan and Sell.FreshPlan(VP.plan) or VP.plan
    local ah = Sell.Surplus(fresh)
    if Sell.SellFirst and Sell.SellFirst() and Sell.AllAHStacks then
      ah = Sell.AllAHStacks(fresh)
    elseif VP.Earn and VP.Earn.On() then
      ah = VP.Earn.SaleStacks(fresh, ah)
    end
    local current
    local sum = 0
    for _, o in ipairs(ah) do
      if o.id == st.id then
        sum = sum + (o.sell or o.count or 0)
        if o.bag == st.bag and o.slot == st.slot then current = o end
      end
    end
    if not current then
      for _, o in ipairs(ah) do
        if not current and o.id == st.id and not o.locked then current = o end
      end
      if current then
        st.bag, st.slot = current.bag, current.slot
        st.count = current.count
        st.sell = current.sell or current.count
      end
    end
    if not current then
      if VP.Debug then VP.Debug.Add("post: " .. tostring(st.name or st.id) .. " больше не предлагается к продаже, пропускаю") end
      return false, "skip"
    end
    if current.partial then
      local ready, why
      if A.postBatch then
        st.bag, st.slot, st.count = current.bag, current.slot, current.count
        A.postBatch.partial = true
        ready, why = A.BatchPrepare(prof, st, current.sell)
        A.postBatch.partial = nil
        if not ready then return false, why end
        if why == "split" then return true, "Отделяю часть стопки" end
      else
        return Sell.SplitSurplus(fresh, current, "ah")
      end
    end
    isMaterial = not Sell.Products(fresh.prof)[st.id]
    if VP.Earn and VP.Earn.On() and VP.Earn.IsEarnSale(st.id) then isMaterial = false end
    -- Extra sell-first stacks (enchanting mats, scrolls, cuts) are not limited by JC leftover,
    -- unless the jewelcrafting route still needs this material.
    if current.rawEarn then
      isMaterial = false
    elseif current.enchanting or current.scroll or current.earnCut then
      local jcNeeds = false
      local jcPlan = fresh
      if fresh.prof ~= VP.professions.jc and VP.Planner and VP.Planner.Build then
        jcPlan = VP.Planner.Build("jc")
      end
      if Sell.JCRouteNeeds then
        jcNeeds = Sell.JCRouteNeeds(st.id, jcPlan)
      elseif Sell.IsJCMaterial and Sell.IsJCMaterial(st.id)
          and (tonumber(jcPlan.leftover and jcPlan.leftover[st.id]) or 0) <= 0
          and not (VP.professions.jc and Sell.Products(VP.professions.jc)[st.id]) then
        jcNeeds = true
      end
      if not jcNeeds then isMaterial = false end
    end
    preAllowed = sum
    if isMaterial then
      preAllowed = math.min(sum, math.floor(tonumber(fresh.leftover and fresh.leftover[st.id]) or 0))
      beforeTotal = Sell.TotalInBags(st.id)
    end
    if preAllowed <= 0 or (isMaterial and st.count > preAllowed) then
      if VP.Debug then VP.Debug.Add("post: " .. tostring(st.name or st.id) .. " больше нельзя выставить как предложено, пропускаю") end
      return false, "skip"
    end
  elseif st.partial then
    if VP.Debug then VP.Debug.Add("post: частичный стак изменился, пропускаю") end
    return false, "skip"
  end
  if A.postBatch then
    local ready, why = A.BatchPrepare(prof, st, preAllowed or st.sell or st.count)
    if not ready then return false, why end
    if why == "split" then return true, "Отделяю часть стопки" end
  end
  local inventoryBefore = Sell and Sell.TotalInBags and Sell.TotalInBags(st.id) or nil
  PickupContainerItem(st.bag, st.slot)
  ClickAuctionSellItemButton()
  local placed = sellSlot()
  if not placed or placed.count ~= st.count then
    if placed then ClickAuctionSellItemButton() end
    if ClearCursor then ClearCursor() end
    return false, "Не удалось положить предмет в ячейку продажи. Открой вкладку аукциона и нажми ЛКМ ещё раз"
  end
  local unit, priceReason, priceInfo = A.ChooseSellUnit(prof, st)
  local stackSize = st.count
  local numStacks = 1
  local sellCount, stackCount, totalCount
  if GetAuctionSellItemInfo then
    local _, _, c, _, _, _, _, sc, tc = VP.Safe(GetAuctionSellItemInfo)
    sellCount, stackCount, totalCount = tonumber(c), tonumber(sc), tonumber(tc)
  end
  -- Count surplus from the bags before placing the item: the sell slot may report
  -- only the placed item, while totalCount may include items still needed by the route.
  local maxAllowed = preAllowed or st.sell or st.count
  local available = maxAllowed
  local maxStack = stackCount or (VP.Space and VP.Space.StackSize(st.id)) or st.count
  if not maxStack or maxStack < 1 then maxStack = st.count end
  -- Unknown stack size must not turn a material stack into single items.
  if maxStack <= 1 and (sellCount or st.count or 1) > 1 then
    maxStack = sellCount or st.count
  end
  if maxStack <= 1 then
    stackSize = 1
    numStacks = math.max(1, available)
  else
    stackSize = math.min(maxStack, available)
    numStacks = math.max(1, math.floor(available / stackSize))
    if numStacks < 1 then numStacks = 1 end
  end
  if A.singleOnly and A.singleOnly[st.id] and numStacks > 1 then
    stackSize = math.min(st.count, maxAllowed)
    numStacks = 1
  end
  -- 0.12.17: choose lot size; never post one big stack of expensive items.
  do
    local want, why = A.PreferredLotSize(st.id, maxStack)
    local fails = A.postFails[st.id]
    if fails and (fails.n or 0) > 0 then want, why = 1, "прошлая попытка не удалась, выставляю поштучно" end
    -- Liquidity: if this item keeps coming back unsold, shrink lots to singles.
    if VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(st.id) == "ask" then want = 1 end
    want = math.max(1, math.min(want, available))
    if want < stackSize or stackSize * numStacks > available then
      stackSize = want
    end
    numStacks = math.max(1, math.floor(available / stackSize))
    local q = itemQualityClass(st.id)
    local maxLots = (q and q >= 3) and 5 or 10
    if numStacks > maxLots then numStacks = maxLots end
    A.lastLotChoice = { id = st.id, size = stackSize, lots = numStacks, why = why }
    if VP.Debug then
      VP.Debug.Add("размер лота " .. tostring(st.name) .. ": " .. stackSize .. " x " .. numStacks .. " лот(ов), " .. tostring(why))
    end
  end
  local buyout = unit * stackSize
  local bid = math.max(1, math.floor(buyout * 0.95))
  if bid > buyout then bid = buyout end
  local duration = VP.AuctionDuration()
  local deposit = 0
  if CalculateAuctionDeposit then
    -- WotLK 3.3.5a signature: CalculateAuctionDeposit(runTime, totalCount)
    deposit = tonumber((VP.Safe(CalculateAuctionDeposit, duration, stackSize * numStacks))) or 0
  end
  local reducedDeposit = false
  if GetMoney and GetMoney() < deposit then
    local have = GetMoney()
    local function dep(n)
      return tonumber((VP.Safe(CalculateAuctionDeposit, duration, n))) or 0
    end
    local single = A.singleOnly and A.singleOnly[st.id]
    local size, num, fitted = A.FitDeposit(stackSize * numStacks, stackSize, maxStack, have, dep, single)
    if fitted < 1 then
      ClickAuctionSellItemButton()
      if ClearCursor then ClearCursor() end
      return false, "Не хватает золота на залог даже за " .. tostring(st.name) .. " x1: нужно " .. VP.Money(dep(1))
        .. ". Получи золото у торговца или с почты, затем вернись к аукционеру"
    end
    stackSize, numStacks = size, num
    deposit = dep(fitted)
    buyout = unit * stackSize
    bid = math.max(1, math.floor(buyout * 0.95))
    if bid > buyout then bid = buyout end
    reducedDeposit = true
  end
  if A.postBatch then
    numStacks = 1
    if A.postBatch.direct then stackSize = math.min(stackSize, A.postBatch.direct) end
    stackSize = math.min(stackSize, st.count)
    buyout = unit * stackSize
    bid = math.max(1, math.floor(buyout * 0.95))
  end
  -- Duration follows the option. WotLK 3.3.5 also accepts stack size and number of stacks.
  local postedCount = stackSize * numStacks
  local now = GetTime and GetTime() or 0
  A.posting = { duration = duration, id = st.id, name = st.name, stackSize = stackSize, stacks = numStacks, at = now, before = inventoryBefore,
    expected = postedCount, removed = 0, progressAt = now }
  if VP.Earn and VP.Earn.TrackPosted then VP.Earn.TrackPosted(st.id) end
  if A.postBatch then A.BatchSent(A.posting) end
  StartAuction(bid, buyout, duration, stackSize, numStacks)
  if inventoryBefore == nil and numStacks == 1 then A.posting = nil end
  if isMaterial and beforeTotal then
    Sell.TrackRemoval(st.id, beforeTotal, postedCount, "ah")
  end
  if A.posting and inventoryBefore then
    A.CheckPosting()
    if A.posting then ensurePoll() end
  end
  log("post request " .. tostring(st.name) .. " surplus=" .. tostring(maxAllowed)
    .. " slot=" .. tostring(sellCount) .. " total=" .. tostring(totalCount)
    .. " stackSize=" .. tostring(stackSize) .. " numStacks=" .. tostring(numStacks))
  local db = VP.InitDB()
  db.ahPosted = db.ahPosted or {}
  db.ahPosted[#db.ahPosted + 1] = { id = st.id, count = postedCount, buyout = buyout, at = time and time() or 0 }
  while #db.ahPosted > 50 do table.remove(db.ahPosted, 1) end
  A.status = "Выставлено: " .. st.name .. " x" .. postedCount .. " за " .. VP.Money(buyout) .. " (" .. VP.Money(unit) .. "/шт), " .. (duration == 3 and "48 ч" or "24 ч")
  if reducedDeposit then
    A.status = A.status .. ". Меньше, потому что не хватает золота на залог за всё количество"
  end
  if postedCount >= maxAllowed then
    if A.pendingPost == st.id then A.pendingPost = nil end
    if A.sellRequested then A.sellRequested[st.id] = nil end
  end
  log("posted " .. st.name .. " x" .. postedCount .. " stacks=" .. tostring(numStacks) .. " buyout=" .. tostring(buyout)
    .. " unit=" .. tostring(unit) .. " mode=" .. tostring(priceInfo.mode) .. " lowest=" .. tostring(priceInfo.lowest)
    .. " ref=" .. tostring(priceInfo.ref) .. " floor=" .. tostring(priceInfo.floor) .. ": " .. tostring(priceReason))
  -- Keep the scan so the same item is not rescanned within 60 seconds.
  if A.sell and A.sell.scanned then
    A.sellCache = A.sellCache or {}
    A.sellCache[st.id] = { lowestUnit = A.sell.lowestUnit, at = A.sell.scannedAt or (time and time() or 0) }
  end
  A.sell = nil
  return true, A.status
end

-- Bulk purchase authorization ----------------------------------------------

function A.BulkState()
  local db = VP.InitDB()
  if type(db.bulk) ~= "table" then db.bulk = {} end
  return db.bulk
end

function A.BulkEstimate(plan)
  local total, unknown, rows = 0, 0, {}
  if not plan.bulk then return 0, 0, rows end
  local ids = {}
  for id, n in pairs(plan.bulk.buy) do if n > 0 then ids[#ids + 1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local n = plan.bulk.buy[id]
    local price = VP.Planner.Price(plan.prof, id)
    if price then total = total + price * n else unknown = unknown + 1 end
    rows[#rows + 1] = { id = id, count = n, price = price, name = VP.Planner.ItemName(plan.prof, id) }
  end
  return total, unknown, rows
end

function A.BulkAuthorized(plan)
  if VP.InitDB().shoppingSteps ~= nil then return true end
  local b = A.BulkState()
  if not plan.bulk or not b.auth then return false end
  return b.authTarget == plan.bulk.target
end

-- Ask once before bulk shopping starts. Returns true if the click was consumed.
function A.BulkNeedsConfirm(plan)
  if not plan or not VP.UI.BulkShopping(plan) then return false end
  if A.BulkAuthorized(plan) then return false end
  if not A.IsOpen() then return false end
  if not StaticPopupDialogs or not StaticPopup_Show then return false end
  local total, unknown, rows = A.BulkEstimate(plan)
  local lines = {}
  for i, r in ipairs(rows) do
    if i > 12 then lines[#lines + 1] = "и ещё " .. (#rows - 12); break end
    lines[#lines + 1] = r.name .. " x" .. r.count .. (r.price and (" - " .. VP.Money(r.price * r.count)) or " - цена ?")
  end
  local limit = math.floor(total * 1.15)
  local text = "Закупить всё до " .. plan.bulk.target .. "?\n" .. table.concat(lines, "\n")
    .. "\nОценка по Аукционатору: " .. VP.MoneyFull(total)
    .. (unknown > 0 and (" + нет цены для " .. unknown .. " " .. VP.Plural(unknown, "товара", "товаров", "товаров")) or "")
    .. "\nРазрешить траты до " .. VP.MoneyFull(limit) .. " (оценка + 15%)."
  local target = plan.bulk.target
  StaticPopupDialogs["VIBEPROF_BULK_CONFIRM"] = {
    text = "%s",
    button1 = "Закупить",
    button2 = "Отмена",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
      if not VP.IsActive() then return end
      local b = A.BulkState()
      b.auth = true
      b.authTarget = target
      b.budget = limit
      b.spent = 0
      VP.RequestUpdate()
    end,
  }
  VP.UI.ShowConfirmPopup("VIBEPROF_BULK_CONFIRM", text)
  A.status = "Подтверди закупку в окне"
  return true
end

VP.On("AUCTION_MULTISELL_START", function()
  if A.posting then A.posting.started = true end
end)
VP.On("AUCTION_MULTISELL_UPDATE", function(_, done, total)
  if not A.posting then return end
  if tonumber(done) and tonumber(total) and tonumber(done) >= tonumber(total) then
    if A.posting.before and A.posting.expected then
      -- The bags may update after this event; keep waiting until they do.
      A.posting.ended = true
      A.posting.progressAt = GetTime and GetTime() or 0
      A.CheckPosting()
    else
      A.posting = nil
    end
    VP.RequestUpdate()
  end
end)
VP.On("AUCTION_MULTISELL_FAILURE", function()
  local p = A.posting
  if p then
    if (p.stacks or 1) > 1 then
      A.singleOnly = A.singleOnly or {}
      A.singleOnly[p.id] = true
    end
    local Sell = VP.Sell
    local r = Sell and Sell.removing and Sell.removing[p.id]
    if p.before and r and r.where == "ah" and r.before == p.before then Sell.removing[p.id] = nil end
  end
  A.posting = nil
  A.status = "Не получилось выставить лоты"
  VP.RequestUpdate()
end)

-- 0.13.23: sequential auctions from one launcher click.
do
  local function now() return GetTime and GetTime() or 0 end
  local function blog(s) if VP.Debug and VP.Debug.Add then VP.Debug.Add(s) end end
  local function copy(t)
    local c = {}
    for k, v in pairs(t or {}) do c[k] = v end
    return c
  end
  local function slot(b, s)
    local link = VP.Safe(GetContainerItemLink, b, s)
    local _, c = VP.Safe(GetContainerItemInfo, b, s)
    return type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil, tonumber(c) or 0
  end

  function A.Option(key)
    local v = tonumber(VP.InitDB()[key]) or 10
    return math.max(1, math.min(50, math.floor(v)))
  end

  function A.PostLimit()
    if A.batchFallback then return 1 end
    return A.Option("ahPostPerClick")
  end

  local timer
  local function finish(reason)
    local q = A.postBatch
    if not q then return end
    A.postBatch = nil
    if timer then timer:Hide() end
    blog("post batch finished: " .. tostring(q.sent) .. "/" .. tostring(q.max) .. (reason and (" (" .. reason .. ")") or ""))
    A.status = "Выставлено лотов: " .. tostring(q.done) .. (reason and (". " .. reason) or "")
    if VP.RequestUpdate then VP.RequestUpdate() end
  end

  local function fallback(reason)
    A.batchFallback = true
    blog("post batch fallback: " .. reason .. "; next clicks post one auction")
    finish("по одному лоту за клик: " .. reason)
  end

  function A.BatchRoom(id)
    local q, E = A.postBatch, VP.Earn
    if not q or not E or not E.On or not E.On() then return nil end
    local isCut = false
    for _, c in ipairs(VP.EarnCuts or {}) do if c.item == id then isCut = true; break end end
    if not isCut then return nil end
    if q.base[id] == nil then
      q.base[id] = math.max((E.posted and tonumber(E.posted[id])) or 0,
        (E.LiquidityActive and tonumber(E.LiquidityActive(id))) or 0)
      q.used[id] = 0
    end
    local active = math.max(q.base[id] + q.used[id], (E.posted and tonumber(E.posted[id])) or 0,
      (E.LiquidityActive and tonumber(E.LiquidityActive(id))) or 0)
    return math.max(0, E.EffectiveMax(id) - active)
  end

  local function splitReady(sp)
    local id, c = slot(sp.st.bag, sp.st.slot)
    local sid, sc = slot(sp.bag, sp.slot)
    local _, _, dl = VP.Safe(GetContainerItemInfo, sp.st.bag, sp.st.slot)
    local _, _, sl = VP.Safe(GetContainerItemInfo, sp.bag, sp.slot)
    local function locked(v) return v and v ~= 0 end
    return id == sp.st.id and c == sp.st.count and sid == sp.st.id and sc == sp.remaining
      and not locked(dl) and not locked(sl)
      and not (VP.Sell.CursorBusy and VP.Sell.CursorBusy())
  end

  -- Prepare exactly one lot, splitting into an empty bag slot when necessary.
  function A.BatchPrepare(prof, st, allowed)
    local q = A.postBatch
    local t = { VP.Safe(GetItemInfo, st.id) }
    local maxStack = tonumber(t[8]) or 1
    if maxStack <= 1 and st.count > 1 then maxStack = st.count end
    local want = A.PreferredLotSize(st.id, math.max(1, maxStack))
    local fails = A.postFails[st.id]
    if fails and (fails.n or 0) > 0 then want = 1 end
    want = math.max(1, math.min(want, allowed or st.count))
    local room = A.BatchRoom(st.id)
    if room then
      if room <= 0 then return false, "Достигнут максимум на аукционе: " .. tostring(st.name or st.id) end
      want = math.min(want, room)
    end
    q.want = want
    q.direct = nil
    if st.count <= want then return true end
    local S = VP.Sell
    if S.CursorBusy and S.CursorBusy() then return false, "Сначала положи предмет из курсора в сумку" end
    local b, s
    if SplitContainerItem then b, s = S.SplitDestination(prof, st.id, st.bag) end
    if not b then
      -- No free bag slot: WotLK can still post one smaller lot from a fully sellable stack.
      if not q.partial and (allowed or st.count) >= st.count then
        q.direct = want
        return true
      end
      return false, S.NoSplitSpace(st)
    end
    local srcBag, srcSlot, srcCount = st.bag, st.slot, st.count
    local dest = copy(st)
    dest.bag, dest.slot, dest.count, dest.sell, dest.partial = b, s, want, want, nil
    local sp = { st = dest, at = now(), bag = srcBag, slot = srcSlot, remaining = srcCount - want }
    q.split = sp
    if VP.Bags and VP.Bags.Pause then VP.Bags.Pause(1) end
    SplitContainerItem(srcBag, srcSlot, want)
    local destId = slot(b, s)
    if not destId then PickupContainerItem(b, s) end
    if S.CursorBusy and S.CursorBusy() then
      local kind, cid = VP.Safe(GetCursorInfo)
      if not GetCursorInfo or (kind == "item" and tonumber(cid) == st.id) then
        PickupContainerItem(srcBag, srcSlot)
      end
      q.split = nil
      return false, "Не получилось отделить часть стопки. Проверь сумки"
    end
    if splitReady(sp) then
      q.split = nil
      st.bag, st.slot, st.count, st.sell, st.partial = b, s, want, want, nil
      return true
    end
    return true, "split"
  end

  function A.BatchSent(p)
    local q = A.postBatch
    if not q then return end
    q.sent = q.sent + 1
    q.current = p
    q.at = now()
    q.event = nil
    q.used[p.id] = (q.used[p.id] or 0) + p.expected
  end

  local function nextStack(q)
    local S = VP.Sell
    local plan = VP.plan and (S.FreshPlan and S.FreshPlan(VP.plan) or VP.plan)
    if not plan then return nil end
    local list = S.Surplus(plan)
    if S.SellFirst and S.SellFirst() and S.AllAHStacks then
      list = S.AllAHStacks(plan)
    elseif VP.Earn and VP.Earn.On() then
      list = VP.Earn.SaleStacks(plan, list)
    end
    if VP.SellRules and VP.SellRules.Postable then list = VP.SellRules.Postable(list) end
    local same, other
    for _, o in ipairs(list) do
      local room = A.BatchRoom(o.id)
      if not o.locked and not A.PostBlocked(o.id) and (room == nil or room > 0) then
        if o.id == q.lastId then
          same = same or o
        elseif not other then
          local c = A.CachedSellScan and A.CachedSellScan(o.id)
          if c or (A.sell and A.sell.id == o.id and A.sell.scanned) then other = o end
        end
      end
    end
    local o = same or other
    return o and copy(o) or nil
  end

  local function submit(q, st)
    q.busy = true
    local before = q.sent
    q.st = st
    local okCall, ok, msg = pcall(A.PostOne, q.prof, st)
    q.busy = false
    if not okCall then
      fallback("ошибка выставления: " .. tostring(ok))
      return false, tostring(ok)
    end
    if q.sent > before then
      q.lastId = st.id
    elseif not (ok and q.split) then
      if A.postBatch == q then finish(type(msg) == "string" and msg or "больше нечего выставлять") end
    end
    return ok, msg
  end

  function A.BatchTick()
    local q = A.postBatch
    if not q or q.busy then return end
    if not A.IsOpen() or not VP.IsActive() or (VP.InCombat and VP.InCombat()) then
      finish("выставление остановлено")
      return
    end
    if q.split then
      local sp = q.split
      if splitReady(sp) then
        q.split = nil
        submit(q, sp.st)
      elseif now() - sp.at >= 3 then
        finish("не удалось отделить часть стопки")
      end
      return
    end
    local p = q.current
    if not p then return end
    local removed = p.before and VP.Sell.TotalInBags and (p.before - VP.Sell.TotalInBags(p.id)) or 0
    local confirmed = removed >= p.expected or (p.before == nil and q.event)
    if not confirmed then
      if now() - q.at >= 3 then
        if A.posting == p then A.CheckPosting() end
        fallback("нет подтверждения за 3 с")
      elseif not A.posting and q.failed then
        fallback("аукцион не создан")
      end
      return
    end
    q.done = q.done + 1
    q.current = nil
    A.CheckPosting()
    if q.sent >= q.max then finish(); return end
    if VP.Sell.SplitStatus and VP.Sell.SplitStatus() then
      -- The confirmed lot has left the bags; stop rather than risk a duplicate.
      finish("ждём обновления сумок")
      return
    end
    local st = nextStack(q)
    if not st then finish(); return end
    submit(q, st)
    if A.postBatch == q and q.current then
      local p2 = q.current
      if p2.before and VP.Sell.TotalInBags(p2.id) <= p2.before - p2.expected then A.BatchTick() end
    end
  end

  function A.PostBatch(prof, st)
    if A.postBatch then return false, "Выставляю лоты, подожди" end
    local max = A.PostLimit()
    local q = { prof = prof, max = max, sent = 0, done = 0, base = {}, used = {}, lastId = st.id, at = now() }
    A.postBatch = q
    if CreateFrame then
      if not timer then
        timer = CreateFrame("Frame", "VibeAIToolsPostBatch")
        timer:SetScript("OnUpdate", function() A.BatchTick() end)
      end
      timer:Show()
    end
    local ok, msg = submit(q, copy(st))
    if A.postBatch == q then A.BatchTick() end
    if ok and q.sent > 0 then
      return true, "Выставление: до " .. tostring(max) .. " лот(ов) за клик"
    end
    return ok, msg
  end

  local function confirmEvent()
    local q = A.postBatch
    if q then
      q.event = true
      A.BatchTick()
    end
  end
  VP.On("NEW_AUCTION_UPDATE", confirmEvent)
  VP.On("AUCTION_OWNED_LIST_UPDATE", confirmEvent)
  VP.On("BAG_UPDATE", function() if A.postBatch then A.BatchTick() end end)
  VP.On("CHAT_MSG_SYSTEM", function(_, msg)
    if type(msg) ~= "string" then return end
    local low = msg:lower()
    if msg:find("Аукцион создан", 1, true) or msg:find("аукцион создан", 1, true) or low:find("auction created", 1, true)
        or (_G.ERR_AUCTION_STARTED and msg == _G.ERR_AUCTION_STARTED) then
      confirmEvent()
    end
  end)
  for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    VP.On(ev, function(_, addon, action)
      if A.postBatch then fallback(ev .. " " .. tostring(action or "")) end
    end)
  end
  VP.On("AUCTION_MULTISELL_FAILURE", function()
    if A.postBatch and A.postBatch.current then fallback("аукцион не создан") end
  end)
  VP.On("AUCTION_HOUSE_CLOSED", function()
    if A.postBatch then finish("аукцион закрыт") end
  end)
end
