-- VibeProf - Sell
-- Vendor helper: sells finished leveling products of the plan, never intermediates,
-- reagents, reserved gems, designs or anything outside the plan.
-- Selling happens only from a hardware click, and only while the merchant window is open.

local VP = _G.VibeProf
local S = {}
VP.Sell = S

S.MAX_PER_CLICK = 12
S.earned = 0

-- Items that are never sold even if they appear as products.
local NEVER = {
  [36923] = true, -- Кальцедоний (quest)
  [42225] = true, -- Око дракона
  [42154] = true, -- Ясное око дракона
  [41596] = true, -- Даларанский знак ювелира
  [20815] = true, -- Набор ювелира
}
-- Keep every Dragon's Eye cut, its design and its raw material.
for _, id in ipairs({ 42142, 42143, 42144, 42145, 42146, 42147, 42148, 42149, 42150, 42151, 42152, 42153, 42154, 42155, 42156, 42157, 42158, 36766, 36767, 42298, 42299, 42300, 42301, 42302, 42303, 42304, 42305, 42306, 42307, 42308, 42309, 42310, 42311, 42312, 42313, 42314, 42315, 49110 }) do NEVER[id] = true end


function S.IsOpen()
  return MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() and true or false
end

-- Final products of all plan recipes (including alternatives), minus intermediates.
function S.Products(prof)
  if prof._products then return prof._products end
  local products = {}
  for _, r in pairs(prof.recipes) do
    if r.item and not prof.crafted[r.item] then products[r.item] = true end
  end
  for id in pairs(NEVER) do products[id] = nil end
  for _, r in pairs(prof.recipes) do
    if r.design then products[r.design] = nil end
  end
  if prof.reserve then for id in pairs(prof.reserve) do products[id] = nil end end
  prof._products = products
  return products
end

-- Items that remaining steps (current and later) still use as reagents, directly or
-- through crafted intermediates.
function S.StillNeeded(plan)
  local prof = plan.prof
  local needed = {}
  local function add(id)
    if needed[id] then return end
    needed[id] = true
    local spell = prof.crafted[id]
    if spell then
      for _, rg in ipairs(prof.recipes[spell].reagents) do add(rg[1]) end
    end
  end
  for _, sp in ipairs(plan.steps or {}) do
    for _, part in ipairs(sp.parts) do
      for _, rg in ipairs(part.recipe.reagents) do add(rg[1]) end
    end
  end
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do if n > 0 then add(id) end end
  end
  -- All intermediates and raw reagents of every recipe are protected anyway.
  for id in pairs(prof.crafted) do needed[id] = true end
  for _, r in pairs(prof.recipes) do
    for _, rg in ipairs(r.reagents) do needed[rg[1]] = true end
  end
  return needed
end

local function vendorPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end

