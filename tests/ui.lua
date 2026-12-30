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
local lab = btn.label
check(lab.side == "RIGHT" and lab._points[1][1] == "BOTTOMRIGHT", "default label anchored on load to right")

local bx, by = 1800, 60
btn.GetCenter = function() return bx, by end
btn.GetWidth = function() return 32 end
btn.GetHeight = function() return 32 end
UIParent.GetWidth = function() return 1920 end
UIParent.GetHeight = function() return 1080 end

-- realistic-ish widths: cyrillic chars are 2 bytes
lab.measure.GetStringWidth = function(self)
  local n = 0
  for _ in (self._text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  return n * 6
end
local function lines()
  local t = {}
  for l in ((lab.text._text or "") .. "\n"):gmatch("(.-)\n") do t[#t + 1] = l end
  return t
end
local function validate(tag)
  local ls = lines()
  check(#ls <= 3, tag .. ": at most 3 lines")
  check((lab.layoutWidth or 999) <= 220, tag .. ": width <= 220")
  for _, l in ipairs(ls) do
    lab.measure:SetText(l)
    check(lab.measure:GetStringWidth() <= 208, tag .. ": line fits: " .. l)
  end
  print(tag .. " | " .. table.concat(ls, " / "))
end

VP.Refresh()
validate("outside AH")
local ls = lines()
check(ls[1] == "Иди к аукционеру" and ls[2] == "купить Камень теней ×36", "split into where and what")

bx = 100
btn._scripts.OnDragStop(btn)
check(lab.side == "LEFT" and lab._points[1][1] == "BOTTOMLEFT", "left half after drag")
btn.justDragged = nil
bx = 1910; by = 1070
UI.AnchorLabel()
check(lab.side == "RIGHT" and lab._points[1][1] == "TOPRIGHT", "top right: label below button")
check(lab._points[1][4] < 0, "near right edge: shifted left")
bx = 1800; by = 60

UI.SetLauncherText("Иди к тренеру ювелиров (Даларан, Тимоти Джонс): выучить Кольцо сумеречных призраков")
validate("trainer")
UI.SetLauncherText(string.rep("оченьдлинноеслово", 10))
validate("long word")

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
validate("above cap")
ls = lines()
check(ls[1]:find("5з/шт", 1, true) ~= nil, "cheapest unit price shown")
check(ls[2]:find("1з выше потолка", 1, true) ~= nil, "excess over cap shown")
check(ls[3] == "/vibeprof cap 250", "suggested cap shown: " .. tostring(ls[3]))
check(#MOCK.bids == 0, "nothing bought above cap")
check(tipText():find("потолка", 1, true) ~= nil, "tooltip shows cap info")

SlashCmdList.VIBEPROF("cap 250")
VP.Refresh()
check(VP.decision.click == "buy", "raising cap makes lot available")
validate("buy")
local t = tipText()
check(t:find("Текущий лот: 10 шт.", 1, true) ~= nil, "tooltip current lot")
check(t:find("ещё нужно 36", 1, true) ~= nil, "tooltip remaining")
check(t:find("Потолок цены (250%)", 1, true) ~= nil, "tooltip cap")
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "purchase works from launcher")
VP.Refresh()
t = tipText()
check(t:find("Потрачено на аукционе за сессию: 50з", 1, true) ~= nil, "tooltip spent")
UI.ShowWindow()
check((UI.window.body._text or ""):find("Потрачено на аукционе за сессию: 50з", 1, true) ~= nil, "main window spent")

AuctionFrame:Hide()
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
VP.Refresh()
check(VP.decision.click == "sell", "vendor sell decision")
check(UI.mPanel == nil and VibeProfMerchantPanel == nil, "no vendor side panel")
validate("vendor")
check(tipText():find("Кольцо с тигровым глазом ×4", 1, true) ~= nil, "tooltip sell list")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
