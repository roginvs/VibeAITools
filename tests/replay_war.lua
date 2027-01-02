-- Optional local replay fixture; portable tests do not require private SavedVariables.
local fixture = io.open("/workspace/svwar/account.lua", "r")
if not fixture then print("SKIP: private replay fixture /workspace/svwar is absent"); return end
fixture:close()

dofile("tests/mock.lua")
MOCK.skills = { { name = "Ювелирное дело", rank = 444, max = 450 }, { name = "Наложение чар", rank = 450, max = 450 } }
MOCK.load()
local VP = VibeProf
dofile("/workspace/svwar/account.lua"); VibeAIToolsAccountDB = VibeAIToolsAccountDB
dofile("/workspace/svwar/char.lua"); VibeAIToolsDB = VibeAIToolsDB
dofile("/workspace/svwar/auc.lua")
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
UnitName = function() return "Булкобаба" end
UnitFactionGroup = function() return "Alliance" end
local db = VP.InitDB()
print("tab", db.tab, db.workMode)
local calls = 0
debug.sethook(function() calls = calls + 1; if calls > 20000000 then error("TOO MANY CALLS") end end, "", 1000)
local t0 = os.clock()
local ok, err = pcall(VP.Refresh)
debug.sethook()
print("refresh", ok, err, "cpu", os.clock() - t0, "calls", calls)
print("decision", VP.decision and VP.decision.click, VP.decision and VP.decision.label)
for _, name in ipairs({"AuctionFrame","MerchantFrame"}) do _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide() end
MOCK.bags = { [0] = { slots = 20, [1] = { id = 36928, count = 17 } } }
MOCK.itemNames[36928] = "Страхолит"
MOCK.money = 800000
for _, mode in ipairs({"none","ah","merchant"}) do
  if mode == "ah" then AuctionFrame:Show() else AuctionFrame:Hide() end
  if mode == "merchant" then MerchantFrame:Show() else MerchantFrame:Hide() end
  local counts = {}
  debug.sethook(function(ev, line) local info = debug.getinfo(2, "S") end, "", 0)
  debug.sethook(function() local i = debug.getinfo(2, "Sl"); if i then local k = i.short_src .. ":" .. i.currentline; counts[k] = (counts[k] or 0) + 1 end end, "l")
  local t0 = os.clock()
  for k = 1, 5 do VP.Refresh(); if UI and VP.UI.RenderLauncherTooltip then pcall(VP.UI.RenderLauncherTooltip, true) end end
  debug.sethook()
  local arr = {}
  for k, v in pairs(counts) do arr[#arr+1] = {k, v} end
  table.sort(arr, function(a,b) return a[2] > b[2] end)
  print(mode, "cpu", os.clock()-t0, VP.decision.click, tostring(VP.decision.label):sub(1,120))
  for i = 1, 8 do if arr[i] then print("   ", arr[i][2], arr[i][1]) end end
end
