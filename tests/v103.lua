dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m)
  checks = checks + 1
  if not c then fails = fails + 1; print("FAIL: " .. tostring(m)) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.itemNames = {
  [36920] = "Солнечный хрусталь",
  [36932] = "Темный нефрит",
  [42106] = "Кость протодракона",
  [43274] = "Изысканная костяная статуэтка",
  [36917] = "Кровавый камень",
  [39906] = "Яркий кровавый камень",
}
MOCK.load()
local VP = VibeProf
local UI = VP.UI
IsQuestFlaggedCompleted = function() return true end
UI.Init()

local TITLE = "Заказ от торговой компании: изысканная костяная статуэтка"

local function logWithID()
  GetNumQuestLogEntries = function() return 2 end
  GetQuestLogTitle = function(i)
    if i == 1 then return "Профессии", 0, nil, nil, true, false end
    return TITLE, 80, nil, nil, false, false, nil, 1, 12961
  end
  GetQuestLink = nil
end

logWithID()
local qid = VP.Daily.ActiveQuest()
check(qid == 12961, "quest id from GetQuestLogTitle: " .. tostring(qid))

GetQuestLogTitle = function(i)
  if i == 1 then return "Профессии", 0, nil, nil, true, false end
  return TITLE, 80, nil, nil, false, false, nil, 1
end
GetQuestLink = function(i)
  if i == 2 then return "|cffffff00|Hquest:12961:80|h[" .. TITLE .. "]|h|r" end
end
qid = VP.Daily.ActiveQuest()
check(qid == 12961, "quest id from GetQuestLink: " .. tostring(qid))

GetQuestLink = nil
qid = VP.Daily.ActiveQuest()
check(qid == 12961, "quest id from title: " .. tostring(qid))

-- Collapsed header hides the daily until expanded.
local expanded = false
GetNumQuestLogEntries = function() return expanded and 2 or 1 end
GetQuestLogTitle = function(i)
  if i == 1 then return "Профессии", 0, nil, nil, true, not expanded end
  if expanded and i == 2 then return TITLE, 80, nil, nil, false, false, nil, 1, 12961 end
end
ExpandQuestHeader = function() expanded = true end
CollapseQuestHeader = function() expanded = false end
qid = VP.Daily.ActiveQuest()
check(qid == 12961, "daily under collapsed header: " .. tostring(qid))
check(expanded == false, "collapsed header restored")
ExpandQuestHeader, CollapseQuestHeader = nil, nil

logWithID()
VP.Modes.Set("earn")
AuctionFrame = MOCK.newRegion("Frame", "AuctionFrame")
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
VP.Refresh()
local d = VP.decision
check(d and d.activeDaily and d.daily, "active daily is the main action in earn mode: " .. tostring(d and d.click) .. " " .. tostring(d and d.label))
check(d and d.label and d.label:find("Солнечный хрусталь x1", 1, true) and d.label:find("Темный нефрит x1", 1, true) and d.label:find("Кость протодракона x1", 1, true),
  "hint lists reagents: " .. tostring(d and d.label))
check(d and d.buy and (d.buy.id == 36920 or d.buy.id == 36932), "at AH click buys a missing gem: " .. tostring(d and d.buy and d.buy.id))

VP.Modes.Set("jc")
VP.Refresh()
d = VP.decision
check(d and not d.activeDaily and d.optionalDaily and d.optionalDaily.activeDaily, "active daily is optional in JC leveling while buying leveling materials: " .. tostring(d and d.label))
VP.Modes.Set("earn")
VP.Refresh()

-- Both gems present, bone missing: farm, do not buy the bone.
MOCK.bags = { [0] = { slots = 16, { id = 36920, count = 1 }, { id = 36932, count = 1 } } }
MOCK.fire("BAG_UPDATE")
VP.Refresh()
d = VP.decision
check(d and d.optionalDaily and d.optionalDaily.label:find("протодракон", 1, true)
  and d.optionalDaily.label:find("не купить", 1, true), "farm hint remains optional at AH")
check(d and (d.click == "search" or d.click == "buy") and (not d.buy or d.buy.id ~= 42106),
  "continue local purchases without buying quest bone")

-- Bone present: use it from bags.
MOCK.bags = { [0] = { slots = 16, { id = 36920, count = 1 }, { id = 36932, count = 1 }, { id = 42106, count = 1 } } }
MOCK.fire("BAG_UPDATE")
VP.Refresh()
d = VP.decision
check(d and d.click == "dailycombine" and d.combine and d.combine.id == 42106, "combine uses Кость протодракона: " .. tostring(d and d.click))
local macro = d and VP.Daily.Macro(d)
check(macro and macro:find("/use", 1, true), "secure macro uses the bag item: " .. tostring(macro))

-- Product ready: turn in.
MOCK.bags = { [0] = { slots = 16, { id = 43274, count = 1 } } }
MOCK.fire("BAG_UPDATE")
VP.Refresh()
d = VP.decision
check(d and d.optionalDaily and d.optionalDaily.label:find("Тимоти Джонс", 1, true),
  "travel to Timothy stays optional while working at AH: " .. tostring(d and d.label))

-- All six dailies are use-item combines with one drop and two gems.
local expect = {
  [12958] = { drop = 41989, gems = { 36932, 36917 } },
  [12959] = { drop = 42104, gems = { 36923, 36926 } },
  [12960] = { drop = 42105, gems = { 36929, 36920 } },
  [12961] = { drop = 42106, gems = { 36920, 36932 } },
  [12962] = { drop = 42107, gems = { 36917, 36929 } },
  [12963] = { drop = 42108, gems = { 36920, 36926 } },
}
for id, e in pairs(expect) do
  local q = VP.JCDaily.quests[id]
  check(q and q.drop == e.drop and q.gems[1] == e.gems[1] and q.gems[2] == e.gems[2], "daily reagents " .. id)
end

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
