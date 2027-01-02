dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and (s:gsub("Я ", "я ")):find((sub:gsub("Я ", "я ")), 1, true) ~= nil end
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 150 } }
MOCK.bags = { [0] = { { id = 25439, count = 3 } } }
MOCK.prices = { [25439] = 40 }
for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame", "TradeSkillFrame", "ClassTrainerFrame" }) do
  _G[name] = MOCK.newRegion("frame", name)
  _G[name]:Hide()
end
MOCK.load()
local VP = VibeProf
local UI = VP.UI
VP.db.sellAH = false
local prof = VP.professions.jc
VP.db.recipes = { jc = {} }
for spell in pairs(prof.recipes) do VP.db.recipes.jc[spell] = true end

local function refresh()
  VP.Refresh()
  return UI.Instruction(VP.decision, VP.plan), VP.plan.tasks
end
local function tooltip()
  local out = {}
  for i, l in ipairs(VP.Tooltip.BuildStable(VP.decision, VP.plan)) do out[i] = plain(l) end
  return out, table.concat(out, "\n")
end
local function find(list, kind)
  for _, t in ipairs(list) do if t.kind == kind then return t end end
end

-- Training is required; selling to a vendor is optional.
local text, tasks = refresh()
print("train + vendor: " .. text:gsub("\n", " | "))
local train = find(tasks.required, "train")
local vendor = find(tasks.optional, "vendor")
check(train and train.place == "trainer" and train.priority == "required", "training is a required trainer task")
check(vendor and vendor.place == "vendor" and vendor.priority == "optional", "vendor sale is optional")
check(has(text, "Главное: Открой окно учителя. Я выучу Умелец (тренер ювелиров, Даларан, Тимоти Джонс)"), "main training action: " .. text)
check(has(text, "\nМожно заодно: я продам торговцу Кольцо с тигровым глазом x3"), "optional vendor action: " .. text)
check(not has(text, "на выбор"), "single required task is not a choice")
check(has(table.concat(VP.decision.nextActions, " | "), "Я куплю Мифриловый слиток x80 (аукцион)"),
  "next actions continue after training")
check(has(table.concat(VP.decision.nextActions, " | "), "я изготовлю Мифриловая филигрань"), "next actions include crafting")
local lines, whole = tooltip()
local separate = false
for _, l in ipairs(lines) do if l:find("^Можно заодно: ") then separate = true end end
check(separate and has(lines[1], "Я выучу"), "tooltip separates main and optional tasks: " .. whole)
check(has(plain(VP.Tooltip.Build(VP.decision, VP.plan)[2]), "Можно заодно:"), "simple tooltip separates optional tasks")

