-- VibeAITools 0.13.3: buy Damaged Necklaces and Chalcedony at jewelcrafting 450 when the AH is idle.
dofile("tests/mock.lua")
local checks = 0
local function check(c, m) checks = checks + 1; if not c then print("FAIL: " .. tostring(m)) end end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame", "QuestFrame" }) do
  _G[name] = MOCK.newRegion("Frame", name); _G[name]:Hide()
end
StaticPopupDialogs = {}
local popup
function StaticPopup_Show(which) popup = which; return {} end
function StaticPopup_Hide() end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.itemNames = { [43299] = "Поврежденное ожерелье", [36923] = "Кальцедоний",
  [43298] = "Прелестное ожерелье из кальцедония", [42225] = "Око дракона" }
MOCK.load()
local VP = VibeProf
local UI, N, A = VP.UI, VP.Necklace, VP.Auction
UI.ShowConfirmPopup = function(which) popup = which; return {} end
IsQuestFlaggedCompleted = function() return true end
GetNumQuestLogEntries = function() return 0 end
local clock = 1000
GetTime = function() return clock end
local market, prices, bought = {}, {}, {}
local pendingName
function QueryAuctionItems(name, _, _, _, _, _, page)
  table.insert(MOCK.queries, { name = name, page = page })
  pendingName = name
