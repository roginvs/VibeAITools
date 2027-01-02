-- Shopping horizon must preserve an orange scroll recipe outside the route table.
dofile("tests/mock.lua")
MOCK.skills = {{name="Наложение чар", rank=110, max=150}}
MOCK.bags = {[0]={slots=20, {id=6339,count=1}}}
MOCK.money = 100000000
MOCK.load()
local VP = VibeProf
local EN, db = VP.Enchant, VP.InitDB()
VP.Modes.Set("ench")
db.enchDEOff, db.enchBuyGreensOff, db.enchOwnGear = true, true, false
db.recipes.ench = {[7745]=true}
db.scrollKnown = {[7745]=true}
db.enchColours = {[7745]={c="orange",s=110}}
assert(not VP.professions.ench.recipes[7745], "fixture uses an extra scroll recipe")
for _, steps in ipairs({1,3,0}) do
  db.shoppingSteps, db.enchScrollBatch = steps, nil
  local plan = EN.Build()
  assert(plan.spell == 7745 and plan.recipe.altScroll, "keep selected orange scroll")
  assert(plan.segment[1].recipe == plan.recipe, "shopping uses the selected recipe object")
  assert(plan.segment[1].crafts == plan.crafts and plan.crafts == 25,
    "buy all 25 crafts, not synthetic tooltip colour thresholds")
  assert(plan.gross[10978] >= 25 and plan.vellumGross[39349] >= 25,
    "whole active batch includes shards and weapon vellum")
end
MailFrame = MOCK.newRegion("frame", "MailFrame")
MOCK.mail = {{items={{id=10978,count=5},{id=39349,count=4}},subject="Аукцион выигран: материалы"}}
MOCK.fire("MAIL_SHOW")
for _=1,3 do MOCK.fire("MAIL_INBOX_UPDATE"); VP.Refresh() end
assert(not VP.lastError, tostring(VP.lastError))
assert(VP.decision.click == "mail", "mail remains usable after repeated inbox updates")
assert(VP.plan.need[10978] == VP.plan.gross[10978] - 5, "incoming materials counted once: need="..tostring(VP.plan.need[10978]).." gross="..tostring(VP.plan.gross[10978]).." mail="..tostring(VP.plan.mail[10978]))
assert(VP.plan.need[39349] == (VP.plan.gross[39349] or 0) + VP.plan.vellumGross[39349] - 4,
  "incoming weapon vellum counted once")
print("OK: extra orange scroll, full shopping batches and repeated inbox updates")
