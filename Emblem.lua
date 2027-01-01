-- VibeProf - earn strategy "Эмблемы" (option, off by default).
-- Path on this server: Эмблема льда/триумфа -> ... -> Эмблема героизма (1:1 per tier, Усури Златоблям, Даларан, Клоака),
-- then epic gems for Эмблема героизма (Чародейка Ивренна / Магистр Ламбрисса): 20 for red/yellow/blue, 10 for orange/purple/green.
-- Keeps a reserve of Эмблема триумфа (default 100). Clicks buy only at the open vendor, after junk/surplus selling.

local VP = _G.VibeProf
local EM = {}
VP.Emblem = EM

local function db() return VP.InitDB() end

function EM.Enabled() return db().emblemOn == true end
function EM.SetEnabled(v) db().emblemOn = v and true or false end
function EM.Reserve()
  local n = tonumber(db().emblemReserve)
  if not n or n < 0 then return 100 end
  return math.floor(n)
end

local function itemCount(id)
  return tonumber((VP.Safe(GetItemCount, id))) or 0
end
EM.Count = itemCount

-- Emblems above the reserve, expressed as heroism emblems (1:1).
function EM.Spendable()
  local E = VP.Emblems
  local total = 0
  for i = 1, #E - 1 do total = total + itemCount(E[i].id) end
  local triumph = itemCount(47241)
  local reserve = EM.Reserve()
  -- Reserve is kept in triumph; higher emblems (frost) are spendable.
  local frost = itemCount(49426)
  local lower = itemCount(45624) + itemCount(40753) + itemCount(40752)
  local spare = math.max(0, triumph - reserve) + frost + lower
  return spare, total
end

local function merchantOpen() return VP.Sell and VP.Sell.IsOpen() end

