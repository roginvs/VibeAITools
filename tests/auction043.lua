dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, part) return type(s) == "string" and s:find(part, 1, true) ~= nil end

local G = 10000
local BAR = 3860
local clock = 1000
function GetTime() return clock end
function time() return 1798695280 + math.floor(clock - 1000) end

local popup
StaticPopupDialogs = {}
function StaticPopup_Show(which, text)
  popup = { which = which, text = text }
  return popup
end
function StaticPopup_Hide(which)
  if popup and popup.which == which then
    popup = nil
    local info = StaticPopupDialogs[which]
    if info and info.OnHide then info.OnHide() end
  end
end
local function accept(text)
  local p = popup
  popup = nil
  local info = StaticPopupDialogs[p.which]
  info.OnAccept()
  if info.OnHide then info.OnHide() end
end
local function cancel()
  local p = popup
  popup = nil
  local info = StaticPopupDialogs[p.which]
  if info.OnCancel then info.OnCancel() end
  if info.OnHide then info.OnHide() end
end

ERR_AUCTION_WON_S = "Вы выиграли торги. Куплен предмет: %s."
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Hide()

local VP, A, UI, db
local originalBid = PlaceAuctionBid
local hookBid
function PlaceAuctionBid(t, i, bid)
  originalBid(t, i, bid)
  table.remove(MOCK.auctions, i)
  if hookBid then hookBid() end
end

local function advance(dt)
  clock = clock + (dt or 0.16)
  MOCK.tick(dt or 0.16)
  if VibeProfAuctionPoll and VibeProfAuctionPoll._scripts.OnUpdate then
    VibeProfAuctionPoll._scripts.OnUpdate(VibeProfAuctionPoll, dt or 0.16)
  end
end

