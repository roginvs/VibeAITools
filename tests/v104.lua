dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m)
  checks = checks + 1
  if not c then fails = fails + 1; print("FAIL: " .. tostring(m)) end
end
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 375 } }
MOCK.bags = { [0] = { slots = 16 } }
MOCK.itemNames = { [36920] = "Солнечный хрусталь", [36932] = "Темный нефрит", [42106] = "Кость протодракона", [43274] = "Изысканная костяная статуэтка" }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
IsQuestFlaggedCompleted = function() return true end
GetNumQuestLogEntries = function() return 1 end
GetQuestLogTitle = function() return "Заказ от торговой компании: изысканная костяная статуэтка", 80, nil, nil, false, false, nil, 1, 12961 end
local npc = nil
UnitName = function(unit) if unit == "npc" then return npc end return "Булкобаба" end

UIParent:SetSize(1920, 1080)
UI.Init()
UI.ShowWindow()
local f = UI.window

local function refresh(mode)
  VP.Modes.Set(mode)
  VP.Refresh()
  return VP.decision, UI.Instruction(VP.decision, VP.plan)
end
local function optionalText()
  local out = {}
  for _, t in ipairs(VP.plan.tasks and VP.plan.tasks.optional or {}) do out[#out + 1] = tostring(t.action) end
  return table.concat(out, "; ")
end

local jc, jcText = refresh("jc")
local jcHeader = tostring(f.statusTitle:GetText())
print("JC: " .. jcText)
check(not jc.daily and jcText:find("Великий мастер", 1, true) ~= nil, "375/375 leveling tells to learn Grand Master: " .. jcText)
check(jcText:find("Тимоти Джонс", 1, true) ~= nil and jcText:find("Даларан", 1, true) ~= nil, "leveling names the Dalaran trainer")
check(optionalText():find("Солнечный хрусталь x1", 1, true) ~= nil, "leveling lists daily as optional: " .. optionalText())
check(tostring(f.statusExtra:GetText()):find("Можно заодно", 1, true) ~= nil, "window shows optional daily")

local earn, earnText = refresh("earn")
local earnHeader = tostring(f.statusTitle:GetText())
print("EARN: " .. earnText)
check(earn.activeDaily and earnText:find("Солнечный хрусталь", 1, true) ~= nil, "earn mode makes daily main: " .. earnText)
check(jcText ~= earnText, "leveling and earn hints differ")
check(jcText:find("Можно заодно:", 1, true) ~= nil, "leveling instruction includes optional daily: " .. jcText)
check(tostring(f.statusExtra:GetText()):find("Царственный сумрачный кристалл", 1, true) == nil, "earn window does not list leveling crafts: " .. tostring(f.statusExtra:GetText()))
check(#earn.nextActions > 0, "earn lists what follows the daily")
check(jcHeader:find("Прокачка ювелирного дела", 1, true) ~= nil, "jc header: " .. jcHeader)
check(earnHeader:find("Зарабатывание", 1, true) ~= nil and earnHeader ~= jcHeader, "earn header: " .. earnHeader)

-- 375/450: leveling offers a skill-up craft or its materials.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
jc, jcText = refresh("jc")
print("JC 375/450: " .. jcText)
check(not jc.daily and not jc.earn, "375/450 leveling stays on leveling route: " .. jcText)
local mainLine = jcText:match("^[^\n]+") or ""
check(mainLine:find("выучи", 1, true) or mainLine:find("куп", 1, true) or mainLine:find("сделай", 1, true), "375/450 leveling action: " .. jcText)
earn, earnText = refresh("earn")
check(jcText ~= earnText, "375/450 hints differ")

-- At the auction house while the player needs a rank: daily gems are a quick purchase.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 375 } }
AuctionFrame = MOCK.newRegion("Frame", "AuctionFrame")
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
jc, jcText = refresh("jc")
check(jc.activeDaily and jc.buy and jc.buy.id == 36920, "at AH without leveling purchase, buy daily gems: " .. jcText)
AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")

-- At Timothy Jones after learning the rank.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 } }
GossipFrame = MOCK.newRegion("Frame", "GossipFrame")
GossipFrame:Show()
npc = "Тимоти Джонс"
jc, jcText = refresh("jc")
check(jc.activeDaily, "at Timothy Jones daily becomes main: " .. jcText)
GossipFrame:Hide()
npc = nil

-- Ready to turn in.
MOCK.bags = { [0] = { slots = 16, { id = 43274, count = 1 } } }
MOCK.fire("BAG_UPDATE")
jc, jcText = refresh("jc")
check(jc.activeDaily and jcText:find("сдай", 1, true) ~= nil, "ready daily turn-in becomes main: " .. jcText)
MOCK.bags = { [0] = { slots = 16 } }
MOCK.fire("BAG_UPDATE")

-- Enchanting: daily only optional, and only with JC.
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 }, { name = "Наложение чар", rank = 100, max = 150 } }
local en, enText = refresh("ench")
check(not en.activeDaily, "enchanting main action is not JC daily: " .. enText)
check(en.optionalDaily and enText:find("Можно заодно", 1, true) ~= nil, "enchanting shows daily optionally: " .. enText)
check(tostring(f.statusTitle:GetText()):find("Прокачка наложения чар", 1, true) ~= nil, "enchanting header")
MOCK.skills = { { name = "Наложение чар", rank = 100, max = 150 } }
en, enText = refresh("ench")
check(not en.optionalDaily, "no JC: no daily in enchanting")

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
