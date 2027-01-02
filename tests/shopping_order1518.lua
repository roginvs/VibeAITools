-- A common reagent must not consume the budget for later steps before the
-- other ingredients of the current step have been bought.
dofile("tests/mock.lua")
MOCK.skills = {
  {name="Ювелирное дело",rank=185,max=225},
  {name="Наложение чар",rank=90,max=150},
  {name="Кузнечное дело",rank=1,max=75},
}
MOCK.bags = {[0]={slots=30,{id=5956,count=1},{id=6218,count=1}}}
MOCK.load()
local VP = VibeProf
local P, A, M, db = VP.Planner, VP.Auction, VP.Mail, VP.InitDB()
local function known(key)
  db.recipes[key] = {}
  for spell in pairs(VP.professions[key].recipes) do db.recipes[key][spell] = true end
end
known("jc"); known("bs")
db.choices.jc = {truesilver="truesilver"}
VP.Modes.Set("jc")
P.SetShoppingSteps(3, VP.professions.jc, 185)
local function jcPlan()
  local plan = P.Build("jc")
  plan.bulk = P.BulkPlan(plan)
  VP.plan = plan
  return plan
end
local plan = jcPlan()
local first = plan.bulk.plan.steps[1].buy
local mithril, silver = first[3860], first[6037]
assert(mithril and silver and plan.bulk.buy[3860] > mithril, "shared mithril spans several steps")
local nextBuy = VP.UI.NextBuy(plan)
assert(nextBuy.id == 3860 and nextBuy.count == mithril, "JC buys mithril for first step only")
M.AddRecord(3860, mithril)
plan = jcPlan()
nextBuy = VP.UI.NextBuy(plan)
assert(nextBuy.id == 6037 and nextBuy.count == silver, "then buy the other ingredient")
assert(A.RemainingNeed(VP.professions.jc,3860) == 0, "purchase guard blocks future mithril")
-- Even a previously prepared auction lot must not spend money on future mithril.
A.itemID, A.itemName = 3860, "Мифриловый слиток"
A.results = {{name="Мифриловый слиток",count=20,buyout=2000,unit=100,index=1,page=0}}
assert(not A.Buy(VP.professions.jc,20) and #MOCK.bids == 0, "cached lot cannot bypass step ordering")
M.AddRecord(6037, silver)
plan = jcPlan()
assert(plan.bulk.stepBuy[7909] and plan.bulk.stepBuy[8151] and not plan.bulk.stepBuy[3860],
  "second step is completed before buying shared mithril for third")
for id,count in pairs(plan.bulk.stepBuy) do M.AddRecord(id,count) end
plan = jcPlan()
assert(plan.bulk.stepBuy[3860] and not plan.bulk.stepBuy[8151], "shared mithril unlocks for third step")

VP.Modes.Set("bs")
P.SetShoppingSteps(3, VP.professions.bs, 1)
plan = VP.Blacksmith.Build()
local rough = plan.shopNeed[2835]
assert(rough and plan.buyNow[2835] > rough and not plan.shopNeed[2840],
  "smith buys first-step stone before future copper")
M.AddRecord(2835,rough)
plan = VP.Blacksmith.Build()
assert(plan.shopNeed[2835] > 0 and not plan.shopNeed[2840], "next stone step stays ahead of copper")
M.AddRecord(2835,plan.shopNeed[2835])
plan = VP.Blacksmith.Build()
assert(plan.shopNeed[2840] and not plan.shopNeed[2835], "copper unlocks after both stone steps")

VP.Modes.Set("ench")
db.enchDEOff, db.enchBuyGreensOff, db.enchOwnGear = true, true, false
db.recipes.ench = {[7457]=true}
P.SetShoppingSteps(3, VP.professions.ench, 90)
plan = VP.Enchant.Build(); VP.plan = plan
local dust, vellum = plan.shopNeed[10940], plan.shopNeed[38682]
assert(dust and vellum and plan.need[10940] > dust and not plan.shopNeed[6338],
  "enchanting buys current dust and vellum before next rod")
M.AddRecord(10940,dust)
-- No UI refresh: the spending guard must still see the freshly confirmed mail.
assert(A.RemainingNeed(VP.professions.ench,10940) == 0, "fresh transit blocks future dust until vellum is bought")
plan = VP.Enchant.Build(); VP.plan = plan
assert(plan.shopNeed[38682] == vellum and not plan.shopNeed[10940], "finish current vellum first")
M.AddRecord(38682,vellum)
plan = VP.Enchant.Build(); VP.plan = plan
assert(plan.shopNeed[6338] and plan.shopNeed[10940], "next rod and its dust unlock together")
assert(not plan.shopNeed[38682], "no premature vellum for future recipes")

-- An oversized whole stack covers later use too; never buy it a second time.
local stages = {{gross={[3860]=8,[6037]=2}}, {gross={[3860]=12,[7910]=3}}}
local need = VP.Shopping.StepNeeds(stages,"gross",{[3860]=20,[6037]=2,[7910]=3},
  {[3860]=20,[6037]=2})
assert(not need[3860] and need[7910] == 3, "whole-stack surplus is credited to future steps")
print("OK: ordered shopping and spending guards for JC, smithing and enchanting")
