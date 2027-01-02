dofile("tests/mock.lua")
MOCK.skills = { {name="Кузнечное дело",rank=1,max=75} }
MOCK.bags = { [0]={slots=8,{id=5956,count=1},{id=2862,count=5}} }
local market = true
function GetItemInfo(id) return "item "..id,nil,1,nil,nil,"Хозяйственные товары","",20,nil,nil,100 end
MOCK.load()
local VP=VibeProf
VP.Modes.Set("bs")
VP.Planner.SetShoppingSteps(1,VP.professions.bs,1)
VP.Planner.Price=function(_,id) if market and id==2862 then return 20000 end end
local plan=VP.Blacksmith.Build()
local list=VP.Sell.AllAHStacks(plan)
local found=false
for _,s in ipairs(list) do assert(s.id~=5956,"hammer cannot be auctioned"); if s.id==2862 then found=true end end
assert(found,"profitable smith products offered on AH")
local vendor=VP.Sell.VendorList(plan)
for _,s in ipairs(vendor) do assert(s.id~=5956 and s.id~=2862,"profitable products and hammer not vendored") end
market=false
plan=VP.Blacksmith.Build()
vendor=VP.Sell.VendorList(plan)
found=false
for _,s in ipairs(vendor) do assert(s.id~=5956,"hammer cannot be vendored"); if s.id==2862 then found=true end end
assert(found,"products without profitable market go to vendor")
print("OK: smith product market/vendor choice and hammer protection")
