dofile("tests/mock.lua")
local money=100000
GetMoney=function() return money end
GetTime=function() return 100 end
MOCK.skills={{name="Наложение чар",rank=160,max=225},{name="Ювелирное дело",rank=100,max=150}}
MOCK.load()
local VP=VibeProf
VP.Modes.Set("ench")
local plan=VP.Enchant.Build()
VP.plan=plan
assert(VP.Spend.StepKey(plan)=="ench_156_185","enchant steps have stable spending keys")
GetTrainerServiceCost=function() return 200 end
VP.Spend.BeforeLearn(1)
VP.Modes.Set("jc")
money=money-200
VP.Spend.OnMoney(money)
assert(VP.Store.Spent("ench").training==200,"delayed charge remains with training profession")
assert(VP.Store.Spent("jc").training==0,"switching tab does not move training costs")
-- Enchanting must never build a jewelcrafting route just to get inventory.
local build=VP.Planner.Build
VP.Planner.Build=function(key,...) assert(key~="jc","unrelated route built");return build(key,...) end
assert(VP.Enchant.Build().enchMode)
VP.Planner.Build=build
-- Within a refresh the inventory is shared, but it never survives to the next refresh.
local inventory=VP.Planner.GetInventory
local scans=0
VP.Planner.GetInventory=function(...) scans=scans+1;return inventory(...) end
VP.refreshing=true; VP.refreshInventory=nil
VP.Planner.InventoryPlan(); VP.Planner.InventoryPlan()
assert(scans==1,"one inventory scan per refresh")
VP.refreshing=false; VP.refreshInventory=nil
VP.Planner.InventoryPlan()
assert(scans==2,"outside refresh reads fresh inventory")
VP.Planner.GetInventory=inventory
-- The secure macro executes before PostClick, so the guard must be in DoCast itself.
MOCK.tradeLine="Наложение чар"; MOCK.trade={{spell=7418,colour="optimal",avail=10}}
UnitCastingInfo=function() return "Чары" end
assert(not VP.Enchant.DoCast(7418) and #MOCK.crafts==0,"no duplicate cast while already casting")
UnitCastingInfo=function() return nil end
SpellIsTargeting=function() return true end
assert(not VP.Enchant.DoCast(7418) and #MOCK.crafts==0,"pending target not overwritten")
SpellIsTargeting=function() return false end
SpellCanTargetItem=function() return true end
assert(VP.Enchant.DoCast(7418) and #MOCK.crafts==1,"casting resumes after previous action completes")
print("OK: training ownership, step accounting, inventory snapshots and duplicate secure casts")
