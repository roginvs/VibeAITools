-- VibeProf - earn strategy "Просеивание": buy ore when the expected prospecting result
-- (sold at fast-sell prices, after AH cut and deposit) beats the ore cost with a margin,
-- then prospect 5 ore per click (secure macro), results are cut/sold by existing logic.

local VP = _G.VibeProf
local E = VP.Earn
local PR = {}
VP.Prospect = PR

local function count(t, id) return tonumber(t and t[id]) or 0 end

function PR.Known()
  if VP.Safe(IsSpellKnown, VP.ProspectSpell) then return true end
  local name = VP.Safe(GetSpellInfo, VP.ProspectSpell) or "Просеивание"
  if GetSpellBookItemInfo and GetNumSpellTabs and GetSpellTabInfo then
    local tabs = GetNumSpellTabs() or 0
    for t = 1, tabs do
      local _, _, offset, num = GetSpellTabInfo(t)
      for i = (offset or 0) + 1, (offset or 0) + (num or 0) do
        local n = GetSpellBookItemName and GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")
        if n == name then return true end
      end
    end
  end
  return false
end

local function vendorPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end

-- Value of one result item: best of raw sale and a known profitable cut.
function PR.ResultValue(prof, id)
  local raw = E.NetSale(id, E.SellUnit(prof, id))
  local best = raw
  for _, c in ipairs(E.AllCuts()) do
    if c.gem == id and E.Knows(prof, c.spell) then
      local net = E.NetSale(c.item, E.SellUnit(prof, c.item))
      if net and (not best or net > best) then best = net end
    end
  end
  if not best then
    local v = vendorPrice(id)
    if v > 0 then best = v end
  end
  return best
end

-- Expected value and profit of one prospect (5 ore). nil if ore price unknown.
function PR.Evaluate(prof, row, skill)
  if (skill or 0) < row.req then return nil end
  local value, missing = 0, false
  for _, y in ipairs(row.yields) do
    if y[2] > 0 then
      local v = PR.ResultValue(prof, y[1])
      if v then value = value + v * y[2] else missing = true end
    end
  end
  local orePrice = E.BuyPrice(prof, row.ore)
  if not orePrice then return nil end
  local cost = orePrice * 5
  -- Unknown result prices count as 0: conservative.
  local profit = value - cost
  return { row = row, value = value, cost = cost, profit = profit, orePrice = orePrice, missing = missing }
end

function PR.Best(plan)
  if not PR.Known() then return nil end
  local prof = plan.prof
  local best
  for _, row in ipairs(VP.ProspectOres) do
    local ev = PR.Evaluate(prof, row, plan.skill)
    if ev and E.Profitable(ev.profit, ev.cost) and (not best or ev.profit > best.profit) then best = ev end
  end
  return best
end

local function oreStack(id)
  local found
  VP.Inventory.EachSlot(function(bag, slot, iid, count, locked)
    if not found and iid == id and (tonumber(count) or 0) >= 5 and not (locked and locked ~= 0) then
      found = { bag = bag, slot = slot, count = count }
    end
  end)
  return found
end

-- Decision when ore is in bags or worth buying. nil if prospecting has nothing to do.
function PR.Decide(plan)
  if not E.On() or not PR.Known() or not E.StrategyOn("prospect") then return nil end
  local prof = plan.prof
  -- 1. Prospect ore already in bags (5+), if prospecting it is profitable.
  for _, row in ipairs(VP.ProspectOres) do
    local have = count(plan.bags, row.ore)
    if have >= 5 and (plan.skill or 0) >= row.req then
      local ev = PR.Evaluate(prof, row, plan.skill)
      if ev and ev.profit > 0 then
        local st = oreStack(row.ore)
        if st then
          local text = "ЛКМ: просеять " .. row.name .. " x5 (в сумках " .. have .. ", ожидаемая прибыль ~" .. VP.Money(ev.profit) .. " за 5 шт.)"
          return { click = "prospect", prospect = { bag = st.bag, slot = st.slot, ore = row.ore }, earn = true, label = text, todo = text }
        end
      end
    end
  end
  -- 2. Buy ore.
  if VP.EarnRotation.Full(plan) then return nil end
  local best = PR.Best(plan)
  if not best then return nil end
  local row = best.row
  local inMail = count(plan.mail, row.ore)
  if inMail > 0 and count(plan.bags, row.ore) < 5 then
    local text = "Иди на почту / забери покупки: " .. row.name .. " x" .. inMail
    return { click = "window", earn = true, label = text, todo = text }
  end
  local limit = math.max(5, E.Limit() * 5)
  local need = limit - count(plan.bags, row.ore)
  if need < 5 then return nil end
  need = math.floor(need / 5) * 5
  if VP.Auction.IsOpen() then
    if VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(row.ore) then return nil end
    if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
      return { click = "wait", earn = true, label = "Покупка подтверждается", todo = "Покупка подтверждается." }
    end
    local kind = VP.Auction.NextClickKind(row.ore)
    local text
    if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
      local lot = VP.Auction.results[1]
      text = "я куплю " .. row.name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
    else
      text = "я найду на аукционе " .. row.name .. " x" .. need .. " для просеивания"
    end
    return { click = kind == "buy" and "buy" or "search", buy = { id = row.ore, count = need }, earn = true, label = text, todo = text }
  end
  local text = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. row.name .. " x" .. need .. " для просеивания (прибыль ~"
    .. VP.Money(best.profit) .. " за 5 шт.)"
  return { click = "window", earn = true, plannedBuy = { id = row.ore, count = need }, label = text, todo = text }
end

function PR.Macro(d)
  local p = d and d.prospect
  if not p then return nil end
  local link = VP.Safe(GetContainerItemLink, p.bag, p.slot)
  if VP.Inventory.ItemID(link) ~= p.ore then return nil end
  local spell = VP.Safe(GetSpellInfo, VP.ProspectSpell) or "Просеивание"
  return "/cast " .. spell .. "\n/use " .. tostring(p.bag) .. " " .. tostring(p.slot)
end

function PR.TooltipLines(plan)
  local lines = {}
  if not E.StrategyOn("prospect") then return { "Просеивание: выкл" } end
  if not PR.Known() then
    lines[#lines + 1] = "Просеивание: не изучено (учит тренер ювелирного дела)"
    return lines
  end
  local rows = {}
  for _, row in ipairs(VP.ProspectOres) do
    local ev = PR.Evaluate(plan.prof, row, plan.skill)
    if ev then rows[#rows + 1] = ev end
  end
  table.sort(rows, function(a, b) return a.profit > b.profit end)
  lines[#lines + 1] = "Просеивание (прибыль за 5 руды, цены «быстро продать»):"
  if #rows == 0 then lines[#lines + 1] = "  нет цен руды в Аукционаторе или мал навык" end
  for i, ev in ipairs(rows) do
    if i > 4 then break end
    lines[#lines + 1] = "  " .. ev.row.name .. ": руда ~" .. VP.Money(ev.cost) .. ", результат ~" .. VP.Money(ev.value)
      .. ", " .. (ev.profit >= 0 and "+" or "-") .. VP.Money(math.abs(ev.profit))
      .. (E.Profitable(ev.profit, ev.cost) and " - выгодно" or "")
  end
  return lines
end

E.RegisterStrategy({ id = "prospect", title = "Просеивание", Cuts = function() return {} end })
