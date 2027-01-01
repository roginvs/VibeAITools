dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local M, UI = VP.Mail, VP.UI
MailFrame = MOCK.newRegion("frame", "MailFrame")
TakeInboxMoney = function(i) MOCK.mail[i].money = 0 end
local btn = UI.button

local function click()
  btn._scripts.PreClick(btn, "LeftButton")
  btn._scripts.PostClick(btn, "LeftButton")
end
local function run()
  local guard = 0
  while M.OpenAllRunning() and guard < 40 do
    guard = guard + 1
    if VibeAIToolsMailOpenAll and VibeAIToolsMailOpenAll._scripts.OnUpdate then
      VibeAIToolsMailOpenAll._scripts.OnUpdate(VibeAIToolsMailOpenAll, 0.5)
    else
      M.OpenAllStep()
    end
  end
end

-- Mailbox open, inbox already loaded: one click takes collectible mail.
MOCK.mail = {
  { items = { { id = 3860, count = 4 } }, subject = "Аукцион выигран: Мифриловый слиток" },
  { items = {}, money = 50000, sender = "Друг", subject = "Деньги" },
  { items = { { id = 2840, count = 1 } }, cod = 100, sender = "Друг", subject = "Наложенный" },
}
MailFrame:Show()
MOCK.fire("MAIL_SHOW")
MOCK.fire("MAIL_INBOX_UPDATE")
VP.Refresh()
check(VP.decision.click == "mail", "mailbox click is mail: " .. tostring(VP.decision.click))
check(not tostring(VP.decision.label):find("Нажми ЛКМ у почтового", 1, true), "label does not ask to click again: " .. tostring(VP.decision.label))
click()
run()
check(#MOCK.taken == 1 and MOCK.taken[1].id == 3860, "one click takes the item mail")
check(MOCK.mail[2].money == 0, "one click takes money mail")
check(MOCK.mail[3].items[1] and MOCK.mail[3].cod == 100, "COD mail is skipped")
local hint = UI.hint and UI.hint.text or ""
check(not tostring(hint):find("Нажми ЛКМ у почтового ящика", 1, true), "hint after click is not the old instruction: " .. tostring(hint))

-- Inbox arrives after the click.
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
MOCK.mail = {}
MOCK.taken = {}
MailFrame:Show()
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check(VP.decision.click == "mail", "before inbox load click is still mail: " .. tostring(VP.decision.click) .. " " .. tostring(VP.decision.label))
click()
check(M.autoTake == true, "click before inbox load waits for inbox")
check(#MOCK.taken == 0, "nothing taken before inbox arrives")
MOCK.mail = {
  { items = { { id = 3860, count = 2 } }, subject = "Аукцион выигран: Мифриловый слиток" },
}
MOCK.fire("MAIL_INBOX_UPDATE")
run()
check(#MOCK.taken == 1 and MOCK.taken[1].count == 2, "mail is taken automatically when inbox arrives: " .. tostring(#MOCK.taken))

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
