-- VibeAITools 0.13.7: earn mode buys each raw gem up to the limit (rotation changes order only),
-- necklace offer only when nothing else remains; earn tooltip status lines; limit max 50.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.money = 200000000
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local gt = 100
GetTime = function() gt = gt + 1; return gt end
local VP = VibeProf
local E, UI = VP.Earn, VP.UI
local db = VP.InitDB()
local known = {}
local prices = {}
local K = "WoW Circle 3.3.5a x1_Alliance"
for _, c in ipairs(VP.EarnCuts) do known[c.spell] = true; MOCK.known = MOCK.known or {}; MOCK.known[c.spell] = true; MOCK.itemNames[c.item] = c.name; local rn = VP.EarnGemNames and VP.EarnGemNames[c.gem] or ('raw'..c.gem); MOCK.itemNames[c.gem] = rn; prices[rn] = 1000000; prices[c.name] = 1500000 + (c.spell % 97) * 10000 end
db.recipes = { jc = known }
AUCTIONATOR_PRICE_DATABASE = { [K] = prices }
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
local gems = {}
for _, c in ipairs(VP.EarnCuts) do gems[c.gem] = true end
-- price raw low, cuts high
local rawNames = {}
for _, c in ipairs(VP.EarnCuts) do rawNames[c.gem] = c.gemName end
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  return MOCK.itemNames[id] or rawNames[id] or ("item" .. tostring(id)), nil, 4, 70, 0, "Самоцветы", "Самоцветы", 20, "", nil, 1000
end
UI.Init()
VP.Modes.Set("earn")
IsQuestFlaggedCompleted = function() return true end
AuctionFrame:Show()
db.earnBatch = 20; db.earnMax = 30
VP.Refresh()
local ep = E.Plan(VP.plan)
print("limit", ep.limit, "planned", #ep.planned, "known", #ep.known)
for _, r in ipairs(ep.known) do print(" known", r.cut.name, r.cut.gem, r.qty, r.profit, r.posted) end
for _, r in ipairs(ep.planned) do print(" planned", r.cut.name, r.qty) end
local d = VP.decision
print("decision", d.click, d.label, d.buy and d.buy.id, d.buy and d.buy.count, d.done, d.necklaceShop)
local ed = E.Decide(VP.plan)
print("edecide", ed.click, ed.label, ed.buy and ed.buy.count)

local boughtBy = {}
local seq = {}
for step = 1, 60 do
  VP.Refresh()
  local d = VP.decision
  if d.necklaceShop or not d.buy or not (d.click == "search" or d.click == "buy") then seq[#seq + 1] = "stop:" .. tostring(d.label) .. " neck=" .. tostring(d.necklaceShop); break end
  seq[#seq + 1] = d.buy.id .. "x" .. d.buy.count
  boughtBy[d.buy.id] = (boughtBy[d.buy.id] or 0) + 1
  local nm = GetItemInfo(d.buy.id)
  VP.Mail.BeginPurchase(d.buy.id, { name = nm, count = 1, buyout = 1 })
  MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету |cff0070dd|Hitem:" .. d.buy.id .. ":0|h[" .. nm .. "]|h|r.")
end
-- First gem is filled to 10 before moving on.
-- Defaults: batch 20, max 30. Buy the most profitable gem up to the batch, then up to max.
local perGem, order = {}, {}
for _, x in ipairs(seq) do
  local id = x:match("^(%d+)x")
  if id then
    id = tonumber(id)
    if not perGem[id] then order[#order + 1] = id end
    perGem[id] = (perGem[id] or 0) + 1
  end
end
check(#order >= 1, "bought something")
check(perGem[order[1]] == 20, "first gem gets one batch before other variants, got " .. tostring(perGem[order[1]]))
check(seq[1]:find("x20$") ~= nil, "first buy asks for batch 20, got " .. tostring(seq[1]))
for _, id in ipairs(order) do check(perGem[id] <= 30, "gem " .. id .. " not above max 30: " .. perGem[id]) end

-- Tooltip status lines
VP.Refresh()
local lines = E.StatusLines(VP.plan, VP.decision)
local txt = table.concat(lines, "\n")
check(txt:find("На аукционе:", 1, true), "status has AH plan line")
check(txt:find("Куплено за сессию:", 1, true), "status has bought line")
check(txt:find("Ждём на почте:", 1, true) and txt:find("в пути", 1, true), "status shows gems waiting in mail/transit")
check(txt:find("Получено с почты:", 1, true), "status has received line")
local tip = VP.Tooltip.BuildStable(VP.decision, VP.plan, 480)
local tt = table.concat(tip, "\n")
check(tt:find("Ждём на почте:", 1, true), "earn launcher tooltip includes status lines")

-- Limit bounds
check(E.MAX_LIMIT == 50 and E.DEFAULT_LIMIT == 10 and E.DEFAULT_MAX == 30, "batch default 10, max default 30, cap 50")
db.earnBatch = 45
check(E.Batch() == 45, "batch 45 accepted, got " .. E.Batch())
db.earnBatch = 80
check(E.Batch() == 50, "batch capped at 50, got " .. E.Batch())

-- Migration of the old single limit.
local function migrate(old)
  local d = VP.InitDB()
  d.earnSplit = nil; d.earnBatch = nil; d.earnMax = nil; d.earnLimit = old
  VP.ValidateDB(d)
  return d.earnBatch, d.earnMax
end
if VP.ValidateDB then
  local b, m = migrate(3); check(b == 10 and m == 30, "migrate old 3 -> batch 10, max 30: " .. tostring(b) .. "/" .. tostring(m))
  b, m = migrate(10); check(b == 10, "migrate old 10 -> batch 10: " .. tostring(b))
  b, m = migrate(7); check(b == 7, "migrate custom old 7 -> batch 7: " .. tostring(b))
end

-- Adaptive max.
db.earnBatch = 20; db.earnMax = 30
local EP = E.Plan(VP.plan)
local cid = EP.known[1].cut.item
local m0, w0 = E.EffectiveMax(cid)
check(m0 == 30 and w0 == "base", "no stats: base max 30, got " .. m0 .. " " .. w0)
local now = time()
for k = 1, 10 do E.AddLiquidityEvent(cid, "p", 1, now - 3600) end
for k = 1, 9 do E.AddLiquidityEvent(cid, "s", 1, now - 1800) end
E.LiquidityDB().lots[cid] = 1
local m1, w1 = E.EffectiveMax(cid)
check(w1 == "raised" and m1 == 45, "sold out cut: max raised to 45, got " .. m1 .. " " .. w1)
local sid = EP.known[2] and EP.known[2].cut.item
if sid and sid ~= cid then
  for k = 1, 10 do E.AddLiquidityEvent(sid, "p", 1, now - 3600) end
  for k = 1, 6 do E.AddLiquidityEvent(sid, "e", 1, now - 1800) end
  E.LiquidityDB().lots[sid] = 4
  local m2, w2 = E.EffectiveMax(sid)
  check(w2 == "slow" and m2 <= 30, "unsold cut: max only replaces sold, got " .. m2 .. " " .. w2)
end

do
  local nm = GetItemInfo(36917)
  VP.Mail.BeginPurchase(36917, { name = nm, count = 1, buyout = 1 })
  MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету |cff0070dd|Hitem:36917:0|h[" .. nm .. "]|h|r.")
  AuctionFrame:Hide()
  VP.Refresh()
  check(VP.decision and VP.decision.mailFirst, "away from AH with a purchase in transit: main hint is the mailbox, got " .. tostring(VP.decision and VP.decision.label))
end

if fails == 0 then print("OK earn137 " .. checks) end