local function confirmLast()
  local b = MOCK.bids[#MOCK.bids]
  if b and not b.confirmed then
    b.confirmed = true
    MOCK.money = MOCK.money - b.bid
    MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги. Куплен предмет: Мифриловый слиток.")
  end
end

local function setup(o)
  o = o or {}
  popup, hookBid = nil, nil
  VibeProfDB = nil
  VibeExportDB = nil
  MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
  MOCK.bags = { [0] = {} }
  MOCK.money = 100000 * G
  MOCK.bids = {}
  MOCK.auctions = {}
  for i = 1, 38 do
    MOCK.auctions[#MOCK.auctions + 1] = { id = BAR, name = "Мифриловый слиток", count = o.size or 10, buyout = (o.size or 10) * (o.unit or 16) * G }
  end
  AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Мифриловый слиток"] = 160000 } }
  MOCK.load()
  VP = VibeProf
  A, UI, db = VP.Auction, VP.UI, VP.InitDB()
  db.capPercent = 1000
  if o.bags then MOCK.bags[0][1] = { id = BAR, count = o.bags } end
  if o.bank or o.bankBag then
    MOCK.bags[-1] = o.bank and { { id = BAR, count = o.bank } } or { slots = 28 }
    MOCK.bags[5] = o.bankBag and { { id = BAR, count = o.bankBag } } or nil
    MOCK.fire("BANKFRAME_OPENED")
    MOCK.fire("BANKFRAME_CLOSED")
    MOCK.bags[-1], MOCK.bags[5] = nil, nil
  end
  if o.transit then VP.Mail.AddRecord(BAR, o.transit) end
  if o.mail then
    MOCK.mail = { { items = { { id = BAR, count = o.mail } } } }
    MailFrame:Show()
    MOCK.fire("MAIL_SHOW")
    MailFrame:Hide()
    MOCK.fire("MAIL_CLOSED")
    MOCK.mail = {}
  end
  if o.export then
    VibeExportDB = { bank = { updatedAt = time(), main = { { itemID = BAR, count = 40 } },
      bagItems = { { itemID = BAR, count = 40 } } } }
  end
  AuctionFrame:Show()
  MOCK.fire("AUCTION_HOUSE_SHOW")
  VP.Refresh()
end

local function search()
  A.Search(VP.professions.jc, BAR)
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end

local function tip()
  VP.Refresh()
  return table.concat(VP.Tooltip.Build(VP.decision, VP.plan), "\n")
end
local function stale()
  return { click = "buy", buy = { id = BAR, count = 360 } }
end

local function rapid(n)
  for i = 1, n or 60 do
    advance()
    -- Stale decision and direct calls, as if the old search still said 360 bars.
    if not A.results or #A.results == 0 then search() end
    UI.Perform(stale())
    advance()
    local btn = UI.button
    btn._scripts.PostClick(btn, "LeftButton")
    advance()
    A.Buy(VP.professions.jc, 360)
    confirmLast()
    MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    VP.Refresh()
  end
end

local cases = {
  { name = "bags", bags = 100 },
  { name = "bank", bank = 100 },
  { name = "bank bag", bankBag = 100 },
  { name = "transit", transit = 80 },
  { name = "inbox", mail = 80 },
  { name = "combined", bags = 20, bank = 20, bankBag = 10, transit = 20, mail = 10 },
  { name = "VibeExport bank", export = true },
}
for _, c in ipairs(cases) do
  setup(c)
  check(VP.plan.current and VP.plan.current.step.id == "filigree", c.name .. ": filigree step")
  check((VP.plan.current.gross[BAR] or 0) == 80, c.name .. ": step needs 80 bars, got " .. tostring(VP.plan.current.gross[BAR]))
  check((VP.plan.buyNow[BAR] or 0) == 0, c.name .. ": nothing to buy, got " .. tostring(VP.plan.buyNow[BAR]))
  VP.Mail.buyOverride = BAR
  rapid(20)
  check(#MOCK.bids == 0, c.name .. ": zero purchases, got " .. #MOCK.bids)
  local t = tip()
  check(has(t, "Мифриловый слиток: нужно 80 | есть (сумки + банк)"), c.name .. ": tooltip breakdown\n" .. t)
end

setup({ bags = 20, bank = 10, bankBag = 10, transit = 20, mail = 10 })
MOCK.load()
VP = VibeProf; A, UI, db = VP.Auction, VP.UI, VP.InitDB()
AuctionFrame:Show()
VP.Refresh()
check(has(tip(), "Мифриловый слиток: нужно 80 | есть (сумки + банк) 40 | в пути 30 | купить 10"),
  "bank cache survives reload and tooltip counts every source\n" .. tip())

-- exact per-click limit
setup({ bags = 10, bank = 20, size = 6, unit = 1 })
search()
local before = #MOCK.bids
VP.Refresh()
UI.Perform(stale())
check(#MOCK.bids == before + 1, "one click buys exactly one lot: " .. #MOCK.bids)
confirmLast()
for i = 1, 20 do advance(1) end
check(#MOCK.bids == 1, "no automatic continuation after a purchase: " .. #MOCK.bids)

setup({ bags = 10, bank = 20, size = 6, unit = 1 })
local total = 0
for i = 1, 80 do
  advance()
  VP.Refresh()
  if not A.results or #A.results == 0 then search() end
  local n = #MOCK.bids
  local last = MOCK.auctions[1]
  UI.Perform(stale())
  check(#MOCK.bids - n <= 1, "never more than one lot per click")
  if #MOCK.bids > n then total = total + (MOCK.bids[#MOCK.bids].bid / G) end
  confirmLast()
end
check(total == 54, "50 bars needed, 6-bar lots: bought " .. total)
check((VP.Mail.TransitPending()[BAR] or 0) == 54, "transit records every purchased bar")

-- Unconfirmed bid also counts toward the need after its short blocking timeout.
setup({ bags = 70, size = 10, unit = 1 })
search()
UI.Perform(stale())
check(#MOCK.bids == 1, "first unconfirmed bid")
advance(11)
search()
A.Buy(VP.professions.jc, 10)
check(#MOCK.bids == 1, "unconfirmed bid prevents duplicate purchase: " .. #MOCK.bids)

-- Re-entrant call from inside PlaceAuctionBid.
setup({ size = 10, unit = 1 })
search()
hookBid = function()
  hookBid = nil
  A.Buy(VP.professions.jc, 80)
end
A.Buy(VP.professions.jc, 80)
check(#MOCK.bids == 1, "re-entrant purchase is blocked: " .. #MOCK.bids)

-- Expensive lot: cap 1000 does not bypass the 3x confirmation.
setup({ size = 1, unit = 49 })
-- keep visit spending below 300
VP.Refresh()
search()
A.Buy(VP.professions.jc, 80)
check(#MOCK.bids == 0 and popup and popup.which == "VIBEPROF_CONFIRM_PURCHASE", "expensive lot asks for confirmation")
check(popup and has(popup.text, "Итого за лот: 49з 0с 0м"), "popup shows total: " .. tostring(popup and popup.text))
A.Buy(VP.professions.jc, 80)
check(#MOCK.bids == 0, "clicking again does not bypass popup")
cancel()
check(#MOCK.bids == 0, "cancel buys nothing")
A.Buy(VP.professions.jc, 80)
accept()
check(#MOCK.bids == 1, "accept buys exactly one expensive lot: " .. #MOCK.bids)
confirmLast()

setup({ size = 1, unit = 49 })
search()
A.Buy(VP.professions.jc, 80)
MOCK.bags[0][1] = { id = BAR, count = 80 }
accept()
check(#MOCK.bids == 0, "confirmed purchase still rechecks inventory")

setup({ size = 1, unit = 48 })
search()
A.Buy(VP.professions.jc, 80)
check(#MOCK.bids == 1 and not popup, "exactly 3x price needs no popup")

-- Visit spend limit.
setup({ size = 10, unit = 15 }) -- 150g per lot
search()
A.Buy(VP.professions.jc, 80); confirmLast(); advance()
search()
A.Buy(VP.professions.jc, 70); confirmLast(); advance()
check(#MOCK.bids == 2 and not popup, "300g allowed without popup: " .. #MOCK.bids)
search()
A.Buy(VP.professions.jc, 60)
check(#MOCK.bids == 2 and popup and popup.which == "VIBEPROF_CONFIRM_PURCHASE", "spending over 300g asks to continue")
check(popup and has(popup.text, "150з 0с 0м") and has(popup.text, "300з 0с 0м"), "spend popup shows amounts: " .. tostring(popup and popup.text))
cancel()
check(#MOCK.bids == 2, "cancel stops spending")
A.Buy(VP.professions.jc, 60)
accept()
check(#MOCK.bids == 3, "accept continues with one lot: " .. #MOCK.bids)
confirmLast()

AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED")
AuctionFrame:Show(); MOCK.fire("AUCTION_HOUSE_SHOW")
check(A.visitSpent == 0, "new auction visit resets spending")
search()
A.Buy(VP.professions.jc, 50)
check(#MOCK.bids == 4 and not popup, "new visit can buy normally")

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
