dofile("tests/mock.lua")
GetTime = function() return 100 end
MOCK.skills = { { name="Кузнечное дело", rank=1, max=75 } }
MOCK.bags = { [0] = { {id=5956,count=1}, {id=2835,count=100} } }
MOCK.load()
local VP, BS = VibeProf, VibeProf.Blacksmith
assert(VP.Modes.Current() == "bs", "smith auto selected")
VP.Planner.SetShoppingSteps(1,VP.professions.bs,1)
MOCK.tradeLine = "Кузнечное дело"
MOCK.trade = { {spell=2660,colour="optimal",avail=100,name="Грубое точило"} }
TradeSkillFrame = MOCK.newRegion("frame","TradeSkillFrame")
VP.UI.Init()
VP.Refresh()
assert(VP.plan.prof.key == "bs" and VP.decision.click == "bscraft", "real refresh routes to smith craft")
local d = VP.decision
VP.UI.Perform(d); VP.UI.Perform(d)
assert(#MOCK.crafts == 1 and MOCK.crafts[1].n > 1, "craft batch started once")
for _, mode in ipairs({"party","raid","combat","instance"}) do
 MOCK.party,MOCK.raid,MOCK.combat,MOCK.instance = 0,0,false,nil
 if mode=="party" then MOCK.party=1 elseif mode=="raid" then MOCK.raid=1 elseif mode=="combat" then MOCK.combat=true else MOCK.instance="party" end
 assert(not BS.CanAct(), "paused in "..mode)
 BS.Perform(d)
 VP.UI.Perform(d)
 assert(#MOCK.crafts == 1, "no stale craft in "..mode)
end
MOCK.party,MOCK.raid,MOCK.combat,MOCK.instance = 0,0,false,nil
VP.UI.craftBusyUntil = nil
TradeSkillFrame:Hide()
VP.Refresh()
assert(VP.decision.openJC, "secure profession opener offered")
assert(VP.UI.button.secureSpell == "Кузнечное дело", "correct profession opened by click")
local rendered = VP.Tooltip.BuildStable(VP.decision, VP.plan, 480)
assert(#rendered > 10, "real tooltip renderer includes smith details")
local tip = VP.Blacksmith.TooltipLines(VP.plan)
local text = table.concat(tip,"\n")
assert(text:find("сумки",1,true) and text:find("банк",1,true) and text:find("почта",1,true) and text:find("в пути",1,true), "detailed inventory tooltip")
assert(text:find("оранжевый",1,true) and text:find("Потрачено",1,true), "recipe colour and spending tooltip")
assert(VP.NPCMap.Find("Иди к Аларду Шмиду"), "trainer map point")
local sk = VibeExport.Collectors.Skills()
assert(sk.primary[1].name == "Кузнечное дело", "AI export recognizes smith")
MOCK.skills[1].rank=450
VP.Refresh()
assert(VP.decision.label:find("Хватит",1,true), "done says enough")
assert(VP.decision.label:find("Протовар",1,true) and VP.decision.label:find("Фури",1,true), "sockets for both outfits")
VP.InitDB().bsSocketsOn=false
assert(BS.SocketHint(VP.plan)=="", "socket checkbox works")
print("OK: smith mode, real refresh/click, secure opening, tooltip, export and group guards")
