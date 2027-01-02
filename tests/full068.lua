dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function compact(s)
  return (plain(s):gsub("%s+", ""))
end
local function has(s, part) return compact(s):find(compact(part), 1, true) ~= nil end

for _, name in ipairs({ "AuctionFrame", "MerchantFrame", "MailFrame" }) do
  _G[name] = MOCK.newRegion("frame", name); _G[name]:Hide()
end
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame"); TradeSkillFrame:Show()
MOCK.skills = { { name = "Ювелирное дело", rank = 204, max = 225 } }
MOCK.bags = { [0] = { slots = 16 } }
local AH, VENDOR, BAR = 21764, 25439, 3860
MOCK.prices = { [AH] = 6420, [VENDOR] = 40, [BAR] = 100 }
MOCK.itemNames[AH] = "Рубиновая подвеска огня"
MOCK.load()
local VP = VibeProf
local UI, S = VP.UI, VP.Sell
VP.db.autoBags = false
VP.db.sellAH = true
VP.db.recipes.jc = {}
for _, spell in ipairs({ 25620, 25621, 25615, 25287, 32179 }) do VP.db.recipes.jc[spell] = true end
MOCK.trade = { { spell = 25620, name = "Чеканное кольцо из истинного серебра", colour = "optimal", avail = 2 } }

local prof = VP.professions.jc
local ahName = VP.Planner.ItemName(prof, AH)
local vendorName = VP.Planner.ItemName(prof, VENDOR)
local barName = VP.Planner.ItemName(prof, BAR)
local prices = { [ahName] = 40000 }
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = prices }

