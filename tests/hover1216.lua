-- VibeProf 0.12.16: hovering the launcher uses the cached decision (at most one recompute per second).
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
MOCK.load()
local VP = VibeProf
local UI = VP.UI
VP.InitDB()
local clock = 100
GetTime = function() return clock end
local n = 0
local orig = VP.Refresh
VP.Refresh = function(...) n = n + 1; return orig(...) end
VP.Refresh()
check(n == 1, "initial refresh")
clock = clock + 0.2
check(VP.RefreshIfStale(1) == false and n == 1, "fresh decision is reused")
local btn = UI.button
if btn and btn._scripts and btn._scripts.OnEnter then
  for i = 1, 20 do btn._scripts.OnEnter(btn) end
  check(n == 1, "20 hovers within a second do not recompute: " .. n)
end
clock = clock + 1.1
check(VP.RefreshIfStale(1) == true and n == 2, "stale decision is recomputed")
print("hover1216: " .. checks .. " checks")
