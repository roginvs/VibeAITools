-- VibeProf 0.12.11: the disenchant confirmation click must reach Enchant.Perform.
dofile("tests/disenchant1210.lua")
local VP = VibeProf
local checks = 0
local function check(c, m) checks = checks + 1; if not c then print("FAIL " .. m) end end
VP.InitDB().enchDEConfirmed = nil
VP.UI.Init()
VP.Refresh()
check(VP.decision.click == "enchdeconfirm", "starts at confirmation: " .. tostring(VP.decision.click))
local btn = VP.UI.button
btn._scripts.PreClick(btn, "LeftButton")
btn._scripts.PostClick(btn, "LeftButton")
check(VP.InitDB().enchDEConfirmed == true, "click confirms disenchanting")
VP.Refresh()
check(VP.decision.click == "enchde", "next click disenchants: " .. tostring(VP.decision.click))
print(checks .. " checks")
