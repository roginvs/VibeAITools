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
      local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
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

-- Sell up to MAX_PER_CLICK stacks. Call only from a click handler.
function S.Sell(plan)
  if not VP.IsActive() then return "Дождись окончания боя или выйди из подземелья, затем продай изделия от прокачки любому торговцу." end
  if not S.IsOpen() then return "Иди к любому торговцу: открой его окно и продай изделия от прокачки." end
  local list = S.BuildList(plan)
  local sold, value = 0, 0
  local n = 0
  for _, e in ipairs(list) do
    for _, s in ipairs(e.slots) do
      if not s.locked and n < S.MAX_PER_CLICK then
        if not S.IsOpen() then break end
        -- Re-check the slot still holds the same item.
        local link = VP.Safe(GetContainerItemLink, s.bag, s.slot)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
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
  if n == 0 then return "Закрой окно торговца и открой ювелирное дело: сделай ещё изделия от прокачки." end
  return "Продано: " .. sold .. " шт. примерно за " .. VP.Money(value) .. ". Нажми ЛКМ по VibeProf, чтобы продолжить прокачку."
end

VP.On("MERCHANT_SHOW", function() S.open = true; VP.RequestUpdate() end)
VP.On("MERCHANT_CLOSED", function() S.open = false; VP.RequestUpdate() end)
