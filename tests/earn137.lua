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
MOCK.money = 20000000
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
db.earnLimit = 10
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
check(seq[1] == "36928x10", "first buy is Страхолит x10, got " .. tostring(seq[1]))
check(boughtBy[36928] == 10, "Страхолит bought 10 times (one per lot), got " .. tostring(boughtBy[36928]))
check(seq[11] and seq[11]:find("^36922x10"), "after 10 Страхолит next gem is Царский янтарь x10, got " .. tostring(seq[11]))
local firstNecklace
for i, s in ipairs(seq) do if s:find("ожерелье") then firstNecklace = i end end
for id, n in pairs(boughtBy) do check(n == 10, "gem " .. id .. " bought up to limit 10, got " .. n) end
local nb = 0
for _ in pairs(boughtBy) do nb = nb + 1 end
check(nb >= 3, "several gem types bought, got " .. nb)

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
check(E.MAX_LIMIT == 50 and E.DEFAULT_LIMIT == 10, "limit default 10, max 50")
db.earnLimit = 45
check(E.Limit() == 45, "limit 45 accepted, got " .. E.Limit())
db.earnLimit = 80
check(E.Limit() == 50, "limit capped at 50, got " .. E.Limit())
print("SEQ", table.concat(seq, " "))
if fails == 0 then print("OK earn137 " .. checks) end
