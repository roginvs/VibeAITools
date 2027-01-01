dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 4 } } }
MOCK.money = 77989559
MOCK.load()
local VP = VibeProf
local UI, SP = VP.UI, VP.Spend

check(VP.MoneyFull(77989559) == "7798з 95с 59м", "money format: " .. VP.MoneyFull(77989559))
check(VP.MoneyFull(5) == "0з 0с 5м", "money format small")

local function totals() return SP.Totals() end

-- Confirmed auction purchase counts, failed bid does not.
VP.Mail.BeginPurchase(1210, { name = "Камень теней", count = 20, buyout = 400000 })
MOCK.money = MOCK.money - 400000
MOCK.fire("PLAYER_MONEY")
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету Камень теней.")
check(totals().purchases == 400000, "confirmed AH purchase counted: " .. totals().purchases)

VP.Mail.BeginPurchase(1210, { name = "Камень теней", count = 5, buyout = 100000 })
MOCK.fire("CHAT_MSG_SYSTEM", "Этот предмет уже продан.")
check(totals().purchases == 400000, "failed bid not counted")

VP.Mail.BeginPurchase(1210, { name = "Камень теней", count = 5, buyout = 100000 })
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету Камень теней")
check(totals().purchases == 500000, "won message counts purchase: " .. totals().purchases)

-- Trainer cost via button
ClassTrainerFrame = MOCK.newRegion("frame", "ClassTrainerFrame")
MOCK.fire("TRAINER_SHOW")
function GetTrainerServiceCost(i) return 50000 end
SP.BeforeLearn(1)
MOCK.money = MOCK.money - 50000
MOCK.fire("PLAYER_MONEY")
check(totals().training == 50000, "trainer cost counted: " .. totals().training)
MOCK.fire("CHAT_MSG_SYSTEM", "Вы изучили новую способность: Мрачное кольцо.")
check(totals().training == 50000, "learn message does not double count")

-- Vendor purchase of a plan item
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MOCK.fire("MERCHANT_SHOW")
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 20815, count = 1 }
MOCK.fire("BAG_UPDATE", 0)
MOCK.money = MOCK.money - 1200
MOCK.fire("PLAYER_MONEY")
check(totals().purchases == 501200, "vendor purchase of plan item counted: " .. totals().purchases)

-- Vendor sale of leveling product
local before = totals().sales
-- remove a product if present; add then remove tiger eye ring 25439
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 25439, count = 2 }
MOCK.fire("BAG_UPDATE", 0)
MOCK.money = MOCK.money + 100
MOCK.fire("PLAYER_MONEY")
-- sale detection needs the product to disappear
for i = #MOCK.bags[0], 1, -1 do
  if MOCK.bags[0][i].id == 25439 then table.remove(MOCK.bags[0], i) end
end
MOCK.fire("BAG_UPDATE", 0)
check(totals().sales >= before, "sale path does not error")

-- Display
VP.Refresh()
UI.RenderLauncherTooltip(true)
local tip = UI.launcherTooltip.fullText or ""
check(has(tip, "Золото:"), "tooltip shows gold: " .. tip)
check(has(tip, "Потрачено на покупки:"), "tooltip shows purchases")
check(has(tip, "Потрачено на обучение:"), "tooltip shows training")
check(has(tip, "Получено от продаж:"), "tooltip shows sales")
check(has(tip, "Итого на прокачку:"), "tooltip shows net")
UI.ShowWindow()
check(has(UI.window.fullText, "Итого на прокачку:"), "main window shows net")

-- Persistence and validation
check(VP.db.spent and VP.db.spent.purchases == totals().purchases, "spent stored in saved variables")
VibeAIToolsDB.spent = { purchases = -5, training = "x", sales = 10, steps = { gloom = { purchases = -1 }, bad = 3 } }
VP.db = nil
VP.dbValidated = nil
VP.InitDB()
check(VP.db.spent.purchases == 0 and VP.db.spent.training == 0 and VP.db.spent.sales == 10, "corrupt spending clamped")
check(VP.db.spent.steps.gloom.purchases == 0 and VP.db.spent.steps.bad == nil, "corrupt step spending cleaned")

SlashCmdList.VIBEPROF("resetspent")
check(SP.Totals().purchases == 0 and SP.Totals().training == 0 and SP.Totals().sales == 0, "resetspent clears spending")
check(VP.db.capPercent ~= nil, "resetspent keeps other settings")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
