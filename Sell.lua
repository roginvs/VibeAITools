-- VibeAITools - Sell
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
  [5956]  = true, -- Кузнечный молот
}
-- Keep every Dragon's Eye cut, its design and its raw material.
for _, id in ipairs({ 42142, 42143, 42144, 42145, 42146, 42147, 42148, 42149, 42150, 42151, 42152, 42153, 42154, 42155, 42156, 42157, 42158, 36766, 36767, 42298, 42299, 42300, 42301, 42302, 42303, 42304, 42305, 42306, 42307, 42308, 42309, 42310, 42311, 42312, 42313, 42314, 42315, 49110 }) do NEVER[id] = true end


function S.IsOpen()
  return MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() and true or false
end

-- Final products of all plan recipes (including alternatives), minus intermediates.
local ENCH_RODS_SELL_NEVER = {
  [6217] = true, [6218] = true, [6338] = true, [6339] = true, [11128] = true, [11130] = true,
  [11144] = true, [11145] = true, [16206] = true, [16207] = true, [25843] = true, [22461] = true,
  [25844] = true, [22462] = true, [25845] = true, [22463] = true, [41741] = true, [44451] = true,
  [41745] = true, [44452] = true, [20815] = true,
}

function S.Products(prof)
  if prof._products and prof.key ~= "ench" then return prof._products end
  local products = {}
  for _, r in pairs(prof.recipes) do
    if r.item and not prof.crafted[r.item] then products[r.item] = true end
  end
  for id in pairs(NEVER) do products[id] = nil end
  for _, r in pairs(prof.recipes) do
    if r.design then products[r.design] = nil end
  end
  if prof.reserve then for id in pairs(prof.reserve) do products[id] = nil end end
  -- 0.13.15: enchanting leveling crafts (wands) and items the game refused to disenchant
  -- go to the vendor. Enchanting rods and profession tools are never products.
  if prof.key == "ench" and not (VP.SellRules and VP.SellRules.IsEarn and VP.SellRules.IsEarn()) then
    for _, id in ipairs({ 11287, 11288, 11289, 11290 }) do products[id] = true end
    local blocked = VP.InitDB().deBlocked
    if type(blocked) == "table" then
      for id in pairs(blocked) do products[tonumber(id) or id] = true end
    end
    for _, r in ipairs(prof.rods or {}) do products[r.item] = nil end
    for id in pairs(ENCH_RODS_SELL_NEVER) do products[id] = nil end
  end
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

-- Splitting surplus from a stack whose other part is still needed -------------

local function clock() return GetTime and GetTime() or 0 end
local function yes(v) return v ~= nil and v ~= false and v ~= 0 end

local function readInv(bag, slot)
  local texture, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
  local link = VP.Safe(GetContainerItemLink, bag, slot)
  local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
  return { id = id, count = tonumber(count) or (id and 1 or 0), locked = yes(locked),
    empty = not id and not texture and not (type(link) == "string" and link ~= ""),
    link = type(link) == "string" and link or nil }
end
S.ReadSlot = readInv

local function cursorBusy()
  if CursorHasItem and yes(VP.Safe(CursorHasItem)) then return true end
  if GetCursorInfo then
    local kind = VP.Safe(GetCursorInfo)
    if kind ~= nil then return true end
  end
  return false
end
S.CursorBusy = cursorBusy

local function totalInBags(id)
  local n = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local x = readInv(bag, slot)
      if x.id == id then n = n + x.count end
    end
  end
  return n
end
S.TotalInBags = totalInBags

function S.FreshPlan(plan)
  local mode = plan and plan.prof and VP.Modes.ForProfession(plan.prof.key)
  if mode and mode.build then return mode.build() end
  if plan and plan.prof and plan.prof.key and VP.Planner and VP.Planner.Build then
    return VP.Planner.Build(plan.prof.key)
  end
  return plan
end

local function contextOpen(where)
  if where == "ah" then return VP.Auction and VP.Auction.IsOpen() end
  return S.IsOpen()
end

-- Track removals until the client actually removes the material from bags.
-- Otherwise a repeated click could treat another stack as the same surplus.
S.removing = {}
function S.TrackRemoval(id, before, amount, where)
  if not id or not amount or amount <= 0 then return end
  if totalInBags(id) <= before - amount then return end
  S.removing[id] = { at = clock(), before = before, amount = amount, where = where }
  S.WatchSplit()
end

