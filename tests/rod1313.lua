-- VibeAITools 0.13.13: the bag the user moved the rod / JC kit into becomes the profession bag;
-- key items are never moved by the sorter. enchcraft click does not pass the recipe colour to math.min.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Наложение чар", rank = 95, max = 150 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.load()
local VP = VibeProf
local B, EN = VP.Bags, VP.Enchant
local db = VP.InitDB()
db.tab = "ench"; db.workMode = "ench"; db.autoBags = true; db.autoBagsEvict = true
local bagTypes = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
function GetContainerNumFreeSlots(bag)
  local b = MOCK.bags[bag]
  if not b then return 0, bagTypes[bag] or 0 end
  local free = 0
  for i = 1, (b.slots or 4) do if not b[i] then free = free + 1 end end
  return free, bagTypes[bag] or 0
end

local function where(id)
  local r = {}
  for bag = 0, 3 do
    local b = MOCK.bags[bag]
    for i = 1, (b and b.slots or 0) do
      if b[i] and b[i].id == id then r[#r + 1] = bag end
    end
  end
  return table.concat(r, ",")
end

-- Two rods: old Рунический медный жезл (6218) and Рунический серебряный жезл (6339) in bag 1, dust in bag 1.
MOCK.bags = {
  [0] = { slots = 6 },
  [1] = { slots = 6, { id = 6218, count = 1 }, { id = 6339, count = 1 }, { id = 10940, count = 5 } },
  [2] = { slots = 6 },
  [3] = { slots = 6 },
}
local moves = B.Plan()
check(#moves == 0, "baseline: everything already in rod bag 1, got " .. #moves)
check(db.enchKeyBag == 1, "baseline ench bag 1, got " .. tostring(db.enchKeyBag))

-- User moves the copper rod to bag 2 (silver rod stays in bag 1).
MOCK.bags[1][1] = nil
MOCK.bags[2][1] = { id = 6218, count = 1 }
moves = B.Plan()
local rodMoved, dustTo2 = false, false
for _, m in ipairs(moves) do
  if m.id == 6218 or m.id == 6339 then rodMoved = true end
  if m.id == 10940 and m.fromBag == 1 and m.toBag == 2 then dustTo2 = true end
end
check(not rodMoved, "sorter never moves a rod back")
check(dustTo2, "dust follows the moved rod into bag 2")
check(#moves == 1, "only dust moves, got " .. #moves)
check(db.enchKeyBag == 2, "ench bag updated to 2, got " .. tostring(db.enchKeyBag))

-- Reload: saved choice survives while bag 2 still holds a rod.
B.TrackKeys = nil
moves = B.Plan()
check(#moves == 1 and moves[1].toBag == 2, "plan stays toward bag 2")

-- User moves the silver rod from bag 1 to bag 0: bag 0 becomes the ench bag.
MOCK.bags[1] = { slots = 6, { id = 10940, count = 5 } }
MOCK.bags[0][1] = { id = 6339, count = 1 }
MOCK.bags[2][2] = { id = 10940, count = 3 }
moves = B.Plan()
local bad = false
for _, m in ipairs(moves) do
  if m.id == 6218 or m.id == 6339 then bad = true end
  if m.id == 10940 and m.toBag ~= 0 then bad = true end
end
check(not bad and #moves == 2 and db.enchKeyBag == 0, "second rod move: bag 0 is ench bag, rods untouched, got " .. #moves .. " key " .. tostring(db.enchKeyBag))

-- JC kit symmetric: two kits, user moves one to bag 3.
db.tab = "jc"; db.workMode = "jc"
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = {
  [0] = { slots = 6 },
  [1] = { slots = 6, { id = 20815, count = 1 }, { id = 20815, count = 1 }, { id = 2840, count = 5 } },
  [2] = { slots = 6 },
  [3] = { slots = 6 },
}
-- fresh tracking state is not resettable; emulate by planning baseline then moving.
moves = B.Plan()
MOCK.bags[1][2] = nil
MOCK.bags[3][1] = { id = 20815, count = 1 }
moves = B.Plan()
local kitMoved, copperTo3 = false, false
for _, m in ipairs(moves) do
  if m.id == 20815 then kitMoved = true end
  if m.id == 2840 and m.toBag == 3 then copperTo3 = true end
end
check(not kitMoved, "sorter never moves the JC kit")
check(copperTo3 and db.jcKeyBag == 3, "JC items follow the moved kit into bag 3, key " .. tostring(db.jcKeyBag))

-- enchcraft: FindSpell returns index, colour, avail.
db.tab = "ench"; db.workMode = "ench"
MOCK.tradeLine = "Наложение чар"
MOCK.trade = { { spell = 7795, name = "Рунический серебряный жезл", colour = "optimal", avail = 1 } }
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Show()
MOCK.crafts = {}
local ok, res = pcall(EN.Perform, { click = "enchcraft", spell = 7795, count = 1 })
check(ok, "enchcraft does not error: " .. tostring(res))
check(MOCK.crafts[1] and MOCK.crafts[1].n == 1, "enchcraft crafts 1")

print(string.format("rod1313: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