UI.Perform(VP.decision)
check(#MOCK.sold == 0 and has(UI.hint.text:GetText(), "Я выучу"), "click without an open place shows the message")
ClassTrainerFrame:Show()
MOCK.trainer = { { name = "Ювелирное дело", rank = "Умелец", category = "available" } }
refresh()
check(VP.decision.click == "learn", "open trainer learns required rank: " .. tostring(VP.decision.click))
ClassTrainerFrame:Hide()
MerchantFrame:Show()
refresh()
check(VP.decision.click == "sell", "open vendor performs optional sale: " .. tostring(VP.decision.click))
MOCK.sold = {}
UI.Perform(VP.decision)
check(#MOCK.sold > 0, "left click at vendor sells")
MerchantFrame:Hide()

-- Mail and auction purchases are independent required tasks.
MOCK.skills[1].max = 225
MOCK.skills[1].rank = 150
MOCK.bags = { [0] = {} }
VP.db.mail = { [3860] = 1 }
VP.db.mailScannedAt = time()
text, tasks = refresh()
print("mail + auction: " .. text:gsub("\n", " | "))
check(find(tasks.required, "buy") and find(tasks.required, "mail"), "buying and collecting mail are both required")
check(tasks.choice, "independent tasks are choices")
check(has(text, "Главное (на выбор): Открой аукцион. Я куплю Мифриловый слиток x79 (аукцион) или Открой почтовый ящик. Я заберу Мифриловый слиток x1 (почта)"),
  "choice between auction and mail: " .. text)
local nextText = table.concat(VP.decision.nextActions, " | ")
check(has(nextText, "я изготовлю Мифриловая филигрань") and not has(nextText, "забери Мифриловый слиток"),
  "next actions list dependent crafting without repeating choices: " .. nextText)

AuctionFrame:Show()
text = refresh()
check(VP.decision.click == "search" or VP.decision.click == "buy", "auction performs required purchase: " .. tostring(VP.decision.click))
AuctionFrame:Hide()

MOCK.mail = { { items = { { id = 3860, count = 1 } } } }
MailFrame:Show()
MOCK.fire("MAIL_SHOW")
VP.Mail.ScanInbox()
refresh()
check(VP.decision.click == "mail", "mailbox collects required materials: " .. tostring(VP.decision.click))
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

-- Nothing optional.
MOCK.mail = {}
VP.db.mail = {}
VP.db.mailBuys = {}
MOCK.bags = { [0] = {} }
local p = VP.Planner.Build("jc")
local slot = 0
for id, c in pairs(p.current.gross) do
  slot = slot + 1
  MOCK.bags[0][slot] = { id = id, count = c }
end
text, tasks = refresh()
print("nothing optional: " .. text:gsub("\n", " | "))
check(#tasks.required == 1 and tasks.required[1].kind == "craft", "only crafting is required: " .. text)
check(#tasks.optional == 0, "no optional tasks")
check(text == "Главное: Открой ювелирное дело. Я изготовлю Мифриловая филигрань x45 (ювелирное дело)", "exact crafting message: " .. text)
check(not has(text, "Можно заодно"), "no empty optional section")
lines, whole = tooltip()
check(not has(whole, "Можно заодно"), "tooltip has no optional section")
check(#VP.decision.nextActions > 0, "future steps remain available")

-- Money-only mail is optional.
MOCK.mail = { { items = {}, money = 50000 } }
MailFrame:Show()
MOCK.fire("MAIL_SHOW")
VP.Mail.ScanInbox()
refresh()
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
text, tasks = refresh()
check(find(tasks.optional, "moneymail") ~= nil, "money-only mail is optional: " .. text)
check(#tasks.required == 1 and tasks.required[1].kind == "craft", "money-only mail does not block progress")
check(has(text, "Можно заодно: на почте я заберу деньги: 5з"), "money mail hint: " .. text)

-- At most three optional actions, nearest or most useful first.
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 25439, count = 1 }
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 20961, count = 1 }
MOCK.prices[20961] = 800
VP.db.bank = { updatedAt = time(), items = { [20960] = 1 } }
VP.db.sellAH = true
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Цитриновое кольцо быстрого исцеления"] = 800000 } }
text, tasks = refresh()
local optionalLine = text:match("Можно заодно: ([^\n]+)")
check(#tasks.optional >= 3, "several optional tasks exist")
if optionalLine then
  local _, separators = optionalLine:gsub(";", "")
  check(separators <= 2, "at most three optional actions: " .. text)
else
  check(false, "optional actions shown: " .. text)
end
local previous = math.huge
for _, t in ipairs(tasks.optional) do
  check(t.score <= previous, "optional tasks sorted by usefulness")
  previous = t.score
end

-- Preserve full-bag and busy messages.
local full = VP.Sell.FullBagsText(VP.plan, true)
local fd = { click = "window", space = true, label = full, instruction = full }
check(UI.Instruction(fd, VP.plan):sub(1, #full) == full, "full bags text unchanged")
local busy = VP.UI.BusyStatus
UI.BusyStatus = function() return "Забираю почту: 1/2" end
check(UI.Instruction(VP.decision, VP.plan) == "Забираю почту: 1/2", "busy status unchanged")
UI.BusyStatus = busy

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end

