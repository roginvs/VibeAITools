-- Синтетическая четвёртая профессия: подключается только регистрациями.
-- ID ниже вымышлены исключительно для mock; в игровые данные не загружаются.
dofile("tests/mock.lua")
GetTime = function() return 100 end
MOCK.skills = { {name="Тестовая профессия",rank=1,max=75} }
MOCK.bags = { [0]={slots=8,{id=650001,count=1},{id=650002,count=40}}, [1]={slots=8,{id=650003,count=1}} }
MOCK.load()
local VP=VibeProf
local P=VP.Planner
-- Build the old producer cache before dynamically registering another profession.
VP.SellRules.CraftableProduct(2862)
VP.RegisterProfession({ key="probe",name="Тестовая профессия",target=10,tool=650003,
 skillNames={["Тестовая профессия"]=true},ranks={},crafted={},
 items={[650002]="Тестовый материал",[650003]="Тестовый инструмент",[650004]="Тестовый продукт"},
 recipes={ [650005]={name="Тестовый рецепт",source="auto",item=650004,colours={1,10,20,30},reagents={{650002,2}}} },
 steps={ {id="probe_1_10",from=1,to=10,options={{id="only",parts={{650005,10}}}}} },
})
VP.Modes.Register({id="probe",title="Проба",prof="probe"})
VP.RegisterSettings("Probe",{probeOn=true})
local allowed=true
local calls,armed=0,0
VP.Modes.Attach("probe",{
 build=function() return P.Build("probe") end,
 decide=function(plan) return {click="probeaction",label="Сделай тестовый рецепт у инструмента"} end,
 canAct=function() return allowed end,
 cacheTooltip=function(plan) plan.probeTip={"Тестовая подробная подсказка"} end,
 tooltipLines=function(plan) return plan.probeTip end,
 remainingNeed=function(id) return id==650002 and 5 or 0 end,
 options={{key="probeOn",label="Тестовая опция",tip="Тестовый переключатель"}},
})
VP.Actions.Register("probeaction",{
 mode="probe", perform=function(_,plan) assert(plan.prof.key=="probe");calls=calls+1;return "Сделано" end,
 macro=function() return "/use 0 1",0,1 end,
 arm=function(d) if d then armed=armed+1 end end,
})
VP.Modes.Set("probe")
local route = VP.RouteMode.New("probe")
local routePlan = route.Build()
assert(route.Decide(routePlan).openJC, "shared route controller opens a fourth profession")
assert(VP.Shopping.AhBuy(routePlan,650002,1).label:find("Тестовый материал",1,true), "shared shopping uses the new profession names")
VP.UI.window = nil -- emulate module registration before the initial options construction
VP.UI.Init(); VP.Refresh()
assert(VP.plan.prof.key=="probe" and VP.decision.mode=="probe","generic refresh selects new profession")
assert(VP.UI.HasAction(VP.decision),"new action visible without editing UI")
assert(VP.UI.button.secureMacro and armed>0,"registered secure macro armed")
VP.UI.Perform(VP.decision)
assert(calls==1,"registered action executes through normal click pipeline")
local text=table.concat(VP.Tooltip.BuildStable(VP.decision,VP.plan,480),"\n")
assert(text:find("Тестовая подробная подсказка",1,true),"tooltip callback used")
VP.UI.ShowWindow()
assert(VP.UI.window.probeOn and VP.UI.window.probeOn:IsShown(),"declarative checkbox appears")
assert(VP.Store.OWNERS.Probe[1]=="probeOn" and VP.InitDB().probeOn==true,"settings registered and owned")
VibeAIToolsDB.probeOn="bad"; VP.dbValidated=nil
assert(VP.InitDB().probeOn==true,"module setting corruption repaired")
assert(VP.Spend.ProfForItem(650002)=="probe","shared item attribution uses registry")
assert(VP.SellRules.CraftableProduct(650004)==true,"new products found after old cache existed")
assert(VP.Sell.Protected(VP.professions.jc)[650003],"new tool protected on every tab")
local moves=VP.Bags.Plan()
local found=false
for _,m in ipairs(moves) do if m.id==650002 then found=true;assert(m.toBag==1) end;assert(m.id~=650003) end
assert(found,"new profession bag follows registered tool")
VP.Store.Spent("probe").purchases=123
assert(VP.Summary.Lines()[1]:find("Тестовая профессия",1,true),"new profession appears in summary")
assert(VP.Auction.RemainingNeed(VP.professions.probe,650002)==5,"remaining-need callback used")
allowed=false
VP.Refresh(); VP.UI.Perform(VP.decision)
assert(calls==1 and not VP.UI.button.secureMacro,"mode guard blocks clicks and secure macros")
allowed=true
VP.Refresh()
local old=VP.decision
VP.Modes.Set("jc")
local handled=VP.Actions.Perform(old,VP.plan)
assert(handled and calls==1,"old action cannot run after switching tabs")
-- New files load from the game manifest; there is no second manual list.
local files=MOCK.addonFiles()
assert(#files==#MOCK.loadedFiles)
for i,file in ipairs(files) do assert(file==MOCK.loadedFiles[i],"load order matches toc") end
print("OK: fourth profession, action, secure macro, options, bags, sales, spending, summary and manifest")
