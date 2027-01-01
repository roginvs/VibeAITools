-- VibeAITools 0.13.2: O(1) hover display, no Refresh or BuildStable per hover, profiler logs slow handlers and hover storms.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. tostring(msg)) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
local D = VP.Debug
VP.InitDB()

local clock = 100
local profMs = 1000
GetTime = function() return clock end
debugprofilestop = function() return profMs end

local refreshCalls = 0
local origRefresh = VP.Refresh
VP.Refresh = function(...) refreshCalls = refreshCalls + 1; return origRefresh(...) end

local buildCalls = 0
local origBuild = VP.Tooltip.BuildStable
VP.Tooltip.BuildStable = function(...) buildCalls = buildCalls + 1; return origBuild(...) end

VP.Refresh()
check(refreshCalls == 1, "initial refresh")
check(buildCalls == 0, "no tooltip build before hover")

local btn = UI.button
btn._scripts.OnEnter(btn)
check(refreshCalls == 1, "first hover does not recompute cached decision")
check(buildCalls == 1, "first hover builds tooltip once")
check(UI.launcherTooltip and UI.launcherTooltip:IsShown(), "tooltip shown on hover")
check(VibeAIToolsTooltipUpdater and not VibeAIToolsTooltipUpdater:IsShown(), "idle hover does not keep OnUpdate updater running")

-- Repeated OnEnter/OnLeave across several seconds must do ZERO Refresh and ZERO BuildStable.
for i = 1, 15 do
  clock = clock + 2
  btn._scripts.OnLeave(btn)
  btn._scripts.OnEnter(btn)
end
check(refreshCalls == 1, "15 OnEnter/OnLeave cycles over 30s do not call VP.Refresh: " .. refreshCalls)
check(buildCalls == 1, "15 OnEnter/OnLeave cycles reuse cached tooltip without BuildStable: " .. buildCalls)

-- Event-driven VP.Refresh invalidates cache and updates visible tooltip once.
VP.Refresh()
check(refreshCalls == 2, "explicit refresh runs")
check(buildCalls == 2, "refresh while hovered re-renders tooltip once: " .. buildCalls)

-- Profiler: OnEnter > 10/s logs a single throttled hover storm line.
D.ResetPerf()
local db = VP.InitDB()
db.debug = {}
clock = 500
for i = 1, 15 do
  btn._scripts.OnLeave(btn)
  btn._scripts.OnEnter(btn)
end
local storms = 0
for _, line in ipairs(db.debug) do
  if line:find("perf hover storm", 1, true) then storms = storms + 1 end
end
check(storms == 1, "hover storm (>10 OnEnter/s) logged once (throttled): " .. storms)

-- Profiler: handler > 30ms logs a single throttled slow line.
D.ResetPerf()
db.debug = {}
clock = 600
local origShow = UI.ShowLauncherTooltip
UI.ShowLauncherTooltip = function(...)
  profMs = profMs + 45
  return origShow(...)
end
btn._scripts.OnEnter(btn)
btn._scripts.OnEnter(btn)
UI.ShowLauncherTooltip = origShow
local slows = 0
for _, line in ipairs(db.debug) do
  if line:find("perf slow OnEnter", 1, true) then slows = slows + 1 end
end
check(slows == 1, "slow OnEnter (>30ms) logged once (throttled): " .. slows)

print(string.format("hover132: %d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
