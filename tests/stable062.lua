dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local UI, T = VP.UI, VP.Tooltip
local btn = UI.button
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame"); AuctionFrame:Hide()
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame"); TradeSkillFrame:Hide()
VP.Refresh()
btn._scripts.OnEnter(btn)
local f = UI.launcherTooltip
local firstCount, firstHeight = #f.lines, f:GetHeight()
local firstKey = T.StepKey(VP.plan)
local first = {}
for k, v in pairs(f.sections) do first[k] = v end

check(plain(f.lines[f.sections.wait]) == "Ожидание: -", "wait line present without waiting")
local order = { "action", "wait", "step", "materials", "details", "money", "next", "warnings" }
for i = 2, #order do
  check(f.sections[order[i - 1]] < f.sections[order[i]], "section order: " .. order[i])
end
local capacity = T.MaterialCapacity(VP.plan)
check(capacity == 5, "step capacity includes intermediate materials and designs: " .. capacity)
check(f.sections.details - f.sections.materials == capacity + 3, "materials section has fixed rows")

local originalWait = UI.WaitState
MOCK.bags[0] = { { id = 1210, count = 40 }, { id = 20817, count = 20 }, { id = 20816, count = 40 } }
MOCK.skills[1].rank = 85
UI.WaitState = function() return { left = 3, why = "идёт поиск на аукционе" } end
VP.lastError = string.rep("Очень длинная ошибка ", 30)
AuctionFrame:Show()
VP.Refresh()
UI.RenderLauncherTooltip(false)
check(T.StepKey(VP.plan) == firstKey, "still the same step")
check(#f.lines == firstCount, "same line count within a step: " .. #f.lines .. " / " .. firstCount)
check(f:GetHeight() == firstHeight, "same height within a step")
check(plain(f.lines[f.sections.wait]):find("3 сек.", 1, true) ~= nil, "countdown shown")
check(plain(f.lines[f.sections.warnings]):find("%.%.%.$") ~= nil, "long warning truncated with ellipsis")
for k, v in pairs(first) do check(f.sections[k] == v, "section did not move: " .. k) end

AuctionFrame:Hide()
TradeSkillFrame:Show()
UI.WaitState = originalWait
VP.lastError = nil
VP.Refresh()
UI.RenderLauncherTooltip(false)
check(#f.lines == firstCount and f:GetHeight() == firstHeight, "crafting context keeps layout")
check(plain(f.lines[f.sections.wait]) == "Ожидание: -", "wait line remains after waiting")

-- A literal ellipsis is normalized to the three-dot character sequence supported by 3.3.5.
local wrapped, truncated = T.Wrap("|cffff4040" .. string.rep("Длинный текст ", 40) .. "|r", 2, 200)
check(#wrapped == 2 and truncated, "wrapped text limited to two lines")
check(plain(wrapped[2]):sub(-3) == "...", "truncation marker")
check(wrapped[2]:find("|cffff4040", 1, true) == 1, "colour continues on next line")
for _, l in ipairs(wrapped) do check(T.EstimateWidth(l) <= 200, "wrapped line fits") end
local longWord = T.Wrap(string.rep("Ж", 200), 1, 100)
check(#longWord == 1 and longWord[1]:sub(-3) == "...", "single long word truncated")

TradeSkillFrame:Hide()
MOCK.skills = { { name = "Ювелирное дело", rank = 120, max = 150 } }
MOCK.bags = { [0] = {} }
VP.Refresh()
UI.RenderLauncherTooltip(false)
local tallCount, tallHeight = #f.lines, f:GetHeight()
check(T.StepKey(VP.plan) ~= firstKey, "step changed")
check(tallHeight > firstHeight, "larger step enlarges tooltip")

MOCK.skills[1].rank = 150
MOCK.skills[1].max = 225
VP.Refresh()
UI.RenderLauncherTooltip(false)
check(#f.lines == tallCount and f:GetHeight() == tallHeight, "smaller later step keeps maximum height")

local none = T.BuildStable(nil, nil)
check(#none > 0, "missing plan still renders fixed layout")

-- WoW returns batch and total from GetNumAuctionItems.
local A = VP.Auction
MOCK.auctions = {
  { id = 25439, name = "Кольцо с тигровым глазом", count = 1, buyout = 20000 },
  { id = 25439, name = "Кольцо с тигровым глазом", count = 2, buyout = 10000 },
}
MOCK.auctionTotal = 87
local batch, total = GetNumAuctionItems("list")
check(select("#", GetNumAuctionItems("list")) == 2 and batch == 2 and total == 87, "mock returns batch and total")
VP.lastError = nil
A.itemID = 25439
A.itemName = "Кольцо с тигровым глазом"
A.sell = { id = 25439, waiting = true }
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
check(VP.lastError == nil, "sell scan with multiple auction pages: " .. tostring(VP.lastError))
check(A.sell.scanned and A.sell.lowestUnit == 5000, "sell scan finds lowest unit price: " .. tostring(A.sell.lowestUnit))

MOCK.auctions = {}
MOCK.auctionTotal = 0
A.sell = { id = 25439, waiting = true }
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
check(VP.lastError == nil and A.sell.scanned and A.sell.lowestUnit == nil, "sell scan with no auctions")

MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = {} }
local prof = VP.professions.jc
GetNumQuestLogEntries = function() return 2, 1 end
GetQuestLogTitle = function(i)
  if i == 1 then return "Заголовок", 0, 0, 0, 1 end
  if i == 2 then return prof.finish.quest, 0, 0, 0, nil end
end
-- Tokens make the final decision inspect the quest log.
MOCK.bags[0] = { { id = prof.finish.token, count = 2 } }
VP.Refresh()
local plan = VP.plan
local originalAccept = nil
local ok, d = pcall(UI.FinishDecision, { click = "window" }, plan)
check(ok, "finish decision with two quest-log return values: " .. tostring(d))

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
