-- VibeAITools 0.13.9: enchanting hover tooltip has the same detail as jewelcrafting
-- (color-threshold crafts, multi-step until trainer/recipe boundary, minus bags/bank/mail/transit,
-- capped by gold, vellum when using scrolls, bulk non-rod crafts).
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 } } }
MOCK.money = 50000000 -- 5000g
MOCK.load()
local VP = VibeProf
local EN = VP.Enchant
local A = VP.Auction
local db = VP.InitDB()
db.earnBatch = 20 -- explicit legacy leveling fixture, independent of the earn default
db.workMode = "ench"
db.tab = "ench"
db.enchBuyGreensOff = true -- isolate mat buying from green-DE scan

-- Equip wrists so own-gear mode is active for bracer enchants.
local eq = { [9] = { id = 37113, ench = 0, name = "Демонические тканые поручи", equipLoc = "INVTYPE_WRIST" } }
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, "Доспехи", "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
local bagCounts = {}

function GetItemCount(id) return bagCounts[id] or 0 end

local prices = { [10940] = 20000, [38682] = 10000, [6217] = 5000, [10938] = 3000, [11039] = 40000 }
VP.Prices.ByID = function(prof, id) return prices[id] end
VP.Auction.Reference = function(prof, id) return prices[id] end

local function plain(lines)
  local out = {}
  for i, l in ipairs(lines) do out[i] = (tostring(l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  return table.concat(out, "\n")
end
local function tip()
  VP.Refresh()
  return plain(VP.Tooltip.BuildStable(VP.decision, VP.plan, 1000))
end
local function expect(t, sub)
  check(has(t, sub), "missing <" .. sub .. ">")
end

-- Own gear, inventory in every location, full shopping list.
bagCounts[10940] = 5
MOCK.bags[0][2] = { id = 10940, count = 5 }
db.bank = { updatedAt = time(), items = { [10940] = 10 } }
VP.Mail.AddRecord(10940, 6)
local t = tip()
expect(t, "Наложение чар: 14/75")
expect(t, "Шаг 2 (2-90): Чары для браслетов: здоровье I (оранжевый)")
expect(t, "Осталось сделать: ~66 шт. до навыка 75 (затем тренер)")
expect(t, "С навыка 70 станет жёлтый (~56 шт.)")
expect(t, "Странная пыль: нужно 66 | сумки 5 | банк 10 | почта 0 | в пути 6")
expect(t, "Странная пыль x45: 45 x 2з = 90з")
expect(t, "Ещё нужно (оценка): 90з 0с 0м до 75")
expect(t, "Золото: 5000з 0с 0м")
expect(t, "Хватит: после покупок останется 4910з 0с 0м")
expect(t, "На почте: -")
expect(t, "Письма в пути: Странная пыль x6")
expect(t, "Дальше: выучи следующий ранг у тренера наложения чар; затем с навыка 75 (2-90): Чары для браслетов: здоровье I")
expect(t, "Наложить чары: Чары для браслетов: здоровье I x66 (14-75) -> Наручи (Демонические тканые поручи) | из сумок сейчас: 5 шт.")
expect(t, [["Чарить свои вещи": включено - Наручи]])
expect(t, "Подмастерье (до 150): с навыка 50 - тренер наложения чар")

-- Hover displays the cached render and does not rebuild anything.
local btn = VP.UI.button
btn._scripts.OnEnter(btn)
local calls = { refresh = 0, build = 0, stable = 0, cache = 0, price = 0 }
local function spy(tbl, key, name)
  local orig = tbl[key]
  tbl[key] = function(...) calls[name] = calls[name] + 1; return orig(...) end
  return function() tbl[key] = orig end
end
local restore = {
  spy(VP, "Refresh", "refresh"), spy(EN, "Build", "build"),
  spy(VP.Tooltip, "BuildStable", "stable"), spy(EN, "CacheTooltip", "cache"),
  spy(VP.Prices, "ByID", "price"),
}
for i = 1, 3 do btn._scripts.OnLeave(btn); btn._scripts.OnEnter(btn) end
for _, f in ipairs(restore) do f() end
for k, v in pairs(calls) do check(v == 0, "hover must not call " .. k .. ", got " .. v) end

-- Inbox mail is displayed separately from items in transit.
local inboxPlan = {}
for k, v in pairs(VP.plan) do inboxPlan[k] = v end
inboxPlan.enchTip = nil
inboxPlan.mail = { [10940] = 15 }
local inbox = EN.CacheTooltip(inboxPlan, VP.decision)
local inboxText = plain(VP.Tooltip.BuildStable(VP.decision, inboxPlan, 1000))
expect(inboxText, "Странная пыль: нужно 66 | сумки 5 | банк 10 | почта 15 | в пути 6")
expect(inboxText, "На почте: Странная пыль x15 - забери письма")
expect(inboxText, "Странная пыль x30: 30 x 2з = 60з")

-- Scrolls: vellum is part of the shopping list.
db.enchOwnGear = false
db.bank, db.mail, db.mailBuys = nil, {}, {}
bagCounts = {}
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 } } }
db.mailPending = { { id = 10940, count = 6, at = time() } }
t = tip()
expect(t, "Материал для свитка брони x20: 20 x 1з = 20з")
expect(t, "Странная пыль x14: 14 x 2з = 28з")
expect(t, "Покупка подтверждается: Странная пыль x6")
expect(t, "Ещё нужно (оценка): 48з 0с 0м до 75")
expect(t, [["Чарить свои вещи": выключено]])
db.mailPending = {}

-- Not enough gold: show the full cost and the affordable part.
MOCK.money = 300000
t = tip()
expect(t, "Странная пыль x10: 10 x 2з = 20з")
expect(t, "Материал для свитка брони x10: 10 x 1з = 10з [свитки]")
MOCK.money = 50000000

db.enchScrollBatch = nil
-- Rod craft.
MOCK.skills = { { name = "Наложение чар", rank = 1, max = 75 } }
MOCK.bags = { [0] = { slots = 16 } }
t = tip()
expect(t, "Медный жезл x1: 1 x 50с = 50с")
expect(t, "Сделать: Рунический медный жезл x1 (1-2)")
expect(t, "Подмастерье (до 150): с навыка 50")

-- Missing tool rod before an enchant.
MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
t = tip()
expect(t, "Жезл: нет Рунический медный жезл")
expect(t, "Медный жезл x1")

-- Current formula and upcoming trainer recipe.
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 } } }
prices[10998] = 10000
EN.Formulas.recordAH(11039, true)
t = tip()
expect(t, "Формула чар для плаща: ловкость I x1: 1 x 4з = 4з [формула]")
expect(t, "Сейчас: купи Формула чар для плаща: ловкость I x1 - Дальрия, Ясеневый лес или аукцион")
expect(t, "С навыка 135: открой окно учителя. Я выучу Чары для браслетов: выносливость II")

-- Rank cap, not learned and done states render without errors.
MOCK.skills = { { name = "Наложение чар", rank = 75, max = 75 } }
t = tip()
expect(t, "Достигнут предел ранга 75: сначала выучи следующий ранг у тренера наложения чар")
MOCK.skills = { { name = "Наложение чар", rank = 450, max = 450 } }
t = tip()
expect(t, "Прокачка до 450 завершена")
MOCK.skills = {}
t = tip()
expect(t, "Наложение чар: не изучено")

print(string.format("ench_tooltip139: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
