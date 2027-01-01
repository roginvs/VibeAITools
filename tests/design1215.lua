-- VibeProf 0.12.15: hint to buy a cut design for raw Страхолит without a known cut.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 }, { name = "Наложение чар", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP = VibeProf
local E, UI, SR, A = VP.Earn, VP.UI, VP.SellRules, VP.Auction
local db = VP.InitDB()
local clock = 100
GetTime = function() return clock end
local now = 1800000000
time = function() return now end
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
IsQuestFlaggedCompleted = function() return true end

local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {} }
local prices = AUCTIONATOR_PRICE_DATABASE[K]
local vendor = {}
local function named(id, name, price, vp)
  MOCK.itemNames[id] = name
  prices[name] = price
  vendor[id] = vp or 1000
end
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  local class = "Хозяйственные товары"
  if type(id) == "number" and E.IsRawGem(id) then class = "Самоцветы" end
  return MOCK.itemNames[id] or ("item" .. tostring(id)), nil, 2, 70, 0, class, class, 20, "", nil, vendor[id] or 1000
end
GetItemCount = function() return 0 end

local jc = VP.professions.jc
local products = {}
local needed = {}
for _, r in pairs(jc.recipes) do
  for _, rg in ipairs(r.reagents or {}) do needed[rg[1]] = true end
end
for id in pairs(VP.Sell.Products(jc)) do
  if not needed[id] and not E.IsCutItem(id) and not E.IsRawGem(id) and not VP.Sell.Protected(jc)[id] then
    products[#products + 1] = id
  end
end
table.sort(products)
local X, Y
for _, id in ipairs(products) do
  for spell, r in pairs(jc.recipes) do
    if r.item == id then
      db.recipes = db.recipes or {}
      db.recipes.jc = db.recipes.jc or {}
      db.recipes.jc[spell] = true
    end
  end
end
local SCROLL = 52740
named(SCROLL, "Свиток чар для нагрудника - все характеристики VI", 2000000, 1000)
local DS
for _, c in ipairs(VP.EarnCuts) do if c.gem == 36928 then DS = c; break end end
named(36928, "Страхолит", 2000000, 40000)
named(DS.item, DS.name, 3000000, 40000)

UI.Init()
db.sellFirst = true
if VP.Daily and db.daily then db.daily = false end

local function refresh()
  A.StopScan()
  A.posting = nil
  A.itemID = nil
  VP.Refresh()
  return VP.decision or {}
end
local function desc(d) return tostring(d and d.click) .. " / " .. tostring(d and d.label) end
local function contains(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local function reset()
  E.LiquidityDB().illiquid = {}
  E.LiquidityDB().items = {}
  MOCK.sold = {}
  posts = {}
  A.sell = nil
  A.sellCache = {}
  A.pendingPost = nil
  VP.Sell.removing = {}
  clock = clock + 10
end
local function setAH(on)
  MerchantFrame:Hide()
  if on then AuctionFrame:Show() else AuctionFrame:Hide() end
end
local function bag(list)
  MOCK.bags = { [0] = { slots = 20 } }
  for i, id in ipairs(list) do
    if type(id) == "table" then MOCK.bags[0][i] = id else MOCK.bags[0][i] = { id = id, count = 1 } end
  end
end


local function tipHas(sub)
  for _, l in ipairs(E.TooltipLines(VP.plan)) do if contains(l, sub) then return true end end
  return false
end
named(36928, "Страхолит", 2000000, 40000)
named(40136, "Сбалансированный страхолит", 3735000, 1000)
named(40135, "Таинственный страхолит", 3545000, 1000)
named(40131, "Непрочный страхолит", 1780000, 1000)
named(46934, "Эскиз: сбалансированный страхолит", nil, 1000)
UI.SelectTab("earn")
setAH(true)
db.recipes.jc = {}
bag({ { id = 36928, count = 4 } })
MOCK.money = 740000
local d = refresh()
check(contains(d.label, "Эскиз: сбалансированный страхолит"), "hint names best design: " .. desc(d))
check(contains(d.label, "4 Даларанских знака ювелира") and contains(d.label, "Тимоти Джонса"), "hint names cost and vendor: " .. desc(d))
check(contains(d.label, "прибыль ~"), "hint says cutting is better: " .. desc(d))
check(tipHas("Эскиз: сбалансированный страхолит"), "tooltip has hint")

-- A known cut: no hint.
local DS
for _, c in ipairs(VP.EarnCuts) do if c.gem == 36928 and not DS then DS = c end end
db.recipes.jc = { [DS.spell] = true }
d = refresh()
check(not contains(d.label, "Можно купить «Эскиз"), "known cut: no hint: " .. desc(d))
db.recipes.jc = {}

-- No raw gem and not a buy candidate: no hint.
bag({})
d = refresh()
check(not contains(d.label, "Можно купить «Эскиз"), "no gem: no hint: " .. desc(d))

-- Leveling mode: no hint.
UI.SelectTab("jc")
bag({ { id = 36928, count = 4 } })
d = refresh()
check(not contains(d.label, "Можно купить «Эскиз"), "leveling: no hint: " .. desc(d))
print("design1215: " .. checks .. " checks")
