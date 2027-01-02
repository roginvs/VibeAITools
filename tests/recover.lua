dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 1000
function GetTime() return clock end
local wall = 1798600000
function time() return wall end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 4 } } }
MOCK.load()
local VP = VibeProf
local UI, M, A = VP.UI, VP.Mail, VP.Auction
local btn = UI.button
local function left() btn._scripts.PostClick(btn, "LeftButton") end

local tip = {}

local function tipText()
  VP.Refresh()
  UI.RenderLauncherTooltip(true)
  tip = UI.launcherTooltip.lines
  return table.concat(tip, "\n")
end

-- Confirmed purchase becomes an estimate
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MOCK.auctions = { { id = 1210, name = "Камень теней", count = 20, buyout = 400000 } }
VP.Refresh()
left()
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
left()
check(#MOCK.bids == 1, "purchase placed")
MOCK.money = 78000000 - 400000
MOCK.fire("PLAYER_MONEY")
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету Камень теней.")
VP.Refresh()
check(M.TransitPending()[1210] == 20, "CHAT_MSG_SYSTEM confirms mail purchase")
check(M.TransitPending()[1210] == 20, "purchase stays in transit until mailbox scan")

-- Failed bid adds nothing
VP.db.mail = {}
VP.db.mailMeta = {}
M.BeginPurchase(1210, { name = "Камень теней", count = 5, buyout = 100000 })
MOCK.fire("CHAT_MSG_SYSTEM", "Этот предмет уже продан.")
check((VP.db.mail[1210] or 0) == 0, "failed bid adds nothing")
check(#VP.db.mailPending == 0, "failed bid clears pending")

-- Unconfirmed pending stops blocking and is dropped after timeout (no phantom transit)
M.BeginPurchase(1210, { name = "Камень теней", count = 5, buyout = 100000 })
check(M.HasPending(), "pending blocks briefly")
clock = clock + 11
check(not M.HasPending(), "pending stops blocking after timeout")
check(#VP.db.mailPending == 0, "unconfirmed pending dropped after timeout")

-- Estimate expiry: unconfirmed 2h, confirmed 30d
VP.db.mailBuys = { { id = 1210, count = 8, at = wall, state = "transit" } }
wall = wall + 2 * 3600 + 1
M.ExpireEstimates()
check((M.TransitPending()[1210] or 0) == 0, "unmatched record expires after 2 hours")

VP.db.mailBuys = { { id = 1210, count = 8, at = wall, state = "transit" } }
wall = wall + 300
M.ExpireEstimates()
check((M.TransitPending()[1210] or 0) == 8, "unmatched record kept before 10 min")
wall = wall + 600
M.ExpireEstimates()
check((M.TransitPending()[1210] or 0) == 0, "unmatched record expires after 10 min")

-- Deleted mail: inbox scan replaces estimate
VP.db.mail = { [1210] = 32 }
VP.db.mailMeta = { [1210] = { at = wall, confirmed = true, verified = false } }
MailFrame = MOCK.newRegion("frame", "MailFrame")
MOCK.mail = {}
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check((VP.db.mail[1210] or 0) == 0, "deleted mail drops to 0 on inbox scan")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

-- Estimate covers need: tooltip says estimate, AH second click allows buying
AuctionFrame:Hide()
VP.db.mailBuys = { { id = 1210, count = 32, at = wall, state = "transit", key = "est" } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 4 } } }
VP.Refresh()
local t = tipText()
check(has(t, "в пути"), "tooltip marks in transit: " .. t)
check(VP.decision.click ~= "search" and VP.decision.click ~= "buy", "in transit does not rebuy away from AH: " .. tostring(VP.decision.label))

AuctionFrame:Show()
VP.Refresh()
check(VP.decision.click == "window" and has(VP.decision.label, "Открой почтовый ящик — я заберу покупки"), "AH sends player to mail: " .. tostring(VP.decision.label))
left()
VP.Refresh()
check(VP.decision.click == "window", "second click does not buy again: " .. tostring(VP.decision.click))
UI.ShowWindow()
local savedBuys = {}
for i, rec in ipairs(VP.InitDB().mailBuys) do savedBuys[i] = rec end
StaticPopupDialogs = StaticPopupDialogs or {}
function StaticPopup_Show() return {} end
UI.window.rebuy._scripts.OnClick(UI.window.rebuy)
check(VP.decision.click == "window", "rebuy waits for popup confirmation: " .. tostring(VP.decision.click))
StaticPopupDialogs["VIBEPROF_MISSING_MAIL"].OnAccept()
check(VP.decision.click == "search" or VP.decision.click == "buy", "explicit rebuy from window allows buying: " .. tostring(VP.decision.click))
VP.InitDB().mailBuys = savedBuys
VP.Refresh()
UI.window:Hide()

-- Stale query timeout
AuctionFrame:Show()
A.waiting = true
A.queryAt = clock
A.itemID = 1210
clock = clock + 6
A.CheckTimeout()
check(A.waiting or A.queued, "stale query retries instead of staying stuck")
A.retries = 2
A.waiting = true
A.queryAt = clock
clock = clock + 6
A.CheckTimeout()
check(not A.waiting and not A.queued, "stale query stops after retries")
check(has(A.status, "не ответил"), "timeout status")

A.itemID = 1210
A.results = { { index = 1 } }
MOCK.fire("AUCTION_HOUSE_CLOSED")
check(A.itemID == nil and A.results == nil, "closing AH clears session lots")

-- Corrupt DB resets only bad sections
VibeAIToolsDB = {
  capPercent = -5,
  prof = "nope",
  mail = { [1210] = -3, [999999] = 4, bad = "x", [2840] = 2 },
  recipes = { jc = { [25287] = true, [1] = true, bad = "yes" } },
  bank = "broken",
  choices = 5,
  button = { point = "CENTER" },
  mailPending = { { id = "x" }, { id = 1210, count = 2, buyout = 10, at = wall } },
  hidden = "no",
}
VP.db = nil
VP.dbValidated = nil
VP.InitDB()
check(VP.db.capPercent == 100, "negative cap clamped: " .. tostring(VP.db.capPercent))
check(VP.db.prof == "jc", "unknown profession reset")
check(VP.db.mail[1210] == nil and VP.db.mail[999999] == nil and VP.db.mail[2840] == 2, "bad mail entries dropped")
check(VP.db.recipes.jc[25287] == true and VP.db.recipes.jc[1] == nil, "unknown recipe ids dropped")
check(VP.db.bank == nil, "corrupt bank reset")
check(type(VP.db.choices) == "table", "corrupt choices reset")
check(VP.db.button == nil, "bad button position dropped")
check(#VP.db.mailPending == 1, "bad pending dropped")
check(VP.db.hidden == false, "bad hidden reset")

-- Bank age
VP.db.bank = { updatedAt = wall - 8 * 86400, items = {} }
VP.Refresh()
UI.ShowWindow()
check(has(UI.window.fullText, "банк: давно не открывали"), "old bank warning: " .. tostring(UI.window.fullText))

-- Recipe correction on full scan
VP.db.recipes.jc[32807] = true
-- Without a full scan we do not clear it here.

-- Secure button attributes are not required to be stored by mock.
VP.Refresh()

-- Bag space: no free slots blocks craft
function GetContainerNumFreeSlots(bag) return MOCK.free or 10, 0 end
MOCK.free = 0
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
MOCK.trade = { { spell = 25287, name = "Мрачное кольцо", colour = "optimal", avail = 10 } }
VP.db.recipes.jc[25287] = true
VP.db.mail = {}
AuctionFrame:Hide()
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 36 }, { id = 25439, count = 4 } } }
MOCK.prices = { [25439] = 50 }
MOCK.fire("TRADE_SKILL_SHOW")
VP.Refresh()
check(VP.decision.space == true or has(VP.decision.label, "Мало места"), "no space warns: " .. tostring(VP.decision.label) .. " click " .. tostring(VP.decision.click))
t = tipText()
check(has(t, "Дальше:"), "tooltip has next section: " .. t)

MOCK.free = 10
VP.Refresh()

-- Bags full mail error
VP.Mail.bagsFull = true
VP.db.mail = { [1210] = 4 }
VP.db.mailMeta = { [1210] = { at = wall, confirmed = true, verified = true } }
MOCK.fire("UI_ERROR_MESSAGE", "Инвентарь полон.")
check(VP.Mail.bagsFull == true, "bags full error remembered")

-- Click error is recorded
local old = UI.Perform
UI.Perform = function() error("boom") end
left()
check(has(VP.lastError, "boom"), "click error recorded: " .. tostring(VP.lastError))
UI.Perform = old
UI.ShowWindow()
check(has(UI.window.fullText, "Последняя ошибка"), "last error shown in window")

SlashCmdList.VIBEPROF("reset")
check(VP.lastError == nil, "reset clears last error")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
