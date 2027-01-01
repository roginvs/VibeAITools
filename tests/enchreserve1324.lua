-- VibeAITools 0.13.24: leveling enchanting keeps dust that later route steps need.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 }, { id = 10940, count = 7 }, { id = 10939, count = 2 } } }
MOCK.money = 1000000
MOCK.load()
local VP = VibeProf
local EN, S = VP.Enchant, VP.Sell
VP.Modes.Set("ench")
local db = VP.InitDB()
db.enchDEOff = true
db.sellFirst = true
db.recipes = db.recipes or {}
db.recipes.ench = { [14807] = true, [7457] = true }
AuctionFrame:Show()

local plan = EN.Build()
local reserve = EN.RouteReserve(plan)
check((reserve[10940] or 0) > 0, "later steps reserve strange dust, got " .. tostring(reserve[10940]))
check(EN.SellableAmount(plan, 10940, 7) == 0, "strange dust is not sellable while later steps need it")

local offered = false
for _, st in ipairs(S.AllAHStacks(plan)) do if st.id == 10940 then offered = true end end
check(not offered, "strange dust needed later is not offered for sale")

-- Once the route no longer needs it, surplus can be sold again.
plan.state = "done"
check(EN.SellableAmount(plan, 10940, 7) == 7, "finished route does not reserve dust")

print(string.format("enchreserve1324: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