function S.SplitStatus()
  local t = clock()
  local p = S.splitting
  if p then
    local a, b = readInv(p.bag, p.slot), readInv(p.toBag, p.toSlot)
    local age = t - p.at
    if not contextOpen(p.where) then
      S.splitting = nil
    elseif p.ticked and not a.locked and not b.locked and not cursorBusy()
        and a.id == p.id and a.count == p.count - p.amount
        and b.id == p.id and b.count == p.amount then
      S.splitting = nil
      S.prepared = { id = p.id, bag = p.toBag, slot = p.toSlot, count = p.amount, where = p.where }
    elseif age >= 3 or age < 0 then
      S.splitting = nil
      S.splitError = "Не получилось отделить излишек: " .. tostring(p.name) .. ". Проверь сумки"
    else
      return "Отделяю излишек: " .. tostring(p.name) .. " x" .. tostring(p.amount)
    end
  end
  for id, r in pairs(S.removing) do
    local age = t - r.at
    if totalInBags(id) <= r.before - r.amount or age >= 3 or age < 0 then
      S.removing[id] = nil
    else
      return r.where == "ah" and "Выставляю излишек на аукцион" or "Продаю излишек торговцу"
    end
  end
  return nil
end

function S.HoldSorting()
  if S.splitting then return true end
  local p = S.prepared
  if p then
    local b = readInv(p.bag, p.slot)
    if not contextOpen(p.where) or ((b.id ~= p.id or b.count ~= p.count) and not b.locked) then
      S.prepared = nil
    else
      return true
    end
  end
  if next(S.removing) then
    local t = clock()
    for id, r in pairs(S.removing) do
      local age = t - r.at
      if age >= 3 or age < 0 or totalInBags(id) <= r.before - r.amount then
        S.removing[id] = nil
      else
        return true
      end
    end
  end
  return false
end

local splitFrame = CreateFrame and CreateFrame("Frame", "VibeAIToolsSplitFrame", UIParent)
S.splitFrame = splitFrame
if splitFrame then
  splitFrame:Hide()
  splitFrame:SetScript("OnUpdate", function(self)
    if VP.InGroupInstance() then
      if S.splitting then S.splitting.ticked = true end
      self:Hide()
      return
    end
    if S.splitting then S.splitting.ticked = true end
    local ok, busy = pcall(S.SplitStatus)
    if not ok then
      S.splitting = nil
      S.removing = {}
      if VP.RecordError then VP.RecordError("разделение стопки", busy) end
      self:Hide()
      return
    end
    if not busy then
      self:Hide()
      if S.splitError then
        if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(S.splitError) end
        S.splitError = nil
      end
      if VP.IsActive() and VP.Refresh then VP.Refresh() end
    end
  end)
end
function S.WatchSplit()
  if splitFrame then splitFrame:Show() end
end

local function bitAnd(a, b)
  if bit and bit.band then return bit.band(a, b) end
  local result, power = 0, 1
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then result = result + power end
    a, b, power = math.floor(a / 2), math.floor(b / 2), power * 2
  end
  return result
end

local function bagAccepts(prof, bag, id)
  if bag == 0 then return true end
  if not GetContainerNumFreeSlots then return false end
  local _, family = VP.Safe(GetContainerNumFreeSlots, bag)
  family = tonumber(family) or 0
  if family == 0 then return true end
  if GetItemFamily then
    local f = tonumber((VP.Safe(GetItemFamily, id)))
    if f and f > 0 then return bitAnd(f, family) ~= 0 end
  end
  local _, _, _, _, _, itemType, subType = VP.Safe(GetItemInfo, id)
  local kind = 0
  if itemType == "Самоцветы" or itemType == "Gem" then kind = 512
  elseif subType == "Металл и камень" or subType == "Metal & Stone" then kind = 1024
  elseif subType == "Трава" or subType == "Herb" then kind = 32
  elseif subType == "Кожа" or subType == "Leather" then kind = 8 end
  return kind ~= 0 and bitAnd(kind, family) ~= 0
end

