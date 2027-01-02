dofile("tests/mock.lua")
MOCK.skills = { {name="Кузнечное дело",rank=350,max=450} }
function GetItemInfo(id) return "item "..id,nil,1,nil,nil,"Хозяйственные товары","",20 end
MOCK.load()
local VP = VibeProf
VP.Modes.Set("bs")
local function verify(sameBag)
 MOCK.bags = {
  [0] = { slots=8, {id=36916,count=10}, {id=20816,count=5}, {id=2840,count=5} },
  [1] = { slots=8, {id=5956,count=1} },
  [2] = { slots=8 },
 }
 if sameBag then MOCK.bags[1][2]={id=20815,count=1} else MOCK.bags[2][1]={id=20815,count=1} end
 local moves = VP.Bags.Plan()
 assert(#moves < 20,"sorting must converge")
 local smith, jc = false, false
 for _, m in ipairs(moves) do
  assert(m.id~=5956 and m.id~=20815,"tools are never moved")
  if m.id==36916 then smith=true; assert(m.toBag==1,"smith material follows hammer") end
  if m.id==20816 then jc=true; assert(m.toBag==(sameBag and 1 or 2),"JC material follows kit") end
  if not sameBag then assert(m.id~=2840,"shared copper stays in place") end
 end
 assert(smith and jc,"both professions sorted, including when tools share a bag")
end
verify(false); verify(true)
-- Smith + enchanting tools in the same bag use the same union rule.
MOCK.bags = { [0]={slots=8,{id=36916,count=10},{id=10940,count=10}}, [1]={slots=8,{id=5956,count=1},{id=6218,count=1}} }
local moves=VP.Bags.Plan()
local smith,dust=false,false
for _,m in ipairs(moves) do
 assert(m.id~=5956 and m.id~=6218,"smith/enchant tools immovable")
 if m.id==36916 then smith=true; assert(m.toBag==1) end
 if m.id==10940 then dust=true; assert(m.toBag==1) end
end
assert(smith and dust,"smith and enchanting reagents share the tool bag")
print("OK: smith sorting, shared reagents, shared tool bags and immovable hammer")