end
local function respond()
  local key
  for id, nm in pairs(MOCK.itemNames) do if nm == pendingName then key = id end end
  MOCK.auctions = {}
  for _, l in ipairs(market[key] or {}) do MOCK.auctions[#MOCK.auctions + 1] = l end
  MOCK.auctionTotal = #MOCK.auctions
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end
function PlaceAuctionBid(_, i, bid)
  local l = MOCK.auctions[i]
  assert(l and l.buyout == bid, "wrong auction lot")
  bought[#bought + 1] = { id = l.id, count = l.count, buyout = l.buyout }
  MOCK.money = MOCK.money - bid
  table.remove(MOCK.auctions, i)
  for j, x in ipairs(market[l.id]) do if x == l then table.remove(market[l.id], j) break end end
end
local function confirm()
  while #(VP.InitDB().mailPending or {}) > 0 do
    local p = VP.InitDB().mailPending[1]
    MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги за " .. p.name)
    if VP.InitDB().mailPending[1] == p then error("purchase not confirmed: " .. tostring(p.name)) end
  end
  VP.Refresh()
end
local function lot(id, count, unit)
  return { id = id, name = MOCK.itemNames[id], count = count, buyout = count * unit }
end
local function desc()
  local d = VP.decision
  return tostring(d and d.click) .. " " .. tostring(d and d.buy and d.buy.id) .. " " .. tostring(d and d.label)
end
local function reset(opts)
  opts = opts or {}
  AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED")
  clock = clock + 100
  local db = VP.InitDB()
  db.mailPending, db.mailBuys, db.mail, db.mailMeta = {}, {}, {}, {}
  MOCK.bags = { [0] = { slots = 16 } }
  if opts.bags then for i, b in ipairs(opts.bags) do MOCK.bags[0][i] = { id = b[1], count = b[2] } end end
  MOCK.skills[1].rank = opts.skill or 450
  MOCK.money = opts.money or 1000000
  N.SetEnabled(not opts.disabled)
  VP.Daily.SetEnabled(opts.daily or false)
  prices = { ["Око дракона"] = 100000, ["Поврежденное ожерелье"] = 20000, ["Кальцедоний"] = 10000 }
  if opts.prices then for k, v in pairs(opts.prices) do prices[k] = v or nil end end
  if opts.noEye then prices["Око дракона"] = nil end
  if opts.noPrices then prices["Поврежденное ожерелье"] = nil; prices["Кальцедоний"] = nil end
  AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = prices }
  market = opts.market or { [43299] = {}, [36923] = {} }
  if not opts.market then
    for i = 1, 7 do market[43299][#market[43299] + 1] = lot(43299, 1, 20000) end
    market[36923] = { lot(36923, 5, 10000), lot(36923, 5, 10000) }
    -- Individual chalcedony lots make any necklace count possible.
    market[36923] = {}
    for i = 1, 7 do market[36923][i] = lot(36923, 1, 10000) end
  end
  A.market = {}
  bought, MOCK.queries, popup = {}, {}, nil
  UI.Init()
  VP.Modes.Set(opts.mode or "earn")
  AuctionFrame:Show(); MOCK.fire("AUCTION_HOUSE_SHOW")
  MOCK.fire("BAG_UPDATE")
  VP.Refresh()
end
local function run(verbose)
  for _ = 1, 40 do
    VP.Refresh()
    local d = VP.decision
    if verbose then print(desc()) end
    if not d or not d.necklaceShop then break end
    if d.click == "search" then
      local before = #MOCK.queries
      UI.Perform(d)
      if #MOCK.queries > before then respond() end
    elseif d.click == "buy" then
      popup = nil
      UI.Perform(d)
      if popup then
        local which = popup; popup = nil
        StaticPopupDialogs[which].OnAccept()
      end
      if A.waiting then respond() end
      confirm()
    else
      break
    end
    clock = clock + 1
  end
end
local function total(id)
  local c = 0
  for _, b in ipairs(bought) do if b.id == id then c = c + b.count end end
  return c
end

reset()
check(VP.decision.necklaceShop and VP.decision.click == "search", "idle AH offers necklace search: " .. desc())
check(#MOCK.queries == 0 and #bought == 0, "refresh neither searches nor buys")
run()
check(total(43299) == 5 and total(36923) == 5, "buys at most five matching pairs: " .. total(43299) .. "/" .. total(36923) .. " " .. desc())
check(VP.decision.label:find("почт", 1, true) ~= nil, "guides to mailbox after buying: " .. desc())

-- Collect from the mailbox, then the existing repair flow takes over.
AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED")
VP.Refresh()
check(VP.decision.label:find("почт", 1, true) ~= nil, "outside AH still guides to mailbox: " .. desc())
local db = VP.InitDB()
db.mailBuys, db.mail = {}, {}
MOCK.bags[0][1] = { id = 43299, count = 5 }
MOCK.bags[0][2] = { id = 36923, count = 5 }
MOCK.fire("BAG_UPDATE"); VP.Refresh()
check(VP.decision.necklace and VP.decision.click == "dailycombine", "existing repair flow starts: " .. desc())

reset({ skill = 449 })
check(not VP.decision.necklaceShop, "no offer below 450: " .. desc())
reset({ disabled = true })
check(not VP.decision.necklaceShop, "checkbox disables offer: " .. desc())
reset({ noEye = true })
check(not VP.decision.necklaceShop, "unknown Dragon's Eye price skips offer: " .. desc())
reset({ prices = { ["Поврежденное ожерелье"] = 90000 } })
check(not VP.decision.necklaceShop, "price equal to token value skips offer: " .. desc())
reset({ money = 25000 })
check(not VP.decision.necklaceShop, "not enough gold for a pair: " .. desc())

reset({ money = 65000 })
run()
check(total(43299) == 2 and total(36923) == 2 and MOCK.money == 5000,
  "gold limits the count and covers chalcedony: " .. total(43299) .. "/" .. total(36923) .. " " .. desc())

reset({ noPrices = true })
run()
check(total(43299) == 5 and total(36923) == 5, "live search finds prices unknown to Auctionator: " .. total(43299) .. "/" .. total(36923) .. " " .. desc())

reset()
do
  -- The live auction price changes between seeing the buy prompt and buying.
  for _ = 1, 3 do
    if VP.decision.click == "buy" then break end
    UI.Perform(VP.decision)
    if A.waiting then respond() end
  end
  check(VP.decision.click == "buy", "buy prompt after scanning both items: " .. desc())
  if VP.decision.click == "buy" and A.results and A.results[1] then
    prices["Око дракона"] = 25000
    A.Buy(VP.professions.jc, VP.decision.buy.count)
    check(#bought == 0, "final purchase check rejects a pair no longer cheaper than the token")
  end
end

reset({ market = { [43299] = { lot(43299, 20, 20000) }, [36923] = { lot(36923, 1, 10000) } } })
run()
check(#bought == 0, "oversized stack is not bought: " .. desc())

reset({ noPrices = true, market = { [43299] = { lot(43299, 1, 80000) }, [36923] = { lot(36923, 1, 30000) } } })
run()
check(#bought == 0, "unprofitable live pair is not bought: " .. desc())

reset({ bags = { {36923, 2} } })
-- Owned chalcedony may itself be offered for sale first.
local initial = VP.decision
if initial.click == "sellscan" or initial.click == "post" then
  check(not initial.necklaceShop, "selling comes before necklace offer")
else
  run()
  check(total(43299) == 5 and total(36923) == 3, "owned chalcedony reduces gem purchases: " .. total(43299) .. "/" .. total(36923) .. " " .. desc())
end

reset({ bags = { {36917, 5} }, prices = { ["Багровый рубин"] = 500000 } })
check(not VP.decision.necklaceShop and (VP.decision.click == "sellscan" or VP.decision.click == "post"), "pending sale has priority: " .. desc())
reset({ bags = { {43299, 1} } })
check(not VP.decision.necklaceShop and VP.decision.buy and VP.decision.buy.id == 36923, "existing necklace purchase flow has priority: " .. desc())

reset({ mode = "jc", daily = true })
check(VP.decision.necklaceShop, "finished leveling mode offers necklaces: " .. desc())
run()
check(total(43299) == 5 and total(36923) == 5, "leveling mode completes purchase: " .. total(43299) .. "/" .. total(36923) .. " " .. desc())

reset({ daily = true })
check(VP.decision.necklaceShop, "daily reminder does not hide AH offer: " .. desc())

-- Disable the checkbox between displaying and clicking.
reset()
local stale = VP.decision
N.SetEnabled(false)
UI.Perform(stale)
check(#MOCK.queries == 0 and #bought == 0, "stale click after disabling does nothing")

reset()
VP.Modes.Set("start"); VP.Refresh()
check(not VP.decision.necklaceShop, "start mode remains passive")

print(checks .. " checks necklace133")
