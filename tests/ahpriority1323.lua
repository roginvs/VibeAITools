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
local daily = {
  click = "window", daily = true, activeDaily = true, necklace = true, dailyTurnIn = true,
  label = "Иди к Тимоти Джонс: сдай «Починка ожерелья», предмет Прелестное ожерелье из кальцедония x1",
  dailyAction = "Иди к Тимоти Джонс: сдай «Починка ожерелья», предмет Прелестное ожерелье из кальцедония x1",
  dailyReagents = "",
}
VP.Daily.Decide = function() return daily end
VP.Daily.Enabled = function() return true end
VP.Refresh()
local d = VP.decision
check(d.click == "search" or d.click == "buy", "open AH buys before necklace turn-in: " .. tostring(d.click) .. " " .. tostring(d.label))
local text = UI.Instruction(d, VP.plan)
check(text:find("Тимоти Джонс", 1, true) ~= nil, "necklace turn-in remains a secondary line: " .. tostring(text))
local first = text:match("^[^" .. string.char(10) .. "]+") or text
check(not first:find("Тимоти Джонс", 1, true), "necklace turn-in is not the main line: " .. tostring(text))

local post = { click = "post", earn = true, sell = { id = VP.EarnCuts[1].item, sell = 1 }, label = "ЛКМ: выставить предмет" }
local oldRules = UI.EarnRules
UI.EarnRules = { { name = "sell", run = function() return post end } }
VP.Refresh()
check(VP.decision.click == "post", "posting comes before necklace turn-in: " .. tostring(VP.decision.click))
UI.EarnRules = oldRules

local oldAHBuy = E.AHBuy
E.AHBuy = function() return nil end
local ep = VP.plan.earn or E.Plan(VP.plan)
local oldPlan = E.Plan
local cases = {
  { name = "limit", plan = { known = { ep.known[1] }, planned = {}, designs = {} }, want = "достигнут лимит" },
  { name = "unprofitable", plan = { known = {}, planned = {}, designs = {} }, want = "нет прибыльных" },
}
cases[1].plan.known[1].buyQty = 0
for _, c in ipairs(cases) do
  E.Plan = function() return c.plan end
  VP.Refresh()
  d = VP.decision
  text = UI.Instruction(d, VP.plan)
  check(text:find("Не покупаю:", 1, true) and text:find(c.want, 1, true), c.name .. " reason shown: " .. tostring(text))
  check(d.daily or d.optionalDaily or (d.click ~= "buy" and d.click ~= "search"), "no purchase for " .. c.name)
end

local row = ep.known[2]
row.buyQty = 1
E.Plan = function() return { known = { row }, planned = { row }, designs = {} } end
MOCK.money = 0
VP.Refresh()
text = UI.Instruction(VP.decision, VP.plan)
check(text:find("Не покупаю:", 1, true) and text:find("не хватает золота", 1, true), "no gold reason shown: " .. tostring(text))
MOCK.money = 200000000
E.Plan = oldPlan
E.AHBuy = oldAHBuy

AuctionFrame:Hide()
VP.Refresh()
check(VP.decision.earn and VP.decision.optionalDaily and VP.decision.optionalDaily.necklace, "away from AH earning remains main and necklace is optional: " .. tostring(VP.decision.label))
check(VP.decision.ahNoBuy == nil, "no AH explanation away from AH")

print(string.format("ahpriority1323: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