local free = 0
function GetContainerNumFreeSlots(bag) if bag == 0 then return free, 0 end return 0, 0 end
local hints = {}
local show = UI.ShowHint
UI.ShowHint = function(text, ...) hints[#hints + 1] = text; return show(text, ...) end

local function setup(items)
  free = 0
  VP.lastGameError = nil
  VP.Mail.bagsFull = nil
  MOCK.bags = { [0] = { slots = 16, { id = 6037, count = 1 }, { id = 20963, count = 1 }, { id = 90001, count = 1 } } }
  for _, it in ipairs(items) do table.insert(MOCK.bags[0], it) end
  local i = #MOCK.bags[0] + 1
  while i <= 16 do MOCK.bags[0][i] = { id = 90000 + i, count = 1 }; i = i + 1 end
  VP.Refresh()
end

local cases = {
  {
    name = "auction only", items = { { id = AH, count = 1 }, { id = AH, count = 1 } },
    expected = "Сумки полны: открой аукцион - я выставлю " .. ahName .. " (2 шт.)", sell = true,
  },
  {
    name = "vendor only", items = { { id = VENDOR, count = 1 }, { id = VENDOR, count = 1 } },
    expected = "Сумки полны: открой окно торговца - я продам " .. vendorName .. " x2", sell = true,
  },
  {
    name = "both", items = { { id = AH, count = 1 }, { id = VENDOR, count = 1 } },
    expected = "Сумки полны: я продам торговцу " .. vendorName .. " x1, я выставлю на аукционе " .. ahName .. " (1 шт.)", sell = true,
  },
  {
    name = "nothing profession-related", items = {},
    expected = "Сумки полны, вещей от профессии на продажу нет: освободи место сам (банк или ненужные вещи)", sell = false,
  },
}

for _, c in ipairs(cases) do
  setup(c.items)
  local actual = S.FullBagsText(VP.plan, true)
  check(actual == c.expected, c.name .. " helper: " .. actual)

  local craft = { click = "craft", label = "craft", todo = "craft" }
  local d = UI.SpaceDecision(craft, VP.plan)
  check(d.space and d.label == actual, c.name .. " hint decision: " .. tostring(d.label))
  check(has(UI.Instruction(d, VP.plan), actual), c.name .. " instruction: " .. tostring(UI.Instruction(d, VP.plan)))

  hints = {}
  UI.Perform(d)
  local clicked = false
  for _, h in ipairs(hints) do if has(h, actual) then clicked = true end end
  check(clicked, c.name .. " click message: " .. table.concat(hints, " | "))

  VP.Bags.full = true
  UI.RenderLauncherTooltip(true)
  local tip = UI.launcherTooltip and UI.launcherTooltip.fullText or ""
  if tip == "" and UI.launcherTooltip and UI.launcherTooltip.lines then tip = table.concat(UI.launcherTooltip.lines, " ") end
  check(has(tip, actual), c.name .. " tooltip: " .. plain(tip))
  VP.Bags.full = nil

  local originalLimit = VP.Space.CraftLimit
  VP.Space.CraftLimit = function() return 0 end
  local craftMsg = VP.Craft.DoCraft(VP.plan)
  VP.Space.CraftLimit = originalLimit
  check(craftMsg == actual, c.name .. " craft message: " .. tostring(craftMsg))

  MOCK.fire("UI_ERROR_MESSAGE", "Инвентарь полон.")
  if VP.lastGameError then
    local saved = VP.decision
    VP.decision = d
    UI.RenderLauncherTooltip(true)
    local t = UI.launcherTooltip.fullText or ""
    check(has(t, actual), c.name .. " game error tooltip")
    VP.decision = saved
  end

  if c.sell then
    check(not actual:find("банк", 1, true), c.name .. " never suggests bank: " .. actual)
  end

  MailFrame:Show(); MOCK.fire("MAIL_SHOW")
  MOCK.mail = { { items = { { id = 90050, count = 1 } }, sender = "Друг", subject = "Посылка" } }
  MOCK.chat = {}
  function TakeInboxItem() MOCK.fire("UI_ERROR_MESSAGE", "Инвентарь полон.") end
  VP.Mail.ToggleOpenAll()
  for _ = 1, 10 do
    if not VP.Mail.OpenAllRunning() then break end
    if VibeAIToolsMailOpenAll and VibeAIToolsMailOpenAll._scripts.OnUpdate then
      VibeAIToolsMailOpenAll._scripts.OnUpdate(VibeAIToolsMailOpenAll, 0.5)
    else
      VP.Mail.OpenAllStep()
    end
  end
  local mail = plain(table.concat(MOCK.chat, "\n"))
  check(has(mail, actual .. ". Затем вернись к почтовому ящику"), c.name .. " mail message: " .. mail)
  if VP.Mail.OpenAllRunning() then VP.Mail.StopOpenAll("cancel") end
  MailFrame:Hide(); MOCK.fire("MAIL_CLOSED")
  VP.Mail.bagsFull = nil
end

-- Partial surplus split from a needed stack is sellable too.
for _, where in ipairs({ "ah", "vendor" }) do
  MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
  prices[barName] = where == "ah" and 100000 or 100
  VP.db.bank = { items = { [BAR] = 165 }, updatedAt = time() }
  MOCK.bags = { [0] = { slots = 16, [1] = { id = BAR, count = 10 } } }
  VP.Refresh()
  local a, v = S.Surplus(VP.plan)
  local list = where == "ah" and a or v
  check(list[1] and list[1].id == BAR and list[1].partial, "partial surplus for " .. where)
  local text = S.FullBagsText(VP.plan, true)
    check(has(text, barName), "partial surplus named for " .. where .. ": " .. text)
  check(not text:find("банк", 1, true), "partial surplus does not suggest bank")
  if where == "ah" then check(has(text, "(" .. tostring(list[1] and list[1].sell) .. " шт.)"), "partial surplus counts only sellable amount") end
end

-- At the auction house, auctions come first when both destinations exist.
MOCK.skills = { { name = "Ювелирное дело", rank = 204, max = 225 } }
VP.db.bank = nil
setup(cases[3].items)
AuctionFrame:Show()
local atAH = S.FullBagsText(VP.plan, true)
check(atAH:find("Сумки полны: я выставлю на аукционе", 1, true) == 1, "auction first when standing at AH: " .. atAH)
AuctionFrame:Hide()

free = 2
local low = S.FullBagsText(VP.plan)
check(low:find("Мало места в сумках: ", 1, true) == 1, "low space prefix: " .. low)

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
