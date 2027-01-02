-- Regression: 14 owned Eye of Zul + ready necklace must still cut and earn.
dofile("tests/mock.lua")
GetTime=function() return 100 end
MOCK.skills={{name="Ювелирное дело",rank=450,max=450}}
MOCK.bags={[0]={slots=20,{id=36934,count=14},{id=43297,count=1}}}
MOCK.known={[66429]=true}
MOCK.load()
local VP=VibeProf
local E,UI=VP.Earn,VP.UI
local cut
for _,c in ipairs(VP.EarnCuts)do if c.spell==66429 then cut=c end end
assert(cut)
MOCK.itemNames[36934]="Око Зула";MOCK.itemNames[40166]=cut.name
AUCTIONATOR_PRICE_DATABASE={['WoW Circle 3.3.5a x1_Alliance']={['Око Зула']=1000000,[cut.name]=3000000}}
local db=VP.InitDB()
db.earnBatch=20;db.earnMax=30;db.earnLiquidity=false
VP.Modes.Set("earn")
-- A ready necklace was overriding this real craft outside the quest NPC.
VP.Daily.Decide=function()return {click="window",daily=true,activeDaily=true,necklace=true,dailyTurnIn=true,
 label="Иди к Тимоти Джонс",dailyAction="Иди к Тимоти Джонс",dailyReagents=""}end
VP.Daily.DoableHere=function()return false end
UI.Init();VP.Refresh()
assert(VP.decision.earn and VP.decision.openJC,"ready necklace must not block opening JC")
assert(VP.decision.optionalDaily and VP.decision.optionalDaily.necklace,"necklace remains optional")
MOCK.trade={{spell=66429,colour="medium",avail=14,name=cut.name}}
TradeSkillFrame=MOCK.newRegion("frame","TradeSkillFrame")
VP.Refresh()
assert(VP.decision.click=="craft" and VP.decision.earnRow.qty==14,"cut all 14 owned gems")
UI.Perform(VP.decision)
assert(#MOCK.crafts==1 and MOCK.crafts[1].n==14,"real click starts batch of 14")
-- A later travel suggestion must not displace this already available batch.
local priority=UI.EarnPriority
UI.EarnPriority=function() return {click="window",label="Иди на аукцион: продай камни"} end
VP.Refresh()
assert(VP.decision.click=="craft" and VP.decision.earnRow.qty==14,
  "open profession keeps available craft ahead of travel to sell")
UI.EarnPriority=priority
-- Need must equal the already-net buyQty, never buyQty minus owned a second time.
TradeSkillFrame:Hide();VP.Refresh()
local ep=E.Plan(VP.plan)
local row=ep.planned[1]
assert(row and row.cut.gem==36934)
assert(row.buyQty==6,"20 in current round minus 14 owned leaves 6")
assert(E.Need(VP.professions.jc,36934)==6,"owned gems counted exactly once")
VP.Mail.BeginPurchase(36934,{name="Око Зула",count=2,buyout=2000000})
assert(E.Need(VP.professions.jc,36934)==4,"unconfirmed purchase deducted once")
MOCK.fire("CHAT_MSG_SYSTEM","Вы выиграли торги по предмету Око Зула.")
VP.Refresh()
assert(E.Need(VP.professions.jc,36934)==4,"confirmed transit also deducted once")
-- Raw materials that should be cut must not leak into spare-gem sales.
local originalItemInfo=GetItemInfo
GetItemInfo=function(id)
  local raw=type(id)=="string" and tonumber(id:match("item:(%d+)")) or id
  if raw==36934 then return "Око Зула",nil,4,nil,nil,"Самоцветы" end
  return originalItemInfo(id)
end
VP.SellRules.TooltipLines=function()return {"Око Зула"}end
local allowed,why=VP.SellRules.EarnSellable({id=36934,bag=0,slot=1})
assert(not allowed and why:find("сырой камень",1,true),"raw cutting inputs not sold as spare gems")
print("OK: earning cuts 14 owned gems despite ready necklace; quantity and transit counted once")
