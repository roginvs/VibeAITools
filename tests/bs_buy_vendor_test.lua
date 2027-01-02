dofile("tests/mock.lua")
local clock = 100
GetTime = function() return clock end
MOCK.skills = { { name="Кузнечное дело", rank=165, max=225 } }
MOCK.known = { [3501]=true }
MOCK.bags = { [0] = { {id=5956,count=1}, {id=3575,count=150} } }
MOCK.load()
local VP, BS = VibeProf, VibeProf.Blacksmith
VP.Modes.Set("bs")
VP.Planner.SetShoppingSteps(1, VP.professions.bs, 165)
local plan = BS.Build()
assert(plan.vendorNeed[2605] == 25 and not plan.buyNow[2605], "green dye belongs to vendor")
local d = BS.Decide(plan)
assert(d.label:find("Доминик Стефано",1,true), "actual dye supplier named")
MerchantFrame = MOCK.newRegion("frame","MerchantFrame")
local stock = { {id=2605,available=-1,quantity=1} }
function GetMerchantNumItems() return #stock end
function GetMerchantItemLink(i) return "|Hitem:"..stock[i].id.."|h[x]|h" end
function GetMerchantItemInfo(i) local s=stock[i]; return "x","tex",100,s.quantity,s.available end
function GetMerchantItemMaxStack() return 20 end
local bought = {}
function BuyMerchantItem(i,count) bought[#bought+1]={i=i,count=count} end
d = BS.Decide(plan)
assert(d.click == "bsvendor" and d.count == 25, "full vendor batch offered")
BS.Perform(d); BS.Perform(d)
assert(#bought == 1 and bought[1].count == 20, "vendor API stack limit and repeated click guard")
MOCK.bags[0][3] = {id=2605,count=20}
BS.Perform(d)
assert(#bought == 2 and bought[2].count == 5, "stale button recomputes remaining amount")
MOCK.bags[0][3].count = 25
BS.Perform(d)
assert(#bought == 2, "received vendor reagent is not bought again")
assert(VP.Sell.Protected(VP.professions.bs)[5956], "hammer never sold")
VP.InitDB().bsVendorOn = false
MOCK.bags[0][3] = nil
BS.Invalidate()
d = BS.Decide(BS.Build())
assert(d.click == "window", "vendor checkbox honored")
-- A limited design: AH first, then vendor, then a viable trainer fallback.
VP.InitDB().bsVendorOn = true
MOCK.skills[1].rank = 225
MOCK.skills[1].max = 300
stock = { {id=7995,available=0,quantity=1} }
d = BS.Decide(BS.Build())
assert(d.label:find("аукцион",1,true), "design checks AH before vendor")
VP.Auction.IsUnavailable = function(id) return id == 7995 end
d = BS.Decide(BS.Build())
assert(BS.unavailable[9937], "sold-out design recorded")
assert(BS.Build().part.spell == 9928, "sold-out design switches route")
assert(VP.NPCMap.Find("Иди к Харггану") and VP.NPCMap.Find("Аарон Холлман"), "vendor map points available")
print("OK: vendor reagents, stale clicks, checkboxes and limited-design fallback")
