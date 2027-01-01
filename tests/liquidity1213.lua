-- VibeProf 0.12.13: earn mode rotates epic raw gems and tracks which cuts sell.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP = VibeProf
local E, UI = VP.Earn, VP.UI
local db = VP.InitDB()

local function cutOf(raw, n)
  local list = {}
  for _, c in ipairs(VP.EarnCuts) do if c.gem == raw then list[#list + 1] = c end end
  return list[n or 1]
end
local DS, KA, CR = cutOf(36928), cutOf(36922), cutOf(36919)
check(DS and KA and CR, "epic cuts exist in data")
for _, c in ipairs({ DS, KA, CR }) do MOCK.itemNames[c.item] = c.name end
MOCK.itemNames[36928], MOCK.itemNames[36922], MOCK.itemNames[36919] = "Страхолит", "Царский янтарь", "Багровый рубин"
local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Страхолит"] = 1000000, [DS.name] = 3000000,
  ["Царский янтарь"] = 1000000, [KA.name] = 2800000,
  ["Багровый рубин"] = 1000000, [CR.name] = 2600000,
} }
GetRealmName = function() return "WoW Circle 3.3.5a x1" end
local now = 1800000000
time = function() return now end
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  return MOCK.itemNames[id] or ("item" .. tostring(id)), nil, 4, 70, 0, "Самоцветы", "Самоцветы", 20, "", nil, 1000
end
db.recipes = { jc = { [DS.spell] = true, [KA.spell] = true, [CR.spell] = true } }
db.earnBatch = 3; db.earnMax = 3
UI.Init()
VP.Modes.Set("earn")
IsQuestFlaggedCompleted = function() return true end

local function plan()
  VP.Refresh()
  local p = VP.plan
  return E.Plan(p)
end
local function gemsOf(ep)
  local t = {}
  for _, r in ipairs(ep.planned) do t[#t + 1] = r.cut.gem end
  return t
end
local function has(t, g) for _, x in ipairs(t) do if x == g then return true end end return false end

check(E.LiquidityOn(), "liquidity option default on")
local ep = plan()
local g = gemsOf(ep)
check(#g >= 3 and has(g, 36928) and has(g, 36922) and has(g, 36919), "plan spreads over the three epic gems: " .. table.concat(g, ","))
local first = g[1]

-- Buying a raw gem moves the rotation on.
VP.Mail.BeginPurchase(first, { name = "x", count = 1, buyout = 1 })
VP.InitDB().mailPending = {}
local g2 = gemsOf(plan())
check(g2[1] == first, "0.13.7: no rotation, most profitable gem stays first after buying " .. first .. ": " .. tostring(g2[1]))

-- Own auctions: posted lots counted once.
local owner = {}
GetNumAuctionItems = function(kind) if kind == "owner" then return #owner end return 0 end
GetAuctionItemInfo = function(kind, i) local o = owner[i]; if o then return o.name, nil, o.count end end
GetAuctionItemLink = function(kind, i) local o = owner[i]; if o then return "|Hitem:" .. o.id .. ":0|h[x]|h" end end
owner = { { id = DS.item, name = DS.name, count = 1 }, { id = DS.item, name = DS.name, count = 1 } }
E.LiquidityOwnScan(); E.LiquidityOwnScan()
local c = E.LiquidityCounts(DS.item)
check(c.posted == 2, "posted lots counted once, got " .. c.posted)
check(E.LiquidityActive(DS.item) == 2, "active lots 2")

-- Mail: expired dreadstone cuts.
local inbox = {}
GetInboxNumItems = function() return #inbox, #inbox end
GetInboxHeaderInfo = function(i)
  local m = inbox[i]
  if not m then return end
  return nil, nil, "Аукционный дом", m.subject, m.money or 0, 0, m.days or 30, m.item and 1 or 0, nil, nil, nil, nil, nil
end
GetInboxItem = function(i, a) local m = inbox[i]; if m and m.item then return m.name, "t", 1 end end
GetInboxItemLink = function(i, a) local m = inbox[i]; if m and m.item then return "|Hitem:" .. m.item .. ":0|h[x]|h" end end
GetInboxInvoiceInfo = function(i) local m = inbox[i]; if m and m.sold then return "seller", m.name end end
inbox = {
  { subject = "Аукцион не состоялся: " .. DS.name, item = DS.item, name = DS.name, days = 29 },
  { subject = "Аукцион не состоялся: " .. DS.name, item = DS.item, name = DS.name, days = 28 },
}
owner = {}
E.LiquidityOwnScan = E.LiquidityOwnScan
-- lots disappeared from the owner list
GetNumAuctionItems = function(kind) if kind == "owner" then return 1 end return 0 end
owner = { { id = KA.item, name = KA.name, count = 1 } }
E.LiquidityOwnScan()
E.LiquidityMailScan(); E.LiquidityMailScan()
MOCK.fire("MAIL_INBOX_UPDATE")
c = E.LiquidityCounts(DS.item)
check(c.expired == 2, "expired dreadstone lots counted once each, got " .. c.expired)
local f, state = E.LiquidityFactor(DS.item)
check(state == "bad", "two expired and none sold => bad, got " .. tostring(state))

-- Sold king's amber via invoice.
inbox[#inbox + 1] = { subject = "Аукцион состоялся: " .. KA.name, sold = true, name = KA.name, money = 500000, days = 30 }
E.LiquidityMailScan()
c = E.LiquidityCounts(KA.item)
check(c.sold == 1, "sold king's amber counted, got " .. c.sold)

-- Rotation skips the bad dreadstone.
local badFirst = 0
for k = 1, 3 do
  local gg = gemsOf(plan())
  if gg[1] == 36928 then badFirst = badFirst + 1 end
  local r = E.LiquidityDB().rot
  r.buys = (r.buys or 0) + 1
  r.lastGem = gg[1]
end
check(badFirst <= 1, "bad dreadstone chosen first only on a rare re-test, got " .. badFirst)

-- Old data ages out.
now = now + 15 * 86400
c = E.LiquidityCounts(DS.item)
check(c.expired == 0 and c.posted == 0, "events older than 14 days dropped")

-- Option off restores plain profit order.
E.SetLiquidity(false)
local gp = gemsOf(plan())
check(gp[1] == 36928, "option off: top profit gem first, got " .. tostring(gp[1]))
E.SetLiquidity(true)

-- Stats lines exist.
local lines = E.LiquidityLines()
check(type(lines) == "table" and #lines > 0, "stats lines")

-- Window shows the checkbox on the earn tab.
UI.ShowWindow(); local fr = UI.window
UI.SelectTab("earn")
UI.RefreshOptions()
check(fr and fr.liqToggle ~= nil, "liquidity checkbox exists")
check(fr and fr.liqToggle and fr.liqToggle:IsShown(), "liquidity checkbox shown on earn tab")
local shownStats = false
for _, fs in ipairs(fr and fr.extraTexts or {}) do
  local t = fs.GetText and fs:GetText() or ""
  if fs:IsShown() and tostring(t):find("Царский янтарь: выставлено", 1, true) then shownStats = true end
end
check(shownStats, "stats line shown on earn tab")
UI.SelectTab("general")
UI.RefreshOptions()
check(fr and fr.liqToggle and not fr.liqToggle:IsShown(), "liquidity checkbox hidden on other tabs")
print("checks: " .. checks)
