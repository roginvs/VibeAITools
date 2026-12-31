dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 204, max = 225 } }
MOCK.prices = { [20961] = 800 }
MOCK.bags = { [0] = { { id = 20961, count = 4 } } }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Цитриновое кольцо быстрого исцеления"] = 50000 } }
MOCK.load()
local VP = VibeProf
local plan = VP.Planner.Build("jc")
local ah, vendor = VP.Sell.Surplus(plan)
check(#ah > 0, "high Auctionator price initially marks rings for auction: ah " .. #ah)

VP.Auction.sellCache = { [20961] = { lowestUnit = 4500, at = time() } }
plan = VP.Planner.Build("jc")
ah, vendor = VP.Sell.Surplus(plan)
local ringAH, ringVendor = false, false
for _, st in ipairs(ah) do if st.id == 20961 then ringAH = true end end
for _, st in ipairs(vendor) do if st.id == 20961 and st.where == "vendor" then ringVendor = true end end
check(not ringAH and ringVendor, "45s market price classifies citrine rings as vendor")

VP.Refresh()
local lines = VP.Tooltip.BuildStable and VP.Tooltip.BuildStable(VP.decision, VP.plan) or VP.Tooltip.Build(VP.decision, VP.plan)
local text = table.concat(lines, "\n")
check(text:find("Продать:", 1, true) ~= nil, "tooltip always has sell section: " .. text:sub(1, 200))
check(text:find("торговец", 1, true) ~= nil, "tooltip sell section says vendor")

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
