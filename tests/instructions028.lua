dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function plain(s)
  return (tostring(s or "")):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end
local function has(s, sub) return type(s) == "string" and (s:gsub("Я ", "я ")):find((sub:gsub("Я ", "я ")), 1, true) ~= nil end

local verbs = { "купи", "сделай", "выучи", "забери", "найди", "жди", "иди", "я куплю", "открой", "я изготовлю", "я выучу", "зажми", "нажми", "я заберу", "заберите",
  "используй", "подожди", "дождись", "проверь", "продай", "освободи", "закрой", "выйди",
  "возьми", "введи", "сдай", "раскрой", "собери", "сбрось", "подтверди", "я найду", "выполни",
  "отнеси", "вернись", "ищу", "забираю", "куплено", "покупка", "выставляю", "делаю", "хватит", "изучаю", "перейди", "выбери", "достигни", "изучаю" }
local function hasVerb(s)
  for _, v in ipairs(verbs) do
    if has(s, v) then return true end
    local lead = string.byte(v, 1)
    local second = string.byte(v, 2)
    local first = v:sub(1, 2)
    if lead == 208 and second >= 176 and second <= 191 then
      first = string.char(208, second - 32)
    elseif lead == 209 and second >= 128 and second <= 143 then
      first = string.char(208, second + 32)
    end
    if has(s, first .. v:sub(3)) then return true end
  end
  return false
end

local VP, UI
local function frame(name)
  local f = MOCK.newRegion("frame", name)
  f:Hide()
  return f
end

local function reset(skill, opts)
  opts = opts or {}
  MOCK.combat = false
  MOCK.instance = nil
  MOCK.skills = skill and { { name = "Ювелирное дело", rank = skill, max = opts.max or 150 } } or {}
  MOCK.bags = { [0] = {} }
  MOCK.bags[0].slots = 100
  for id, n in pairs(opts.bags or {}) do table.insert(MOCK.bags[0], { id = id, count = n }) end
  MOCK.money = opts.money or 78000000
  MOCK.mail = {}
  MOCK.trade = nil
  MOCK.known = {}
  MOCK.trainer = {}
  MOCK.auctions = {}
  MOCK.canQuery = true
  MOCK.bids = {}
  MOCK.queries = {}
  AuctionFrame = frame("AuctionFrame")
  MailFrame = frame("MailFrame")
  TradeSkillFrame = frame("TradeSkillFrame")
  ClassTrainerFrame = frame("ClassTrainerFrame")
  MerchantFrame = frame("MerchantFrame")
  AUCTIONATOR_PRICE_DATABASE = nil
VibeAIToolsDB = nil
  MOCK.load()
  VP = VibeProf
  UI = VP.UI
  local db = VP.InitDB()
  db.choices.jc = {}
  db.recipes.jc = {}
  db.recipesScanned = db.recipesScanned or {}
  db.recipesScanned.jc = opts.unscanned and false or true
  for _, spell in ipairs(opts.known or {}) do db.recipes.jc[spell] = true end
  if opts.bank then db.bank = { updatedAt = time(), items = opts.bank } end
  VP.Auction.ClearSession()
  VP.Mail.buyOverride = nil
  VP.Refresh()
end

local jade = { 25255, 25278, 36524 }
local jadeMats = { [1529] = 40, [20817] = 40, [3575] = 80, [3577] = 80, [20816] = 80 }

local function tip()
  UI.RenderLauncherTooltip(true)
  local lines = VP.Tooltip.Build(VP.decision, VP.plan)
  local all = {}
  for i, l in ipairs(lines) do all[i] = plain(l) end
  return all[1] or "", table.concat(all, "\n"), all
end

