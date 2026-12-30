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
function A.Search(prof, itemID)
  local name = VP.Planner.ItemName(prof, itemID)
  A.itemID = itemID
  A.itemName = name
  A.results = nil
  A.confirm = nil
  A.scanInfo = nil
  local canQuery = true
  if CanSendAuctionQuery then
    local cq = CanSendAuctionQuery()
    canQuery = cq and true or false
  end
  if not canQuery then
    A.pendingQuery = itemID
    A.status = "Аукцион ещё не готов к поиску, нажми ещё раз через пару секунд."
    return false
  end
  A.pendingQuery = nil
  A.waiting = true
  A.queryAt = GetTime and GetTime() or 0
  A.status = "Ищу: " .. name
  QueryAuctionItems(name, nil, nil, 0, nil, nil, false, true)
  return true
end

-- If the auction list never arrives, stop waiting and allow a new search.
function A.CheckTimeout()
  if not A.waiting then return false end
  local t = GetTime and GetTime() or 0
  local age = t - (A.queryAt or t)
  if age >= A.QUERY_TIMEOUT or age < 0 then
    A.waiting = false
    A.resultsReady = nil
    A.results = nil
    A.scanInfo = nil
    A.confirm = nil
    A.status = "Аукцион не ответил, нажми ещё раз, чтобы искать заново."
    return true
  end
  return false
end

VP.On("AUCTION_ITEM_LIST_UPDATE", function()
  if not VP.IsActive() then return end
  if A.waiting and A.itemID then
    A.waiting = false
    A.resultsReady = true
  end
  VP.RequestUpdate()
end)

function A.ClearSession()
  A.results = nil
  A.resultsReady = nil
  A.waiting = false
  A.confirm = nil
  A.pendingQuery = nil
  A.scanInfo = nil
  A.itemID = nil
  A.itemName = nil
  A.queryAt = nil
  A.lastSearchOK = nil
end

VP.On("AUCTION_HOUSE_CLOSED", function()
  A.ClearSession()
end)
VP.On("AUCTION_HOUSE_SHOW", function()
  A.ClearSession()
end)

-- Called after scan results arrive (from refresh, no purchases here).
function A.CollectResults(prof, needed)
  if A.resultsReady and A.itemID then
    A.resultsReady = nil
    local lots, info = A.Scan(prof, A.itemID, needed)
    A.results = lots
    A.scanInfo = info
    if #lots == 0 then
      A.lastSearchOK = false
      if info.over then
        local o = info.over
        A.status = "Все лоты дороже потолка (" .. info.expensive .. " шт.), не покупаю. Дешевле всего: "
          .. VP.Money(o.unit) .. "/шт, на " .. VP.Money(o.excess) .. " выше потолка. Поднять потолок: /vibeprof cap " .. math.min(o.needPercent, 1000)
      else
        A.status = "Лотов с выкупом не найдено: " .. tostring(A.itemName)
      end
    else
      A.lastSearchOK = true
      A.status = nil
    end
  end
end

-- Buy the cheapest valid lot (call only from a click handler).
-- Returns true if a purchase was placed.
function A.Buy(prof, needed)
  if VP.Mail and VP.Mail.HasPending() then
    A.status = "Жду подтверждения предыдущей покупки."
    return false
  end
  if not A.results or #A.results == 0 then return false end
  -- Re-scan: indices may have changed since the last scan.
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
