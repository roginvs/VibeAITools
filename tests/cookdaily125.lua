-- VibeProf 0.12.5: Dalaran cooking dailies.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame", "QuestFrame", "GossipFrame",
  "QuestFrameDetailPanel", "QuestFrameProgressPanel", "QuestFrameRewardPanel" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
local cookSkills = { { name = "Ювелирное дело", rank = 450, max = 450 }, { name = "Кулинария", rank = 450, max = 450 } }
MOCK.skills = cookSkills
MOCK.bags = { [0] = { slots = 30 } }
MOCK.itemNames = { [41163] = "Титановый слиток" }
MOCK.money = 10000000
local clock = os.time()
function GetTime() return clock end
function date(fmt, t) return os.date(fmt, t) end
local oldTick = MOCK.tick
MOCK.tick = function(dt) clock = clock + (dt or 1); return oldTick(dt) end
MOCK.load()
local VP = VibeProf
local UI, CD, db = VP.UI, VP.CookDaily, VP.InitDB()
for id, n in pairs(CD.items) do MOCK.itemNames[id] = n end
GetItemInfo = function(id)
  if type(id) == "string" then id = tonumber((id:match("item:(%d+)"))) or id end
  return MOCK.itemNames[id] or ("item" .. tostring(id)), nil, 1, 70, 0, "Хозяйственные товары", "Хозяйственные товары", 20, "", nil, 1000
end
GetItemCount = function(id)
  local n = 0
  for _, b in pairs(MOCK.bags) do
    for _, it in pairs(b) do if type(it) == "table" and it.id == id then n = n + it.count end end
  end
  return n
end
local K = "WoW Circle 3.3.5a x1_Alliance"
AUCTIONATOR_PRICE_DATABASE = { [K] = {
  ["Охлажденное мясо"] = 10000, ["Мясо люторога"] = 20000,
  ["Северная похлебка"] = 30000, ["Сосиски из люторога"] = 40000,
  ["Титановый слиток"] = 2000000,
} }
local faction = "Alliance"
function UnitFactionGroup() return faction end
local active, complete = nil, false
GetNumQuestLogEntries = function() return active and 1 or 0 end
GetQuestLogTitle = function()
  if active then return CD.quests[active].name, 80, nil, nil, false, false, complete and 1 or nil, 1, active end
end
IsQuestFlaggedCompleted = function() return true end
local known = true
function IsSpellKnown(spell) return known and (spell == 57421 or spell == 45553) end
local npc, title
function UnitName(unit) if unit == "npc" then return npc end return "Булкобаба" end
function GetTitleText() return title end
local accepted, turned, continued = 0, 0, 0
function AcceptQuest() accepted = accepted + 1 end
function GetQuestReward() turned = turned + 1 end
function CompleteQuest() continued = continued + 1 end
function GetNumQuestChoices() return 0 end
GetTradeSkillItemLink = function(i)
  local t = MOCK.trade and MOCK.trade[i]
  return t and t.item and ("|Hitem:" .. t.item .. "|h[x]|h") or nil
