dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
local btn = UI.button
local bx, by = 1800, 40
local sw, sh = 1920, 1080
btn.GetCenter = function() return bx, by end
btn.GetWidth = function() return 32 end
btn.GetHeight = function() return 32 end
UIParent.GetWidth = function() return sw end
UIParent.GetHeight = function() return sh end

VP.Refresh()
btn._scripts.OnEnter(btn)
local f = UI.launcherTooltip
check(f and f:IsShown(), "hover shows tooltip")
check(f:GetWidth() == 500, "tooltip width is 500")
check(f.side == "LEFT" and f.position.x + 500 <= bx - 16, "right half: tooltip is left of button")

local rightX = f.position.x
local original = VP.Tooltip.Build
VP.Tooltip.Build = function() return { string.rep("Очень длинная строка ", 10) } end
VP.Refresh()
check(f:GetWidth() == 500, "long line keeps fixed width")
check(f.fontStrings[1]:GetWidth() == 480, "text wraps within fixed width")
check(#f.lines == 1 and not f.fontStrings[2]:IsShown(), "unused lines hidden")
check(f.position.x == rightX, "horizontal position stable after refresh")
VP.Tooltip.Build = function() return { "Коротко", "Ещё" } end
VP.Refresh()
check(f:GetWidth() == 500 and f.position.x == rightX, "short content keeps fixed width and position")
check(f.fontStrings[2]:IsShown(), "new line shown")
check(f.position.y == 24, "bottom button aligns tooltip bottom")

bx, by = 100, 1070
VP.Refresh()
check(f.side == "RIGHT" and f.position.x >= bx + 16, "left half: tooltip is right of button after moving")
check(f.position.y + f:GetHeight() <= sh - 4, "top edge clamped")

sw = 800
bx, by = 390, 0
VP.Refresh()
check(f.side == "RIGHT", "narrow screen still follows requested side")
check(f.position.x + f:GetWidth() <= sw - 4, "right screen edge clamped")
check(f.position.y >= 4, "bottom screen edge clamped")

bx = 410
VP.Refresh()
check(f.side == "LEFT" and f.position.x >= 4, "left screen edge clamped")

sw, sh = 1920, 1080
UIParent.GetEffectiveScale = function() return 0.8 end
btn.GetEffectiveScale = function() return 0.8 end
bx, by = 700, 500
VP.Refresh()
check(f.side == "RIGHT" and f.position.x == 722, "scaled coordinates")

local many = {}
for i = 1, 200 do many[i] = "Строка " .. i end
VP.Tooltip.Build = function() return many end
VP.Refresh()
local scale = f.position.scale
check(scale < 1 and f.position.y >= 4 and f.position.y + f:GetHeight() * scale <= sh - 3, "very tall tooltip fits on screen")

VP.Tooltip.Build = original
btn._scripts.OnLeave(btn)
check(not f:IsShown() and not VibeProfTooltipUpdater:IsShown(), "leaving hides tooltip and stops updates")

btn._scripts.OnEnter(btn)
check(f:IsShown() and f.position.scale == 1, "showing again restores normal scale")
MOCK.combat = true
MOCK.fire("PLAYER_REGEN_ENABLED")
MOCK.fire("PLAYER_REGEN_DISABLED")
VibeProfTooltipUpdater._scripts.OnUpdate(VibeProfTooltipUpdater, 1)
check(not f:IsShown(), "combat hides tooltip")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
