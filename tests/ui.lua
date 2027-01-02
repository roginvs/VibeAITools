dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg) count = count + 1; if not cond then fails = fails + 1; print("FAIL " .. msg) end end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 25439, count = 4 } } }
MOCK.prices = { [25439] = 50 }
VibeAIToolsDB = { capPercent = 130 }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
check(VP.db.capPercent == 200, "saved 130 migrated to 200")
VP.db.capPercent = 130
check(VP.InitDB().capPercent == 130, "migration only once")
VP.db.capPercent = 200
local saved = VibeAIToolsDB
VibeAIToolsDB = { capPercent = 160 }
check(VP.InitDB().capPercent == 160, "custom cap preserved")
VibeAIToolsDB = saved
VP.InitDB()

local btn = UI.button
check(btn.label == nil and VibeAIToolsLabel == nil, "no label above launcher")

local bx, by = 1800, 60
btn.GetCenter = function() return bx, by end
btn.GetWidth = function() return 32 end
btn.GetHeight = function() return 32 end
UIParent.GetWidth = function() return 1920 end
UIParent.GetHeight = function() return 1080 end

local function plain(s)
  return (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end
local function firstLine()
  return plain(VP.Tooltip.Build(VP.decision, VP.plan)[1])
end

VP.Refresh()
check(btn.actionAvailable == false, "button dim when no action available")
check(firstLine() == "Главное: Открой аукцион. Я куплю Камень теней x36 (аукцион)", "first tooltip line without action: " .. firstLine())
UI.Perform(VP.decision)
check(UI.hint and plain(UI.hint.text:GetText()):find("Главное: Открой аукцион. Я куплю Камень теней x36 (аукцион)", 1, true) ~= nil, "left click shows where to go")

local anchor
UI.RenderLauncherTooltip(true)
anchor = UI.launcherTooltip.side
check(anchor == "LEFT", "tooltip left of button on right side")
bx = 100
btn._scripts.OnDragStop(btn)
UI.RenderLauncherTooltip(true)
anchor = UI.launcherTooltip.side
check(anchor == "RIGHT", "tooltip right of button after dragging left")
btn.justDragged = nil
bx = 1800

local function tipText()
  btn._scripts.OnEnter(btn)
  return UI.launcherTooltip.fullText
end

AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MOCK.auctions = {
  { id = 1210, name = "Камень теней", count = 20, buyout = 1200000 }, -- 6g
  { id = 1210, name = "Камень теней", count = 10, buyout = 500000 },  -- 5g
  { id = 1210, name = "Камень теней", count = 20, buyout = 400000 },  -- 2g market
  { id = 1210, name = "Камень теней", count = 1, buyout = 0 },
}
VP.Refresh()
UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
check(UI.ahPanel == nil and VibeAIToolsAHPanel == nil, "no AH side panel")
local above = tipText()
check(above:find("2з/шт", 1, true) ~= nil, "cheapest unit price shown")
check(VP.decision.click == "buy", "market-priced lot is offered: " .. tostring(VP.decision.click))
check(above:find("обычная цена", 1, true) ~= nil, "tooltip shows ordinary price: " .. tostring(above))
check(btn.actionAvailable == true, "button highlighted when action available")
check(firstLine() == "Главное: я куплю Камень теней x36 (аукцион)" and plain(VP.Tooltip.Build(VP.decision, VP.plan)[2]):find("Я куплю Камень теней x20", 1, true) == 1, "first tooltip line shows buy action: " .. firstLine())
local t = tipText()
check(t:find("Самый дешёвый лот: 20 шт.", 1, true) ~= nil, "tooltip current lot")
check(t:find("Потолок (200%)", 1, true) ~= nil, "tooltip cap")
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "purchase works from launcher")
VP.Refresh()
t = tipText()
check(t:find("Потрачено на аукционе за сессию: 40з", 1, true) ~= nil, "tooltip spent: " .. tostring(t))
UI.ShowWindow()
check((UI.window.fullText or ""):find("Потрачено на аукционе за сессию: 40з", 1, true) ~= nil, "main window spent")

AuctionFrame:Hide()
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
VP.Refresh()
check(VP.decision.click == "sell", "vendor sell decision")
check(UI.mPanel == nil and VibeAIToolsMerchantPanel == nil, "no vendor side panel")
check(tipText():find("Кольцо с тигровым глазом x4", 1, true) ~= nil, "tooltip sell list")
check(firstLine() == "Главное: Открой аукцион. Я куплю Камень теней x36 (аукцион)" and plain(VP.Tooltip.Build(VP.decision, VP.plan)[2]):find("Можно заодно: я продам торговцу", 1, true) == 1, "first tooltip line shows sell action")
check(btn.actionAvailable == true, "button highlighted at vendor")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
