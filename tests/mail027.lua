dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local wall = 1798600000
function time() return wall end
local clock = 1000
function GetTime() return clock end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 4 } } }
MOCK.money = 78000000
MOCK.load()
local VP = VibeProf
local UI, M = VP.UI, VP.Mail
local btn = UI.button
local function left() btn._scripts.PostClick(btn, "LeftButton") end

AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MOCK.auctions = { { id = 1210, name = "Камень теней", count = 32, buyout = 640000 } }
VP.Refresh()
left()
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
left()
check(#MOCK.bids == 1, "purchase placed")
MOCK.money = MOCK.money - 640000
MOCK.fire("PLAYER_MONEY")
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги за Камень теней.")
VP.Refresh()
check(M.TransitPending()[1210] == 32, "confirmed purchase is in transit: " .. tostring(M.TransitPending()[1210]))

-- Immediate mailbox visit before the mail arrives.
AuctionFrame:Hide()
MailFrame = MOCK.newRegion("frame", "MailFrame")
MOCK.mail = {}
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check(M.TransitPending()[1210] == 32, "early mailbox visit keeps in-transit purchase")
check((VP.plan.owned[1210] or 0) >= 36, "owned includes in transit: " .. tostring(VP.plan.owned[1210]))
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

AuctionFrame:Show()
VP.Refresh()
check(VP.decision.click ~= "search" and VP.decision.click ~= "buy", "no rebuy while in transit: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
check(VP.decision.click == "window" and has(VP.decision.label, "Открой почтовый ящик — я заберу покупки"), "AH sends player to mail while in transit: " .. tostring(VP.decision.label))
left()
VP.Refresh()
check(VP.decision.click == "window", "second click still sends player to mail: " .. tostring(VP.decision.click))
UI.ShowWindow()
local savedBuys = {}
for i, rec in ipairs(VP.InitDB().mailBuys) do savedBuys[i] = rec end
StaticPopupDialogs = StaticPopupDialogs or {}
function StaticPopup_Show() return {} end
UI.window.rebuy._scripts.OnClick(UI.window.rebuy)
check(VP.decision.click == "window", "rebuy waits for popup confirmation: " .. tostring(VP.decision.click))
StaticPopupDialogs["VIBEPROF_MISSING_MAIL"].OnAccept()
check(VP.decision.click == "search" or VP.decision.click == "buy", "explicit rebuy from window allows buying: " .. tostring(VP.decision.click))
VP.InitDB().mailBuys = savedBuys
VP.Refresh()
UI.window:Hide()

UI.RenderLauncherTooltip(true)
local tip = UI.launcherTooltip.fullText or ""
check(has(tip, "в пути 32"), "tooltip shows in transit: " .. tip)
check(has(tip, "ещё ~"), "tooltip shows remaining time: " .. tip)

-- Reload keeps records
MOCK.load()
VP = VibeProf
UI, M = VP.UI, VP.Mail
btn = UI.button
check(M.TransitPending()[1210] == 32, "in transit survives reload")

-- Mail arrives and matches
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Show()
MOCK.mail = { { items = { { id = 1210, count = 32 } }, subject = "Аукцион выигран: Камень теней" } }
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check((VP.db.mail[1210] or 0) == 32, "arrived mail counted in inbox")
check((M.TransitPending()[1210] or 0) == 0, "matched record leaves transit")

-- Taking the mail clears matched record
MOCK.mail[1].items[1] = false
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 1210, count = 32 }
MOCK.fire("MAIL_INBOX_UPDATE")
MOCK.fire("BAG_UPDATE", 0)
VP.Refresh()
local leftRecords = 0
for _, r in ipairs(VP.db.mailBuys or {}) do leftRecords = leftRecords + 1 end
check(leftRecords == 0, "matched record clears after inbox no longer has it: " .. leftRecords)

-- Expiry of unmatched
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
M.AddRecord(1210, 16, "expire-test")
check(M.TransitPending()[1210] == 16, "unmatched record stored")
wall = wall + 2 * 3600 + 1
check((M.TransitPending()[1210] or 0) == 0, "unmatched record expires after 2 hours")

-- Stuck matched record clears when inbox no longer has it, even if bags did not gain
M.AddRecord(1210, 5, "stuck")
MailFrame:Show()
MOCK.mail = { { items = { { id = 1210, count = 5 } } } }
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check((M.TransitPending()[1210] or 0) == 0, "record matched")
MOCK.mail = {}
MOCK.fire("MAIL_INBOX_UPDATE")
VP.Refresh()
local stuck = 0
for _, r in ipairs(VP.db.mailBuys or {}) do if r.id == 1210 then stuck = stuck + 1 end end
check(stuck == 0, "matched record clears when mail disappears: " .. stuck)

-- Dedupe
M.AddRecord(1210, 3, "same")
M.AddRecord(1210, 3, "same")
local dup = 0
for _, r in ipairs(VP.db.mailBuys) do if r.key == "same" then dup = dup + 1 end end
check(dup == 1, "duplicate purchase event ignored")

-- Cap
VP.db.mailBuys = {
  { id = 1210, count = 10, at = wall, state = "transit", key = "a" },
  { id = 1210, count = 10, at = wall - 3 * 3600, state = "transit", key = "b" },
}
-- old unmatched expires, cap uses bought within 2h
check((M.TransitPending()[1210] or 0) == 10, "transit capped to purchases in last 2h: " .. tostring(M.TransitPending()[1210]))

SlashCmdList.VIBEPROF("reset")
check(#(VP.db.mailBuys or {}) == 0, "reset clears purchase records")

-- Open all
MailFrame:Show()
MOCK.mail = {
  { items = { { id = 2589, count = 1 } }, money = 0 },
  { items = {}, money = 500 },
  { items = { { id = 1210, count = 2 } }, cod = 100 },
  { items = { { id = 1210, count = 1 } }, gm = true },
}
function GetInboxNumItems() return #MOCK.mail, MOCK.mailTotal or #MOCK.mail end
function TakeInboxMoney(i)
  MOCK.mail[i].money = 0
  MOCK.moneyTaken = (MOCK.moneyTaken or 0) + 1
  MOCK.fire("MAIL_INBOX_UPDATE")
end
MOCK.taken = {}
VP.Refresh()
check(VP.decision.click == "mail", "mailbox offers open all: " .. tostring(VP.decision.label))
left()
check(M.OpenAllRunning(), "open all starts")
local guard = 0
while M.OpenAllRunning() and guard < 30 do
  guard = guard + 1
  if VibeAIToolsMailOpenAll and VibeAIToolsMailOpenAll._scripts.OnUpdate then
    VibeAIToolsMailOpenAll._scripts.OnUpdate(VibeAIToolsMailOpenAll, 0.5)
  end
end
check(not M.OpenAllRunning(), "open all finishes")
check(#MOCK.taken == 1 and MOCK.taken[1].id == 2589, "open all takes non-plan attachment")
check((MOCK.moneyTaken or 0) == 1, "open all takes money")
check(MOCK.mail[3].items[1] ~= false, "COD skipped")
check(MOCK.mail[4].items[1] ~= false, "GM mail skipped")

-- Cancel
MOCK.mail = { { items = { { id = 2589, count = 1 } } }, { items = { { id = 2592, count = 1 } } } }
MOCK.deferMail = true
MOCK.taken = {}
VP.Refresh()
left()
check(M.OpenAllRunning(), "open all running before cancel")
M.openAll.done = 8
M.openAll.total = 25
local collection = M.openAll
left()
left()
check(M.OpenAllRunning() and M.openAll == collection, "repeated clicks do not cancel open all")
check(UI.hint and UI.hint.text._text == "Забираю почту: 8/25", "repeated click shows progress: " .. tostring(UI.hint and UI.hint.text._text))
check(btn.waiting == true, "launcher keeps waiting state while collecting mail")
VP.Refresh()
check(UI.Instruction(VP.decision, VP.plan) == "Забираю почту: 8/25", "tooltip shows mail progress")
UI.ShowWindow()
UI.SelectTab("general")
check(UI.window.mailStop and UI.window.mailStop:IsShown(), "window shows stop button during mail collection")
UI.window.mailStop._scripts.OnClick(UI.window.mailStop)
check(not M.OpenAllRunning(), "window stop button cancels open all")
check(not UI.window.mailStop:IsShown(), "stop button hides after stopping")

VP.Refresh()
left()
check(M.OpenAllRunning(), "can start collecting mail again")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
check(not M.OpenAllRunning(), "closing mailbox cancels open all")
MOCK.deferMail = false

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
