dofile("tests/mock.lua")
local fails, checks = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
VibeAIToolsDB = { spent = { purchases = 500, training = 0, sales = 0, steps = {} }, bulk = { on = true, target = 300 } }
MOCK.skills = { { name = "Ювелирное дело", rank = 100, max = 150 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local db = VP.InitDB()
check(db.spent.purchases == 500, "spent migrated: " .. tostring(db.spent.purchases))
check(db.spentByProf.jc == db.spent, "spent alias jc")
check(db.bulk.on == true and db.bulkByProf.jc == db.bulk, "bulk migrated")
VP.Modes.Set("ench")
db = VP.InitDB()
check(db.spent.purchases == 0, "ench spent separate")
db.spent.purchases = 77
VP.Modes.Set("jc")
check(VP.InitDB().spent.purchases == 500, "jc spent kept")
VP.Modes.Set("ench")
check(VP.InitDB().spent.purchases == 77, "ench spent kept")
check(#VP.Earn.AllCuts() > 0, "cuts strategy")
-- account reserve
UnitName = function() return "Булкобаба" end
VibeAIToolsAccountDB = { enchNeeds = { needs = { [34054] = 10 } } }
check(VP.Account.ReservedForOwl(34054), "reserved for owl")
UnitName = function() return "Булкодевка" end
check(not VP.Account.ReservedForOwl(34054), "owl itself not reserved")
print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