local function merchantItems()
  local out = {}
  if not merchantOpen() or not GetMerchantNumItems then return out end
  for i = 1, GetMerchantNumItems() or 0 do
    local link = VP.Safe(GetMerchantItemLink, i)
    local id = VP.Inventory.ItemID(link)
    if id then out[#out + 1] = { index = i, id = id } end
  end
  return out
end

local function emblemIndex(id)
  for i, e in ipairs(VP.Emblems) do if e.id == id then return i end end
  return nil
end

-- Lower emblem offered by the open vendor, and the higher emblem we hold for it.
function EM.ExchangeHere()
  local items = merchantItems()
  local best
  for _, it in ipairs(items) do
    local li = emblemIndex(it.id)
    if li then
      -- find a higher emblem we own
      for hi = 1, li - 1 do
        local h = VP.Emblems[hi]
        local have = itemCount(h.id)
        if h.id == 47241 then have = math.max(0, have - EM.Reserve()) end
        if have > 0 then
          if not best or hi > best.hi then best = { index = it.index, to = it.id, toName = VP.Emblems[li].name, from = h.id, fromName = h.name, count = have, hi = hi } end
          break
        end
      end
    end
  end
  return best
end

local function gemValue(prof, g)
  local best
  for _, c in ipairs(VP.Earn.AllCuts()) do
    if c.gem == g.id and VP.Earn.Knows(prof, c.spell) then
      local net = VP.Earn.NetSale(c.item, VP.Earn.SellUnit(prof, c.item))
      if net and (not best or net > best) then best = net end
    end
  end
  local raw = VP.Earn.NetSale(g.id, VP.Earn.SellUnit(prof, g.id))
  if raw and (not best or raw > best) then best = raw end
  return best
end

-- Best gem per heroism emblem.
function EM.BestGem(prof)
  local best
  for _, g in ipairs(VP.EmblemGems) do
    local v = gemValue(prof, g)
    if v and v > 0 then
      local per = v / g.cost
      if not best or per > best.per then best = { gem = g, value = v, per = per } end
    end
  end
  return best
end

function EM.GemHere(prof)
  local items = merchantItems()
  local offered = {}
  for _, it in ipairs(items) do offered[it.id] = it.index end
  local heroism = itemCount(40752)
  local best
  for _, g in ipairs(VP.EmblemGems) do
    if offered[g.id] and heroism >= g.cost then
      local v = gemValue(prof, g)
      if v and v > 0 then
        local per = v / g.cost
        if not best or per > best.per then best = { index = offered[g.id], gem = g, value = v, per = per, heroism = heroism } end
      end
    end
  end
  return best, heroism
end

local function gemsVendorText()
  local f = VP.Safe(UnitFactionGroup, "player")
  if f == "Horde" then return VP.EmblemVendors.gemsHorde end
  return VP.EmblemVendors.gemsAlliance
end

-- Main decision when nothing else remains in earn mode.
function EM.Decide(plan)
  if not EM.Enabled() or not VP.Earn.On() then return nil end
  local prof = plan.prof
  local spare = EM.Spendable()
  local heroism = itemCount(40752)
  if merchantOpen() then
    local gem = EM.GemHere(prof)
    if gem then
      local text = "ЛКМ: купить " .. gem.gem.name .. " x1 за " .. gem.gem.cost .. " Эмблема героизма (есть " .. heroism
        .. ", продажа ~" .. VP.Money(gem.value) .. ")"
      return { click = "emblemgem", emblem = gem, earn = true, label = text, todo = text }
    end
    local ex = EM.ExchangeHere()
    if ex and spare > 0 then
      local text = "ЛКМ: обменять " .. ex.fromName .. " x1 на " .. ex.toName .. " x1 (можно обменять " .. ex.count .. ")"
      return { click = "emblemexchange", emblem = ex, earn = true, label = text, todo = text }
    end
  end
  if heroism >= 10 then
    local best = EM.BestGem(prof)
    local text = "Иди к торговцу эмблемами героизма: " .. gemsVendorText() .. ": купи эпический камень за Эмблема героизма x" .. heroism
    if best then text = text .. " (лучше всего " .. best.gem.name .. " за " .. best.gem.cost .. ")" end
    return { click = "window", earn = true, label = text, todo = text }
  end
  if spare > 0 then
    local text = "Иди к " .. VP.EmblemVendors.exchange .. ": обменяй эмблемы вниз до Эмблема героизма (сверх запаса " .. EM.Reserve()
      .. " Эмблема триумфа доступно " .. spare .. ")"
    return { click = "window", earn = true, label = text, todo = text }
  end
  return nil
end

-- "Можно заодно" at an emblem vendor when other vendor work is done.
function EM.Optional(plan)
  if not EM.Enabled() or not merchantOpen() then return nil end
  local prof = plan.prof
  local gem = EM.GemHere(prof)
  if gem then
    return { click = "emblemgem", emblem = gem, label = "Можно заодно: купить " .. gem.gem.name .. " за " .. gem.gem.cost .. " Эмблема героизма (ЛКМ)" }
  end
  local ex = EM.ExchangeHere()
  if ex and EM.Spendable() > 0 then
    return { click = "emblemexchange", emblem = ex, label = "Можно заодно: обменять " .. ex.fromName .. " на " .. ex.toName .. " (ЛКМ)" }
  end
  return nil
end

-- Secondary hint away from the emblem vendors.
function EM.Hint(plan)
  if not EM.Enabled() or not VP.Earn.On() then return nil end
  local triumph = itemCount(47241)
  local text
  if triumph > EM.Reserve() then
    text = "Есть " .. triumph .. " Эмблема триумфа — можно обменять у " .. VP.EmblemVendors.exchange
  else
    for _, e in ipairs(VP.Emblems) do
      local n = itemCount(e.id)
      if e.id ~= 47241 and e.id ~= 40752 and n > 0 then
        text = "Есть " .. n .. " " .. e.name .. " — можно обменять у " .. VP.EmblemVendors.exchange
        break
      end
    end
    if not text then
      local heroism = itemCount(40752)
      if heroism >= 10 and EM.Decide(plan) then
        text = "Есть " .. heroism .. " Эмблема героизма — можно обменять у " .. gemsVendorText()
      end
    end
  end
  if text then return { click = "window", earn = true, emblemHint = true, label = text, todo = text } end
  return nil
end

function EM.Perform(d)
  if not VP.IsActive() then return "Дождись окончания боя." end
  if not merchantOpen() then return "Открой окно торговца." end
  local e = d.emblem
  if not e then return nil end
  if d.click == "emblemexchange" then
    local have = itemCount(e.from)
    if e.from == 47241 then have = math.max(0, have - EM.Reserve()) end
    if have <= 0 then return "Нечего обменивать: запас Эмблема триумфа " .. EM.Reserve() .. " не трогаем." end
    BuyMerchantItem(e.index, 1)
    return "Обмениваю " .. e.fromName .. " на " .. e.toName .. ". Если появится подтверждение, нажми «Да»."
  elseif d.click == "emblemgem" then
    if itemCount(40752) < e.gem.cost then return "Не хватает Эмблема героизма." end
    BuyMerchantItem(e.index, 1)
    return "Покупаю " .. e.gem.name .. " за " .. e.gem.cost .. " Эмблема героизма."
  end
  return nil
end

function EM.TooltipLines()
  local lines = {}
  lines[#lines + 1] = "Эмблемы: " .. (EM.Enabled() and "включено" or "выключено") .. ", запас Эмблема триумфа " .. EM.Reserve()
    .. ", можно потратить " .. EM.Spendable()
  return lines
end

VP.Earn.RegisterStrategy({ id = "emblems", title = "Эмблемы", Cuts = function() return {} end })
