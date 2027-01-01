dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

VibeAIToolsDB = { hidden = true }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
local db = VP.InitDB()
check(db.hidden == false, "previously hidden launcher is restored once")
UI.Init()
UI.ShowWindow()
local f = UI.window

local printed = {}
local origPrint = VP.Print
VP.Print = function(msg) printed[#printed + 1] = msg end
local function click(b) b:GetScript("OnClick")(b) end

function debugstack() return "Interface\\AddOns\\VibeProf\\UI.lua:42: in function 'test'" end
VP.Debug.Add("событие для проверки | особое")
VP.RecordError("тест", "тестовая ошибка")

click(f.optDebug)
local p = f.detail
check(p and p:IsShown(), "debug button opens panel inside main window")
check(f:IsShown() and not f.scroll:IsShown(), "debug panel replaces main content")
check(p.edit._kind == "EditBox", "debug text is in an edit box")
local text = p.edit:GetText() or ""
check(has(text, "тестовая ошибка"), "last error shown")
check(has(text, "UI.lua:42"), "error stack shown")
check(has(text, "событие для проверки"), "events shown")
check(has(text, "|| особое"), "pipe characters escaped")
check(#printed == 0, "debug does not print to chat: " .. tostring(#printed))

click(p.selectAll)
p.edit:SetText("изменено")
p.edit:GetScript("OnTextChanged")(p.edit)
check(p.edit:GetText() == text, "debug text is read-only")

VP.Debug.Add("новое событие")
VP.Refresh()
check(p.edit:GetText() == text and p:IsShown(), "refresh keeps selection snapshot")
click(p.refresh)
check(has(p.edit:GetText(), "новое событие"), "refresh button reloads log")

p.edit:SetHeight(1000)
p.scroll:SetHeight(300)
p.edit:GetScript("OnMouseWheel")(p.edit, -1)
check(p.offset == 42, "mouse wheel scrolls log: " .. tostring(p.offset))
UI.ScrollDetail(5000)
check(p.offset == 700, "scroll is bounded")

click(p.back)
check(not p:IsShown() and f.scroll:IsShown(), "back returns to main content")

click(f.optHelp)
check(p:IsShown() and has(p.edit:GetText(), "ПКМ по кнопке - открыть это окно"), "help opens inside window")
check(not has(p.edit:GetText(), "/vibeprof"), "help has no slash commands")
f:Hide()
f:GetScript("OnHide")(f)
check(not p:IsShown() and f.scroll:IsShown(), "closing window resets panel")

-- Over-cap auction item: one click raises the cap.
UI.ShowWindow()
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
db.capPercent = 200
VP.Auction.itemID = 1529
VP.Auction.results = nil
VP.Auction.scanInfo = { over = { needPercent = 320 } }
UI.RefreshOptions()
check(f.optRaise:IsShown() and has(f.optRaise:GetText(), "320%"), "raise cap button shown")
click(f.optRaise)
check(db.capPercent == 320, "raise cap button applies suggested cap: " .. tostring(db.capPercent))
AuctionFrame:Hide()

-- Remaining options cover the old commands.
local expected = { reset = false, cap = f.optEdit ~= nil, button = true, resetspent = false, help = f.optHelp ~= nil, debug = f.optDebug ~= nil }
local names = {}
-- Find option buttons through the global mock isn't necessary: check visible labels below.

MOCK.combat = true
UI.CloseDetail()
click(f.optDebug)
check(not p:IsShown(), "debug panel does not open in combat")
MOCK.combat = false

-- Fallbacks still work.
SlashCmdList.VIBEPROF("cap 250")
check(db.capPercent == 250, "fallback cap works")
printed = {}
SlashCmdList.VIBEPROF("debug")
check(p:IsShown() and p.kind == "debug" and #printed == 0, "fallback debug opens panel")
SlashCmdList.VIBEPROF("help")
check(p:IsShown() and p.kind == "help", "fallback help opens panel")
SlashCmdList.VIBEPROF("cap nonsense")
for _, m in ipairs(printed) do check(not has(m, "/vibeprof"), "no slash command in message: " .. tostring(m)) end

-- No user-facing string in the addon refers to slash commands.
local toc = io.open("VibeAITools.toc")
for line in toc:lines() do
  line = line:gsub("\r", "")
  if line ~= "" and not line:match("^#") then
    local file = io.open(line)
    local n = 0
    for l in file:lines() do
      n = n + 1
      local code = l:match("^%s*%-%-") and "" or l
      if code:find("/vibeprof", 1, true) and not code:match("^SLASH_VIBEPROF1%s*=") then
        check(false, line .. ":" .. n .. " mentions a slash command: " .. l)
      end
    end
    file:close()
  end
end
toc:close()
check(true, "source audit finished")

VP.Print = origPrint
print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
