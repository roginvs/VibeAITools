dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function eq(a, b, msg) check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

MOCK.skills = { { name = "Ювелирное дело", rank = 274, max = 300 } }
MOCK.bags = { [0] = {} }
MOCK.prices = { [24243] = 2250, [22452] = 4000, [3860] = 100 }
MOCK.itemNames[22452] = "Изначальная Земля"
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local prof = VP.professions.jc
local db = VP.InitDB()
local K = "WoW Circle 3.3.5a x1_Alliance"

eq(A.SellPriceMode(), "fast", "default sell price mode is fast")

-- Logged case 2026-12-31: Адамантитовый порошок, scan lowest 66з70с, Auctionator 41з.
AUCTIONATOR_PRICE_DATABASE = { [K] = { ["Адамантитовый порошок"] = 410000, ["Изначальная Земля"] = 299000 } }
AUCTIONATOR_MEAN_PRICE_DATABASE = { [K] = {
  ["Адамантитовый порошок"] = { 320000, 405994, 410000, 450000, 538000 },
  ["Изначальная Земля"] = { 250000, 266000, 268000, 272000, 299000 },
} }
A.sell = { id = 24243, scanned = true, lowestUnit = 667000, scannedAt = time() }
local unit, reason, info = A.ChooseSellUnit(prof, { id = 24243, count = 20, vendor = 2250 })
eq(unit, math.floor(410000 * 0.95), "adamantite powder posts at 95% of Auctionator median")
check(reason:find("ниже рынка Аукционатора", 1, true) ~= nil, "reason mentions Auctionator market: " .. tostring(reason))
eq(info.vendorInstead, false, "adamantite powder still goes to the auction")
local buyout, u2 = A.SellPrice(prof, { id = 24243, count = 20, vendor = 2250 })
eq(u2, unit, "SellPrice uses the helper")
eq(buyout, unit * 20, "stack buyout = unit * count")

-- Изначальная Земля: scan 39з, median 26з80с.
A.sell = { id = 22452, scanned = true, lowestUnit = 390000, scannedAt = time() }
unit, reason = A.ChooseSellUnit(prof, { id = 22452, count = 5, vendor = 4000 })
eq(unit, math.floor(268000 * 0.95), "primal earth posts at 95% of Auctionator median")

-- Old mode keeps lowest - 1c.
db.sellPriceMode = "high"
A.sell = { id = 24243, scanned = true, lowestUnit = 667000, scannedAt = time() }
unit, reason = A.ChooseSellUnit(prof, { id = 24243, count = 20, vendor = 2250 })
A.sell.lowestUnit = 667000
unit = A.ChooseSellUnit(prof, { id = 24243, count = 20, vendor = 2250 })
eq(unit, 666999, "high mode: lowest - 1c")
db.sellPriceMode = "fast"

-- Cheapest lot near the reference: undercut it by 1c.
A.sell = { id = 24243, scanned = true, lowestUnit = 420000, scannedAt = time() }
unit, reason = A.ChooseSellUnit(prof, { id = 24243, count = 1, vendor = 2250 })
eq(unit, 410000, "near reference: min(lowest - 1c, reference)")

-- Cheapest lot below the reference: undercut it by 1c.
A.sell.lowestUnit = 300000
unit = A.ChooseSellUnit(prof, { id = 24243, count = 1, vendor = 2250 })
eq(unit, 299999, "below reference: lowest - 1c")

-- Cheapest slightly above reference (<= 110%): post just below the reference.
A.sell.lowestUnit = 440000
unit, reason = A.ChooseSellUnit(prof, { id = 24243, count = 1, vendor = 2250 })
eq(unit, 410000, "slightly above reference: at reference")

-- No other lots: 95% of reference.
A.sell = { id = 24243, scanned = true, lowestUnit = nil, scannedAt = time() }
unit, reason = A.ChooseSellUnit(prof, { id = 24243, count = 1, vendor = 2250 })
eq(unit, math.floor(410000 * 0.95), "no other lots: 95% of reference")

-- No history: current Auctionator price is the reference.
AUCTIONATOR_MEAN_PRICE_DATABASE = nil
A.sell = { id = 22452, scanned = true, lowestUnit = 390000, scannedAt = time() }
unit = A.ChooseSellUnit(prof, { id = 22452, count = 5, vendor = 4000 })
eq(unit, math.floor(299000 * 0.95), "no history: 95% of current Auctionator price")

-- Floor: net after 5% cut and deposit >= 1.2x vendor.
local floor = A.SellFloor(3860, 100, 1)
check(floor * 0.95 - VP.Sell.Deposit(3860, 1, 100) >= 120 - 0.001, "floor net >= 1.2x vendor: " .. tostring(floor))
check(floor > 120, "floor above plain 1.2x vendor because of cut and deposit")

-- Market below the floor: price is the floor and the item goes to the vendor.
AUCTIONATOR_PRICE_DATABASE = { [K] = { ["Мифриловый слиток"] = 110 } }
A.sell = { id = 3860, scanned = true, lowestUnit = 110, scannedAt = time() }
unit, reason, info = A.ChooseSellUnit(prof, { id = 3860, count = 1, vendor = 100 })
eq(unit, floor, "never below the floor")
eq(info.vendorInstead, true, "floor above market: vendor instead")
eq(A.SellFloorAboveMarket(prof, { id = 3860, count = 1, vendor = 100 }), true, "SellFloorAboveMarket")

-- Scan lowest is per unit: stack buyout divided by count.
-- Sell scan stores buyout/count (per unit), not the stack buyout.
MOCK.auctions = { { id = 24243, name = "Адамантитовый порошок", count = 20, buyout = 13340000 } }
A.itemID = nil
A.sell = { id = 24243, name = "Адамантитовый порошок", waiting = true }
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
eq(A.sell.lowestUnit, 667000, "sell scan lowest is per unit (stack buyout / count)")

print(checks .. " checks, " .. fails .. " failures")