-- Returns list of { id, name, count, price (per item), total, slots = { {bag, slot, count, locked} } }
function S.BuildList(plan)
  local prof = plan.prof
  local products = S.Products(prof)
  local needed = S.StillNeeded(plan)
  local byId, order = {}, {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and products[id] and not needed[id] then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        local price = vendorPrice(id)
        if price > 0 then
          local e = byId[id]
          if not e then
            e = { id = id, name = VP.Planner.ItemName(prof, id), count = 0, price = price, total = 0, slots = {} }
            byId[id] = e
            table.insert(order, e)
          end
          count = tonumber(count) or 1
          table.insert(e.slots, { bag = bag, slot = slot, count = count, locked = locked and locked ~= 0 })
          if not (locked and locked ~= 0) then
            e.count = e.count + count
            e.total = e.total + price * count
          end
        end
      end
    end
  end
  local list, items, value, stacks = {}, 0, 0, 0
  for _, e in ipairs(order) do
    if e.count > 0 then
      table.insert(list, e)
      items = items + e.count
      value = value + e.total
      for _, s in ipairs(e.slots) do if not s.locked then stacks = stacks + 1 end end
    end
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list, items, value, stacks
end

-- Vendor list without stacks that should go to the auction house, plus surplus
-- materials that are better sold to the vendor.
function S.VendorList(plan)
  local list, items, value, stacks = S.BuildList(plan)
  local ah = S.Surplus(plan)
  local ahSlots = {}
  for _, st in ipairs(ah) do ahSlots[st.bag .. ":" .. st.slot] = true end
  local out = {}
  items, value, stacks = 0, 0, 0
  local seen = {}
  for _, e in ipairs(list) do
    local keep = { id = e.id, name = e.name, count = 0, price = e.price, total = 0, slots = {} }
    for _, sl in ipairs(e.slots) do
      if not ahSlots[sl.bag .. ":" .. sl.slot] then
        keep.slots[#keep.slots + 1] = sl
        if not sl.locked then
          keep.count = keep.count + sl.count
          keep.total = keep.total + sl.count * e.price
        end
      end
    end
    if keep.count > 0 then
      out[#out + 1] = keep
      seen[keep.id] = keep
      items = items + keep.count
      value = value + keep.total
      for _, sl in ipairs(keep.slots) do if not sl.locked then stacks = stacks + 1 end end
    end
  end
  local _, vend = S.Surplus(plan)
  local products = S.Products(plan.prof)
  for _, st in ipairs(vend) do
    if st.where == "vendor" and not products[st.id] and st.vendor > 0 then
      local e = seen[st.id]
      if not e then
        e = { id = st.id, name = st.name, count = 0, price = st.vendor, total = 0, slots = {} }
        seen[st.id] = e
        out[#out + 1] = e
      end
      e.slots[#e.slots + 1] = { bag = st.bag, slot = st.slot, count = st.sell, locked = false }
      e.count = e.count + st.sell
      e.total = e.total + st.sell * st.vendor
      items = items + st.sell
      value = value + st.sell * st.vendor
      stacks = stacks + 1
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out, items, value, stacks
end

-- Free slots in bags 0-4, counting every bag type. nil if the client cannot say.
function S.FreeSlots()
  if not GetContainerNumFreeSlots then return nil end
  local free = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n = tonumber((VP.Safe(GetContainerNumFreeSlots, bag))) or 0
    free = free + n
  end
  return free
end

-- AH-destined surplus that may be vendored only when bags are critically full.
-- Lowest vendor value first. Partial stacks are not split.
function S.EmergencyVendorList(plan)
  local ah = S.Surplus(plan)
  local out, items, value, stacks = {}, 0, 0, 0
  local seen = {}
  for _, st in ipairs(ah) do
    if not st.partial and (st.sell or 0) > 0 then
      local e = seen[st.id]
      if not e then
        e = { id = st.id, name = st.name, count = 0, price = st.vendor or 0, total = 0, slots = {}, emergency = true }
        seen[st.id] = e
        out[#out + 1] = e
      end
      e.slots[#e.slots + 1] = { bag = st.bag, slot = st.slot, count = st.sell, locked = false }
      e.count = e.count + st.sell
      e.total = e.total + st.sell * (st.vendor or 0)
      items = items + st.sell
      value = value + st.sell * (st.vendor or 0)
      stacks = stacks + 1
    end
  end
  table.sort(out, function(a, b)
    local av = a.count > 0 and a.total / a.count or 0
    local bv = b.count > 0 and b.total / b.count or 0
    if av ~= bv then return av < bv end
    return a.id < b.id
  end)
  return out, items, value, stacks
end

-- Sell up to MAX_PER_CLICK stacks. Call only from a click handler.
function S.Sell(plan)
  if not VP.IsActive() then return "Дождись окончания боя или выйди из подземелья, затем продай изделия от прокачки любому торговцу." end
  if not S.IsOpen() then return "Иди к любому торговцу: открой его окно и продай изделия от прокачки." end
  local list = S.VendorList(plan)
  local sold, value = 0, 0
  local n = 0
  for _, e in ipairs(list) do
    for _, s in ipairs(e.slots) do
      if not s.locked and n < S.MAX_PER_CLICK then
        if not S.IsOpen() then break end
        -- Re-check the slot still holds the same item.
        local link = VP.Safe(GetContainerItemLink, s.bag, s.slot)
        local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
        local _, _, locked = VP.Safe(GetContainerItemInfo, s.bag, s.slot)
        if id == e.id and not (locked and locked ~= 0) then
          UseContainerItem(s.bag, s.slot)
          n = n + 1
          sold = sold + s.count
          value = value + s.count * e.price
        end
      end
    end
  end
  S.earned = S.earned + value
  if n == 0 then return "Сумки полны: освободи место - нечего продавать автоматически." end
  local prefix = "Продано: "
  return prefix .. sold .. " шт. примерно за " .. VP.Money(value) .. ". Нажми ЛКМ по VibeProf, чтобы продолжить прокачку."
end

VP.On("MERCHANT_SHOW", function() S.open = true; VP.RequestUpdate() end)
VP.On("MERCHANT_CLOSED", function() S.open = false; VP.RequestUpdate() end)

-- Auction house selling -----------------------------------------------------

S.AH_CUT = 0.95          -- auction house keeps 5%
S.AH_MARGIN = 1.5        -- AH net must be at least 1.5x vendor value
S.AH_MARGIN_ADD = 10000  -- and at least 1 gold more
S.AH_FLOOR = 1.2         -- never post below 1.2x vendor price
S.DEPOSIT_RATE = 0.05    -- faction auction house deposit per 12h, share of vendor price
S.DEPOSIT_MULT = 2       -- 24h

function S.AHEnabled()
  local db = VP.InitDB()
  return db.sellAH ~= false
end

local function sellPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end
S.VendorPrice = sellPrice

-- Deposit for one stack of count items for 24h.
function S.Deposit(id, count, vendor)
  vendor = vendor or sellPrice(id)
  return math.floor(vendor * count * S.DEPOSIT_RATE * S.DEPOSIT_MULT)
end

-- Decide where one item goes. Returns "ah" or "vendor", ahNet, vendorTotal.
function S.Where(prof, id, count, vendor, market)
  vendor = vendor or sellPrice(id)
  local vendorTotal = vendor * count
  local ref = market or VP.Planner.Price(prof, id)
  if not ref or ref <= 0 then return "vendor", nil, vendorTotal end
  local net = ref * count * S.AH_CUT - S.Deposit(id, count, vendor)
  if net >= vendorTotal * S.AH_MARGIN and net >= vendorTotal + S.AH_MARGIN_ADD * math.max(count or 1, 1) then
    return "ah", net, vendorTotal
  end
  return "vendor", net, vendorTotal
end

-- Protected items: never sold anywhere by the addon.
function S.Protected(prof)
  local prot = {}
  for id in pairs(NEVER) do prot[id] = true end
  for _, r in pairs(prof.recipes) do
    if r.design then prot[r.design] = true end
  end
  if prof.reserve then for id in pairs(prof.reserve) do prot[id] = true end end
  if prof.tool then prot[prof.tool] = true end
  if prof.finish then
    if prof.finish.questItem then prot[prof.finish.questItem] = true end
    if prof.finish.token then prot[prof.finish.token] = true end
  end
  return prot
end

-- Surplus stacks in bags: leveling products and materials left over after the
-- remaining route to the target. Returns ah, vendor lists of stacks.
function S.Surplus(plan)
  local prof = plan.prof
  local products = S.Products(prof)
  local prot = S.Protected(prof)
  local left = plan.leftover or {}
  -- Materials: only items the route uses as reagents or intermediates.
  local material = {}
  for _, r in pairs(prof.recipes) do
    for _, rg in ipairs(r.reagents) do material[rg[1]] = true end
  end
  for id in pairs(prof.crafted or {}) do material[id] = true end

  local bagLeft = {}
  local stacks = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and not prot[id] and (products[id] or material[id]) then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        count = tonumber(count) or 1
        local avail
        if products[id] then
          avail = count
        else
          if bagLeft[id] == nil then bagLeft[id] = math.max(0, tonumber(left[id]) or 0) end
          avail = math.min(count, bagLeft[id])
          bagLeft[id] = bagLeft[id] - avail
        end
        if avail > 0 and not (locked and locked ~= 0) then
          stacks[#stacks + 1] = { id = id, bag = bag, slot = slot, count = count, sell = avail,
            partial = avail < count, name = VP.Planner.ItemName(prof, id) }
        end
      end
    end
  end

  -- Decide per item using its total surplus count.
  local totals = {}
  for _, st in ipairs(stacks) do totals[st.id] = (totals[st.id] or 0) + st.sell end
  local ah, vendor = {}, {}
  for _, st in ipairs(stacks) do
    local vendorPrice = sellPrice(st.id)
    st.vendor = vendorPrice
    local market = nil
    local cached = VP.Auction and VP.Auction.CachedSellScan and VP.Auction.CachedSellScan(st.id)
    if cached and cached.lowestUnit and cached.lowestUnit > 0 then market = cached.lowestUnit end
    local where, net = S.Where(prof, st.id, totals[st.id], vendorPrice, market)
    st.where = where
    st.ahNet = net
    st.ref = market or VP.Planner.Price(prof, st.id)
    st.market = market
    st.auctionator = VP.Planner.Price(prof, st.id)
    local sig = tostring(where) .. ":" .. tostring(vendorPrice) .. ":" .. tostring(st.ref) .. ":" .. tostring(totals[st.id])
    S.logged = S.logged or {}
    if S.logged[st.id] ~= sig and VP.Debug and VP.Debug.Add then
      S.logged[st.id] = sig
      VP.Debug.Add("sell decision " .. tostring(st.name) .. " x" .. tostring(totals[st.id])
        .. " vendor=" .. tostring(vendorPrice)
        .. " auctionator=" .. tostring(st.auctionator)
        .. " scan=" .. tostring(market)
        .. " net=" .. tostring(net and math.floor(net) or nil)
        .. " -> " .. tostring(where))
    end
    if where == "ah" and S.AHEnabled() and not st.partial then
      ah[#ah + 1] = st
    else
      if st.partial then st.where = "keep" end
      vendor[#vendor + 1] = st
    end
  end
  local function byId(a, b)
    if a.id ~= b.id then return a.id < b.id end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end
  table.sort(ah, byId)
  table.sort(vendor, byId)
  return ah, vendor
end
