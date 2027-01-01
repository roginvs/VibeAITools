dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local M = VP.Mail
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Show()
GetInboxNumItems = function() return #MOCK.mail, #MOCK.mail end
TakeInboxMoney = function(i) MOCK.mail[i].money = 0 end

local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function matches(sub)
  local n, found = 0, nil
  for _, m in ipairs(MOCK.chat) do
    local p = plain(m)
    if p:find(sub, 1, true) then n = n + 1; found = p end
  end
  return n, found
end
local function run()
  local guard = 0
  while M.OpenAllRunning() and guard < 40 do
    guard = guard + 1
    VibeAIToolsMailOpenAll._scripts.OnUpdate(VibeAIToolsMailOpenAll, 0.5)
  end
end

MOCK.mail = {
  { items = { { id = 3860, count = 10 }, { id = 3860, count = 5 } }, subject = "Аукцион выигран: Мифриловый слиток" },
  { items = {}, money = 123400, sender = "Друг", subject = "Деньги" },
  { items = { { id = 2840, count = 1 } }, cod = 100, sender = "Друг", subject = "Медь" },
  { items = {}, sender = "Друг", subject = "Пустое письмо" },
}
MOCK.chat = {}
M.ToggleOpenAll()
run()
check(not M.OpenAllRunning(), "collection finishes")
check(matches("письмо 1/2 - 12з 34с") == 1, "money mail printed")
check(matches("письмо 2/2 - Аукцион: Мифриловый слиток x15") == 1, "multiple attachments combined into one mail line")
check(matches("пропущено (COD)") == 1, "COD skip printed once")
check(matches("Пустое письмо") == 0, "empty text mail not reported")
local n, summary = matches("Итого получено с почты:")
check(n == 1 and summary:find("Мифриловый слиток x15", 1, true) and summary:find("12з 34с", 1, true),
  "summary contains items and money: " .. tostring(summary))

-- Stopping after a partial collection reports only confirmed items.
MOCK.mail = {
  { items = { { id = 3860, count = 2 }, { id = 2840, count = 3 } }, sender = "Друг", subject = "Подарок" },
}
MOCK.chat = {}
M.ToggleOpenAll()
M.OpenAllStep() -- confirm first attachment and take the next
MOCK.deferMail = true
-- The second attachment was already taken immediately; stop before the next confirmation.
M.StopOpenAll("cancel")
n, summary = matches("Итого получено с почты:")
check(n == 1, "interrupted collection prints a summary")
check(summary and summary:find("Медный слиток x3", 1, true) and summary:find("Мифриловый слиток x2", 1, true),
  "interrupted summary includes confirmed attachments: " .. tostring(summary))
MOCK.deferMail = false

-- An unconfirmed attachment must not be reported as received.
MOCK.mail = { { items = { { id = 3860, count = 4 } } } }
MOCK.deferMail = true
MOCK.chat = {}
M.ToggleOpenAll()
M.StopOpenAll("cancel")
check(matches("письмо 1/") == 0, "unconfirmed mail is not reported")
check(matches("Мифриловый слиток") == 0, "unconfirmed item is not included")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then
  for _, m in ipairs(MOCK.chat) do print(plain(m)) end
  os.exit(1)
end
