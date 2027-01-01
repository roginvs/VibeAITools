dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 10000
function GetTime() return clock end

MOCK.skills = { { name = "Ювелирное дело", rank = 120, max = 150 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local M = VP.Mail
local UI = VP.UI

-- 1. VP.Safe preserves return values after nil holes (3.3.5a boolean nil returns)
local function withHoles()
  return nil, "stationery", "Sender", "Subject", 5000, 0, 30, nil, nil, nil, nil, nil, 1
end
local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13 = VP.Safe(withHoles)
check(a1 == nil and a3 == "Sender" and a5 == 5000 and a13 == 1,
  "VP.Safe preserves tuple after nil holes: a3=" .. tostring(a3) .. " a13=" .. tostring(a13))

local function auctionHole()
  return "Нефрит", "tex", 5, 2, nil, 0, 1000, 100, 40000, 0, nil, "Seller", 0
end
local nm, _, cnt, _, canUse, _, _, _, buyout = VP.Safe(auctionHole)
check(nm == "Нефрит" and cnt == 5 and canUse == nil and buyout == 40000,
  "VP.Safe preserves buyout after nil canUse: buyout=" .. tostring(buyout))

-- 2. Data_JC recipe 28938 output item is cut gem 23113, not raw 23112
local jc = VP.professions.jc
check(jc.recipes[28938].item == 23113, "28938 creates 23113, got " .. tostring(jc.recipes[28938].item))
local prods = VP.Sell.Products(jc)
check(prods[23113] == true, "cut gem 23113 is a sellable product")
check(prods[23112] == nil, "raw gem 23112 is never a sellable product")

-- 3. VP.Plural Russian pluralization
check(VP.Plural(1, "вещь", "вещи", "вещей") == "вещь", "plural 1")
check(VP.Plural(2, "вещь", "вещи", "вещей") == "вещи", "plural 2")
check(VP.Plural(3, "вещь", "вещи", "вещей") == "вещи", "plural 3")
check(VP.Plural(5, "вещь", "вещи", "вещей") == "вещей", "plural 5")
check(VP.Plural(11, "вещь", "вещи", "вещей") == "вещей", "plural 11")
check(VP.Plural(21, "вещь", "вещи", "вещей") == "вещь", "plural 21")
check(VP.Plural(22, "вещь", "вещи", "вещей") == "вещи", "plural 22")
check(VP.Plural(25, "вещь", "вещи", "вещей") == "вещей", "plural 25")

-- 4. Mail.PendingRemaining counts down and timer hides after PENDING_TIMEOUT
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
M.DiscardPending()
M.BeginPurchase(1529, { name = "Нефрит", count = 5, buyout = 40000 })
check(M.HasPending() == true, "pending active right after buy")
local w1 = A.WaitState()
check(w1 and w1.left == 10, "wait countdown starts at 10, got " .. tostring(w1 and w1.left))
clock = clock + 4
local w2 = A.WaitState()
check(w2 and w2.left == 6, "wait countdown decreases to 6, got " .. tostring(w2 and w2.left))
clock = clock + 7
check(M.HasPending() == false, "pending expires after 10s")
check(#VP.InitDB().mailPending == 0, "timed out pending leaves the pending list")
check((M.TransitPending()[1529] or 0) == 0, "timed out unconfirmed purchase is not recorded as in transit")
if VibeAIToolsMailTimer and VibeAIToolsMailTimer._scripts.OnUpdate then
  VibeAIToolsMailTimer._scripts.OnUpdate(VibeAIToolsMailTimer, 0.3)
end
check(VibeAIToolsMailTimer and not VibeAIToolsMailTimer:IsShown(), "mail timer hides after timeout instead of spinning")
M.DiscardPending()
AuctionFrame:Hide()

-- 5. UI.UpdateLauncher keeps designLocked wait across OnUpdate and detaches OnUpdate when done
UI.CreateButton()
local btn = UI.button
VP.decision = { click = "window", designLocked = 20970 }
UI.UpdateLauncher(VP.decision, VP.plan)
check(btn.waiting == true and btn:GetScript("OnUpdate") ~= nil, "locked design sets waiting and OnUpdate")
btn:GetScript("OnUpdate")(btn, 0.05)
check(btn.waiting == true and btn:GetScript("OnUpdate") ~= nil, "locked design stays waiting after OnUpdate tick")
VP.decision = { click = "craft" }
btn:GetScript("OnUpdate")(btn, 0.05)
check(btn.waiting == nil and btn:GetScript("OnUpdate") == nil, "OnUpdate detaches once waiting ends")

-- 6. ValidateDB cleans and bounds debug ring buffer
local db = VP.InitDB()
db.debug = {}
for i = 1, 150 do db.debug[i] = (i % 2 == 0) and ("line " .. i) or 12345 end
db.lastError = 999
VP.ValidateDB(db)
check(#db.debug <= 100 and #db.debug == 75, "ValidateDB filters non-strings and bounds debug: " .. tostring(#db.debug))
check(db.lastError == nil, "ValidateDB clears non-string lastError")
db.debug = {}
for i = 1, 130 do db.debug[i] = "entry " .. i end
VP.ValidateDB(db)
check(#db.debug == 100 and db.debug[1] == "entry 31" and db.debug[100] == "entry 130", "ValidateDB keeps newest 100 debug entries")

-- 7. Empty AH scan Russian grammar
AuctionFrame:Show()
MOCK.auctionPages = { { { id = 36932, name = "Темный нефрит", count = 1, buyout = 50000 } } }
MOCK.canQuery = true
A.Search(jc, 1529)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
A.CollectResults(jc, 5)
check(has(A.status or "", "нет лотов с ценой выкупа: Нефрит"), "grammatical empty status: " .. tostring(A.status))
check(has(A.status or "", "просмотрено 1 стр."), "pages count in status: " .. tostring(A.status))

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
