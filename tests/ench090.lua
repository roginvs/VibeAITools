dofile("tests/mock.lua")
local fails, checks = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
MOCK.skills = { { name = "Наложение чар", rank = 20, max = 75 } }
MOCK.bags = { [0] = { { id = 6218, count = 1 } } }
MOCK.itemNames = {}
MOCK.load()
local VP = VibeProf
VP.Modes.Set("ench")
VP.Refresh()
local d = VP.decision
print("skill", VP.plan.skill, "step", VP.plan.step and VP.plan.step.spell, "click", d.click, "label", d.label)
print("instr", VP.UI.Instruction(d, VP.plan))
check(VP.plan.enchMode, "ench plan")
GetShapeshiftForm = function() return 1 end
VP.Refresh()
print("form", VP.decision.label)
check(tostring(VP.decision.label):find("облика", 1, true) ~= nil, "form hint")
GetShapeshiftForm = function() return 0 end
MOCK.skills = { { name = "Наложение чар", rank = 75, max = 75 } }
VP.Refresh()
print("cap", VP.decision.label)
VP.Modes.Set("jc")
VP.Refresh()
check(not VP.plan.enchMode, "back to jc")
print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
