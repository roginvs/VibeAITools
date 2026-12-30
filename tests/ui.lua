dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg) count = count + 1; if not cond then fails = fails + 1; print("FAIL " .. msg) end end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 25439, count = 4 } } }
MOCK.prices = { [25439] = 50 }
VibeProfDB = { capPercent = 130 }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
check(VP.db.capPercent == 200, "saved 130 migrated to 200")
VP.db.capPercent = 130
check(VP.InitDB().capPercent == 130, "migration only once")
VP.db.capPercent = 200
local saved = VibeProfDB
VibeProfDB = { capPercent = 160 }
check(VP.InitDB().capPercent == 160, "custom cap preserved")
VibeProfDB = saved
VP.InitDB()

local btn = UI.button
check(btn.label == nil and VibeProfLabel == nil, "no label above launcher")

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
check(firstLine() == "ЛКМ: показать подсказку - Иди к аукционеру: купить Камень теней x36", "first tooltip line without action: " .. firstLine())
UI.Perform(VP.decision)
check(UI.hint and plain(UI.hint.text:GetText()):find("Иди к аукционеру: купить Камень теней x36", 1, true) ~= nil, "left click shows where to go")

local anchor
GameTooltip.SetOwner = function(_, _, a) anchor = a end
UI.RenderLauncherTooltip(true)
check(anchor == "ANCHOR_LEFT", "tooltip left of button on right side")
bx = 100
btn._scripts.OnDragStop(btn)
UI.RenderLauncherTooltip(true)
check(anchor == "ANCHOR_RIGHT", "tooltip right of button after dragging left")
btn.justDragged = nil
bx = 1800

local tip = {}
GameTooltip.AddLine = function(_, t) tip[#tip + 1] = t end
local function tipText()
  tip = {}
  btn._scripts.OnEnter(btn)
  return table.concat(tip, "\n")
end

AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MOCK.auctions = {
  { id = 1210, name = "Камень теней", count = 20, buyout = 1200000 }, -- 6g
  { id = 1210, name = "Камень теней", count = 10, buyout = 500000 },  -- 5g cheapest
  { id = 1210, name = "Камень теней", count = 1, buyout = 0 },
}
VP.Refresh()
UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
check(UI.ahPanel == nil and VibeProfAHPanel == nil, "no AH side panel")
local above = tipText()
check(above:find("5з/шт", 1, true) ~= nil, "cheapest unit price shown")
check(above:find("1з выше потолка", 1, true) ~= nil, "excess over cap shown")
check(above:find("/vibeprof cap 250", 1, true) ~= nil, "suggested cap shown")
check(#MOCK.bids == 0, "nothing bought above cap")
check(tipText():find("потолка", 1, true) ~= nil, "tooltip shows cap info")

SlashCmdList.VIBEPROF("cap 250")
VP.Refresh()
check(VP.decision.click == "buy", "raising cap makes lot available")
check(btn.actionAvailable == true, "button highlighted when action available")
check(firstLine():find("ЛКМ: купить Камень теней x10", 1, true) == 1, "first tooltip line shows buy action: " .. firstLine())
local t = tipText()
check(t:find("Самый дешёвый лот: 10 шт.", 1, true) ~= nil, "tooltip current lot")
check(t:find("осталось 36", 1, true) ~= nil, "tooltip remaining")
check(t:find("Потолок (250%)", 1, true) ~= nil, "tooltip cap")
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "purchase works from launcher")
VP.Refresh()
t = tipText()
check(t:find("Потрачено на аукционе за сессию: 50з", 1, true) ~= nil, "tooltip spent")
UI.ShowWindow()
check((UI.window.fullText or ""):find("Потрачено на аукционе за сессию: 50з", 1, true) ~= nil, "main window spent")

AuctionFrame:Hide()
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
VP.Refresh()
check(VP.decision.click == "sell", "vendor sell decision")
check(UI.mPanel == nil and VibeProfMerchantPanel == nil, "no vendor side panel")
check(tipText():find("Кольцо с тигровым глазом x4", 1, true) ~= nil, "tooltip sell list")
check(firstLine():find("ЛКМ: продать", 1, true) == 1, "first tooltip line shows sell action")
check(btn.actionAvailable == true, "button highlighted at vendor")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
