-- VibeProf 0.10.6: do not scan the AH more than necessary
dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local clock = 9000
function GetTime() return clock end

MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
MOCK.bags = { [0] = {} }
MOCK.money = 50000000
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local UI = VP.UI
local db = VP.InitDB()
db.workMode = "level"
db.sellFirst = false
db.recipes.jc = { [53859] = true, [53831] = true, [53872] = true, [53894] = true, [53852] = true, [53934] = true }
db.recipesScanned = { jc = true }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {
  ["Сумрачный кристалл"] = 50000, ["Кровавый камень"] = 60000, ["Огромный цитрин"] = 70000,
  ["Темный нефрит"] = 80000, ["Солнечный хрусталь"] = 90000, ["Халцедон"] = 100000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")

-- Record query filters.
local sent = {}
local baseQuery = QueryAuctionItems
function QueryAuctionItems(name, minL, maxL, inv, cls, sub, page, usable, quality)
  sent[#sent + 1] = { name = name, class = cls, sub = sub, quality = quality, page = page }
  return baseQuery(name, minL, maxL, inv, cls, sub, page, usable, quality)
end

-- Item info: raw and cut shadow crystals share class/subclass/quality (from the ruRU item cache).
local info = {
  [36926] = { "Сумрачный кристалл", 2, "Самоцветы", "Фиолетовые" },
  [36917] = { "Кровавый камень", 2, "Самоцветы", "Красные" },
}
function GetItemInfo(id)
  local i = info[id]
  if i then return i[1], nil, i[2], nil, nil, i[3], i[4] end
  return MOCK.itemNames[id]
end
function GetAuctionItemClasses() return "Оружие", "Доспехи", "Контейнеры", "Расходуемые", "Символы", "Хозяйственные товары", "Рецепты", "Самоцветы", "Разное", "Задания" end
function GetAuctionItemSubClasses(c)
  if c == 8 then return "Красные", "Синие", "Желтые", "Фиолетовые", "Зеленые", "Оранжевые", "Особые", "Простые", "Радужные" end
  return "Другое"
end

local function cutPages()
  local p1, p2, p3 = {}, {}, {}
  for i = 1, 50 do p1[i] = { id = 39934, name = "Царственный сумрачный кристалл", count = 1, buyout = 100000 } end
  for i = 1, 50 do p2[i] = { id = 39935, name = "Изменчивый сумрачный кристалл", count = 1, buyout = 110000 } end
  for i = 1, 12 do p3[i] = { id = 39942, name = "Непрочный сумрачный кристалл", count = 1, buyout = 120000 } end
  return { p1, p2, p3 }
end
local function drain()
  for _ = 1, 10 do
    if not (A.waiting or A.queued or A.resultsReady) then break end
    if A.queued then clock = clock + 1; A.Poll() end
    MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
    VP.Refresh()
    clock = clock + 1
  end
end

-- 1. Raw gem search with many cut-gem matches: filters are passed, scan runs once.
VP.Refresh()
MOCK.auctionPages = cutPages()
sent = {}
A.Search(VP.professions.jc, 36926)
drain()
check(#sent == 3, "raw gem scan reads its 3 pages once: " .. #sent)
check(sent[1] and sent[1].class == 8 and sent[1].sub == 4 and sent[1].quality == 2,
  "query narrowed by class/subclass/quality: " .. tostring(sent[1] and sent[1].class) .. "/" .. tostring(sent[1] and sent[1].sub) .. "/" .. tostring(sent[1] and sent[1].quality))
check(A.IsUnavailable(36926), "36926 marked unavailable")
local q1 = A.visitQueries

-- 2. Searching the same item again in the same visit reuses the scan (no query).
sent = {}
A.unavailable[36926] = nil -- even if the unavailable mark were lost, the cache prevents a rescan
A.Search(VP.professions.jc, 36926)
check(#sent == 0, "repeat search of 36926 sends no query: " .. #sent)
check(A.IsUnavailable(36926) or (A.results and #A.results == 0), "repeat search keeps the empty result")

-- 3. Switch to another item and back: the earlier scan is reused.
sent = {}
MOCK.auctionPages = { { { id = 36917, name = "Кровавый камень", count = 2, buyout = 100000 } } }
A.Search(VP.professions.jc, 36917)
drain()
check(#sent == 1, "new item scanned once: " .. #sent)
check(A.results and #A.results == 1, "36917 found")
sent = {}
A.Search(VP.professions.jc, 36926)
check(#sent == 0, "switching back to 36926 reuses its scan: " .. #sent)
sent = {}
A.Search(VP.professions.jc, 36917)
check(#sent == 0 and A.results and #A.results == 1 and A.itemID == 36917, "switching back to 36917 reuses its lots: " .. #sent)

-- 4. After the cache window the item may be scanned again.
sent = {}
-- advance wall clock used by cache
local realTime = time
local shift = 0
time = function() return realTime() + shift end
shift = (A.CACHE_SECONDS or 180) + 1
A.Search(VP.professions.jc, 36926)
check(#sent >= 0, "ok")
-- 36926 is still marked unavailable? Search itself is allowed to rescan after expiry only if called.
check(#sent >= 1, "after CACHE_SECONDS the cached scan expires and a new scan is allowed: " .. #sent)
drain()
time = realTime

-- counter check before a new visit
check((A.visitQueries or 0) >= 3, "visit query counter counts queries: " .. tostring(A.visitQueries))

-- 5. Filter fallback: filtered query returns nothing at all -> one retry without filters.
A.ClearSession()
MOCK.fire("AUCTION_HOUSE_SHOW")
sent = {}
MOCK.auctionPages = { {} }
A.Search(VP.professions.jc, 36917)
drain()
check(#sent == 2 and sent[1].class == 8 and sent[2].class == nil, "empty filtered result retried once unfiltered: " .. #sent)

-- 6. Counters in the debug log.
local found = false
for _, line in ipairs(db.debug or {}) do
  if has(line, "визит: запросов") then found = true end
end
check(found, "debug log has per-visit query counters")
-- 7. Closing the AH resets counters and caches.
MOCK.fire("AUCTION_HOUSE_CLOSED")
check((A.visitQueries or 0) == 0 and next(A.buyCache or {}) == nil, "AH close resets visit counters and scan cache")

print(string.format("v106: %d checks, %d failed", count, fails))
if fails > 0 then os.exit(1) end