-- Find an actually empty slot compatible with this item.
function S.SplitDestination(prof, id, sourceBag)
  local bags, seen = {}, {}
  local function add(b)
    if b and not seen[b] then seen[b] = true; bags[#bags + 1] = b end
  end
  if prof and prof.tool then
    for bag = 0, (NUM_BAG_SLOTS or 4) do
      local n = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
      for slot = 1, n do
        if readInv(bag, slot).id == prof.tool then add(bag) end
      end
    end
  end
  add(sourceBag)
  for bag = 0, (NUM_BAG_SLOTS or 4) do add(bag) end
  for _, bag in ipairs(bags) do
    if bagAccepts(prof, bag, id) then
      local n = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
      for slot = 1, n do
        local x = readInv(bag, slot)
        if x.empty and not x.locked then return bag, slot end
      end
    end
  end
  return nil
end

function S.NoSplitSpace(st)
  return "Нужна 1 свободная ячейка в сумках, чтобы отделить излишек: " .. tostring(st.name)
    .. " x" .. tostring(st.sell or st.count) .. ". Освободи одну ячейку"
end

local function ourCursor(id)
  if not cursorBusy() then return false end
  if GetCursorInfo then
    local kind, cid = VP.Safe(GetCursorInfo)
    return kind == "item" and tonumber(cid) == id
  end
  return true
end

-- Call only from a click. Splitting and placing are not protected.
function S.SplitSurplus(plan, st, where)
  local busy = S.SplitStatus()
  if busy then return false, busy end
  if not VP.IsActive() then return false, "Дождись окончания боя или выйди из подземелья" end
  if not contextOpen(where) then return false, where == "ah" and "Открой аукцион" or "Иди к любому торговцу" end
  if not SplitContainerItem or not PickupContainerItem then
    return false, "Разделение стопок недоступно"
  end
  if cursorBusy() then return false, "Сначала положи предмет из курсора в сумку" end
  local fresh = S.FreshPlan(plan)
  local ah, vendor = S.Surplus(fresh)
  local list = where == "ah" and ah or vendor
  local cur
  for _, o in ipairs(list) do
    if o.id == st.id and o.bag == st.bag and o.slot == st.slot and o.where == where then cur = o; break end
  end
  if not cur or not cur.partial then
    return false, "Предмет в сумке изменился. Нажми ЛКМ ещё раз"
  end
  local a = readInv(cur.bag, cur.slot)
  local amount = math.floor(tonumber(cur.sell) or 0)
  if a.id ~= cur.id or a.locked or a.count ~= cur.count or amount <= 0 or amount >= a.count then
    return false, "Предмет в сумке изменился. Нажми ЛКМ ещё раз"
  end
  local left = math.floor(tonumber(fresh.leftover and fresh.leftover[cur.id]) or 0)
  if cur.rawEarn then left = amount end
  if amount > left then return false, "Предмет в сумке изменился. Нажми ЛКМ ещё раз" end
  local toBag, toSlot = S.SplitDestination(fresh.prof, cur.id, cur.bag)
  if not toBag then return false, S.NoSplitSpace(cur) end

  local p = { id = cur.id, name = cur.name, bag = cur.bag, slot = cur.slot,
    toBag = toBag, toSlot = toSlot, count = a.count, amount = amount, at = clock(), where = where }
  S.splitting = p
  S.splitError = nil
  if VP.Bags and VP.Bags.Pause then VP.Bags.Pause(1) end
  local ok, err = pcall(function()
    SplitContainerItem(cur.bag, cur.slot, amount)
    if ourCursor(cur.id) then
      local dest = readInv(toBag, toSlot)
      if dest.empty and not dest.locked then
        PickupContainerItem(toBag, toSlot)
      end
      -- Return only our own split items to the original stack on failure.
      if ourCursor(cur.id) then
        local src = readInv(cur.bag, cur.slot)
        if src.id == cur.id then PickupContainerItem(cur.bag, cur.slot) end
      end
    end
  end)
  if not ok then
    S.splitting = nil
    if VP.RecordError then VP.RecordError("разделение стопки", err) end
    return false, "Не получилось отделить излишек. Проверь сумки"
  end
  S.WatchSplit()
  if VP.Debug then VP.Debug.Add("split surplus " .. tostring(cur.name) .. " x" .. amount) end
  return true, "Отделяю излишек: " .. tostring(cur.name) .. " x" .. amount
end

for _, ev in ipairs({ "MERCHANT_CLOSED", "AUCTION_HOUSE_CLOSED" }) do
  VP.On(ev, function(event)
    local where = event == "MERCHANT_CLOSED" and "vendor" or "ah"
    if S.splitting and S.splitting.where == where then S.splitting = nil end
    if S.prepared and S.prepared.where == where then S.prepared = nil end
  end)
end

-- Vendor list without stacks that should go to the auction house, plus surplus
-- materials that are better sold to the vendor.
function S.VendorList(plan)
  local list, items, value, stacks = S.BuildList(plan)
  if VP.SellRules and VP.SellRules.Filter then list = VP.SellRules.Filter(list, true) end
  local ah, vend = S.Surplus(plan)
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
  local products = S.Products(plan.prof)
  for _, st in ipairs(vend) do
    if st.where == "vendor" and not products[st.id] and st.vendor > 0 then
      local e = seen[st.id]
      if not e then
        e = { id = st.id, name = st.name, count = 0, price = st.vendor, total = 0, slots = {} }
        seen[st.id] = e
        out[#out + 1] = e
      end
      e.slots[#e.slots + 1] = { bag = st.bag, slot = st.slot, count = st.sell, locked = false,
        partial = st.partial, stack = st }
      e.count = e.count + st.sell
      e.total = e.total + st.sell * st.vendor
      items = items + st.sell
      value = value + st.sell * st.vendor
      stacks = stacks + 1
    end
  end
  -- 0.12.14: items the user moved to the vendor category because they are illiquid.
  if VP.SellRules and VP.SellRules.IlliquidVendorStacks then
    local marked = VP.SellRules.IlliquidVendorStacks(plan)
    local byItem = {}
    for _, e in ipairs(out) do byItem[e.id] = e end
    for _, e in ipairs(out) do
      if VP.SellRules.IlliquidBlock(e.id) == "vendor" then
        for _, sl in ipairs(e.slots) do sl.illiquid = true end
      end
    end
    for _, st in ipairs(marked) do
      local e = byItem[st.id]
      local exists = false
      if e then
        for _, sl in ipairs(e.slots) do
          if sl.bag == st.bag and sl.slot == st.slot then exists = true; break end
        end
      end
      if not exists then
        local price = S.VendorPrice(st.id)
        if not e then
          e = { id = st.id, name = st.name or VP.Planner.ItemName(plan.prof, st.id), count = 0, price = price, total = 0, slots = {} }
          byItem[st.id] = e
          out[#out + 1] = e
        end
        local n = tonumber(st.sell or st.count) or 0
        if n > 0 then
          e.slots[#e.slots + 1] = { bag = st.bag, slot = st.slot, count = n, locked = false,
            partial = st.partial or false, stack = st, illiquid = true }
          e.count = e.count + n
          e.total = e.total + n * e.price
          items = items + n
          value = value + n * e.price
          stacks = stacks + 1
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out, items, value, stacks
end

-- One explanation for every full-bag or low-space message.
function S.FullBagsText(plan, full)
  plan = plan or VP.plan
  local prof = plan and plan.prof
  local ahGroups, vendorGroups = {}, {}
  if prof then
    local function add(groups, id, name, n)
      n = tonumber(n) or 0
      if n <= 0 then return end
      for _, g in ipairs(groups) do
        if g.id == id then g.count = g.count + n; return end
      end
      groups[#groups + 1] = { id = id, name = tostring(name or VP.Planner.ItemName(prof, id)), count = n }
    end
    -- Surplus includes partial stacks that can be split off from needed materials.
    local ah = S.Surplus(plan)
    for _, st in ipairs(ah or {}) do
      add(ahGroups, st.id, st.name, st.sell or st.count)
    end
    local vendor = S.VendorList(plan)
    for _, e in ipairs(vendor or {}) do
      add(vendorGroups, e.id, e.name, e.count)
    end
  end

  if full == nil then
    local free = S.FreeSlots()
    full = free == nil or free <= 0
  end
  local prefix = full and "Сумки полны: " or "Мало места в сумках: "

  local function describe(groups, ah)
    local parts, total = {}, 0
    for i, g in ipairs(groups) do
      total = total + g.count
      if i <= 3 then
        if #groups == 1 and ah then
          parts[#parts + 1] = g.name
        else
          parts[#parts + 1] = g.name .. " x" .. g.count
        end
      end
    end
    local text = table.concat(parts, ", ")
    if #groups > 3 then
      local extra = #groups - 3
      text = text .. " и ещё " .. extra .. " " .. VP.Plural(extra, "вид", "вида", "видов")
    end
    if ah then text = text .. " (" .. total .. " шт.)" end
    return text
  end

  local hasAH, hasVendor = #ahGroups > 0, #vendorGroups > 0
  if hasAH and hasVendor then
    local v = "я продам торговцу " .. describe(vendorGroups, false)
    local a = "я выставлю на аукционе " .. describe(ahGroups, true)
    if VP.Auction and VP.Auction.IsOpen() then
      return prefix .. a .. ", " .. v
    end
    return prefix .. v .. ", " .. a
  elseif hasAH then
    if VP.Auction and VP.Auction.IsOpen() then
      return prefix .. "я выставлю на аукционе " .. describe(ahGroups, true)
    end
    return prefix .. "открой аукцион - я выставлю " .. describe(ahGroups, true)
  elseif hasVendor then
    if S.IsOpen() then
      return prefix .. "я продам торговцу " .. describe(vendorGroups, false)
    end
    return prefix .. "открой окно торговца - я продам " .. describe(vendorGroups, false)
  end
  local start = full and "Сумки полны" or "Мало места в сумках"
  return start .. ", вещей от профессии на продажу нет: освободи место сам (банк или ненужные вещи)"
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
  if not S.IsOpen() then return "Открой окно любого торговца - я продам изделия от прокачки." end
  local busy = S.SplitStatus()
  if busy then return busy end
  local fresh = S.FreshPlan(plan) or plan
  local list = S.VendorList(fresh)
  local products = S.Products(fresh.prof)
  local sold, value = 0, 0
  local n = 0
  local split = nil
  local blocked = nil
  local removed = {}
  local before = {}
  for _, e in ipairs(list) do
    for _, s in ipairs(e.slots) do
      if not s.locked and n < S.MAX_PER_CLICK then
        if not S.IsOpen() then break end
        if s.partial then
          if not split then
            if S.SplitDestination(fresh.prof, e.id, s.bag) then split = s.stack
            elseif not blocked then blocked = s.stack end
          end
        else
          -- Re-check the slot still holds the same item and count.
          local x = readInv(s.bag, s.slot)
          local material = not products[e.id]
          local explicit = s.illiquid and VP.SellRules and VP.SellRules.IlliquidBlock(e.id) == "vendor"
            and not VP.SellRules.Kept(e.id) and x.count == s.count
          local raw = s.stack and s.stack.rawEarn and x.count == s.count
          if x.id == e.id and not x.locked and (explicit or raw or (not material and not s.illiquid)
              or (not s.illiquid and x.count == s.count
              and (removed[e.id] or 0) + x.count <= (tonumber(fresh.leftover and fresh.leftover[e.id]) or 0))) then
            if (material or explicit) and before[e.id] == nil then before[e.id] = totalInBags(e.id) end
            UseContainerItem(s.bag, s.slot)
            n = n + 1
            sold = sold + s.count
            value = value + s.count * e.price
            if material or explicit then removed[e.id] = (removed[e.id] or 0) + s.count end
          end
        end
      end
    end
  end
  for id, amount in pairs(removed) do
    S.TrackRemoval(id, before[id], amount, "vendor")
  end
  S.earned = S.earned + value
  if n == 0 then
    if split then
      local _, msg = S.SplitSurplus(fresh, split, "vendor")
      return msg
    end
    if blocked then return S.NoSplitSpace(blocked) end
    return S.FullBagsText(fresh)
  end
  local prefix = "Продано: "
  return prefix .. sold .. " шт. примерно за " .. VP.Money(value) .. ". Нажми ЛКМ по VibeAITools, чтобы продолжить прокачку."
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

function S.SellFirst()
  local db = VP.InitDB()
  return db.sellFirst ~= false
end

local function sellPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end
S.VendorPrice = sellPrice

-- All AH-destined surplus across modes: JC leftovers, cut gems, unreserved enchanting mats, scrolls.

-- Jewelcrafting reagents and crafted intermediates. Used to keep route materials from being sold as enchanting mats.
function S.IsJCMaterial(id)
  local prof = VP.professions.jc
  if not prof then return false end
  if prof.crafted and prof.crafted[id] then return true end
  for _, r in pairs(prof.recipes or {}) do
    for _, rg in ipairs(r.reagents or {}) do
      if rg[1] == id then return true end
    end
  end
  return false
end

-- 0.11.4: the jewelcrafting route can need a material only if this character has jewelcrafting.
-- Without the profession, leftover is empty and must not block earn-mode sales.
function S.JCRouteNeeds(id, jcPlan)
  local jc = VP.professions.jc
  if not jc or not jcPlan then return false end
  if not (VP.Planner and VP.Planner.GetSkill and VP.Planner.GetSkill(jc)) then return false end
  if not S.IsJCMaterial(id) then return false end
  if (tonumber(jcPlan.leftover and jcPlan.leftover[id]) or 0) > 0 then return false end
  if S.Products(jc)[id] then return false end
  return true
end

function S.AllAHStacks(plan)
  if not S.AHEnabled() then return {} end
  if VP.refreshing and plan and plan._allAHStacks then return plan._allAHStacks end
  local out, seen = {}, {}
  local function add(st)
    if not st or st.locked then return end
    local key = tostring(st.bag) .. ":" .. tostring(st.slot)
    if seen[key] then return end
    seen[key] = true
    st.sell = st.sell or st.count
    st.vendor = st.vendor or sellPrice(st.id)
    out[#out + 1] = st
  end

  local mode = plan and plan.prof and VP.Modes.ForProfession(plan.prof.key)
  if mode and mode.surplus then
    local ah = S.Surplus(plan)
    for _, st in ipairs(ah) do add(st) end
  end

  local jcProf = VP.professions.jc
  local jcPlan = (plan and plan.prof == jcProf) and plan or nil
  if not jcPlan and jcProf and VP.Planner and VP.Planner.GetSkill and VP.Planner.GetSkill(jcProf) then
    jcPlan = VP.Planner.Build("jc")
  end
  if jcPlan then
    local ah = S.Surplus(jcPlan)
    for _, st in ipairs(ah) do add(st) end
  end

  if VP.Earn and jcProf then
    for _, st in ipairs(VP.Earn.CutStacks(jcProf)) do add(st) end
    local enchNeed = (plan and plan.enchMode and (plan.need or {})) or nil
    local levelEnch = VP.Enchant and VP.Enchant.RouteReserve and not (VP.Earn and VP.Earn.On and VP.Earn.On())
      and VP.Planner.GetSkill and VP.professions.ench and VP.Planner.GetSkill(VP.professions.ench)
    local enchPlan = levelEnch and ((plan and plan.enchMode) and plan or VP.Enchant.Build()) or nil
    local enchBags = {}
    for _, st in ipairs(VP.Earn.EnchantingStacks()) do
      -- 0.10.10: do not offer enchanting mats that this jewelcrafting route still needs.
      local jcNeeds = S.JCRouteNeeds(st.id, jcPlan)
      local reserveOK = true
      if enchPlan then
        -- 0.13.24: keep everything the remaining enchanting route still needs.
        if enchBags[st.id] == nil then
          local total = 0
          for bag = 0, (NUM_BAG_SLOTS or 4) do
            for slot = 1, tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0 do
              local l = VP.Safe(GetContainerItemLink, bag, slot)
              local iid = type(l) == "string" and tonumber((l:match("item:(%d+)"))) or nil
              if iid == st.id then total = total + (tonumber((select(2, VP.Safe(GetContainerItemInfo, bag, slot)))) or 1) end
            end
          end
          enchBags[st.id] = VP.Enchant.SellableAmount(enchPlan, st.id, total)
        end
        reserveOK = enchBags[st.id] >= st.count
        if reserveOK then enchBags[st.id] = enchBags[st.id] - st.count end
      end
      if not jcNeeds and reserveOK and not (enchNeed and (tonumber(enchNeed[st.id]) or 0) > 0) then
        local v = sellPrice(st.id)
        local floor = VP.Auction and VP.Auction.SellFloor and VP.Auction.SellFloor(st.id, v, st.count) or 0
        local ref = VP.Earn.Reference(jcProf, st.id)
        if not (v > 0 and ref and floor > ref) then
          st.vendor = v
          add(st)
        end
      end
    end
  end

  if VP.Enchant and VP.Enchant.ScrollStacks then
    for _, st in ipairs(VP.Enchant.ScrollStacks()) do
      st.scroll = true
      add(st)
    end
  end

  -- Earning mode without the jewelcrafting plan still sells owned raw gems.
  if VP.Earn and VP.Earn.RawPlan and VP.Earn.On() and plan and jcPlan ~= plan then
    for _, st in ipairs(VP.Earn.RawPlan(plan).sales) do add(st) end
  end
  if VP.SellRules and VP.SellRules.Filter then out = VP.SellRules.Filter(out) end
  if VP.refreshing and plan then plan._allAHStacks = out end
  return out
end

-- Deposit for one stack of count items for the chosen duration (24h or 48h).
function S.Deposit(id, count, vendor)
  vendor = vendor or sellPrice(id)
  local mult = VP.AuctionDuration() == 3 and 4 or S.DEPOSIT_MULT
  return math.floor(vendor * count * S.DEPOSIT_RATE * mult)
end

-- Decide where one item goes. Returns "ah" or "vendor", ahNet, vendorTotal.
function S.Where(prof, id, count, vendor, market)
  vendor = vendor or sellPrice(id)
  local vendorTotal = vendor * count
  local ref = market or VP.Planner.Price(prof, id)
  if not ref or ref <= 0 then
    -- No usable price: green or better crafted products with an Auctionator price go to the auction.
    local auctionator = VP.Planner.Price(prof, id)
    local quality = select(3, VP.Safe(GetItemInfo, id))
    local products = S.Products(prof)
    if products[id] and auctionator and auctionator > 0 and (tonumber(quality) or 0) >= 2 then
      ref = auctionator
    else
      return "vendor", nil, vendorTotal
    end
  end
  local net = ref * count * S.AH_CUT - S.Deposit(id, count, vendor)
  if net >= vendorTotal * S.AH_MARGIN and net >= vendorTotal + S.AH_MARGIN_ADD * math.max(count or 1, 1) then
    return "ah", net, vendorTotal
  end
  -- The user already checked the sale price: finish posting if the auction still beats the vendor.
  local A = VP.Auction
  if market and market > 0 and A and A.PostRequested and A.PostRequested(id)
      and net > vendorTotal and market >= A.SellFloor(id, vendor, count) then
    return "ah", net, vendorTotal
  end
  return "vendor", net, vendorTotal
end

-- Protected items: never sold anywhere by the addon.
function S.Protected(prof)
  local prot = {}
  for id in pairs(NEVER) do prot[id] = true end
  for _, registered in pairs(VP.professions) do
    if registered.tool then prot[registered.tool] = true end
    for id in pairs(registered.protectedItems or {}) do prot[id] = true end
  end
  if prof and prof.protectedItems then for id in pairs(prof.protectedItems) do prot[id] = true end end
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

-- Choose a set of whole stacks covering as much of budget as possible.
function S.WholeStacks(list, budget)
  local greedy = {}
  local rest = budget
  -- Exact matches first, then the largest stack that fits.
  while rest > 0 do
    local best
    for i, e in ipairs(list) do
      if not greedy[i] and e.count > 0 and e.count <= rest then
        if not best or e.count > list[best].count then best = i end
      end
    end
    if not best then break end
    greedy[best] = true
    rest = rest - list[best].count
  end
  if rest == 0 then return greedy end

  -- Bounded subset-sum search for combinations the greedy pass misses.
  if budget ~= math.floor(budget) or budget * #list > 20000 then return greedy end
  local reach = { [0] = true }
  local changed = {}
  for i, e in ipairs(list) do
    local c = {}
    local count = e.count
    if count > 0 and count == math.floor(count) then
      for sum = budget, count, -1 do
        if not reach[sum] and reach[sum - count] then
          reach[sum] = true
          c[sum] = true
        end
      end
    end
    changed[i] = c
    if reach[budget] then break end
  end
  local best = budget - rest
  for sum = budget, best + 1, -1 do
    if reach[sum] then best = sum; break end
  end
  if best == budget - rest then return greedy end
  local chosen = {}
  local sum = best
  for i = #changed, 1, -1 do
    if changed[i][sum] then
      chosen[i] = true
      sum = sum - list[i].count
    end
  end
  return chosen
end

-- Surplus stacks in bags: leveling products and materials left over after the
-- remaining route to the target. Returns ah, vendor lists of stacks.
-- Locked surplus is still AH-destined (for example while the client finishes a post).
function S.LockedAH(plan)
  if not plan or not plan.prof then return nil end
  local prof = plan.prof
  local products, prot = S.Products(prof), S.Protected(prof)
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
    for slot = 1, slots do
      local x = readInv(bag, slot)
      local id = x.id
      if id and x.locked and not prot[id]
          and not (VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(id)) then
        local n = products[id] and x.count or math.min(x.count, math.max(0, tonumber(plan.leftover and plan.leftover[id]) or 0))
        if n > 0 then
          local c = VP.Auction and VP.Auction.CachedSellScan and VP.Auction.CachedSellScan(id)
          local market = c and c.lowestUnit and c.lowestUnit > 0 and c.lowestUnit or nil
          if S.Where(prof, id, n, sellPrice(id), market) == "ah"
              and not (VP.Auction.SellFloorAboveMarket and VP.Auction.SellFloorAboveMarket(prof, { id = id, count = n, vendor = sellPrice(id) })) then
            return VP.Planner.ItemName(prof, id)
          end
        end
      end
    end
  end
  return nil
end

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
  local materials, materialOrder = {}, {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = VP.Safe(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local link = VP.Safe(GetContainerItemLink, bag, slot)
      local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
      if id and not prot[id] and (products[id] or material[id]) then
        local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
        count = tonumber(count) or 1
        local avail
        local isLocked = locked and locked ~= 0
        if products[id] then
          avail = count
        else
          if bagLeft[id] == nil then bagLeft[id] = math.max(0, tonumber(left[id]) or 0) end
          avail = math.min(count, bagLeft[id])
          bagLeft[id] = bagLeft[id] - avail
        end
        local entry = { id = id, bag = bag, slot = slot, count = count, sell = avail,
          partial = avail < count, locked = isLocked and true or false }
        if not products[id] then
          if not materials[id] then
            materials[id] = {}
            materialOrder[#materialOrder + 1] = id
          end
          table.insert(materials[id], entry)
        end
        stacks[#stacks + 1] = entry
      end
    end
  end

  -- After a split, the separated surplus may be later in the bags than the kept part.
  -- Prefer whole stacks so that the separated stack is sold as it is.
  for _, id in ipairs(materialOrder) do
    local list = materials[id]
    local hasPartial = false
    for _, e in ipairs(list) do
      if e.sell > 0 and e.partial then hasPartial = true end
    end
    if hasPartial then
      local budget = math.floor(math.max(0, tonumber(left[id]) or 0))
      local total = 0
      for _, e in ipairs(list) do total = total + e.count; e.sell = 0; e.partial = false end
      budget = math.min(budget, total)

      -- Locked stacks keep their share reserved: they may already be leaving the bags.
      local unlocked = {}
      for _, e in ipairs(list) do
        if e.locked then
          local n = math.min(e.count, budget)
          if n > 0 then e.sell = n; e.partial = n < e.count; budget = budget - n end
        else
          unlocked[#unlocked + 1] = e
        end
      end

      local chosen = S.WholeStacks(unlocked, budget)
      local rest = budget
      for i, e in ipairs(unlocked) do
        if chosen[i] then e.sell = e.count; e.partial = false; rest = rest - e.count end
      end
      if rest > 0 then
        for i, e in ipairs(unlocked) do
          if not chosen[i] and e.count > rest then
            e.sell = rest
            e.partial = true
            break
          end
        end
      end
    end
  end
  do
    local out = {}
    for _, e in ipairs(stacks) do
      if e.sell > 0 and not e.locked then
        e.locked = nil
        e.name = VP.Planner.ItemName(prof, e.id)
        out[#out + 1] = e
      end
    end
    stacks = out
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
    if where == "ah" and market and VP.Auction and VP.Auction.SellFloorAboveMarket
        and VP.Auction.SellFloorAboveMarket(prof, { id = st.id, count = totals[st.id], vendor = vendorPrice }) then
      where = "vendor"
    end
    if vendorPrice > 0 and VP.SellRules and VP.SellRules.IlliquidBlock
        and VP.SellRules.IlliquidBlock(st.id) == "vendor" then
      where = "vendor"
    end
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
    if where == "ah" and S.AHEnabled() then
      ah[#ah + 1] = st
    else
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
  if VP.SellRules and VP.SellRules.Filter then
    ah = VP.SellRules.Filter(ah)
    vendor = VP.SellRules.Filter(vendor, true)
  end
  if VP.Earn and VP.Earn.RawPlan and VP.Earn.On() and VP.professions.jc and prof == VP.professions.jc then
    local rp = VP.Earn.RawPlan(plan)
    if next(rp.handled) then
      local function without(list)
        local out = {}
        for _, st in ipairs(list) do
          if not rp.handled[st.id] then out[#out + 1] = st end
        end
        return out
      end
      ah, vendor = without(ah), without(vendor)
      for _, st in ipairs(VP.SellRules.Filter(rp.sales, true)) do ah[#ah + 1] = st end
      for _, st in ipairs(VP.SellRules.Filter(rp.vendor, true)) do vendor[#vendor + 1] = st end
    end
  end
  return ah, vendor
end
