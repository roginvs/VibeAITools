dofile("tests/mock.lua")
MOCK.skills = { { name = "Кузнечное дело", rank = 1, max = 75 } }
MOCK.bags = { [0] = { { id=5956, count=1 } } }
MOCK.load()
local VP, BS = VibeProf, VibeProf.Blacksmith
local db = VP.InitDB()
VP.Modes.Set("bs")
VP.Planner.SetShoppingSteps(1, VP.professions.bs, 1)
local plan = BS.Build()
local wanted = plan.grossTotal[2835]
assert(wanted > 1 and plan.buyNow[2835] == wanted, "buy the whole current step")
local d = BS.Decide(plan)
assert(d.click == "window" and d.label:find("аукцион",1,true), "away from auction, say where to go")
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
d = BS.Decide(plan)
assert(d.click == "search" and d.buy.id == 2835 and d.buy.count == wanted, "search first, full batch")
-- Use the real click and auction parser, rather than a stub for buying.
MOCK.itemNames[2835] = "Грубый камень"
MOCK.auctions = { { id=2835, name="Грубый камень", count=20, buyout=2000 } }
MOCK.prices = { [2835]=100 }
VP.plan, VP.decision = plan, d
VP.UI.Perform(d)
assert(#MOCK.queries == 1 and #MOCK.bids == 0, "first click only searches")
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
d = VP.decision
assert(d.click == "buy" and d.buy.count == wanted, "auction results offer a full lot")
VP.UI.Perform(d)
-- If the standard unknown-price confirmation is present, accept it once.
if VP.Auction.safetyRequest and VP.Auction.ConfirmSafety then VP.Auction.ConfirmSafety() end
if #MOCK.bids == 0 then VP.UI.Perform(VP.decision) end
assert(#MOCK.bids == 1, "one lot purchased")
assert(VP.Mail.HasPending(), "bid waits for server confirmation")
assert(VP.Auction.RemainingNeed(VP.professions.bs,2835) == math.max(0,wanted-20), "pending bid deducted")
assert((VP.Mail.TransitPending()[2835] or 0) == 0, "unconfirmed bid is not transit")
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету Грубый камень.")
assert((VP.Mail.TransitPending()[2835] or 0) == 20, "confirmed bid becomes transit")
assert(VP.Store.Spent("bs").purchases == 2000, "purchase charged to smith")
assert(VP.Store.Spent("bs").steps[plan.current.step.id].purchases == 2000, "purchase charged to route step")
VP.Planner.SetShoppingSteps(3, VP.professions.bs, 1)
plan = BS.Build()
assert(#plan.steps == 3 and plan.shoppingTarget == 65, "three-step horizon")
assert(plan.buyNow[2840] and plan.buyNow[2840] > 1, "future step material included")
assert(not plan.buyNow[2880] and not plan.buyNow[2605], "vendor reagents excluded from AH")
print("OK: smith full batches, shared auction clicks, pending/transit and spending")
