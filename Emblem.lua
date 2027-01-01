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

-- Only a single emblem item is an acceptable cost. Honor, arena points, gold,
-- mixed costs and unknown costs are never used for an emblem purchase.
local function emblemCost(index)
  if type(GetMerchantItemCostInfo) ~= "function" or type(GetMerchantItemCostItem) ~= "function"
      or type(GetMerchantItemInfo) ~= "function" then return nil end
  local costs = tonumber((VP.Safe(GetMerchantItemCostInfo, index)))
  if costs ~= 1 then return nil end
  local _, _, price, _, _, _, _, extended = VP.Safe(GetMerchantItemInfo, index)
  if tonumber(price) == nil or tonumber(price) ~= 0 then return nil end
  if not extended or extended == 0 then return nil end
  local _, amount, link = VP.Safe(GetMerchantItemCostItem, index, 1)
  local id = VP.Inventory.ItemID(link)
  amount = tonumber(amount)
  if not id or not amount or amount <= 0 then return nil end
  return id, amount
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
      -- Only the higher emblem that this vendor actually charges.
      local costId, cost = emblemCost(it.index)
      local hi = costId and emblemIndex(costId)
      if hi and hi < li then
        local h = VP.Emblems[hi]
        local have = itemCount(h.id)
        if h.id == 47241 then have = math.max(0, have - EM.Reserve()) end
        if have >= cost then
          if not best or hi > best.hi then
            best = { index = it.index, to = it.id, toName = VP.Emblems[li].name, from = h.id, fromName = h.name,
              count = math.floor(have / cost), cost = cost, hi = hi }
          end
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
  local heroism = itemCount(40752)
  local best
  for _, g in ipairs(VP.EmblemGems) do
    for _, it in ipairs(items) do
      if it.id == g.id then
        local costId, cost = emblemCost(it.index)
        if costId == 40752 and cost and heroism >= cost then
          local v = gemValue(prof, g)
          if v and v > 0 then
            local per = v / cost
            if not best or per > best.per then
              best = { index = it.index, gem = g, cost = cost, value = v, per = per, heroism = heroism }
            end
          end
        end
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

-- Explain why the open vendor cannot be used for an intended emblem purchase.
function EM.VendorWarning()
  if not merchantOpen() then return nil end
  local wrongGem, shortGem, wrongExchange, shortExchange
  local gemById = {}
  for _, g in ipairs(VP.EmblemGems) do gemById[g.id] = g end
  for _, it in ipairs(merchantItems()) do
    local g = gemById[it.id]
    if g then
      local costId, cost = emblemCost(it.index)
      if costId ~= 40752 or not cost then
        wrongGem = wrongGem or g
      elseif itemCount(40752) < cost then
        shortGem = shortGem or ("Не хватает Эмблема героизма для " .. g.name .. ": нужно " .. cost .. ", есть " .. itemCount(40752) .. ".")
      else
        return nil
      end
    else
      local li = emblemIndex(it.id)
      if li and li > 1 then
        local costId, cost = emblemCost(it.index)
        local hi = costId and emblemIndex(costId)
        if not hi or hi >= li or not cost then
          wrongExchange = wrongExchange or VP.Emblems[li]
        else
          local have = itemCount(costId)
          if costId == 47241 then have = math.max(0, have - EM.Reserve()) end
          if have >= cost then return nil end
          shortExchange = shortExchange or ("Не хватает доступных эмблем: " .. VP.Emblems[hi].name .. " x" .. cost
            .. " для обмена на " .. VP.Emblems[li].name .. ".")
        end
      end
    end
  end
  if wrongGem and itemCount(40752) >= wrongGem.cost then
    return "Этот торговец не продаёт " .. wrongGem.name .. " за Эмблема героизма. Иди к торговцу эмблемами героизма: " .. gemsVendorText()
  end
  if shortGem then return shortGem .. " Купить за эмблемы можно здесь: " .. gemsVendorText() end
  if wrongGem then
    return "Этот торговец не продаёт " .. wrongGem.name .. " за Эмблема героизма. Иди к торговцу эмблемами героизма: " .. gemsVendorText()
  end
  if wrongExchange then
    return "Этот торговец не обменивает " .. wrongExchange.name .. " на другие эмблемы. Иди к " .. VP.EmblemVendors.exchange
  end
  if shortExchange then return shortExchange .. " Обмен эмблем: " .. VP.EmblemVendors.exchange end
  return nil
end

