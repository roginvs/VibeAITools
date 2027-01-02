dofile("tests/mock.lua")
MOCK.skills={{name="Ювелирное дело",rank=450,max=450}}
MOCK.bags={[0]={slots=30}}
MOCK.load()
local VP=VibeProf
local E,R,P=VP.Earn,VP.EarnRotation,VP.Planner
local db=VP.InitDB()
VP.Modes.Set("earn")
db.earnLiquidity=false
assert(E.Batch()==10 and E.MaxStock()==30,"default round is 10, total stock cap 30")
local prof=VP.professions.jc
local candidates,cuts,seen={},{},{}
for _,c in ipairs(VP.EarnCuts) do
  if not seen[c.gem] and #cuts<3 then
    cuts[#cuts+1]=c;seen[c.gem]=true
    candidates[#candidates+1]={item=c.item,name=c.name,materials={{c.gem,1}},profit=100000}
  end
end
assert(#cuts==3)
local inventory={bags={},owned={}}
for index=1,9 do
  local rotation=R.Plan(prof,candidates,inventory)
  local which=(index-1)%3+1
  assert(rotation.buy.item==cuts[which].item,"buy A, B, C before returning to A")
  assert(rotation.need[cuts[which].gem]==10,"each round requests just ten")
  inventory.owned[cuts[which].gem]=(inventory.owned[cuts[which].gem] or 0)+10
end
local rotation=R.Plan(prof,candidates,inventory)
assert(rotation.complete and not next(rotation.need),"stop after all three reach 30")
local text=table.concat(R.Lines(rotation),"\n")
assert(text:find("Рекомендовано изготовить",1,true) and text:find("лимит",1,true),"show products to craft and stock cap")
-- Twenty posted items plus ten raw gems already fill a thirty-item stock cap.
E.posted={[cuts[1].item]=20}
inventory.owned[cuts[1].gem]=10
rotation=R.Plan(prof,candidates,inventory)
assert(rotation.complete and not next(rotation.need),"posted auctions and materials share one cap")
E.posted={}
-- Shared ingredients must not magically become materials for two products.
local shared={
 {item=cuts[1].item,name="A",materials={{10940,1}},profit=100000},
 {item=cuts[2].item,name="B",materials={{10940,1}},profit=90000},
}
rotation=R.Plan(prof,shared,{bags={},owned={[10940]=20}})
assert(rotation.rows[1].prepared==10 and rotation.rows[2].prepared==10,
 "twenty dust reserve ten A and ten B, not twenty of both")
assert(rotation.need[10940]==10 and rotation.buy.item==cuts[1].item,"next circle starts with A")
rotation=R.Plan(prof,candidates,{bags={},owned={[cuts[1].gem]=5,[cuts[2].gem]=30}})
assert(rotation.rows[1].prepared==5 and rotation.rows[2].prepared==30,
 "stock display includes partial first batch and materials for later variants")
-- A large indivisible craft must not exceed the stock cap.
rotation=R.Plan(prof,{{item=cuts[1].item,name="A",made=20,materials={{10940,1}},profit=100000}},
 {bags={},owned={[10940]=1}})
assert(rotation.complete and rotation.rows[1].prepared==20,"do not produce forty against cap thirty")

-- Actual earning purchase guard switches variants even before a UI refresh.
E.AllCuts=function()return cuts end
E.Knows=function()return true end
E.CraftProfit=function(_,cut)return 1000000-cut.gem,100000,{sell=200000,net=190000,gemPrice=100000}end
E.BuyPrice=function()return 100000 end
local plan=P.Build("jc")
VP.plan=plan
local ep=E.Plan(plan)
local first=ep.rotation.buy.source.cut
assert(E.Need(prof,first.gem)==10)
VP.Mail.AddRecord(first.gem,10)
assert(E.Need(prof,first.gem)==0,"fresh confirmed transit finishes this round immediately")
ep=E.Plan(P.Build("jc"))
assert(ep.rotation.buy.source.cut.gem~=first.gem,"another variant gets the next batch")
-- Lots sell out: a confirmed empty owner list must release the stock cap.
E.posted={[first.item]=30}
E.ScanOwnAuctions()
assert(E.posted[first.item]==30,"unloaded empty list does not erase stock")
MOCK.fire("AUCTION_OWNED_LIST_UPDATE")
assert(not E.posted[first.item],"confirmed empty auction list clears sold-out stock")
-- A cached whole lot may not push stock beyond thirty.
E.AllCuts=function()return {first}end
VP.Mail.AddRecord(first.gem,15)
VP.plan=P.Build("jc")
E.Plan(VP.plan)
local A=VP.Auction
local name=E.ItemName(prof,first.gem)
MOCK.auctions={{id=first.gem,name=name,count=10,buyout=10000}}
A.Reference=function()return 10000 end
A.itemID,A.itemName,A.loadedPage=first.gem,name,0
A.results=A.Scan(prof,first.gem,5)
assert(E.Need(prof,first.gem)==5 and R.Room(first.gem)==5,"twenty-five owned leave room for just five")
assert(not A.Buy(prof,5) and #MOCK.bids==0,"ten-item lot cannot exceed remaining five-item room")
assert(A.status:find("лимита",1,true),"explain why the large lot was refused")
-- Owned raw gems are cut into the selected rotation product, not another cut
-- of the same gem that a generic liquidation helper happened to suggest.
local alternate
for _,c in ipairs(VP.EarnCuts) do if c.gem==first.gem and c.item~=first.item then alternate=c;break end end
assert(alternate)
local rawPlan=E.RawPlan
E.RawPlan=function()return {cuts={{cut=alternate,qty=10}}}end
local decision=E.RawCutDecision({prof=prof,earnRotation={ready={item=first.item,source={cut=first},ready=3}}})
assert(decision.earnRow.cut==first and decision.earnRow.qty==3,"craft the recommended rotation recipe")
E.RawPlan=rawPlan
-- Returned auction goods are owned stock too, though they are not won-auction transit.
VP.UI.Init()
MailFrame=MOCK.newRegion("frame","MailFrame")
MOCK.mail={{items={{id=first.item,count=5}},subject="Аукцион не состоялся: товар"}}
MOCK.fire("MAIL_SHOW");MOCK.fire("MAIL_INBOX_UPDATE")
assert(R.Inventory().owned[first.item]==5,"returned finished goods remain in total stock")
assert(R.Room(first.gem)==0,"five returned items plus twenty-five raw gems already fill stock")
assert(not VP.lastError,tostring(VP.lastError))
print("OK: earning round robin, shared stock cap, recommendations and fresh purchase guards")
