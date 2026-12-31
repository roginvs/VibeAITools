dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local G = 10000
local BAR = 3860
local clock = 1000
function GetTime() return clock end
function time() return 1798695280 + math.floor(clock - 1000) end

local popup, popups = nil, 0
StaticPopupDialogs = {}
function StaticPopup_Show(which, text)
  popups = popups + 1
  popup = { which = which, text = text }
  return popup
end
function StaticPopup_Hide(which)
  if popup and popup.which == which then popup = nil end
end

ERR_AUCTION_WON_S = "Вы выиграли торги. Куплен предмет: %s."
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Hide()

local originalBid = PlaceAuctionBid
function PlaceAuctionBid(t, i, bid)
  originalBid(t, i, bid)
  table.remove(MOCK.auctions, i)
end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = {} }
MOCK.money = 100000 * G
MOCK.bids = {}
MOCK.auctions = {}
for i = 1, 20 do
  MOCK.auctions[#MOCK.auctions + 1] = { id = BAR, name = "Мифриловый слиток", count = 1, buyout = 49 * G }
end
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Мифриловый слиток"] = 160000 } }
MOCK.load()
local VP = VibeProf
local A, UI = VP.Auction, VP.UI
VP.InitDB().capPercent = 1000
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
VP.Refresh()
A.Search(VP.professions.jc, BAR)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()

local function confirmLast()
  local b = MOCK.bids[#MOCK.bids]
  if b and not b.confirmed then
    b.confirmed = true
    MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги. Куплен предмет: Мифриловый слиток.")
  end
end

A.Buy(VP.professions.jc, 20)
check(#MOCK.bids == 0 and popup and popup.which == "VIBEPROF_CONFIRM_PURCHASE", "expensive lots ask once")
check(popup and popup.text:find("Итого за всё нужное", 1, true) ~= nil, "popup shows total for remaining need: " .. tostring(popup and popup.text))
local shown = popups
for i = 1, 5 do A.Buy(VP.professions.jc, 20) end
check(#MOCK.bids == 0 and popups == shown, "spam clicks do not confirm or reopen the popup: bids " .. #MOCK.bids .. " popups " .. popups)
StaticPopupDialogs["VIBEPROF_CONFIRM_PURCHASE"].OnAccept()
popup = nil
check(#MOCK.bids == 1, "popup button buys one lot: " .. #MOCK.bids)
confirmLast()

local btn = UI.button
for i = 1, 9 do
  VP.Refresh()
  btn._scripts.PostClick(btn, "LeftButton")
  confirmLast()
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  clock = clock + 0.1
end
check(#MOCK.bids == 10, "after one confirmation, 10 lots are bought: " .. #MOCK.bids)
check(popups == shown, "no further popups after the one confirmation: " .. popups)

-- Rapid clicks while a purchase is pending must not buy again or cancel.
setup_pending = #MOCK.bids
VP.Mail.DiscardPending()
-- make next buy pending by not confirming
local before = #MOCK.bids
A.Buy(VP.professions.jc, 20)
local afterBuy = #MOCK.bids
for i = 1, 50 do
  clock = clock + 0.1
  btn._scripts.PostClick(btn, "LeftButton")
end
check(#MOCK.bids == afterBuy, "50 rapid clicks while pending do not buy again: " .. #MOCK.bids .. " vs " .. afterBuy)
check(popups == shown, "pending spam does not open popups")

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
