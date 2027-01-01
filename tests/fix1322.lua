-- VibeAITools 0.13.22:
-- 1. Earn AH buying not blocked by phantom/reconciled transit; confirmed transit only; mailbox hint never blocks batch buying.
-- 2. AH paging stops early (EnoughCollected / firstMatchPage + 1), sorts only on page 0, skips unchanged pages, throttles Refresh <= 4/s.
-- 3. Own-gear enchanting: 2H recipes (subMask 1378) require INVTYPE_2HWEAPON, 1H weapon targets slot 16, holdables excluded, UI error blacklists slot+spell.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end

local nowWall = 1798600000
local nowClock = 100
function time() return nowWall end
function GetTime() return nowClock end

MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 }, { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A, M, E, EN = VP.Auction, VP.Mail, VP.Earn, VP.Enchant
local db = VP.InitDB()

-- === Part 1: Transit reconciliation & earn AH buying ===
db.tab = "earn"
db.workMode = "earn"
db.earnBatch = 20
db.earnMax = 30

-- Unconfirmed pending purchase does NOT create transit.
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
M.BeginPurchase(36934, { name = "Око Зула", count = 2, buyout = 1000000 })
check((M.TransitPending()[36934] or 0) == 0, "unconfirmed pending bid creates no transit")

-- Confirmed purchase creates transit, and receiving into bags at mailbox reconciles it immediately.
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги за Око Зула.")
check((M.TransitPending()[36934] or 0) == 2, "confirmed bid creates transit x2")

MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Show()
MOCK.mail = {}
MOCK.fire("MAIL_SHOW")
MOCK.bags[0][1] = { id = 36934, count = 2 }
MOCK.fire("BAG_UPDATE", 0)
check((M.TransitPending()[36934] or 0) == 0, "OnBagUpdate reconciles received transit immediately")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
MOCK.bags[0] = { slots = 16 }

-- At open AH, confirmed transit under batch limit does NOT let MailFirst block buying.
M.AddRecord(36934, 4, "confirmed-4", true)
local fakePlan = {
  prof = VP.professions.jc,
  bags = {}, bank = {}, owned = {}, mail = {}, transit = { [36934] = 4 },
  earn = { planned = { { cut = { gem = 36934, item = 40162, name = "Прочное око Зула" }, qty = 20, buyQty = 16, profit = 100000 } } }
}
local mf = E.MailFirst({ click = "window" }, fakePlan)
check(mf == nil, "at open AH with batch room left, MailFirst does not block buying")

-- Away from AH, confirmed transit < 1h shows mailbox hint; unconfirmed does not.
AuctionFrame:Hide()
mf = E.MailFirst({ click = "window" }, fakePlan)
check(mf ~= nil and mf.mailFirst == true, "away from AH with confirmed transit < 1h, MailFirst shows mailbox hint")
db.mailBuys = { { id = 36934, count = 4, at = nowWall, state = "transit", confirmed = false } }
check((M.TransitPending()[36934] or 0) == 0, "unconfirmed transit record ignored by TransitPending")
db.mailBuys = {}

-- === Part 2: AH lag fixes (early stop, sort once, unchanged page skip, Refresh throttle) ===
AuctionFrame:Show()
local queries, sorts = 0, 0
local totalLots = 728
local pageLots = {}
-- Simulate 15 pages where matches appear on page 1 and page 2 (out of 15).
for p = 0, 14 do pageLots[p] = {} end
for i = 1, 6 do pageLots[1][i] = { name = "Око Зула", id = 36934, count = 1, buyout = 1500000 + i * 1000 } end
for i = 1, 6 do pageLots[2][i] = { name = "Око Зула", id = 36934, count = 1, buyout = 1600000 + i * 1000 } end
local curPage = 0
function CanSendAuctionQuery() return true end
function SortAuctionClearSort() end
function SortAuctionSetSort(t, col, rev) sorts = sorts + 1 end
function SortAuctionApplySort() end
function QueryAuctionItems(name, a, b, c, d, e, page)
  queries = queries + 1
  curPage = page or 0
end
function GetNumAuctionItems()
  local list = pageLots[curPage] or {}
  if #list == 0 then return 50, totalLots end
  return #list, totalLots
end
function GetAuctionItemInfo(kind, idx)
  local it = (pageLots[curPage] or {})[idx]
  if not it then return "Зазубренное око Зула", "tex", 1, 4, true, 80, 100000, 0, 100000, 0, nil, "Other" end
  return it.name, "tex", it.count, 4, true, 80, it.buyout, 0, it.buyout, 0, nil, "Other"
end
function GetAuctionItemLink(kind, idx)
  local it = (pageLots[curPage] or {})[idx]
  local id = it and it.id or 40162
  return "|cffa335ee|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[x]|h|r"
end

VP.professions.jc.items[36934] = "Око Зула"
A.ClearSession()
A.Search(VP.professions.jc, 36934, true)
for step = 1, 20 do
  if not A.waiting then break end
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  A.CollectResults(VP.professions.jc, 20)
end
-- Before 0.13.22: would scan all 15 pages (+ buyPage = 16 queries, 15+ sorts).
-- After 0.13.22: stops at page 2 (firstMatchPage=1, stops at 1+1=2) -> 3 scan pages (+ 1 buyPage = 4 queries), 1 sort!
check(queries <= 5, "early stop after firstMatchPage+1: queries=" .. tostring(queries) .. " (was 15+)")
check(sorts == 1, "SortAuctionSetSort called once on page 0, got " .. tostring(sorts))
print(string.format("AH query count: before=15 pages, after=%d queries (sorts=%d)", queries, sorts))

-- Unchanged page skipped on duplicate CollectResults.
local prevPages = A.pagesSeen
A.mode = "scan"
A.resultsReady = true
A.CollectResults(VP.professions.jc, 20)
check(A.pagesSeen == prevPages, "unchanged page skipped")

-- Refresh throttled to <= 4/s while AH is open when frame time advances.
VP.lastAHRefreshAt = nil
local bodyCalls = 0
local origBody = VP.RefreshBody
VP.RefreshBody = function() bodyCalls = bodyCalls + 1; return origBody() end
nowClock = 200.00
VP.RefreshThrottled()
nowClock = 200.05
VP.RefreshThrottled()
nowClock = 200.10
VP.RefreshThrottled()
nowClock = 200.30
VP.RefreshThrottled()
VP.RefreshBody = origBody
check(bodyCalls == 2, "AH Refresh throttled to <= 4/s: expected 2 calls in 0.30s, got " .. tostring(bodyCalls))

-- === Part 3: Owl weapon own-gear enchanting ===
AuctionFrame:Hide()
VP.Modes.Set("ench")
db.enchOwnGear = true
EN.ownBlocked = {}
local eq = {
  [16] = { id = 47206, ench = 0, name = "Боевая палица безответной любви", equipLoc = "INVTYPE_WEAPONMAINHAND", sub = "Одноручное дробящее" },
  [17] = { id = 47309, ench = 0, name = "Сфера ледяного рифа", equipLoc = "INVTYPE_HOLDABLE", sub = "Разное" },
}
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cffa335ee|Hitem:" .. it.id .. ":" .. it.ench .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 4, 200, 80, "Оружие", it.sub, 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end

-- (1) 2H-only recipe (7745, subMask 1378) must NOT target 1H mace or holdable.
local t2h = EN.OwnTarget(7745)
check(t2h == nil, "2H recipe 7745 has no target on 1H mace + holdable")

-- (2) 1H / weapon recipe (7788) targets slot 16 (1H mace), never holdable slot 17.
local t1h = EN.OwnTarget(7788)
check(t1h ~= nil and t1h.slot == 16, "1H weapon recipe 7788 targets slot 16, got " .. tostring(t1h and t1h.slot))

-- (3) Shield recipe (13378) must NOT target holdable slot 17.
local tsh = EN.OwnTarget(13378)
check(tsh == nil, "shield recipe 13378 does not target INVTYPE_HOLDABLE")

-- (4) UI error blacklists slot+spell for the session and moves on.
EN.ArmReplace({ click = "enchown", spell = 7788, target = t1h })
MOCK.fire("UI_ERROR_MESSAGE", "На этот предмет нельзя наложить чары.")
check(EN.ownBlocked["16:7788"] == true, "UI error blacklists slot+spell")
check(EN.OwnTarget(7788) == nil, "blacklisted slot+spell no longer targeted")

print(string.format("fix1322: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
