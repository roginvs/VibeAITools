-- Mock test for 0.8.2: no phantom mail wait + tradeskill-open click on choice.
dofile("tests/mock.lua")

local function check(cond, msg)
  if not cond then error("FAIL: " .. msg, 2) end
end

local function has(s, sub)
  return type(s) == "string" and (s:gsub("Я ", "я ")):find((sub:gsub("Я ", "я ")), 1, true) ~= nil
end

local wall = 1700200000
time = function() return wall end
GetTime = function() return wall - 1700000000 end

MOCK.money = 50000000
MOCK.skills = { { name = "Ювелирное дело", header = false, rank = 340, max = 375 } }
MOCK.bags = {
  [0] = {
    slots = 20,
    { id = 20815, count = 1 }, -- Ювелирный набор
    { id = 23446, count = 15 }, -- Адамантитовый слиток
  },
}
MOCK.trade = {
  { name = "Тяжелое адамантитовое кольцо", colour = "optimal", avail = 15, spell = 31052 },
}
MOCK.prices = { [24243] = 20000, [23446] = 20000 }

MOCK.load()
local VP = _G.VibeProf
local M = VP.Mail
local UI = VP.UI

local function left()
  VP.UI.button._scripts.PostClick(VP.UI.button, "LeftButton")
end

-- 1. Money drop alone does NOT record transit; timeout drops unconfirmed bid.
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
VP.InitDB().bulk = { auth = true, cap = 500, spent = 0, limit = 50000000 }
MOCK.auctions = { { id = 24243, name = "Адамантитовый порошок", count = 5, buyout = 100000 } }
VP.Refresh()
M.BeginPurchase(24243, { name = "Адамантитовый порошок", count = 5, buyout = 100000 })
MOCK.money = MOCK.money - 100000
MOCK.fire("PLAYER_MONEY")
VP.Refresh()
check((M.TransitPending()[24243] or 0) == 0, "PLAYER_MONEY alone does not confirm transit")
check(#(VP.InitDB().mailPending or {}) == 1, "bid stays pending until CHAT_MSG_SYSTEM or timeout")

wall = wall + M.PENDING_TIMEOUT + 2
M.SettlePending()
check((M.TransitPending()[24243] or 0) == 0, "timeout drops unconfirmed bid instead of assuming transit")
check(#(VP.InitDB().mailPending or {}) == 0, "pending cleared on timeout")

-- 2. CHAT_MSG_SYSTEM confirms transit with short TTL (<= 10m, never ~2h).
M.BeginPurchase(24243, { name = "Адамантитовый порошок", count = 5, buyout = 100000 })
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги за Адамантитовый порошок.")
check((M.TransitPending()[24243] or 0) == 5, "CHAT_MSG_SYSTEM records transit")
local rem = M.TransitRemaining(24243)
check(rem and rem <= 600 and rem > 0, "transit remaining is <= 10m: " .. tostring(rem))
check(not has(M.FormatRemaining(rem), "ч"), "remaining does not claim hours: " .. M.FormatRemaining(rem))
check(M.FormatRemaining(45) == "45с", "sub-minute formatted in seconds: " .. M.FormatRemaining(45))

-- 3. Early mailbox visit (< ARRIVAL_GRACE) keeps transit; full mailbox after grace drops it.
AuctionFrame:Hide()
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Show()
MOCK.mail = {}
MOCK.fire("MAIL_SHOW")
MOCK.fire("MAIL_INBOX_UPDATE")
check((M.TransitPending()[24243] or 0) == 5, "early empty mailbox keeps transit")

-- Truncated mailbox (shown < total) does NOT drop transit even after grace.
wall = wall + M.ARRIVAL_GRACE + 10
local origGetInboxNumItems = GetInboxNumItems
GetInboxNumItems = function() return 0, 55 end
MOCK.fire("MAIL_INBOX_UPDATE")
check((M.TransitPending()[24243] or 0) == 5, "truncated mailbox does not drop transit")
GetInboxNumItems = origGetInboxNumItems

-- Full mailbox after grace drops absent transit and logs it.
MOCK.fire("MAIL_INBOX_UPDATE")
check((M.TransitPending()[24243] or 0) == 0, "full mailbox after grace drops absent transit")
local foundLog = false
for _, line in ipairs(VP.InitDB().debug or {}) do
  if has(line, "transit reconciled") then foundLog = true end
end
check(foundLog, "reconciliation logged in debug ring")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

-- 4. Auto-expire stale transit after TRANSIT_TTL (10 min).
M.AddRecord(24243, 3, "stale-1")
check((M.TransitPending()[24243] or 0) == 3, "record added")
wall = wall + M.TRANSIT_TTL + 5
check((M.TransitPending()[24243] or 0) == 0, "stale transit auto-expires after 10 min")

-- 5. Clear-transit button in right-click options window works outside AH.
M.AddRecord(24243, 4, "clear-1")
VP.Refresh()
UI.ShowWindow()
UI.SelectTab("general")
check(UI.window.clearTransit and UI.window.clearTransit:IsShown(), "clearTransit button shown when items are in transit")
UI.window.clearTransit:GetScript("OnClick")(UI.window.clearTransit)
check((M.TransitPending()[24243] or 0) == 0, "clearTransit button clears transit")
check(not UI.window.clearTransit:IsShown(), "clearTransit button hides once transit is empty")

-- 6. Bug 2: Tradeskill window open + choice (buy on AH or craft) -> left click crafts!
-- Step 310-320: Тяжелое адамантитовое кольцо (needs 1 Адамантитовый слиток per craft,
-- ~15 crafts for step). Give 5 bars in bags: player can craft 5 now AND still needs to buy more.
MOCK.bags = {
  [0] = {
    slots = 20,
    { id = 20815, count = 1 },
    { id = 23446, count = 5 }, -- Адамантитовый слиток (enough for 5 crafts)
    { id = 31079, count = 5 }, -- Переменчивый адамантит (enough for 5 crafts)
  },
}
MOCK.crafts = {}
MOCK.known = { [31052] = true, [38068] = true }
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Hide()
VP.Refresh()
local buy = UI.NextBuy(VP.plan)
check(buy ~= nil, "step still needs to buy materials")
check(VP.decision.click == "window", "with tradeskill closed, decision is window: " .. tostring(VP.decision.click))
local view = UI.TaskView(VP.decision, VP.plan)
check(has(view.main, "на выбор") and has(view.main, "я изготовлю"), "hint offers choice including craft: " .. tostring(view.main))

-- Open Jewelcrafting tradeskill window -> click must craft!
TradeSkillFrame:Show()
VP.Refresh()
check(VP.decision.click == "craft", "with tradeskill open, click becomes craft: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
left()
check(#MOCK.crafts == 1, "left-click crafted the recipe: " .. tostring(#MOCK.crafts))

-- With AuctionFrame open (and TradeSkillFrame also open), AH action stays active.
AuctionFrame:Show()
VP.Refresh()
check(VP.decision.click == "search" or VP.decision.click == "buy", "with AH open, click stays search/buy: " .. tostring(VP.decision.click))
AuctionFrame:Hide()
TradeSkillFrame:Hide()

print("mail082: ok")
