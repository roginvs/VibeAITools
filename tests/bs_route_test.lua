dofile("tests/mock.lua")
MOCK.skills = { { name = "Кузнечное дело", rank = 1, max = 450 } }
GetSpellInfo = function(id) if id == 3337 then return "Тяжелый шлифовальный камень" end end
MOCK.load()
local VP, BS = VibeProf, VibeProf.Blacksmith
local p = VP.professions.bs
VP.Modes.Set("bs")
for skill = 1, 449 do
  MOCK.skills[1].rank = skill
  local plan = BS.Build()
  local part = assert(plan.part, "no part at " .. skill)
  assert(plan.current.step.from <= skill and plan.current.step.to > skill, "wrong step at " .. skill)
  assert(part.recipe.colours[1] <= skill, "recipe unavailable at " .. skill)
  assert(part.recipe.colours[4] >= part.to, "recipe greys before end of step at " .. skill)
  assert(part.crafts > 0, "zero batch at " .. skill)
end
MOCK.skills[1].rank = 200
MOCK.known = { [9918] = true }
local step = p.steps[13]
local option = VP.Planner.ChooseOption(p, step, 200, {})
assert(option.parts[1][1] == 9916, "orange trainer recipe must beat known yellow stone")
-- Runtime colour beats static colour when the player's window is open.
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
MOCK.tradeLine = p.name
MOCK.trade = { { spell=9916, colour="trivial" }, {spell=9918, colour="optimal"} }
option = VP.Planner.ChooseOption(p, step, 200, {})
assert(option.parts[1][1] == 9918, "prefer live orange recipe")
TradeSkillFrame:Hide()
MOCK.skills[1].rank = 225
BS.unavailable[9937] = true
local plan = BS.Build()
assert(plan.part.spell == 9928, "sold-out design uses trainer fallback")
MOCK.skills[1].rank = 340
BS.unavailable[29568] = true
plan = BS.Build()
assert(plan.part.spell == 29556, "Outland design also has a reachable fallback")
MOCK.skills[1].rank = 450
assert(BS.Build().state == "done", "route completes at 450")
assert(not p.recipes[16649] and not p.recipes[16651], "quest/drop design bottlenecks removed")
assert(p.recipes[9937].source == "design" and p.recipes[29568].design == 23591, "designs are not trainers")
-- Trainer service names use the spell name, even when the product has another name.
assert(p.recipes[3337].name == "Тяжелый шлифовальный камень")
MOCK.skills[1].rank = 125
VibeAIToolsDB.choices.bs = { bs_125_140 = "s3337" }
ClassTrainerFrame = MOCK.newRegion("frame", "ClassTrainerFrame")
MOCK.trainer = { {name="Тяжелый шлифовальный камень", category="available"} }
assert(VP.Craft.NextTrainerService(BS.Build()) == 1, "learn by exact client spell name")
print("OK: blacksmith route at every skill 1–450, live colours and fallbacks")
