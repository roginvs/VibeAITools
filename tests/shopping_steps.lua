dofile("tests/mock.lua")
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 }, { name = "Наложение чар", rank = 90, max = 150 } }
MOCK.known = { [7457] = true }
MOCK.bags = { [0] = { { id = 6218, count = 1 } } }
MOCK.load()
local VP, P = VibeProf, VibeProf.Planner
local d = VP.InitDB()
local function check(ok, msg) assert(ok, msg) end
local jc, ench = VP.professions.jc, VP.professions.ench
local plan = P.Build("jc")
local ending = plan.current.step.to
P.SetShoppingSteps(1, jc, 82)
check(P.ShoppingTarget(jc, 82) == ending, "one step includes current")
check(not P.BulkOn(), "one step uses ordinary shopping")
P.SetShoppingSteps(3, jc, 82)
local bp = P.BulkPlan(plan)
check(bp.target == plan.steps[3].step.to, "three-step horizon")
check(#bp.plan.steps == 3, "exactly three steps simulated")
check(P.BulkOn(), "multiple steps use combined shopping")
check(VP.Auction.BulkAuthorized({ bulk = bp }), "slider choice needs no extra authorization")
for id, count in pairs(bp.buy) do
 check(count == bp.plan.buyTotal[id], "full batches, not single reagents")
end
P.SetShoppingSteps(999, jc, 82)
check(d.shoppingSteps == 0 and P.ShoppingTarget(jc, 82) == jc.target, "right end buys all")
VP.Modes.Set("ench")
check(P.ShoppingTarget(ench, 90) == ench.target, "setting shared with enchanting")
P.SetShoppingSteps(1, ench, 90)
local ep = VP.Enchant.Build()
check(ep.shoppingTarget == 100, "enchanting current step ends at 100")
check(#ep.segment == 1, "one enchanting step")
local firstDust = ep.gross[10940] or 0
check(firstDust > 1, "enchanting buys full batch")
P.SetShoppingSteps(3, ench, 90)
ep = VP.Enchant.Build()
check(ep.shoppingTarget == 110 and #ep.segment == 3, "enchanting three-step horizon crosses rod boundary")
check((ep.gross[10940] or 0) >= firstDust, "future steps included")
check(ep.gross[6338] and ep.gross[6338] > 0, "future rod materials included")
-- Confirmed delivery must be subtracted once; unconfirmed bids are handled by RemainingNeed.
local id = ep.needOrder[1]
local before = ep.need[id] or 0
if before > 0 then
 VP.Mail.InboxCounts = function() return { [id] = before } end
 VP.Mail.TransitPending = function() return {} end
 ep = VP.Enchant.Build()
 check(not ep.need[id], "mail covers the whole planned demand")
end
local future = { target = 450, steps = { {from=1,to=25}, {from=25,to=50}, {from=50,to=450} } }
P.SetShoppingSteps(2, future, 10)
check(P.ShoppingTarget(future,10) == 50, "same helper supports blacksmith route")
check(P.ShoppingTarget(future,25) == 450, "current step follows skill")
print("OK: shopping depth, shared professions, full batches and mail")