-- Exact reported state.
reset(120, { known = jade })
local plan = VP.plan
check(plan.current.option.id == "jade", "120 with known jade picks jade")
check(plan.part.spell == 36524, "120 crafts Heavy Jade Ring")
check((plan.buyTotal[20970] or 0) == 0, "does not buy agate design")
check(plan.current.parts[1].from == 120 and plan.current.parts[1].to == 136, "jade 120-136")
check(plan.current.parts[2].spell == 25613 and plan.current.parts[2].from == 136 and plan.current.parts[2].to == 150, "golden dragon 136-150")
local prof = plan.prof
local function reagents(spell, expected)
  local r = prof.recipes[spell].reagents
  check(#r == #expected, "reagent count " .. spell)
  for i, e in ipairs(expected) do
    check(r[i] and r[i][1] == e[1] and r[i][2] == e[2], "reagent " .. spell .. " #" .. i)
  end
end
reagents(36524, { {1529,1}, {20817,1}, {3575,2} })
reagents(25613, { {1529,1}, {3577,2}, {20816,2} })

-- Even when agate is cheaper, the known recipe wins.
reset(120, { known = jade })
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {
  ["Моховой агат"] = 1, ["Бронзовая оправа"] = 1, ["Бронзовый слиток"] = 1,
  ["Эскиз: подвеска Агатового Щита"] = 1, ["Нефрит"] = 100000,
  ["Железный слиток"] = 100000, ["Золотой слиток"] = 100000,
  ["Тонкая медная проволока"] = 100, ["Медный слиток"] = 100,
} }
VP.Refresh()
check(VP.plan.current.option.id == "jade", "known recipe beats cheaper missing design")

reset(135, { known = jade })
check(VP.plan.part.spell == 36524, "135 still jade")
reset(136, { known = jade })
check(VP.plan.current.option.id == "jade" and VP.plan.part.spell == 25613, "136 switches to golden dragon")
check(has(tip(), "я выучу Кольцо золотого дракона"), "136 tells to learn golden dragon: " .. tip())
check(has(tip(), "Тимоти Джонс"), "136 names trainer")
reset(136, { known = { 25613 } })
check(VP.plan.part.spell == 25613, "known golden dragon is chosen at 136")

reset(120, { known = { 36524 } })
check(has(select(2, tip()), "На навыке 125"), "preview Expert at 120")
reset(125, { known = jade })
check(VP.plan.rankNeeded == nil, "learning Expert is optional before 150")
check(has(select(2, tip()), "я выучу Умелец"), "remind Expert from 125")
reset(125, { known = jade, max = 225 })
check(VP.plan.rankReminder == nil or VP.plan.rankReminder.name ~= "Умелец", "no Expert reminder after learning")
reset(150, { known = jade })
check(VP.plan.rankNeeded and VP.plan.rankNeeded.name == "Умелец", "Expert required at 150")
local ranks = {}
for _, r in ipairs(VP.plan.prof.ranks) do ranks[r.name] = r.req .. "-" .. r.max end
check(ranks["Ученик"] == "0-75" and ranks["Подмастерье"] == "50-150" and ranks["Умелец"] == "125-225"
  and ranks["Искусник"] == "200-300" and ranks["Мастер"] == "275-375" and ranks["Великий мастер"] == "350-450",
  "3.3.5 rank thresholds")

reset(120, { known = jade, max = 150 })
reset(130, { known = jade })
ClassTrainerFrame:Show()
MOCK.trainer = { { name = "Ювелирное дело", rank = "Умелец", category = "available" } }
VP.Refresh()
check(VP.decision.click == "learn" and has(select(2, tip()), "я выучу Умелец"), "trainer can teach Expert early: " .. tip())