end
local cooked = {}
function DoTradeSkill(i, n) cooked[#cooked + 1] = { i = i, n = n } end

db.jcDailyOn = false
db.emblemOn = true
db.sellFirst = true
db.earnStrategies = { cuts = false, prospect = false }
if VP.Cook.SetEnabled then VP.Cook.SetEnabled(false) end
UI.Init()
VP.Modes.Set("earn")

local function setBags(list)
  MOCK.bags = { [0] = { slots = 30 } }
  for i, it in ipairs(list or {}) do MOCK.bags[0][i] = { id = it[1], count = it[2] or 1 } end
end
local function refresh()
  VP.Auction.StopScan()
  VP.Auction.itemID = nil
  VP.Refresh()
  return VP.decision or {}
end
local function desc(d) d = d or {}; return tostring(d.click) .. " / " .. tostring(d.label) end
local function contains(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local function ah(open)
  if open then AuctionFrame:Show(); MOCK.fire("AUCTION_HOUSE_SHOW")
  else AuctionFrame:Hide(); MOCK.fire("AUCTION_HOUSE_CLOSED") end
end
local function dialog(n, t, panel)
  QuestFrame:Hide(); QuestFrameDetailPanel:Hide(); QuestFrameProgressPanel:Hide(); QuestFrameRewardPanel:Hide()
  npc, title = n, t
  if n then
    QuestFrame:Show()
    if panel then _G[panel]:Show() end
  end
end

-- Reminder and accepting the daily.
local d = refresh()
check(d.cookDaily and contains(d.label, "Катерина Ли") and contains(d.label, "40.4, 65.8"), "reminder names giver: " .. desc(d))
db.jcDailyOn = true
dialog("Катерина Ли", CD.quests[13100].name, "QuestFrameDetailPanel")
d = refresh()
check(d.cookDaily and d.click == "dailyaccept", "accept cooking daily: " .. desc(d))
UI.Perform(d)
UI.Perform(d)
check(accepted == 1, "repeated accept click is safe: " .. accepted)
CD.SetQuestEnabled(13100, false)
d = refresh()
check(d.click ~= "dailyaccept", "disabled cooking daily is not accepted by jewelcrafting: " .. desc(d))
CD.SetQuestEnabled(13100, true)
dialog(nil)
db.jcDailyOn = false

local cases = {
  [13100] = { tool = 43101, gather = { {43100, 4} }, buy = 43013, n = 2, product = 43099 },
  [13101] = { gather = { {43128, 1} }, buy = 43013, n = 4, food = 34747, product = 34747 },
  [13102] = { tool = 43147, gather = { {43148, 4} }, buy = 43013, n = 4, product = 43149 },
  [13103] = { tool = 43139, gather = { {43137, 1}, {43138, 6} }, product = 43136 },
  [13107] = { tool = 43142, gather = { {43143, 4} }, buy = 43012, n = 4, food = 34752, product = 43144 },
}

for _, qid in ipairs(CD.QuestOrder) do
  local c, tag = cases[qid], "quest " .. qid .. ": "
  active, complete = qid, false
  local bag = {}
  if c.tool then bag[#bag + 1] = { c.tool, 1 } end
  setBags(bag)
  ah(true)
  d = refresh()
  if c.buy then
    check(d.cookDaily and d.click == "search" and d.buy and d.buy.id == c.buy and d.buy.count == c.n, tag .. "buy missing reagent: " .. desc(d))
    check(VP.Auction.RemainingNeed(VP.plan.prof, c.buy) == c.n, tag .. "auction needs exact quantity")
    local cap = VP.Auction.Cap(VP.plan.prof, c.buy, c.n)
    check(cap ~= nil and cap > 0, tag .. "purchase has price cap")
  else
    check(d.cookDaily and d.click == "window" and contains(d.label, CD.items[c.gather[1][1]]), tag .. "gather: " .. desc(d))
  end
  ah(false)
  d = refresh()
  check(d.cookDaily and contains(d.label, CD.items[c.gather[1][1]]), tag .. "gather away from AH: " .. desc(d))

  for _, g in ipairs(c.gather) do bag[#bag + 1] = { g[1], g[2] } end
  setBags(bag)
  if c.buy then
    d = refresh()
    check(d.cookDaily and d.plannedBuy and d.plannedBuy.id == c.buy, tag .. "send to AH after gathering: " .. desc(d))
    bag[#bag + 1] = { c.buy, c.n }
    setBags(bag)
  end

  if c.food then
    d = refresh()
    check(d.click == "cookdaily" and d.cookOpen, tag .. "open cooking: " .. desc(d))
    check(CD.Macro(d) ~= nil, tag .. "open cooking macro")
    MOCK.tradeLine = "Кулинария"
    MOCK.trade = { { name = CD.items[c.food], item = c.food, colour = "optimal" } }
    TradeSkillFrame:Show()
    d = refresh()
    check(d.click == "cookdaily" and not d.cookOpen and d.cookCount == 4, tag .. "cook four: " .. desc(d))
    local before = #cooked
    UI.Perform(d); UI.Perform(d)
    check(#cooked == before + 1 and cooked[#cooked].n == 4, tag .. "cooking click is not repeated")
    TradeSkillFrame:Hide()
    MOCK.time = (MOCK.time or 0) + 5
    if MOCK.tick then MOCK.tick(5) end
    bag = { { c.food, 4 }, { c.gather[1][1], c.gather[1][2] } }
    if c.tool then table.insert(bag, 1, { c.tool, 1 }) end
    setBags(bag)
  end

  d = refresh()
  if c.tool then
    check(d.cookDaily and d.click == "dailycombine" and d.combine and d.combine.id == c.tool, tag .. "use quest item: " .. desc(d))
    if c.tool == 43101 or c.tool == 43147 then check(contains(d.label, "открытого огня"), tag .. "fire hint: " .. desc(d)) end
    setBags({ { c.product, 1 } })
    d = refresh()
  end
  check(d.cookDaily and d.dailyTurnIn and contains(d.label, CD.quests[qid].endNpc), tag .. "turn in hint: " .. desc(d))

  dialog(CD.quests[qid].endNpc, CD.quests[qid].name, "QuestFrameRewardPanel")
  d = refresh()
  check(d.cookDaily and d.click == "dailyturnin", tag .. "turn in at NPC: " .. desc(d))
  MOCK.tick(5)
  local before = turned
  UI.Perform(d)
  UI.Perform(d)
  check(turned == before + 1, tag .. "turn-in click is safe: " .. (turned - before))
  dialog(nil)
end

-- Unknown cooking recipe: buy the finished food within the cap.
active = 13101
known = false
setBags({})
ah(true)
d = refresh()
check(d.click == "search" and d.buy and d.buy.id == 34747 and d.buy.count == 4, "unknown recipe buys finished food: " .. desc(d))
known = true

-- Price cap: expensive lots are skipped.
MOCK.auctions = {
  { id = 43013, name = "Охлажденное мясо", count = 4, buyout = 400000 },
  { id = 43013, name = "Охлажденное мясо", count = 4, buyout = 40000 },
}
local lots = VP.Auction.Scan(VP.plan.prof, 43013, 4)
check(type(lots) == "table" and #lots == 1 and lots[1].buyout == 40000, "only lots within price cap are selected")
MOCK.auctions = {}

-- No gold: sell unrelated surplus first; keep quest reagents.
active = 13102
setBags({ {43147, 1}, {41163, 1}, {43013, 1} })
MOCK.money = 1000
d = refresh()
check((d.click == "sellscan" or d.click == "post") and d.sell and d.sell.id == 41163 and d.noGold,
  "insufficient gold sells surplus first: " .. desc(d))
setBags({ {43147, 1}, {43013, 1} })
d = refresh()
check(d.noGold and d.click ~= "buy" and d.click ~= "search", "insufficient gold never buys: " .. desc(d))
ah(false)
d = refresh()
-- Away from AH, gathering comes first; provide gathered items to reach the purchase.
setBags({ {43147, 1}, {43148, 4}, {43013, 1} })
d = refresh()
check(d.noGold and d.click == "window" and not d.plannedBuy, "away from AH insufficient gold: " .. desc(d))
MOCK.money = 10000000

-- Quest items are reserved from sale.
active = 13101
setBags({ {34747, 4}, {43013, 2} })
local filtered = VP.SellRules.Filter({ { id = 34747, bag = 0, slot = 1, count = 4 }, { id = 43013, bag = 0, slot = 2, count = 2 } }, true)
check(#filtered == 0, "active cooking daily items are not sold")

-- Purchase click after disabling the quest is blocked.
active = 13100
setBags({ {43101, 1}, {43100, 4} })
ah(true)
d = refresh()
check(d.click == "search", "purchase offered again: " .. desc(d))
CD.SetQuestEnabled(13100, false)
local searched = false
local oldSearch = VP.Auction.Search
VP.Auction.Search = function() searched = true end
UI.Perform(d)
VP.Auction.Search = oldSearch
check(not searched, "stale purchase after disabling quest is blocked")
CD.SetQuestEnabled(13100, true)
ah(false)

-- Eligibility and modes.
VP.Modes.Set("jc")
check(CD.Decide(VP.plan) == nil, "not active in leveling mode")
VP.Modes.Set("earn")
faction = "Horde"
check(CD.Decide(VP.plan) == nil, "not active for Horde")
faction = "Alliance"
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
check(CD.Decide(VP.plan) == nil, "not active without cooking")
MOCK.skills = cookSkills

-- Completed today.
active = nil
setBags({})
MOCK.fire("QUEST_TURNED_IN", 13100)
check(db.cookDailyDone == date("%Y-%m-%d"), "turn-in records daily completion")
d = refresh()
check(not d.cookDaily, "no reminder after completing today's daily: " .. desc(d))
db.cookDailyDone = nil

-- Options layout.
UI.ShowWindow()
UI.SelectTab("earn")
UI.RefreshOptions()
local f = UI.window
local W = UI.CONTENT_W
local function rect(w)
  local _, _, _, x, y = w:GetPoint()
  return x or 0, -(y or 0), w:GetWidth() or 0, w:GetHeight() or 0
end
local function overlap(a, b)
  local ax, ay, aw, ah = rect(a)
  local bx, by, bw, bh = rect(b)
  return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end
local widgets = { f.cookDailyToggle.cb, f.cookDailyToggle.fs }
check(f.cookDailyToggle.cb:IsShown(), "master checkbox shown")
local _, firstY = rect(f.cookDailyChecks[CD.QuestOrder[1]])
local tips = {}
GameTooltip.AddLine = function(_, t) tips[#tips + 1] = t end
for i, qid in ipairs(CD.QuestOrder) do
  local cb, lbl = f.cookDailyChecks[qid], f.cookDailyLabels[qid]
  local x, y = rect(cb)
  local lx, _, lw = rect(lbl)
  check(cb:IsShown() and lbl:IsShown(), "cooking option shown " .. qid)
  check(y == firstY + math.floor((i - 1) / 3) * 26, "cooking option row " .. qid)
  local cx = rect(f.cookDailyChecks[CD.QuestOrder[(i - 1) % 3 + 1]])
  check(x == cx, "cooking option column " .. qid)
  check(lx + lw <= W and UI.TextWidth(lbl:GetText(), 7) <= lw, "cooking label fits " .. qid)
  tips = {}
  cb:GetScript("OnEnter")(cb)
  check(tips[1] == CD.quests[qid].name, "tooltip full quest name " .. qid)
  widgets[#widgets + 1] = cb
  widgets[#widgets + 1] = lbl
end
for i = 1, #widgets do
  for j = i + 1, #widgets do check(not overlap(widgets[i], widgets[j]), "cooking options overlap " .. i .. "," .. j) end
end
local last = f.cookDailyChecks[CD.QuestOrder[#CD.QuestOrder]]
local _, lastY, _, lastH = rect(last)
check(f.optionsHeight == lastY + lastH, "earn options end after cooking grid: " .. tostring(f.optionsHeight) .. " / " .. tostring(lastY + lastH))

local cb = f.cookDailyChecks[13102]
cb:GetScript("OnClick")(cb)
check(not CD.QuestEnabled(13102) and db.cookDailyQuests[13102] == false, "per-daily checkbox disables quest")
cb:GetScript("OnClick")(cb)
check(CD.QuestEnabled(13102), "per-daily checkbox enables quest")
local master = f.cookDailyToggle.cb
master:GetScript("OnClick")(master)
check(not CD.Enabled() and CD.Decide(VP.plan) == nil, "master checkbox disables cooking dailies")
master:GetScript("OnClick")(master)
check(CD.Enabled(), "master checkbox enables cooking dailies")

for _, tab in ipairs({ "jc", "ench", "general" }) do
  UI.SelectTab(tab)
  UI.RefreshOptions()
  check(not f.cookDailyToggle.cb:IsShown(), "cooking master hidden on " .. tab)
  for _, qid in ipairs(CD.QuestOrder) do
    check(not f.cookDailyChecks[qid]:IsShown() and not f.cookDailyLabels[qid]:IsShown(), "cooking option hidden on " .. tab)
  end
end
UI.SelectTab("earn")
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
UI.RefreshOptions()
check(not f.cookDailyToggle.cb:IsShown(), "cooking master hidden without cooking")
for _, qid in ipairs(CD.QuestOrder) do
  check(not f.cookDailyChecks[qid]:IsShown(), "cooking option hidden without cooking " .. qid)
end
MOCK.skills = cookSkills
UI.RefreshOptions()
check(f.cookDailyToggle.cb:IsShown(), "cooking options return with cooking")

print("cookdaily125: " .. checks .. " checks")
