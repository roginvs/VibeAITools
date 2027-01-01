-- VibeAITools 0.13.16: NPC coordinates in hints and map pin.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.load()
local VP = VibeProf
local N = VP.NPCMap
local db = VP.InitDB()
function UnitFactionGroup() return "Alliance" end

check(N and N.Enabled(), "option on by default")
local t = N.Apply("Главное: иди Дальрия, Ясеневый лес: купи Формула x1")
check(t:find("Ясеневый лес 35.1, 52.1", 1, true) ~= nil, "Dalria hint gets coords: " .. t)
check(N.Target() and N.Target().name == "Дальрия", "pin target is Dalria")
local t2 = N.Apply("иди к тренеру наложения чар (Лукан Корделл, Штормград или Таладан, Дарнас): выучи")
check(t2:find("Штормград 52.9, 74.5", 1, true) ~= nil and N.Target().name == "Лукан Корделл", "Alliance trainer chosen: " .. t2)
local t3 = N.Apply("Иди к Тимоти Джонсу, Даларан, Торговая биржа магов, ювелирная лавка (40.6, 35.3): сдай")
check(select(2, t3:gsub("35%.3", "")) == 1 and N.Target().name == "Тимоти Джонс", "existing coords not duplicated: " .. t3)
N.Apply("Главное: сделай что-нибудь")
check(N.Target() == nil, "pin clears when hint has no NPC")
db.npcMapPin = false
local t4 = N.Apply("иди Дальрия, Ясеневый лес")
check(t4 == "иди Дальрия, Ясеневый лес" and N.Target() == nil, "option off: no coords, no pin")
db.npcMapPin = nil
local shown = VP.UI.Instruction({ label = "x", click = "window" }, VP.plan)
check(type(shown) == "string", "instruction works with NPC map hook")

print(string.format("npcmap1316: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
