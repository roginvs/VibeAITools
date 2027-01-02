-- VibeProf 0.11.2: sell rules by mode.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 400, max = 450 } }
MOCK.bags = { [0] = { slots = 16,
  { id = 40118, count = 2 },  -- Ясный багровый рубин (+20 expertise), bought, recipe not known
  { id = 40113, count = 1 },  -- Рунический багровый рубин (+spell power)
} }
MOCK.load()
local VP = VibeProf
local SR, S = VP.SellRules, VP.Sell
local db = VP.InitDB()

local names = { [40118] = "Ясный багровый рубин", [40113] = "Рунический багровый рубин", [36919] = "Багровый рубин" }
local class = { [40118] = "Самоцветы", [40113] = "Самоцветы", [36919] = "Самоцветы" }
function GetItemInfo(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end
  return names[id] or MOCK.itemNames[id], nil, 4, 80, 0, class[id], "Красный самоцвет", 1, "", "tex", 90000
end

local tips = {
  [40118] = { "Ясный багровый рубин", "+20 к мастерству", "Для красного гнезда." },
  [40113] = { "Рунический багровый рубин", "+23 к силе заклинаний", "Для красного гнезда." },
}
SR.TooltipLines = function(bag, slot)
  local it = MOCK.bags[bag] and MOCK.bags[bag][slot]
  return it and tips[it.id] or nil
end

function UnitClass() return "Воин", "WARRIOR" end
function GetNumTalentGroups() return 2 end
-- group 1: protection (tab 3), group 2: fury (tab 2)
function GetTalentTabInfo(tab, inspect, isInspect, group)
  local pts = { [1] = { 5, 3, 63 }, [2] = { 10, 61, 0 } }
  return "tab", "icon", pts[group] and pts[group][tab] or 0
end

local function ids(list)
  local set = {}
  for _, st in ipairs(list) do set[st.id] = st end
  return set
end

-- Specs detected: protection + fury.
local specs = SR.Specs()
check(#specs == 2, "two specs detected: " .. tostring(#specs))
local sn = {}
for _, s in ipairs(specs) do sn[s.name] = true end
check(sn["Защита"] and sn["Неистовство"], "specs are Защита and Неистовство")

-- Leveling: bought cut gem the character cannot craft is not offered.
db.tab = "jc"; db.workMode = "level"
VP.Planner.Build("jc")
local plan = VP.Planner.Build("jc")
local ah = S.AllAHStacks(plan)
check(not ids(ah)[40118], "leveling: bought Ясный багровый рубин is not offered for sale")
check(not ids(ah)[40113], "leveling: bought Рунический багровый рубин is not offered for sale")
local sah = S.Surplus(plan)
check(not ids(sah)[40118], "leveling surplus: bought cut gem not offered")

-- Leveling: once the cut recipe is known, the cut may be sold.
MOCK.known = { [66450] = true }
ah = S.AllAHStacks(plan)
check(ids(ah)[40118] ~= nil, "leveling: known cut recipe -> Ясный багровый рубин may be sold")
check(not ids(ah)[40113], "leveling: other cut still unknown -> not sold")
MOCK.known = nil

-- Earn: spare loose gems sell regardless of their usefulness for either spec.
db.tab = "earn"; db.workMode = "earn"
ah = S.AllAHStacks(plan)
check(ids(ah)[40118] ~= nil, "earn: spare expertise gem sold for prot/fury warrior")
local sp = ids(ah)[40113]
check(sp ~= nil, "earn: spell power gem sold for warrior")
check(sp and sp.sellWhy and sp.sellWhy:find("запасной камень", 1, true), "earn: spare-gem reason shown")

-- Having this gem already socketed must not reserve another loose copy.
GetInventoryItemLink = function(_, slot) if slot == 1 then return "|Hitem:12345:0:40118:0:0:0:0:0|h[gear]|h" end end
SR.InvalidateCache()
check(ids(S.AllAHStacks(plan))[40118] ~= nil, "earn: loose copy of equipped gem is sold")

-- Keep mark.
SR.SetKeep(40113, true)
ah = S.AllAHStacks(plan)
check(not ids(ah)[40113], "keep mark: marked gem is not sold in earn")
SR.SetKeep(40113, false)

-- Soulbound gem kept.
tips[40113] = { "Рунический багровый рубин", "Персональный предмет", "+23 к силе заклинаний" }
ah = S.AllAHStacks(plan)
check(not ids(ah)[40113], "soulbound gem kept")
tips[40113] = { "Рунический багровый рубин", "+23 к силе заклинаний" }

-- Unknown tooltip: keep.
local saved = tips[40113]
tips[40113] = nil
ah = S.AllAHStacks(plan)
check(not ids(ah)[40113], "unreadable tooltip: keep")
tips[40113] = saved

-- Balance druid: spare spell power gem also sells.
function UnitClass() return "Друид", "DRUID" end
function GetTalentTabInfo(tab) return "tab", "icon", tab == 1 and 58 or 0 end
function GetNumTalentGroups() return 1 end
ah = S.AllAHStacks(plan)
check(ids(ah)[40113] ~= nil, "earn: spare spell power gem sold for balance druid")

-- Options button exists.
VP.UI.CreateWindow()
check(VP.UI.window and VP.UI.window.sellKeepToggle ~= nil, "right-click window has the keep toggle")

print(string.format("v1120: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