-- No known alternatives: buy design through the normal AH flow.
reset(120, {})
check(VP.plan.current.option.id == "agate", "no alternatives -> agate")
check(VP.plan.buyNow[20970] == 1, "known-missing design is on shopping list")
check((UI.NextBuy(VP.plan) or {}).id == 20970, "design is bought first")
local first, all = tip()
check(has(first, "я куплю эскиз: Подвеска Агатового Щита"), "buy design action: " .. first)
check(has(all, "Нил Аллен, Гавань Менетил"), "tooltip names cheaper vendor")
check(has(all, "Дальше:") and #VP.decision.nextActions > 0, "design has next actions")

AuctionFrame:Show()
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Эскиз: подвеска Агатового Щита"] = 10000 } }
MOCK.auctions = { { id = 20970, name = "Эскиз: подвеска Агатового Щита", count = 1, buyout = 12000 } }
VP.Refresh()
UI.Perform(VP.decision)
check(#MOCK.queries == 1 and MOCK.queries[1].name == "Эскиз: подвеска Агатового Щита", "searches design")
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
check(VP.decision.click == "buy", "design ready to buy")
UI.Perform(VP.decision)
check(#MOCK.bids == 1, "design purchased normally")

reset(120, {})
AuctionFrame:Show()
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Эскиз: подвеска Агатового Щита"] = 10000 } }
MOCK.auctions = { { id = 20970, name = "Эскиз: подвеска Агатового Щита", count = 1, buyout = 900000 } }
VP.Refresh()
UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
-- Since 0.6.6 the reference price is at least the current scan market, so a single
-- 90z lot with no cheaper lots sets the market itself and is within the cap.
check(VP.Auction.Reference(VP.plan.prof, 20970) == 900000, "single design lot sets scan market reference")
check(#MOCK.bids == 0 and VP.decision.click == "buy", "design within scan-based cap is offered for one click: " .. tostring(VP.decision.click))
check(has(tip(), "я куплю эскиз") and has(select(2, tip()), "Нил Аллен, Гавань Менетил"), "design tooltip still names cheaper vendor: " .. select(2, tip()))

-- Every state: tooltip first line and left-click hint are instructions.
local function ah(items, price)
  AuctionFrame:Show()
  if price then AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Нефрит"] = price } } end
  MOCK.auctions = items or {}
end
local function search()
  VP.Refresh()
  UI.Perform(VP.decision)
  MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
  VP.Refresh()
end
local onlyOther = { [20817] = 40, [3575] = 80, [3577] = 80, [20816] = 80 }
local function jadeAuction(price)
  return { { id = 1529, name = "Нефрит", count = 10, buyout = price * 10 } }
end

local states = {
  { "profession not learned", function() reset(nil) end, "я выучу Ювелирное дело" },
  { "profession not learned, trainer open", function() reset(nil); ClassTrainerFrame:Show(); MOCK.trainer={{name="Ювелирное дело",rank="Ученик",category="available"}} end, "я выучу" },
  { "wrong trainer", function() reset(nil); ClassTrainerFrame:Show() end, "Тимоти Джонс" },
  { "missing mats", function() reset(120,{known=jade}) end, "я куплю" },
  { "needs design", function() reset(120,{}) end, "я куплю эскиз" },
  { "design in bags", function() reset(120,{bags={[20970]=1}}) end, "Главное: я выучу Подвеска Агатового Щита по эскизу (сумки)" },
  { "design in bank", function() reset(120,{bank={[20970]=1}}) end, "банк" },
  { "design in mail", function() reset(120,{}); VP.db.mail[20970]=1 end, "я заберу" },
  { "design in transit", function() reset(120,{}); VP.Mail.AddRecord(20970,1,"design") end, "дождись доставки" },
  { "needs trainer recipe", function() reset(136,{known={36524}}) end, "я выучу Кольцо золотого дракона" },
  { "recipe state unknown", function() reset(1,{unscanned=true,bags={[2840]=20}}); VP.db.recipes.jc={} end, nil },
  { "recipe unknown, materials owned", function()
    reset(82,{unscanned=true,bags={[1210]=100,[20817]=100,[20816]=100}})
    local original=VP.Planner.KnowsRecipe
    VP.Planner.KnowsRecipe=function(p,spell) if spell==25287 then return nil end return original(p,spell) end
  end, "проверь" },
  { "rank cap", function() reset(150,{known={36524,25613},max=150}) end, "я выучу Умелец" },
  { "rank at trainer", function() reset(150,{max=150}); ClassTrainerFrame:Show(); MOCK.trainer={{name="Ювелирное дело",rank="Умелец",category="available"}} end, "Умелец" },
  { "bank materials", function() reset(120,{known=jade,bank=jadeMats}) end, "банк" },
  { "mail pending", function() reset(120,{known=jade}); VP.db.mail[1529]=40 end, "я заберу Нефрит x40 (почта)" },
  { "mailbox open", function() reset(120,{known=jade}); MailFrame:Show(); MOCK.mail={{items={{id=1529,count=40}}}}; MOCK.fire("MAIL_SHOW") end, "я заберу" },
  { "in transit", function() reset(120,{known=jade,bags=onlyOther}); VP.Mail.AddRecord(1529,40,"jade") end, "дождись доставки" },
  { "in transit at AH", function() reset(120,{known=jade,bags=onlyOther}); VP.Mail.AddRecord(1529,40,"jade"); ah() end, nil },
  { "AH search", function() reset(120,{known=jade,bags=onlyOther}); ah() end, "я куплю" },
  { "AH waiting", function() reset(120,{known=jade,bags=onlyOther}); ah(); VP.Refresh(); UI.Perform(VP.decision) end, "Ищу" },
  { "AH throttled", function() reset(120,{known=jade,bags=onlyOther}); ah(); MOCK.canQuery=false; VP.Refresh(); UI.Perform(VP.decision) end, "Ищу" },
  { "AH above cap", function() reset(120,{known=jade,bags=onlyOther}); ah(jadeAuction(10000),1000); search() end, nil, function()
      -- 0.6.6+: the scan itself defines the market when it is above the Auctionator price.
      check(VP.decision.click == "buy" and VP.Auction.Reference(VP.plan.prof, 1529) == 10000, "AH above Auctionator price: scan market sets reference, lot offered")
    end },
  { "AH no lots", function() reset(120,{known=jade,bags=onlyOther}); ah({},1000); search() end, "с ценой выкупа" },
  { "AH buy", function() reset(120,{known=jade,bags=onlyOther}); ah(jadeAuction(1000),1000); search() end, "я куплю" },
  { "AH confirmation", function() reset(120,{known=jade,bags=onlyOther}); ah(jadeAuction(1000)); search(); UI.Perform(VP.decision) end, nil, function()
      -- The click placed one bid; until the server confirms it the addon waits and does not buy again.
      check(#MOCK.bids == 1 and VP.Mail.HasPending(), "AH purchase: one bid placed, waiting for server confirmation")
      check(VP.decision.click == "wait", "AH purchase: waiting state, got " .. tostring(VP.decision.click))
    end },
  { "AH no money", function() reset(120,{known=jade,bags=onlyOther,money=1}); MOCK.money=0; ah(jadeAuction(1000),1000); search() end, "ещё" },
  { "purchase confirmation pending", function() reset(120,{known=jade,bags=onlyOther}); ah(jadeAuction(1000),1000); search(); UI.Perform(VP.decision) end, nil },
  { "open profession", function() reset(120,{known=jade,bags=jadeMats}) end, "Главное: Открой ювелирное дело. Я изготовлю Тяжелое нефритовое кольцо x17 (ювелирное дело)" },
  { "craft", function() reset(120,{known=jade,bags=jadeMats}); TradeSkillFrame:Show(); MOCK.trade={{spell=36524,colour="optimal",avail=16}} end, "я изготовлю" },
  { "hidden recipe", function() reset(120,{known=jade,bags=jadeMats}); TradeSkillFrame:Show(); MOCK.trade={} end, "фильтры" },
  { "bags full", function()
      reset(120,{known=jade,bags={ [1529]=40,[20817]=40,[3575]=80,[3577]=80,[20816]=80 }})
      TradeSkillFrame:Show(); MOCK.trade={{spell=36524,colour="optimal",avail=16}}
      VP.Space.CraftLimit=function() return 0 end
    end, "освободи место" },
  { "vendor", function() reset(120,{known=jade,bags={[30420]=2}}); MOCK.prices={[30420]=100}; MerchantFrame:Show() end, nil },
  { "step finished", function()
      reset(120,{known=jade,bags=jadeMats})
    end, nil, function()
      local p=VP.plan; p.part.crafts=0; p.extraCrafts={}; p.buyNow={}
      VP.decision=UI.Decide(p); VP.decision.nextActions=UI.NextActions(VP.decision,p)
    end },
  { "nothing to craft", function() reset(120,{known=jade,bags=jadeMats}) end, nil, function()
      local p=VP.plan; p.current=nil; p.part=nil; p.buyNow={}
      VP.decision=UI.Decide(p); VP.decision.nextActions=UI.NextActions(VP.decision,p)
    end },
  { "450 quest", function() reset(450,{max=450,bags={[36923]=1}}) end, "Недостающий камень" },
  { "450 no materials", function() reset(450,{max=450}) end, "Тимоти Джонсу" },
  { "450 tokens", function() reset(450,{max=450,bags={[41596]=2}}) end, "Тиффани Картье" },
  { "450 design owned", function() reset(450,{max=450,bags={[42306]=1}}) end, "я выучу Эскиз:" },
  { "450 dragon eye", function() reset(450,{max=450,known={56081},bags={[42225]=1}}) end, "Ясное око дракона" },
  { "combat", function() reset(120,{known=jade}); MOCK.combat=true end, "окончания боя" },
  { "instance", function() reset(120,{known=jade}); MOCK.instance="party" end, "Нажми ЛКМ по VibeAITools, чтобы обновить" },
}

for _, st in ipairs(states) do
  local ok, err = pcall(function()
    st[2]()
    if st[4] then VP.Refresh(); st[4]() else VP.Refresh() end
    local line, whole = tip()
    if VP.IsActive() then
      check(has(whole, "Дальше:"), st[1] .. ": next actions missing: " .. whole)
      check(has(whole, "Золото: " .. VP.MoneyFull(MOCK.money or 0)), st[1] .. ": current gold missing")
    end
    check(#line > 0 and hasVerb(line), st[1] .. ": tooltip lacks instruction: " .. line)
    check(not has(line, "Нужен рецепт") and not has(line, "показать подсказку"), st[1] .. ": bare status: " .. line)
    local instructionText = line
    if st[1] == "AH search" or st[1] == "AH no lots" or st[1] == "AH no money" then
      check(has(line, "Главное: "), st[1] .. ": main task shown first")
      instructionText = UI.Instruction(VP.decision, VP.plan)
    end
    if st[3] then check(has(instructionText, st[3]), st[1] .. ": expected '" .. st[3] .. "', got: " .. line) end

    if UI.hint then UI.hint:Hide(); UI.hint.text:SetText("") end
    if st[1] == "instance" then
      VP.WithClick(function() VP.Refresh(); UI.Perform(VP.decision) end)
    else
      UI.Perform(VP.decision)
    end
    local hint = UI.hint and plain(UI.hint.text:GetText()) or ""
    check(UI.hint and UI.hint:IsShown() and #hint > 0 and hasVerb(hint), st[1] .. ": click hint lacks instruction: " .. hint)
    if os.getenv("VP_PRINT") then print(st[1] .. " => " .. line .. " || " .. hint) end
  end)
  if not ok then check(false, st[1] .. ": error " .. tostring(err)) end
end

-- Synthetic decision kinds, including fallbacks.
reset(120,{known=jade,bags=jadeMats})
local kinds = {
  {click="window"}, {click="craft"}, {click="learn"}, {click="wait"}, {click="mail"},
  {click="sell"}, {click="search"}, {click="buy"}, {click="window",space=true},
  {click="estimate",buy={id=1529,count=2}},
}
for _, d in ipairs(kinds) do
  local line = UI.Instruction(d, VP.plan)
  check(type(line)=="string" and #line>0 and hasVerb(line), "decision kind " .. tostring(d.click) .. ": " .. tostring(line))
end

-- Money block is directly below the action in every context.
local contexts = {
  {"away",function() end},
  {"auction",function() AuctionFrame:Show() end},
  {"craft",function() TradeSkillFrame:Show(); MOCK.trade={{spell=36524,colour="optimal",avail=16}} end},
  {"trainer",function() ClassTrainerFrame:Show() end},
  {"mail",function() MailFrame:Show() end},
  {"vendor",function() MerchantFrame:Show() end},
}
for _, c in ipairs(contexts) do
  reset(120,{known=jade,money=77989500})
  local prices={}
  for id,name in pairs(VP.plan.prof.items) do prices[name]=10000 end
  AUCTIONATOR_PRICE_DATABASE={["WoW Circle 3.3.5a x1_Alliance"]=prices}
  VP.Spend.Add("purchases",12345)
  c[2]()
  VP.Refresh()
  local _,whole,lines=tip()
  local shown=UI.launcherTooltip.fullText or ""
  local rendered={}
  for line in (shown.."\n"):gmatch("(.-)\n") do rendered[#rendered+1]=plain(line) end
  local m=UI.launcherTooltip.sections.money
  check(rendered[m]=="Золото: 7798з 95с 0м", c[1]..": gold in money section: "..tostring(rendered[m]))
  check(has(rendered[m+1],"Потрачено на прокачку: 1з 23с 45м"),c[1]..": spent: "..tostring(rendered[m+1]))
  check(has(rendered[m+2],"Ещё нужно (оценка):"),c[1]..": estimate: "..tostring(rendered[m+2]))
  check(has(rendered[m+3],"Хватит:"),c[1]..": enough: "..tostring(rendered[m+3]))
  MOCK.money=100
  VP.Refresh()
  _,whole,lines=tip()
  local goldIndex
  for i, l in ipairs(lines) do if has(l, "Золото: ") then goldIndex = i; break end end
  check(goldIndex and lines[goldIndex]=="Золото: 0з 1с 0м",c[1]..": gold updates: "..tostring(goldIndex and lines[goldIndex]))
  check(goldIndex and has(lines[goldIndex+3],"Не хватит:"),c[1]..": not enough: "..tostring(goldIndex and lines[goldIndex+3]))
end


-- Complete design flow: AH purchase -> transit -> mailbox -> bags -> learn.
local function designSetup()
  reset(120,{})
  local btn=UI.button
  local attrs={}
  btn.SetAttribute=function(self,k,v) attrs[k]=v end
  btn.GetAttribute=function(self,k) return attrs[k] end
  MOCK.used={}
  UseContainerItem=function(bag,slot)
    local it=MOCK.bags[bag] and MOCK.bags[bag][slot]
    assert(it,"use empty slot")
    table.insert(MOCK.used,{bag=bag,slot=slot,id=it.id})
    MOCK.bags[bag][slot]=false
  end
  VP.Refresh()
  return btn,attrs
end

reset(120,{})
AuctionFrame:Show()
AUCTIONATOR_PRICE_DATABASE={["WoW Circle 3.3.5a x1_Alliance"]={["Эскиз: подвеска Агатового Щита"]=10000}}
MOCK.auctions={{id=20970,name="Эскиз: подвеска Агатового Щита",count=1,buyout=12000}}
VP.Refresh()
UI.Perform(VP.decision)
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
UI.Perform(VP.decision)
check(#MOCK.bids==1,"design flow: bid placed")
MOCK.fire("CHAT_MSG_SYSTEM","Вы выиграли торги по предмету Эскиз: подвеска Агатового Щита")
AuctionFrame:Hide()
VP.Refresh()
check(VP.Mail.TransitPending()[20970]==1,"design flow: purchase tracked in transit")
check(has(tip(),"дождись доставки; на почте я заберу Эскиз: подвеска Агатового Щита"),"design flow: transit instruction: "..tip())
check((VP.plan.buyNow[20970] or 0)==0,"design flow: no rebuy in transit")

MailFrame:Show()
MOCK.mail={{items={{id=20970,count=1}},subject="Аукцион выигран: Эскиз: подвеска Агатового Щита"}}
MOCK.fire("MAIL_SHOW")
VP.Refresh()
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")
VP.Refresh()
check((VP.plan.mail[20970] or 0)>=1,"design flow: arrived design tracked as mail")
check(tip()=="Главное: Открой почтовый ящик. Я заберу Эскиз: подвеска Агатового Щита x1 (почта)","design flow: collect instruction: "..tip())

MailFrame:Show()
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check(VP.decision.click=="mail","design flow: open mailbox collects design")
UI.button._scripts.PostClick(UI.button,"LeftButton")
for i=1,5 do MOCK.tick(2) end

local designBtn,attrs=UI.button,{}
VP.Refresh()
check((VP.plan.bags[20970] or 0)==1,"design flow: design moved to bags")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

-- Reuse the acquired inventory to test the secure launcher action.
designBtn.SetAttribute=function(self,k,v) attrs[k]=v end
designBtn.GetAttribute=function(self,k) return attrs[k] end
VP.Refresh()
check(VP.decision.click=="design","design flow: learn decision: "..tostring(VP.decision.label))
check(attrs.type1=="item" and attrs.item1=="0 1","design flow: secure item attributes: "..tostring(attrs.type1).." "..tostring(attrs.item1))
check(tip()=="Главное: я выучу Подвеска Агатового Щита по эскизу (сумки)","design flow: learn instruction: "..tip())

local secureUses=0
UseContainerItem=function(bag,slot)
 secureUses=secureUses+1
 MOCK.bags[bag][slot]=false
end
-- Simulate the secure template using the item, then PostClick.

if fails > 0 then os.exit(1) end
