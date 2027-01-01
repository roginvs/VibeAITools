-- VibeProf - repost own auctions that were undercut.
-- At the AH: read own auctions; a lot is undercut when another seller's unit price is below ours.
-- Cancel + repost at the current fast-sell price, only above the floor, one confirmation per batch,
-- skip when the lost deposit is large compared with the lot.

local VP = _G.VibeProf
local RP = {}
VP.Repost = RP

RP.MAX_DEPOSIT_SHARE = 0.10

local function vendorPrice(id)
  local _, _, _, _, _, _, _, _, _, _, price = VP.Safe(GetItemInfo, id)
  return tonumber(price) or 0
end

function RP.OwnLots()
  local out = {}
  if not GetNumAuctionItems or not GetAuctionItemInfo then return out end
  local n = tonumber((VP.Safe(GetNumAuctionItems, "owner"))) or 0
  for i = 1, n do
    local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, _, sold = VP.Safe(GetAuctionItemInfo, "owner", i)
    local link = VP.Safe(GetAuctionItemLink, "owner", i)
    local id = VP.Inventory.ItemID(link)
    count = tonumber(count) or 1
    if id and not (sold and sold == 1) and (tonumber(buyout) or 0) > 0 then
      out[#out + 1] = { index = i, id = id, name = name, count = count, unit = buyout / count, buyout = buyout }
    end
  end
  return out
end

-- Lots undercut by others, worth reposting.
function RP.Candidates(prof)
  local out = {}
  for _, lot in ipairs(RP.OwnLots()) do
    local illiquid = VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(lot.id)
    local c = not illiquid and VP.Auction.CachedSellScan and VP.Auction.CachedSellScan(lot.id)
    local lowest = c and c.lowestUnit
    if lowest and lowest > 0 and lowest < lot.unit - 0.0001 then
      local st = { id = lot.id, count = lot.count, vendor = vendorPrice(lot.id) }
      local unit = VP.Auction.ChooseSellUnit(prof, st)
      local floor = VP.Auction.SellFloor(lot.id, st.vendor, lot.count)
      local deposit = VP.Sell.Deposit(lot.id, lot.count, st.vendor)
      if unit and unit >= floor and unit < lot.unit and deposit <= RP.MAX_DEPOSIT_SHARE * unit * lot.count then
        lot.newUnit = unit
        lot.deposit = deposit
        out[#out + 1] = lot
      end
    end
  end
  return out
end

function RP.Decide(plan)
  if not VP.Auction.IsOpen() then return nil end
  if RP.pending and VP.SellRules and VP.SellRules.IlliquidBlock then
    local st = VP.SellRules.IlliquidBlock(RP.pending.id)
    if st == "vendor" or st == "hold" then RP.pending = nil
    elseif st == "ask" then return nil end
  end
  if RP.pending then
    local p = RP.pending
    local text = "ЛКМ: выставить заново " .. tostring(p.name) .. " x" .. p.count .. " по " .. VP.Money(p.newUnit) .. "/шт"
    return { click = "repostpost", repost = p, label = text, todo = text }
  end
  local list = RP.Candidates(plan.prof)
  if #list == 0 then return nil end
  local names = {}
  for i, l in ipairs(list) do
    if i > 3 then break end
    names[#names + 1] = tostring(l.name) .. " x" .. l.count .. " (" .. VP.Money(l.unit) .. " -> " .. VP.Money(l.newUnit) .. "/шт)"
  end
  local text = "ЛКМ: перевыставить перебитые лоты: " .. #list .. " - " .. table.concat(names, ", ")
    .. (RP.armed and " (подтверди: нажми ещё раз)" or " (первое нажатие - подтверждение)")
  return { click = "repost", repostList = list, label = text, todo = text }
end

function RP.Perform(d)
  if not VP.IsActive() then return "Дождись окончания боя." end
  if not VP.Auction.IsOpen() then return "Открой аукцион." end
  if d.click == "repost" then
    local first = d.repostList and d.repostList[1]
    local blocked = first and VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(first.id)
    if blocked then
      RP.armed = nil
      return VP.SellRules.IlliquidText(first.id)
    end
    if not RP.armed then
      RP.armed = true
      return "Подтверди перевыставление: нажми ЛКМ ещё раз. Залог снятых лотов не возвращается."
    end
    RP.armed = nil
    local lot = d.repostList and d.repostList[1]
    if not lot then return "Перебитых лотов нет." end
    if not CancelAuction then return "Снятие лотов недоступно." end
    CancelAuction(lot.index)
    RP.pending = lot
    RP.queue = d.repostList
    RP.queuePos = 1
    return "Снят лот " .. tostring(lot.name) .. ". Положи его в ячейку продажи: нажми ЛКМ ещё раз."
  elseif d.click == "repostpost" then
    return "Выставляю заново. Если предмет не лёг в ячейку, перетащи его сам и нажми ЛКМ."
  end
  return nil
end

-- After the cancelled item is back in bags, the next click posts it through the secure... 
-- Posting needs the item in the auction sell slot; we place it from bags on click.
function RP.PlacePending()
  local p = RP.pending
  if not p then return nil end
  local necklaceBlock = VP.Auction and VP.Auction.NecklaceSaleBlock and VP.Auction.NecklaceSaleBlock(p.id, p.count)
  if necklaceBlock then RP.pending = nil; return necklaceBlock end
  local blocked = VP.SellRules and VP.SellRules.IlliquidBlock and VP.SellRules.IlliquidBlock(p.id)
  if blocked then
    if blocked ~= "ask" then RP.pending = nil end
    return VP.SellRules.IlliquidText(p.id)
  end
  local found
  VP.Inventory.EachSlot(function(bag, slot, id, count, locked)
    if not found and id == p.id and (tonumber(count) or 0) == p.count and not (locked and locked ~= 0) then found = { bag = bag, slot = slot } end
  end)
  if not found then return "Снятый лот не найден в сумках: подожди или положи его в ячейку продажи сам." end
  if CursorHasItem and CursorHasItem() then return "Сначала положи предмет из курсора в сумку." end
  PickupContainerItem(found.bag, found.slot)
  ClickAuctionSellItemButton()
  local _, _, count = GetAuctionSellItemInfo()
  if (tonumber(count) or 0) ~= p.count then
    if ClearCursor then ClearCursor() end
    return "Не удалось положить предмет в ячейку продажи."
  end
  local total = math.floor(p.newUnit * p.count)
  local bid = math.floor(total * 0.95)
  if VP.Earn and VP.Earn.TrackPosted then VP.Earn.TrackPosted(p.id) end
  StartAuction(bid, total, VP.AuctionDuration(), p.count, 1)
  RP.pending = nil
  return "Выставлено заново: " .. tostring(p.name) .. " x" .. p.count .. " по " .. VP.Money(p.newUnit) .. "/шт."
end