local function purchaseText(gem)
  local cost = gem.cost or gem.gem.cost
  return cost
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
      local text = "ЛКМ: купить " .. gem.gem.name .. " x1 за " .. purchaseText(gem) .. " Эмблема героизма (есть " .. heroism
        .. ", продажа ~" .. VP.Money(gem.value) .. ")"
      return { click = "emblemgem", emblem = gem, earn = true, label = text, todo = text }
    end
    local ex = EM.ExchangeHere()
    if ex and spare > 0 then
      local text = "ЛКМ: обменять " .. ex.fromName .. " x" .. (ex.cost or 1) .. " на " .. ex.toName .. " x1 (можно обменять " .. ex.count .. ")"
      return { click = "emblemexchange", emblem = ex, earn = true, label = text, todo = text }
    end
    local warning = EM.VendorWarning()
    if warning then return { click = "window", earn = true, emblemHint = true, label = warning, todo = warning } end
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
  if merchantOpen() and plan then
    if not EM.GemHere(plan.prof) and not (EM.Spendable() > 0 and EM.ExchangeHere()) then
      local warning = EM.VendorWarning()
      if warning then return { click = "window", earn = true, emblemHint = true, label = warning, todo = warning } end
    end
  end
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
  if d.click ~= "emblemexchange" and d.click ~= "emblemgem" then return nil end
  local current = VP.Inventory.ItemID(VP.Safe(GetMerchantItemLink, e.index))
  local costId, cost = emblemCost(e.index)
  if d.click == "emblemexchange" then
    local to, from = emblemIndex(e.to), costId and emblemIndex(costId)
    if not current or current ~= e.to or not to or not from or from >= to or costId ~= e.from
        or not cost or (e.cost and e.cost ~= cost) then
      return "Не покупаю: стоимость или предмет у торговца изменились. Иди к " .. VP.EmblemVendors.exchange
    end
    local have = itemCount(costId)
    if costId == 47241 then have = math.max(0, have - EM.Reserve()) end
    if have < cost then return "Нечего обменивать: не хватает " .. e.fromName .. " x" .. cost .. ". Запас Эмблема триумфа " .. EM.Reserve() .. " не трогаем." end
    BuyMerchantItem(e.index, 1)
    return "Обмениваю " .. e.fromName .. " на " .. e.toName .. ". Если появится подтверждение, нажми «Да»."
  elseif d.click == "emblemgem" then
    if not e.gem or not current or current ~= e.gem.id or costId ~= 40752 or not cost
        or (e.cost and e.cost ~= cost) then
      return EM.VendorWarning() or ("Не покупаю: этот товар не продаётся за Эмблема героизма или ассортимент изменился. Иди к торговцу эмблемами героизма: " .. gemsVendorText())
    end
    if itemCount(40752) < cost then return "Не хватает Эмблема героизма: нужно " .. cost .. "." end
    local _, _, _, quantity, available, purchasable = VP.Safe(GetMerchantItemInfo, e.index)
    local problem
    if tonumber(available) == 0 then
      problem = "У торговца закончился " .. e.gem.name .. ". Купи другой камень в окне торговца."
    elseif purchasable == false or purchasable == 0 then
      problem = "Торговец сейчас не продаёт " .. e.gem.name .. " этому персонажу. Открой окно торговца и проверь товар."
    end
    local free = VP.Space and VP.Space.Capacity and VP.Space.Capacity(VP.professions.jc, e.gem.id)
    local needed = tonumber(quantity) or 1
    if not problem and free and free < math.max(1, needed) then
      problem = "Не покупаю " .. e.gem.name .. ": в сумках нет места. Освободи место и нажми ЛКМ ещё раз."
    end
    if not problem and CursorHasItem and CursorHasItem() then
      problem = "Не покупаю " .. e.gem.name .. ": положи предмет из курсора в сумку и нажми ЛКМ ещё раз."
    end
    if problem then
      if VP.Debug then VP.Debug.Add("эмблемы: " .. problem) end
      return problem
    end
    local now = GetTime and GetTime() or 0
    local prev = EM.lastBuy
    local note = ""
    if prev and not prev.confirmed and itemCount(40752) < prev.emblems then prev.confirmed = true end
    if prev and not prev.confirmed then
      if now - prev.at < 1.5 then
        if VP.Debug then VP.Debug.Add("эмблемы: жду подтверждения покупки " .. tostring(prev.name)) end
        return "Жду подтверждения покупки " .. tostring(prev.name) .. ". Проверь, нет ли окна подтверждения на экране."
      end
      note = " Прошлая покупка не прошла: " .. tostring(prev.name)
        .. ". Проверь окно подтверждения, место в сумках и ассортимент торговца."
    end
    EM.lastBuy = { id = e.gem.id, name = e.gem.name, emblems = itemCount(40752), at = now, cost = cost }
    local ok, err = pcall(BuyMerchantItem, e.index, 1)
    if VP.Debug then
      VP.Debug.Add("эмблемы: запрос покупки " .. tostring(e.gem.name) .. " (строка " .. tostring(e.index)
        .. "), эмблем " .. tostring(itemCount(40752)) .. ", у торговца доступно " .. tostring(available)
        .. ", свободного места " .. tostring(free) .. (ok and "" or (", ошибка " .. tostring(err))))
    end
    if not ok then
      EM.lastBuy = nil
      return "Не удалось купить " .. e.gem.name .. ". Купи его вручную в окне торговца."
    end
    return "Покупаю " .. e.gem.name .. " за " .. cost .. " Эмблема героизма." .. note
  end
  return nil
end

function EM.TooltipLines()
  local lines = {}
  lines[#lines + 1] = "Эмблемы: " .. (EM.Enabled() and "включено" or "выключено") .. ", запас Эмблема триумфа " .. EM.Reserve()
    .. ", можно потратить " .. EM.Spendable()
  return lines
end

local function confirmEmblemBuy()
  local p = EM.lastBuy
  if p and not p.confirmed and itemCount(40752) < p.emblems then
    p.confirmed = true
    if VP.Debug then
      VP.Debug.Add("эмблемы: покупка подтверждена " .. tostring(p.name) .. ", эмблем " .. tostring(itemCount(40752)))
    end
  end
end
VP.On("BAG_UPDATE", confirmEmblemBuy)
VP.On("MERCHANT_UPDATE", confirmEmblemBuy)
VP.On("PLAYER_MONEY", confirmEmblemBuy)
VP.On("MERCHANT_CLOSED", function() confirmEmblemBuy(); EM.lastBuy = nil end)

VP.Earn.RegisterStrategy({ id = "emblems", title = "Эмблемы", Cuts = function() return {} end })
