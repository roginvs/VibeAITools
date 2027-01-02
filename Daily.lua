-- VibeProf - jewelcrafting daily quests (Timothy Jones, Dalaran).
-- Reminds once a day, guides to take the daily, buy/get the gems, combine the dropped item, turn in.

local VP = _G.VibeProf
local DL = {}
VP.Daily = DL

DL.QuestOrder = { 12958, 12959, 12960, 12961, 12962, 12963 }
DL.PREREQ_ITEM = 36923 -- Кальцедоний
DL.PREREQ_WHERE = "Тимоти Джонс, Даларан, Торговая биржа магов, ювелирная лавка (40.6, 35.3)"

local function db() return VP.InitDB() end
local function today() return date and date("%Y-%m-%d") or "" end

local function count(plan, id)
  return (tonumber(plan and plan.bags and plan.bags[id]) or 0)
end

function DL.Enabled()
  return db().jcDailyOn ~= false
end

function DL.SetEnabled(v)
  db().jcDailyOn = v and true or false
end

function DL.QuestEnabled(qid)
  local t = db().jcDailyQuests
  return not (type(t) == "table" and t[qid] == false)
end

function DL.SetQuestEnabled(qid, v)
  local d = db()
  if type(d.jcDailyQuests) ~= "table" then d.jcDailyQuests = {} end
  d.jcDailyQuests[qid] = v and true or false
end

function DL.ShortName(qid)
  local q = VP.JCDaily and VP.JCDaily.quests and VP.JCDaily.quests[qid]
  if not q then return tostring(qid) end
  local s = q.name:gsub("^Заказ от торговой компании:%s*", "")
  return s
end

function DL.Tokens()
  local D = VP.JCDaily
  local n = tonumber((VP.Safe(GetItemCount, D.token, true))) or 0
  return n
end

local DAILY_PREFIX = "Заказ от торговой компании:"

local function normTitle(s)
  s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  return s
end

local function idFromLink(i)
  if type(GetQuestLink) ~= "function" then return nil end
  local link = VP.Safe(GetQuestLink, i)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("quest:(%d+)"))
end

local function idFromTitle(title)
  title = normTitle(title)
  if title == "" then return nil end
  local D = VP.JCDaily
  for _, qid in ipairs(DL.QuestOrder) do
    local q = D.quests[qid]
    if q and normTitle(q.name) == title then return qid end
  end
  if not title:find(DAILY_PREFIX, 1, true) then return nil end
  local tail = normTitle(title:sub(#DAILY_PREFIX + 1)):lower()
  for _, qid in ipairs(DL.QuestOrder) do
    local q = D.quests[qid]
    local short = q and normTitle(q.name:sub(#DAILY_PREFIX + 1)):lower()
    if short and short ~= "" and (tail == short or tail:find(short, 1, true)) then return qid end
  end
  return nil
end

local function scanQuestLog()
  if not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
  local n = tonumber((GetNumQuestLogEntries())) or 0
  for i = 1, n do
    local title, _, _, _, isHeader, _, isComplete = GetQuestLogTitle(i)
    if not isHeader then
      local questID = select(9, GetQuestLogTitle(i))
      questID = tonumber(questID)
      if not (questID and VP.JCDaily.quests[questID]) then
        questID = idFromLink(i)
      end
      if not (questID and VP.JCDaily.quests[questID]) then
        questID = idFromTitle(title)
      end
      if questID and VP.JCDaily.quests[questID] then
        return questID, isComplete == 1 or isComplete == true, i
      end
    end
  end
  return nil
end

-- Active daily in the quest log: quest id, isComplete.
-- 3.3.5: questID is the 9th return of GetQuestLogTitle; if it is missing, use GetQuestLink,
-- then the title («Заказ от торговой компании:» + the quest name).
-- Collapsed headers hide their quests, so expand them for the scan and restore them.
function DL.ActiveQuest()
  local qid, complete, index = scanQuestLog()
  if qid then return qid, complete, index end
  if type(ExpandQuestHeader) ~= "function" or type(CollapseQuestHeader) ~= "function" then return nil end
  local collapsed = {}
  local n = tonumber((GetNumQuestLogEntries())) or 0
  for i = 1, n do
    local title, _, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
    if isHeader and isCollapsed then collapsed[#collapsed + 1] = title end
  end
  if #collapsed == 0 then return nil end
  ExpandQuestHeader(0)
  qid, complete, index = scanQuestLog()
  for i = (tonumber((GetNumQuestLogEntries())) or 0), 1, -1 do
    local title, _, _, _, isHeader = GetQuestLogTitle(i)
    if isHeader then
      for _, name in ipairs(collapsed) do
        if name == title then CollapseQuestHeader(i); break end
      end
    end
  end
  return qid, complete, index
end

function DL.Eligible(plan)
  local D = VP.JCDaily
  local jc = VP.professions.jc
  local learned, skill = VP.Planner.GetSkill(jc)
  if not learned or (skill or 0) < D.skill then return false end
  if IsQuestFlaggedCompleted and not VP.Safe(IsQuestFlaggedCompleted, D.prereq) then return false, "prereq" end
  return true
end

-- How many of itemID the active daily or prereq quest still needs from AH.
function DL.Need(itemID)
  if not itemID or not DL.Enabled() then return 0 end
  local plan = VP.plan
  if not plan then return 0 end
  local qid, complete = DL.ActiveQuest()
  if qid then
    if not DL.QuestEnabled(qid) or complete then return 0 end
    local q = VP.JCDaily.quests[qid]
    if q and count(plan, q.product) == 0 then
      for _, g in ipairs(q.gems) do
        if g == itemID and count(plan, g) < 1 and (tonumber(plan.bank and plan.bank[g]) or 0) < 1 then
          return 1
        end
      end
    end
    return 0
  end
  local ok, why = DL.Eligible(plan)
  if not ok and why == "prereq" and itemID == DL.PREREQ_ITEM then
    if count(plan, itemID) < 1 and (tonumber(plan.bank and plan.bank[itemID]) or 0) < 1
        and (tonumber(plan.mail and plan.mail[itemID]) or 0) < 1 then
      return 1
    end
  end
  return 0
end

local function findSlot(id)
  local found
  VP.Inventory.EachSlot(function(bag, slot, iid, _, locked)
    if not found and iid == id and not (locked and locked ~= 0) then found = { bag = bag, slot = slot } end
  end)
  return found
end

local function questOpen()
  return QuestFrame and QuestFrame.IsShown and QuestFrame:IsShown() and true or false
end
DL.QuestOpen = questOpen

function DL.AtTimothy()
  local interacting = questOpen()
    or (GossipFrame and GossipFrame.IsShown and GossipFrame:IsShown())
    or (VP.Craft and VP.Craft.TrainerOpen and VP.Craft.TrainerOpen())
  if not interacting then return false end
  local name = VP.Safe(UnitName, "npc")
  return name == "Тимоти Джонс" or name == "Timothy Jones"
end

-- Can the daily step be done where the player is now?
function DL.DoableHere(dd, plan)
  if not dd or dd.dailySkipped then return false end
  if dd.click == "dailycombine" or dd.click == "dailyturnin" then return true end
  if (dd.click == "search" or dd.click == "buy") and VP.Auction.IsOpen() then return true end
  local place = VP.Planner.OpenPlace(plan)
  if dd.dailyPlace and dd.dailyPlace == place then return true end
  if DL.AtTimothy() then return true end
  return false
end

-- Returns a decision or nil.
function DL.Decide(plan)
  if not plan then return nil end
  if not DL.Enabled() then return nil end
  local D = VP.JCDaily
  local d = db()
  local qid, complete = DL.ActiveQuest()
  local tokens = DL.Tokens()
  local tok = D.tokenName .. ": " .. tokens

  if qid then
    local q = D.quests[qid]
    if not DL.QuestEnabled(qid) then
      local text = "Ежедневка «" .. q.name .. "»: пропущено по настройке"
      return { click = "window", daily = true, dailySkipped = true, activeDaily = true, label = text, todo = text .. "." }
    end

    local function have(id)
      local bags = count(plan, id)
      local bank = tonumber(plan.bank and plan.bank[id]) or 0
      local mail = tonumber(plan.mail and plan.mail[id]) or 0
      return bags, bank, mail
    end
    local function gemName(id)
      return VP.ProspectNames[id] or VP.Planner.ItemName(VP.professions.jc, id)
    end
    local dropBags, dropBank, dropMail = have(q.drop)
    local productBags = count(plan, q.product)
    local parts = {}
    local missingGems = {}
    for _, g in ipairs(q.gems) do
      local bags, bank, mail = have(g)
      local state
      if bags >= 1 then state = "есть"
      elseif mail >= 1 then state = "на почте"
      elseif bank >= 1 then state = "в банке"
      else
        state = "нет, купить на аукционе"
      end
      if bags < 1 then missingGems[#missingGems + 1] = g end
      parts[#parts + 1] = gemName(g) .. " x1 (" .. state .. ")"
    end
    local dropState
    if dropBags >= 1 then dropState = "есть"
    elseif dropMail >= 1 then dropState = "на почте"
    elseif dropBank >= 1 then dropState = "в банке"
    else dropState = "нет, не продаётся" end
    parts[#parts + 1] = q.dropName .. " x1 (" .. dropState .. ")"
    local reagents = "Реагенты: " .. table.concat(parts, ", ") .. ". "

    local function finish(dec)
      dec.daily = true
      dec.activeDaily = true
      dec.dailyAction = dec.label
      dec.dailyReagents = reagents:gsub("%. $", "")
      dec.label = reagents .. dec.label
      dec.todo = dec.label
      return dec
    end

    if complete or productBags > 0 then
      if questOpen() then
        return finish({ click = "dailyturnin", dailyTurnIn = true, label = "ЛКМ: сдать «" .. q.name .. "» у Тимоти Джонса (" .. tok .. ")" })
      end
      return finish({ click = "window", dailyTurnIn = true, label = "Иди к Тимоти Джонсу, Даларан, Торговая биржа магов, ювелирная лавка (40.6, 35.3): сдай «" .. q.name .. "» (" .. tok .. ")" })
    end

    if #missingGems > 0 then
      local g = missingGems[1]
      if VP.Auction.IsOpen() and VP.Auction.IsUnavailable then
        for _, cand in ipairs(missingGems) do
          if not VP.Auction.IsUnavailable(cand) then g = cand; break end
        end
      end
      local gname = gemName(g)
      local _, bank, mail = have(g)
      if mail >= 1 then
        return finish({ click = "window", dailyPlace = "mail", label = "Забери с почты " .. gname .. " x1 для ежедневки «" .. q.name .. "»" })
      end
      if bank >= 1 then
        return finish({ click = "window", dailyPlace = "bank", label = "Забери из банка " .. gname .. " x1 для ежедневки «" .. q.name .. "»" })
      end
      if VP.Auction.IsOpen() then
        local kind = VP.Auction.NextClickKind(g)
        if kind == "unavailable" then
          local u = VP.Auction.UnavailableInfo(g)
          local text = (u and u.status) or ("На аукционе нет предмета: " .. gname)
          return finish({ click = "unavailable", buy = { id = g, count = 1 }, unavailable = u, label = text })
        end
        local text = "я найду на аукционе " .. gname .. " x1 для ежедневки «" .. q.name .. "»"
        if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
          text = "я куплю " .. gname .. " x" .. VP.Auction.results[1].count .. " за " .. VP.Money(VP.Auction.results[1].buyout)
        end
        return finish({ click = kind == "buy" and "buy" or "search", buy = { id = g, count = 1 }, label = text })
      end
      return finish({ click = "window", plannedBuy = { id = g, count = 1 }, label = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. gname .. " x1 для ежедневки «" .. q.name .. "»" })
    end

    if dropBags < 1 then
      if dropMail >= 1 then
        return finish({ click = "window", dailyPlace = "mail", label = "Забери с почты " .. q.dropName .. " x1" })
      end
      if dropBank >= 1 then
        return finish({ click = "window", dailyPlace = "bank", label = "Забери из банка " .. q.dropName .. " x1" })
      end
      return finish({ click = "window", label = "Добудь «" .. q.dropName .. "» x1: " .. q.farm .. ". На аукционе её не купить." })
    end

    local st = findSlot(q.drop)
    if st then
      return finish({ click = "dailycombine", combine = { bag = st.bag, slot = st.slot, id = q.drop },
        label = "ЛКМ: используй «" .. q.dropName .. "» из сумок и сделай «" .. q.productName .. "»" })
    end
    return finish({ click = "window", label = "«" .. q.dropName .. "» в сумках занята. Подожди и нажми ЛКМ ещё раз." })
  end

  -- No active daily.
  if d.jcDailyDone == today() then return nil end
  local ok, why = DL.Eligible(plan)
  if not ok then
    if why == "prereq" then
      local g = DL.PREREQ_ITEM
      local gname = VP.Planner.ItemName(VP.professions.jc, g)
      if count(plan, g) >= 1 then
        local text = "«" .. D.prereqName .. "»: возьми и сдай у " .. DL.PREREQ_WHERE .. " (" .. gname .. " x1 в сумках)"
        return { click = "window", daily = true, dailyReminder = true, prereq = true, label = text, todo = text }
      end
      if (tonumber(plan.mail and plan.mail[g]) or 0) >= 1 then
        local text = "«" .. D.prereqName .. "»: забери " .. gname .. " x1 с почты и сдай у " .. DL.PREREQ_WHERE
        return { click = "window", daily = true, dailyReminder = true, prereq = true, label = text, todo = text }
      end
      if (tonumber(plan.bank and plan.bank[g]) or 0) >= 1 then
        local text = "«" .. D.prereqName .. "»: возьми у " .. DL.PREREQ_WHERE .. ", забери " .. gname .. " x1 из банка"
        return { click = "window", daily = true, dailyReminder = true, prereq = true, label = text, todo = text }
      end
      if VP.Auction.IsOpen() then
        local kind = VP.Auction.NextClickKind(g)
        if kind == "unavailable" then
          local u = VP.Auction.UnavailableInfo(g)
          local text = (u and u.status) or ("На аукционе нет предмета: " .. gname)
          return { click = "unavailable", buy = { id = g, count = 1 }, unavailable = u, daily = true, prereq = true, label = text, todo = text }
        end
        local text
        if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
          local lot = VP.Auction.results[1]
          text = "я куплю " .. gname .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
            .. " для «" .. D.prereqName .. "» (" .. DL.PREREQ_WHERE .. ")"
        else
          text = "я найду на аукционе " .. gname .. " x1 для «" .. D.prereqName .. "» (" .. DL.PREREQ_WHERE .. ")"
        end
        return { click = kind == "buy" and "buy" or "search", buy = { id = g, count = 1 }, daily = true, prereq = true, label = text, todo = text }
      end
      local text = "«" .. D.prereqName .. "»: возьми у " .. DL.PREREQ_WHERE .. ", купи " .. gname .. " x1 на аукционе"
      return { click = "window", daily = true, dailyReminder = true, prereq = true, plannedBuy = { id = g, count = 1 }, label = text, todo = text }
    end
    return nil
  end
  if questOpen() and not (VP.CookDaily and VP.CookDaily.IsCookingDialog()) then
    return { click = "dailyaccept", daily = true, label = "ЛКМ: взять ежедневку ювелира (" .. tok .. ")", todo = "Возьми ежедневку." }
  end
  local text = "Ежедневка ювелира на сегодня: иди к " .. D.where .. " и возьми её (" .. tok .. ")"
  return { click = "window", daily = true, dailyReminder = true, label = text, todo = text }
end

function DL.Perform(d)
  if d.cookDaily and VP.CookDaily then return VP.CookDaily.Perform(d) end
  if d.click == "dailyaccept" then
    if AcceptQuest then AcceptQuest() end
    return "Беру ежедневку ювелира."
  elseif d.click == "dailyturnin" then
    if GetQuestReward then
      if GetNumQuestChoices and (GetNumQuestChoices() or 0) > 0 then return "Выбери награду в окне задания." end
      GetQuestReward(1)
    elseif CompleteQuest then
      CompleteQuest()
    end
    db().jcDailyDone = today()
    return "Сдаю ежедневку ювелира."
  elseif d.click == "dailycombine" then
    return "Объединяю. Если ничего не произошло, нажми ЛКМ ещё раз."
  end
  return nil
end

function DL.Macro(d)
  local c = d and d.combine
  if not c then return nil end
  local link = VP.Safe(GetContainerItemLink, c.bag, c.slot)
  if VP.Inventory.ItemID(link) ~= c.id then return nil end
  return "/use " .. tostring(c.bag) .. " " .. tostring(c.slot)
end

-- Mark today's daily done when the quest turn-in message appears.
VP.On("QUEST_TURNED_IN", function(_, questID)
  questID = tonumber(questID)
  if questID and VP.JCDaily.quests[questID] then db().jcDailyDone = today() end
end)

-- VibeProf 0.12.12: repeatable "Починка ожерелья" (wowhead WotLK 13148).
-- Using Поврежденное ожерелье starts the quest; using it again consumes Кальцедоний x1.
do
local N = { quest = 13148, damaged = 43299, gem = 36923, product = 43298,
  name = "Починка ожерелья", damagedName = "Поврежденное ожерелье",
  gemName = "Кальцедоний", productName = "Прелестное ожерелье из кальцедония" }
VP.Necklace = N

function N.Enabled() return db().jcNecklaceOn ~= false end
function N.SetEnabled(v) db().jcNecklaceOn = v and true or false end
function N.Visible()
  local learned, skill = VP.Planner.GetSkill(VP.professions.jc)
  return learned and (skill or 0) >= VP.JCDaily.skill or false
end

local function isTitle(t)
  t = normTitle(t)
  return t == N.name or t == "Necklace Repair"
end

local function scan()
  if not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
  for i = 1, (tonumber((GetNumQuestLogEntries())) or 0) do
    local title, _, _, _, isHeader, _, isComplete = GetQuestLogTitle(i)
    if not isHeader then
      local id = tonumber((select(9, GetQuestLogTitle(i))))
      local link = idFromLink(i)
      if id == N.quest or link == N.quest
          or ((not id or id == 0) and not link and isTitle(title)) then
        return true, isComplete == 1 or isComplete == true
      end
    end
  end
  return nil
end

function N.ActiveQuest()
  local active, complete = scan()
  if active then return active, complete end
  if type(ExpandQuestHeader) ~= "function" or type(CollapseQuestHeader) ~= "function" then return nil end
  local collapsed, any = {}, false
  for i = 1, (tonumber((GetNumQuestLogEntries())) or 0) do
    local title, _, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
    if isHeader and isCollapsed then collapsed[title or ""] = true; any = true end
  end
  if not any then return nil end
  ExpandQuestHeader(0)
  active, complete = scan()
  for i = (tonumber((GetNumQuestLogEntries())) or 0), 1, -1 do
    local title, _, _, _, isHeader = GetQuestLogTitle(i)
    if isHeader and collapsed[title or ""] then CollapseQuestHeader(i) end
  end
  return active, complete
end

local function n(t, id) return tonumber(t and t[id]) or 0 end

local function otherGems(plan)
  if not DL.Enabled() then return 0 end
  local qid, complete = DL.ActiveQuest()
  if qid then
    local q = VP.JCDaily.quests[qid]
    if q and DL.QuestEnabled(qid) and not complete and n(plan.bags, q.product) == 0 then
      for _, g in ipairs(q.gems) do if g == N.gem then return 1 end end
    end
    return 0
  end
  local ok, why = DL.Eligible(plan)
  if not ok and why == "prereq" then return 1 end
  return 0
end

function N.Status(plan)
  plan = plan or VP.plan
  if not plan or not N.Enabled() or not N.Visible() then return nil end
  local bags = n(plan.bags, N.damaged)
  local products = n(plan.bags, N.product)
  local active, complete = N.ActiveQuest()
  local repairs = bags
  if active and not complete and products == 0 and bags == 0 then repairs = 1 end
  if repairs == 0 and not (products > 0 and active) and not (active and complete) then return nil end
  local M = VP.Mail
  local inbox = M and M.InboxCounts and M.InboxCounts() or plan.mail
  local transit = M and M.TransitPending and M.TransitPending() or plan.transit
  local pending = 0
  for _, p in ipairs(db().mailPending or {}) do
    if p.id == N.gem then pending = pending + (tonumber(p.count) or 0) end
  end
  local s = { active = active, complete = complete, damaged = bags, products = products, repairs = repairs,
    bags = n(plan.bags, N.gem), bank = n(plan.bank, N.gem), mail = n(inbox, N.gem),
    transit = n(transit, N.gem), pending = pending, other = 0 }
  if repairs > 0 then s.other = otherGems(plan) end
  s.owned = s.bags + s.bank + s.mail + s.transit + s.pending
  s.missing = repairs > 0 and math.max(0, repairs + s.other - s.owned) or 0
  return s
end

local baseNeed = DL.Need
function DL.Need(itemID)
  if itemID == N.gem and VP.plan then
    local s = N.Status(VP.plan)
    if s and s.repairs > 0 then return s.missing end
  end
  return baseNeed(itemID)
end

local function shown(f) return f and f.IsShown and f:IsShown() and true or false end

function N.Decide(plan)
  local s = N.Status(plan)
  if not s then return nil end
  local reagents = "Реагенты: " .. N.gemName .. " x" .. s.repairs .. " (в сумках " .. s.bags .. "), "
    .. N.damagedName .. " x" .. s.damaged
  local function finish(dec)
    dec.daily = true
    dec.necklace = true
    dec.activeDaily = true
    dec.dailyAction = dec.label
    dec.dailyReagents = reagents
    dec.todo = dec.label
    return dec
  end
  local prefix = "«" .. N.name .. "»: "
  if questOpen() and not s.active and shown(QuestFrameDetailPanel) and isTitle(VP.Safe(GetTitleText)) then
    return finish({ click = "dailyaccept", dialog = true, label = "ЛКМ: взять задание «" .. N.name .. "»" })
  end

  if s.active and (s.complete or s.products > 0) then
    local npc = VP.Safe(UnitName, "npc")
    local timothy = npc == "Тимоти Джонс" or npc == "Timothy Jones"
    if questOpen() and timothy then
      if shown(QuestFrameGreetingPanel) and GetNumActiveQuests and GetActiveTitle and SelectActiveQuest then
        for i = 1, (tonumber((GetNumActiveQuests())) or 0) do
          if isTitle(GetActiveTitle(i)) then
            return finish({ click = "dailyturnin", dailyTurnIn = true, selectQuest = i, dialog = true,
              label = "ЛКМ: выбрать «" .. N.name .. "» у Тимоти Джонса" })
          end
        end
      elseif (shown(QuestFrameRewardPanel) or shown(QuestFrameProgressPanel)) and isTitle(VP.Safe(GetTitleText)) then
        return finish({ click = "dailyturnin", dailyTurnIn = true, dialog = true,
          label = "ЛКМ: сдать «" .. N.name .. "» у Тимоти Джонса (" .. VP.JCDaily.tokenName .. " x1)" })
      elseif not QuestFrameRewardPanel and not QuestFrameProgressPanel and not QuestFrameGreetingPanel then
        local title = VP.Safe(GetTitleText)
        if not title or isTitle(title) then
          return finish({ click = "dailyturnin", dailyTurnIn = true, dialog = true,
            label = "ЛКМ: сдать «" .. N.name .. "» у Тимоти Джонса (" .. VP.JCDaily.tokenName .. " x1)" })
        end
      end
    end
    return finish({ click = "window", dailyTurnIn = true,
      label = "Иди к " .. DL.PREREQ_WHERE .. ": сдай «" .. N.name .. "», предмет " .. N.productName .. " x1" })
  end

  -- Keep one bag gem for an active daily only if that daily has no other source.
  local dailyFromBags = 0
  if s.other > 0 and s.owned - s.bags <= 0 then dailyFromBags = s.other end
  local usable = math.max(0, s.bags - dailyFromBags)

  if s.missing > 0 and VP.Auction.IsOpen() then
    local g = N.gem
    local kind = VP.Auction.NextClickKind(g)
    if kind ~= "unavailable" or usable == 0 or s.damaged == 0 then
      if kind == "unavailable" then
        local u = VP.Auction.UnavailableInfo(g)
        local text = (u and u.status) or ("На аукционе нет предмета: " .. N.gemName)
        return finish({ click = "unavailable", buy = { id = g, count = s.missing }, unavailable = u, label = text })
      end
      local text = "я найду на аукционе " .. N.gemName .. " x" .. s.missing .. " для задания «" .. N.name .. "»"
      if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
        text = "я куплю " .. N.gemName .. " x" .. VP.Auction.results[1].count .. " за "
          .. VP.Money(VP.Auction.results[1].buyout) .. " (нужно ещё " .. s.missing .. ") для задания «" .. N.name .. "»"
      end
      return finish({ click = kind == "buy" and "buy" or "search", buy = { id = g, count = s.missing }, label = text })
    end
  end

  if s.damaged > 0 and (not s.active or usable > 0) then
    local st = findSlot(N.damaged)
    if not st then
      return finish({ click = "window", label = prefix .. "«" .. N.damagedName .. "» в сумках занято. Подожди и нажми ЛКМ ещё раз." })
    end
    if not s.active then
      return finish({ click = "dailycombine", combine = { bag = st.bag, slot = st.slot, id = N.damaged },
        label = "ЛКМ: используй «" .. N.damagedName .. "» из сумок и возьми задание «" .. N.name .. "»" })
    end
    return finish({ click = "dailycombine", combine = { bag = st.bag, slot = st.slot, id = N.damaged },
      label = "ЛКМ: используй «" .. N.damagedName .. "» из сумок (" .. N.gemName .. " x1) и сделай «" .. N.productName
        .. "», затем сдай у " .. DL.PREREQ_WHERE })
  end

  if s.damaged == 0 then
    if s.missing > 0 then
      return finish({ click = "window", plannedBuy = { id = N.gem, count = s.missing },
        label = prefix .. "иди к аукционеру и открой аукцион. Я найду и куплю " .. N.gemName .. " x" .. s.missing })
    end
    return finish({ click = "window", label = prefix .. "возьми «" .. N.damagedName .. "» из банка или с почты в сумки" })
  end

  if s.missing > 0 then
    return finish({ click = "window", plannedBuy = { id = N.gem, count = s.missing },
      label = prefix .. "иди к аукционеру и открой аукцион. Я найду и куплю " .. N.gemName .. " x" .. s.missing })
  end
  if s.mail > 0 then
    return finish({ click = "window", dailyPlace = "mail", label = prefix .. "открой почтовый ящик: я заберу " .. N.gemName .. " x" .. s.mail })
  end
  if s.bank > 0 then
    return finish({ click = "window", dailyPlace = "bank", label = prefix .. "забери из банка " .. N.gemName .. " x" .. s.bank })
  end
  return finish({ click = "window", dailyPlace = "mail",
    label = prefix .. "дождись письма и открой почтовый ящик: я заберу " .. N.gemName .. " x" .. math.max(1, s.transit + s.pending) })
end

local baseDecide = DL.Decide
function DL.Decide(plan)
  local base = baseDecide(plan)
  if not plan then return base end
  local nd = N.Decide(plan)
  if not nd then return base end
  if base and base.activeDaily and not base.dailySkipped then
    if nd.dialog then
      nd.optionalDaily = base
      return nd
    end
    -- Prefer the necklace when it can be done now and the daily only gives directions.
    if base.click == "window" and not base.dailyTurnIn and nd.click ~= "window" then
      nd.optionalDaily = base
      return nd
    end
    base.optionalDaily = nd
    return base
  end
  return nd
end

local last = {}
local basePerform = DL.Perform
function DL.Perform(d)
  if d.cookDaily or not d.necklace then return basePerform(d) end
  if VP.IsActive and not VP.IsActive() then return nil end
  local fresh = N.Decide(VP.plan)
  if not fresh or fresh.click ~= d.click then
    return "Задание изменилось. Посмотри новую подсказку и нажми ЛКМ ещё раз."
  end
  local now = GetTime and GetTime() or 0
  if d.click == "dailyaccept" then
    if last.accept and now - last.accept < 1 then return "Жду принятия задания." end
    last.accept = now
    if AcceptQuest then AcceptQuest() end
    return "Беру задание «" .. N.name .. "»."
  elseif d.click == "dailyturnin" then
    if last.turnin and now - last.turnin < 1 then return "Жду окна задания." end
    last.turnin = now
    if fresh.selectQuest then
      SelectActiveQuest(fresh.selectQuest)
      return "Открываю задание «" .. N.name .. "»."
    end
    if shown(QuestFrameProgressPanel) and not shown(QuestFrameRewardPanel) then
      if CompleteQuest then CompleteQuest() end
      return "Продолжаю сдачу «" .. N.name .. "»."
    end
    if GetNumQuestChoices and (GetNumQuestChoices() or 0) > 0 then return "Выбери награду в окне задания." end
    if GetQuestReward then GetQuestReward(1)
    elseif CompleteQuest then CompleteQuest() end
    return "Сдаю «" .. N.name .. "»."
  elseif d.click == "dailycombine" then
    return "Использую «" .. N.damagedName .. "». Если появилось окно задания, нажми ЛКМ ещё раз; если идёт починка, дождись окончания."
  end
  return nil
end
-- 0.13.3: at jewelcrafting 450, idle AH visits offer discounted necklace repairs.
do
N.eye = 42225 -- Око дракона: one Dalaran Jewelcrafter's Token buys one
N.BUY_MAX = 5
local shop
local function state()
  local A = VP.Auction
  if not shop or shop.visit ~= A.visit then
    shop = { visit = A.visit, scans = {}, boughtN = 0, boughtG = 0, maxN = 0, maxG = 0 }
  end
  return shop
end
local function jc() return VP.professions.jc end
local function eligible()
  if not N.Enabled() or not VP.IsActive() or not VP.Auction.IsOpen() then return false end
  local learned, skill = VP.Planner.GetSkill(jc())
  return learned and (skill or 0) >= 450 or false
end
local function tokenValue()
  local p = tonumber(VP.Planner.Price(jc(), N.eye))
  if (not p or p <= 0) then p = tonumber(VP.Auction.ScanMarket(N.eye)) end
  if p and p > 0 then return p end
end
local function incoming(id)
  local M = VP.Mail
  local total = 0
  if M then
    total = n(M.InboxCounts(), id) + n(M.TransitPending(), id)
  end
  for _, p in ipairs(db().mailPending or {}) do
    if p.id == id then total = total + (tonumber(p.count) or 0) end
  end
  return total
end
local function ownedAll(plan, id)
  return n(plan.bags, id) + n(plan.bank, id) + incoming(id)
end
local function gold()
  return tonumber(VP.Safe(GetMoney)) or 0
end
local function nameOf(id) return id == N.damaged and N.damagedName or N.gemName end
local function make(click, text, extra)
  local d = extra or {}
  d.click, d.label, d.todo, d.instruction = click, text, text, text
  d.necklaceShop = true
  return d
end
local function mailText(count)
  return "Открой почтовый ящик — я заберу " .. N.damagedName .. " x" .. count .. " и "
    .. N.gemName .. ", затем используй «" .. N.damagedName .. "» из сумок и сдай «" .. N.name
    .. "». Куда идти: " .. DL.PREREQ_WHERE
end

local function capture(s)
  local A = VP.Auction
  local id = A.itemID
  if id ~= N.damaged and id ~= N.gem then return end
  if s.scanID ~= id then return end
  if A.waiting or A.queued then return end
  if A.resultsReady then
    A.CollectResults(jc(), math.max(1, s.remaining or N.BUY_MAX))
    if A.waiting or A.queued or A.resultsReady then return end
  end
  if A.IsUnavailable(id) then
    s.scans[id] = {}
  elseif A.results then
    local copy = {}
    for _, lot in ipairs(A.results) do copy[#copy + 1] = lot end
    s.scans[id] = copy
  end
end

local function sorted(list)
  local out = {}
  for _, l in ipairs(list or {}) do out[#out + 1] = l end
  table.sort(out, function(a, b)
    local ua, ub = a.buyout / a.count, b.buyout / b.count
    if ua ~= ub then return ua < ub end
    return a.count < b.count
  end)
  return out
end

local function minLot(list, limit)
  local best
  for _, l in ipairs(list or {}) do
    if l.count > 0 and l.count <= limit and l.buyout > 0 then
      local u = l.buyout / l.count
      if not best or u < best then best = u end
    end
  end
  return best
end

-- Price estimate and whether a live scan exists.
local function estimate(s, id, limit)
  if s.scans[id] then return minLot(s.scans[id], limit), true end
  local p = tonumber(VP.Planner.Price(jc(), id))
  if p and p > 0 then return p, false end
  return nil, false
end

local function spareGems(plan)
  return math.max(0, ownedAll(plan, N.gem) - otherGems(plan))
end

-- Validate one actual lot against the token value, the visit cap and gold.
function N.ShopLotOK(id, lot)
  if not lot or not eligible() then return false end
  local s = state()
  local plan = VP.plan
  local value = tokenValue()
  if not plan or not value then return false end
  local c, b = tonumber(lot.count) or 0, tonumber(lot.buyout) or 0
  if c <= 0 or b <= 0 then return false end
  local unit = b / c
  local spare = spareGems(plan)
  if id == N.damaged then
    local limit = N.BUY_MAX - s.boughtN
    if s.goal and s.boughtN > 0 then limit = math.min(limit, s.goal - s.boughtN) end
    if c > limit then return false end
    local haveAfter = s.boughtN + c
    local missing = math.max(0, haveAfter - spare)
    local gp, live = estimate(s, N.gem, math.max(1, missing))
    if gp and s.maxG > gp then gp = s.maxG end
    if missing > 0 and not gp then
      -- An actual purchase waits until the chalcedony price is known.
      return false
    end
    if b + math.ceil((gp or 0) * missing) > gold() then return false end
    return unit + (gp or 0) < value
  elseif id == N.gem then
    local missing = math.max(0, s.boughtN - spare)
    if c > missing then return false end
    local np = s.maxN
    if np <= 0 then return false end
    return b <= gold() and unit + np < value
  end
  return false
end

function N.ShopNeed(id)
  if not shop or shop.visit ~= VP.Auction.visit then return nil end
  local s = shop
  if not eligible() or s.finished then return nil end
  if s.control == id then return s.remaining end
  local A = VP.Auction
  if s.scanID == id and s.current == id and (A.waiting or A.queued or A.resultsReady) then
    return s.remaining
  end
  if A.safetyRequest and A.safetyRequest.itemID == id and s.confirmID == id then
    return s.remaining
  end
  if A.safetyApproval and A.safetyApproval.itemID == id and s.confirmID == id then
    return s.remaining
  end
end

function N.FilterShopLots(id, lots)
  local out = {}
  for _, lot in ipairs(lots or {}) do
    if N.ShopLotOK(id, lot) then out[#out + 1] = lot end
  end
  return out
end

function N.StopShop(reason)
  local s = state()
  s.stopReason = reason
  s.halt = true
end

function N.RecordShopBuy(id, lot)
  local s = state()
  if id == N.damaged then
    if s.boughtN == 0 then s.goal = s.planned or lot.count end
    s.boughtN = s.boughtN + lot.count
    s.maxN = math.max(s.maxN, lot.buyout / lot.count)
  elseif id == N.gem then
    s.boughtG = s.boughtG + lot.count
    s.maxG = math.max(s.maxG, lot.buyout / lot.count)
  end
  local list = s.scans[id] or {}
  for i, l in ipairs(list) do
    if l == lot or (l.page == lot.page and l.index == lot.index and l.count == lot.count and l.buyout == lot.buyout) then
      table.remove(list, i)
      break
    end
  end
  -- Remember the confirmed/pending purchase so a failure stops this visit's offers.
  local pending = db().mailPending or {}
  s.lastPending = pending[#pending]
end

function N.ShopFailed(p)
  if shop and p and shop.lastPending == p then
    shop.halt = true
    shop.stopReason = "Покупка не прошла"
    if p.id == N.damaged then
      shop.boughtN = math.max(0, shop.boughtN - (tonumber(p.count) or 0))
    elseif p.id == N.gem then
      shop.gemFailed = true
      shop.boughtG = math.max(0, shop.boughtG - (tonumber(p.count) or 0))
    end
  end
end

local function idle(d, plan)
  if not d then return false end
  if d.click ~= "window" then return false end
  if d.openJC or d.plannedBuy or d.buy or d.space or d.useDesign or d.illiquidVendor
      or d.mailItems or d.noGold or d.necklace or d.depositBlocked or d.verifyRecipe
      or d.designRecipe or d.activeDaily and not d.dailySkipped then
    return false
  end
  for _, o in ipairs({ d.optionalDaily or false, d.optionalCookDaily or false }) do
    if o and o.click and o.click ~= "window" then return false end
  end
  if d.done or d.dailyReminder or d.dailySkipped then return true end
  if plan.state == "done" and not (VP.Earn and VP.Earn.On()) then return true end
  -- After buying necklaces, earlier daily reminders may be replaced by our own guidance.
  return false
end

local function finishMessage(s, plan, original)
  if s.boughtN > 0 then
    local text = mailText(s.boughtN)
    local missing = math.max(0, s.boughtN - spareGems(plan))
    if missing > 0 then
      text = (s.stopReason and (s.stopReason .. ". ") or "")
        .. "«" .. N.name .. "»: не хватает " .. N.gemName .. " x" .. missing
        .. ". Забери купленное с почты позже; " .. N.gemName .. " купи у аукционера, только если ожерелье вместе с камнем дешевле предмета «Око дракона»"
    end
    return make("window", text)
  end
  return original
end

local function searchDecision(s, id, count)
  s.current, s.remaining = id, count
  local text = "я найду на аукционе " .. nameOf(id) .. " x" .. count .. " для задания «" .. N.name .. "»"
  return make("search", text, { buy = { id = id, count = count } })
end

local function nextAction(s, plan, d)
  local A = VP.Auction
  local value = tokenValue()
  if not value then
    s.finished = true
    return finishMessage(s, plan, d)
  end
  if A.waiting or A.queued or A.resultsReady then
    if s.scanID and A.itemID == s.scanID then
      s.current = s.scanID
      return make("wait", "Ищу " .. nameOf(s.scanID) .. " на аукционе")
    end
    return d
  end
  if A.safetyRequest then return d end
  if VP.Mail and VP.Mail.HasPending() then
    if s.boughtN > 0 then return make("wait", "Жду подтверждения покупки для задания «" .. N.name .. "»") end
    return d
  end
  if s.halt then
    -- Failed necklace purchase before anything was bought: end for this visit.
    if s.boughtN == 0 then
      s.finished = true
      return finishMessage(s, plan, d)
    end
  end

  local spare = spareGems(plan)

  local function buyDecision(id, count, lot)
    s.current, s.remaining = id, count
    if A.itemID ~= id or not A.results or #A.results == 0 then
      return searchDecision(s, id, count)
    end
    local gp = 0
    if id == N.damaged then gp = estimate(s, N.gem, N.BUY_MAX) or 0 else gp = s.maxN end
    local text = "я куплю " .. nameOf(id) .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
      .. " для задания «" .. N.name .. "». Пара с "
      .. (id == N.damaged and (N.gemName) or N.damagedName) .. " ~" .. VP.Money(lot.buyout / lot.count + gp)
      .. ", Око дракона: " .. VP.Money(value)
    return make("buy", text, { buy = { id = id, count = count } })
  end

  -- Stage 1 and 2: check both items before spending any gold.
  if s.boughtN == 0 then
    local np = estimate(s, N.damaged, N.BUY_MAX)
    local gp = estimate(s, N.gem, N.BUY_MAX)
    local gemCost = spare > 0 and (gp or 0) or gp
    if np and gemCost and np + gemCost >= value then return d end
    if np and np >= value then return d end
    if np and np + (spare > 0 and 0 or (gp or 0)) > gold() then return d end

    if not s.scans[N.damaged] then
      return searchDecision(s, N.damaged, N.BUY_MAX)
    end
    if #s.scans[N.damaged] == 0 then s.finished = true; return d end
  end

  local function necklacePlan()
    local lots = sorted(s.scans[N.damaged])
    local limit = N.BUY_MAX - s.boughtN
    if s.boughtN > 0 and s.goal then limit = math.min(limit, s.goal - s.boughtN) end
    local count, cost, first = 0, 0, nil
    local gp = estimate(s, N.gem, N.BUY_MAX)
    if gp and s.maxG > gp then gp = s.maxG end
    for _, l in ipairs(lots) do
      local c = l.count
      if c > 0 and count + c <= limit then
        local totalN = s.boughtN + count + c
        local missing = math.max(0, totalN - spare)
        local u = l.buyout / c
        if u + (gp or 0) < value and cost + l.buyout + math.ceil((gp or 0) * missing) <= gold() then
          -- With a live chalcedony scan, make sure suitable small lots exist.
          local covered = true
          if missing > 0 and s.scans[N.gem] then
            local got, paid = 0, 0
            for _, g in ipairs(sorted(s.scans[N.gem])) do
              if got + g.count <= missing and g.buyout / g.count + math.max(u, s.maxN) < value then
                got = got + g.count
                paid = paid + g.buyout
              end
            end
            -- Exact matching is preferred, but uncovered necklaces cannot exceed available gems.
            covered = got >= missing and cost + l.buyout + paid <= gold()
          end
          if covered then
            first = first or l
            count = count + c
            cost = cost + l.buyout
          end
        end
      end
    end
    return first, count
  end

  if s.boughtN == 0 then
    -- Estimate without filtering by chalcedony availability to decide whether to scan it.
    local possible = 0
    for _, l in ipairs(sorted(s.scans[N.damaged])) do
      if l.count > 0 and possible + l.count <= N.BUY_MAX and l.buyout / l.count < value and l.buyout <= gold() then
        possible = possible + l.count
      end
    end
    if possible == 0 then s.finished = true; return d end
    if not s.scans[N.gem] and (spare < possible) then
      local gp = estimate(s, N.gem, N.BUY_MAX)
      local np = estimate(s, N.damaged, N.BUY_MAX)
      if gp and np and gp + np >= value and spare == 0 then s.finished = true; return d end
      -- If some chalcedony is already owned, it may cover the first necklaces.
      -- Still check the live chalcedony price when more would be bought.
      return searchDecision(s, N.gem, math.max(1, possible - spare))
    end
  end

  if not s.halt and not s.necklacesDone then
    local first, count = necklacePlan()
    if first and count > 0 then
      if s.boughtN == 0 then s.planned = count end
      return buyDecision(N.damaged, count, first)
    end
    s.necklacesDone = true
  end

  if s.boughtN == 0 then
    s.finished = true
    return d
  end

  local missing = math.max(0, s.boughtN - spareGems(plan))
  if missing <= 0 then
    s.finished = true
    return finishMessage(s, plan, d)
  end
  if s.halt and s.gemFailed then
    s.finished = true
    return finishMessage(s, plan, d)
  end
  s.halt = false

  if not s.scans[N.gem] then
    return searchDecision(s, N.gem, missing)
  end
  local valid
  if A.itemID == N.gem and A.results then
    valid = sorted(N.FilterShopLots(N.gem, A.results))
  else
    valid = sorted(N.FilterShopLots(N.gem, s.scans[N.gem]))
  end
  if #valid == 0 then
    s.finished = true
    s.stopReason = "На аукционе нет подходящего лота: " .. N.gemName
    return finishMessage(s, plan, d)
  end
  return buyDecision(N.gem, missing, valid[1])
end

function N.ApplyShop(d, plan, underlying)
  if not plan or not d then return d end
  local A = VP.Auction

  -- Outside the AH: guide the player to collect purchased necklaces from the mailbox.
  if not A.IsOpen() then
    if shop then shop.control = nil end
    if not N.Enabled() or not VP.IsActive() then return d end
    local mails = incoming(N.damaged)
    if mails > 0 and n(plan.bags, N.damaged) == 0
        and not (VP.Mail and VP.Mail.IsOpen()) and idle(d, plan) then
      return make("window", mailText(mails))
    end
    return d
  end

  local s = state()
  s.control = nil
  if not eligible() then
    s.offered, s.scanID, s.current = nil, nil, nil
    return d
  end

  if s.scanID then capture(s) end

  local continuingPurchase = s.boughtN > 0
  local canUse = idle(d, plan)
  if canUse and underlying and underlying ~= d and not idle(underlying, plan) then
    -- A daily reminder must not hide other work that the auction house still has.
    canUse = false
  end

  -- Existing necklace guidance may tell the player to take a mailed necklace.
  if continuingPurchase and not canUse and d.necklace and d.click == "window"
      and n(plan.bags, N.damaged) == 0 and not d.dailyTurnIn then
    canUse = true
  end
  if continuingPurchase and not canUse and d.daily and d.activeDaily and d.necklace
      and (d.click == "search" or d.click == "buy" or d.click == "unavailable")
      and n(plan.bags, N.damaged) == 0 then
    canUse = true
  end

  -- Waiting for our own search or purchase.
  if not canUse and s.offered and d.click == "wait" and not d.waitPost and not d.waitSell
      and (s.scanID or continuingPurchase) then
    canUse = true
  end

  if not canUse then return d end

  if s.finished then
    if continuingPurchase then return finishMessage(s, plan, d) end
    return d
  end

  if not continuingPurchase then
    if not tokenValue() then return d end
    if ownedAll(plan, N.damaged) > 0 or n(plan.bags, N.product) > 0 or incoming(N.product) > 0 then return d end
    if N.ActiveQuest() then return d end
  end

  s.offered = true
  local out = nextAction(s, plan, d)
  if out and out.necklaceShop and (out.click == "search" or out.click == "buy") then
    s.control = out.buy.id
    s.current = out.buy.id
    s.remaining = out.buy.count
  elseif out and out.necklaceShop and out.click == "wait" and s.scanID then
    s.control = s.scanID
  end
  if out and out.necklaceShop then
    out.nextActions = {}
  end
  return out
end

function N.PerformShop(d)
  local A = VP.Auction
  if not eligible() or not d or not d.buy then
    VP.Refresh()
    return "Предложение больше не действует. Посмотри новую подсказку."
  end
  VP.Refresh()
  local fresh = VP.decision
  if not fresh or not fresh.necklaceShop or not fresh.buy or fresh.buy.id ~= d.buy.id or fresh.click ~= d.click then
    return "Предложение изменилось. Посмотри новую подсказку и нажми ЛКМ ещё раз."
  end
  local s = state()
  local id = fresh.buy.id
  s.control, s.current, s.remaining = id, id, fresh.buy.count
  s.confirmID = id
  if fresh.click == "search" then
    s.scanID = id
    capture(s)
    A.CheckTimeout()
    A.Search(jc(), id)
    VP.Refresh()
    if s.scans[id] and not A.waiting and not A.queued then
      return "Найдено: " .. nameOf(id) .. ". Посмотри новую подсказку."
    end
    return "Ищу " .. nameOf(id) .. " на аукционе"
  end
  s.scanID = id
  local ok = A.Buy(jc(), fresh.buy.count)
  VP.Refresh()
  if ok then return A.status or ("Куплено: " .. nameOf(id) .. ". Письмо придёт на почту") end
  return A.status or "Покупка не выполнена. Посмотри новую подсказку."
end

-- Reserve chalcedony for necklaces bought at the auction house and still in the mail.
function N.IncomingNecklaces()
  if not N.Enabled() then return 0 end
  return incoming(N.damaged)
end
end
end

-- VibeProf 0.12.5: Dalaran cooking dailies (Alliance), earning mode.
-- Data: Wowhead WotLK, Russian.
do
local CD = {}
VP.CookDaily = CD
CD.skill = 350
CD.npc = "Катерина Ли"
CD.where = "Катерина Ли, Даларан, кухня таверны Альянса (40.4, 65.8)"
CD.token = 43016
CD.tokenName = "Даларанская кулинарная награда"
CD.QuestOrder = { 13100, 13101, 13102, 13103, 13107 }
CD.items = {
  [43100] = "Странный гриб",
  [43101] = "Мясной рулет",
  [43099] = "Мясной рулет в странногрибном соусе",
  [43013] = "Охлажденное мясо",
  [34747] = "Северная похлебка",
  [43128] = "Кувшин с вином",
  [43149] = "Овощное рагу",
  [43147] = "Казанок для жаркого",
  [43148] = "Морковь из леса Хрустальной Песни",
  [43136] = "Вино и сыр",
  [43139] = "Пустая сырная тарелочка",
  [43137] = "Зрелый даларанский камамбер",
  [43138] = "Полупустой бокал с даларанским вином",
  [43144] = "Корзинка сосисок с горчицей!",
  [43142] = "Пустая корзинка для пикника",
  [43143] = "Полевая горчица",
  [34752] = "Сосиски из люторога",
  [43012] = "Мясо люторога",
  [43016] = "Даларанская кулинарная награда",
}
local FIRE = "у открытого огня (есть на кухне рядом с Катериной Ли, Даларан, 40.4, 65.8)"
CD.quests = {
  [13100] = {
    name = "Мясной рулет в странногрибном соусе", en = "Infused Mushroom Meatloaf", short = "Мясной рулет",
    endNpc = "Ортон Беннет", endEn = "Orton Bennet", endWhere = "Ортон Беннет, Даларан, лавка \"Диковины и редкости\", верхний этаж (52, 55.2)",
    products = { { id = 43099, count = 1 } }, tool = 43101, fire = true,
    gather = {
      { id = 43100, count = 4, where = "Стоки Даларана (например, 30.3, 51.5 или 35.3, 35.6)" },
    },
    direct = { id = 43013, count = 2, where = "выпадает с животных Нордскола" },
    reward = 1,
  },
  [13101] = {
    name = "Сбор в Приюте фокусника", en = "Convention at the Legerdemain", short = "Приют фокусника",
    endNpc = "Арилль Лазурный Взгляд", endEn = "Arille Azuregaze", endWhere = "Арилль Лазурный Взгляд, Даларан, \"Приют фокусника\" (49, 38)",
    products = { { id = 34747, count = 4 }, { id = 43128, count = 1 } },
    cook = { id = 34747, count = 4, spell = 57421, reagent = 43013, where = "выпадает с животных Нордскола", buyFood = true },
    gather = {
      { id = 43128, count = 1, where = "Даларан, сырная лавка \"Еще по сто\" (около 53.4, 32.4)" },
    },
    reward = 1,
  },
  [13102] = {
    name = "Рагу для завсегдатаев Стоков", en = "Sewer Stew", short = "Рагу для Стоков",
    endNpc = "Аджай Грин", endEn = "Ajay Green", endWhere = "Аджай Грин, Стоки Даларана (35.6, 57)",
    products = { { id = 43149, count = 1 } }, tool = 43147, fire = true,
    gather = {
      { id = 43148, count = 4, where = "лес Хрустальной Песни (например, 25.6, 40.3); портал в восточном углу площади Руноплета в Даларане" },
    },
    direct = { id = 43013, count = 4, where = "выпадает с животных Нордскола" },
    reward = 1,
  },
  [13103] = {
    name = "Сыр для Златоплава", en = "Cheese for Glowergold", short = "Сыр для Златоплава",
    endNpc = "Ранид Златоплав", endEn = "Ranid Glowergold", endWhere = "Ранид Златоплав, Даларан, кожевенная лавка в Торговой палате волшебников (36.4, 28.4)",
    products = { { id = 43136, count = 1 } }, tool = 43139,
    gather = {
      { id = 43137, count = 1, where = "Даларан, сырная лавка \"Еще по сто\" (около 53, 32)" },
      { id = 43138, count = 6, where = "полупустые бокалы на столах в тавернах Даларана" },
    },
    reward = 1,
  },
  [13107] = {
    name = "Сосиски с горчицей!", en = "Mustard Dogs!", short = "Сосиски с горчицей",
    endNpc = "Верховный маг Пентарус", endEn = "Archmage Pentarus", endWhere = "Верховный маг Пентарус, Даларан, площадка Краса (68.2, 42)",
    products = { { id = 43144, count = 1 } }, tool = 43142,
    cook = { id = 34752, count = 4, spell = 45553, reagent = 43012, buyFood = true, where = "выпадает с люторогов Нордскола; ближайшие - в Грозовой Гряде (около 43, 58)" },
    gather = {
      { id = 43143, count = 4, where = "зеленые участки Даларана (например, 33.1, 59.9 или 33.4, 35.9)" },
    },
    reward = 2,
  },
}

local function norm(s)
  s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  return s
end
local function num(t, id) return tonumber(t and t[id]) or 0 end
local function name(id)
  local n = VP.Safe(GetItemInfo, id)
  if type(n) == "string" and n ~= "" then return n end
  return CD.items[id] or ("item:" .. tostring(id))
end
CD.ItemName = function(id) return CD.items[id] end
local function shown(f) return f and f.IsShown and f:IsShown() and true or false end

function CD.Skill()
  local n = VP.Safe(GetNumSkillLines) or 0
  for i = 1, n do
    local sname, isHeader, _, rank = VP.Safe(GetSkillLineInfo, i)
    if sname and not isHeader and (sname == "Кулинария" or sname == "Cooking") then
      return true, tonumber(rank) or 0
    end
  end
  return false, 0
end

function CD.Alliance()
  local f = VP.Safe(UnitFactionGroup, "player")
  return f == nil or f == "Alliance"
end

function CD.Enabled() return db().cookDailyOn ~= false end
function CD.SetEnabled(v) db().cookDailyOn = v and true or false end
function CD.QuestEnabled(qid)
  local t = db().cookDailyQuests
  return not (type(t) == "table" and t[qid] == false)
end
function CD.SetQuestEnabled(qid, v)
  local d = db()
  if type(d.cookDailyQuests) ~= "table" then d.cookDailyQuests = {} end
  d.cookDailyQuests[qid] = v and true or false
end

local function byTitle(title)
  title = norm(title)
  if title == "" then return nil end
  for _, qid in ipairs(CD.QuestOrder) do
    local q = CD.quests[qid]
    if title == q.name or title == q.en then return qid end
  end
end

local function scan()
  if not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
  for i = 1, (tonumber((GetNumQuestLogEntries())) or 0) do
    local title, _, _, _, isHeader, _, isComplete = GetQuestLogTitle(i)
    if not isHeader then
      local rawID = select(9, GetQuestLogTitle(i))
        local id = rawID and tonumber(rawID) or nil
      if not (id and CD.quests[id]) then
        local link = VP.Safe(GetQuestLink, i)
        id = type(link) == "string" and tonumber(link:match("quest:(%d+)")) or nil
      end
      if not (id and CD.quests[id]) then id = byTitle(title) end
      if id and CD.quests[id] then return id, isComplete == 1 or isComplete == true, i end
    end
  end
end

function CD.ActiveQuest()
  local qid, complete, index = scan()
  if qid then return qid, complete, index end
  if type(ExpandQuestHeader) ~= "function" or type(CollapseQuestHeader) ~= "function" then return nil end
  if not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
  local collapsed, any = {}, false
  for i = 1, (tonumber((GetNumQuestLogEntries())) or 0) do
    local title, _, _, _, isHeader, isCollapsed = GetQuestLogTitle(i)
    if isHeader and isCollapsed then collapsed[title or ""] = true; any = true end
  end
  if not any then return nil end
  ExpandQuestHeader(0)
  qid, complete, index = scan()
  for i = (tonumber((GetNumQuestLogEntries())) or 0), 1, -1 do
    local title, _, _, _, isHeader = GetQuestLogTitle(i)
    if isHeader and collapsed[title or ""] then CollapseQuestHeader(i) end
  end
  return qid, complete, index
end

local function inventory(plan, id)
  local bags = num(plan and plan.bags, id)
  if type(GetItemCount) == "function" then
    local live = VP.Safe(GetItemCount, id, false)
    if type(live) == "number" then bags = live end
  end
  local pending = 0
  for _, p in ipairs(db().mailPending or {}) do
    if p.id == id then pending = pending + (tonumber(p.count) or 0) end
  end
  local mail = num(plan and plan.mail, id)
  local transit = num(plan and plan.transit, id)
  if VP.Mail and VP.Mail.InboxCounts then mail = num(VP.Mail.InboxCounts(), id) end
  if VP.Mail and VP.Mail.TransitPending then transit = num(VP.Mail.TransitPending(), id) end
  local bank = num(plan and plan.bank, id)
  return { bags = bags, bank = bank, mail = mail, transit = transit, pending = pending,
    total = bags + bank + mail + transit + pending }
end

local function recipeIndex(c)
  if not (VP.Cook and VP.Cook.WindowOpen()) then return nil end
  local wanted = name(c.id)
  for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
    local rn, kind = VP.Safe(GetTradeSkillInfo, i)
    if rn and kind ~= "header" and kind ~= "subheader" then
      local link = VP.Safe(GetTradeSkillItemLink, i)
      local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      if id == c.id or (not id and (rn == wanted or rn == CD.items[c.id])) then return i end
    end
  end
end

local function recipe(c)
  local r = { spell = c.spell, id = c.reagent, per = 1, made = 1 }
  local known = VP.Safe(IsSpellKnown, c.spell) and true or false
  if recipeIndex(c) then known = true end
  for _, x in ipairs(db().cookRecipes or {}) do
    if x.item == c.id then
      -- The live spell check is authoritative when available.
      if type(IsSpellKnown) ~= "function" then known = true end
      if x.reagents and #x.reagents == 1 and x.reagents[1].id == c.reagent then
        r.per = math.max(1, tonumber(x.reagents[1].count) or 1)
        r.made = math.max(1, tonumber(x.made) or 1)
      end
    end
  end
  r.known = known
  return r
end

local function allProducts(q, plan)
  for _, p in ipairs(q.products) do
    if inventory(plan, p.id).bags < p.count then return false end
  end
  return true
end

-- Purchasable items and the quantity still missing everywhere.
local function purchases(q, plan)
  local out = {}
  if q.direct then
    local g = q.direct
    local inv = inventory(plan, g.id)
    local product = inventory(plan, q.products[1].id)
    if product.total < q.products[1].count then
      out[#out + 1] = { id = g.id, count = g.count, where = g.where }
    end
  end
  local c = q.cook
  if c then
    local food = inventory(plan, c.id)
    local deficit = c.count - food.total
    if deficit > 0 then
      local r = recipe(c)
      if r.known then
        local crafts = math.ceil(deficit / r.made)
        out[#out + 1] = { id = c.reagent, count = crafts * r.per, where = c.where }
      elseif c.buyFood then
        out[#out + 1] = { id = c.id, count = c.count, where = "можно приготовить самому, изучив рецепт" }
      end
    end
  end
  for _, p in ipairs(out) do
    p.inv = inventory(plan, p.id)
    p.missing = math.max(0, p.count - p.inv.total)
  end
  return out
end

function CD.Need(itemID)
  if not itemID or not CD.items[itemID] or not CD.Enabled() or not CD.Alliance() then return 0 end
  if not (VP.Earn and VP.Earn.On()) or not CD.Skill() then return 0 end
  local plan = VP.plan
  if not plan then return 0 end
  local qid, complete = CD.ActiveQuest()
  if not qid or complete or not CD.QuestEnabled(qid) then return 0 end
  local q = CD.quests[qid]
  if allProducts(q, plan) then return 0 end
  for _, p in ipairs(purchases(q, plan)) do
    if p.id == itemID then return p.missing end
  end
  return 0
end

-- Stacks needed by an active cooking daily must not be sold.
function CD.Reserved()
  local out = {}
  if not CD.Enabled() then return out end
  local qid = CD.ActiveQuest()
  if not qid or not CD.QuestEnabled(qid) then return out end
  local q = CD.quests[qid]
  for _, p in ipairs(q.products) do out[p.id] = true end
  for _, g in ipairs(q.gather or {}) do out[g.id] = true end
  if q.direct then out[q.direct.id] = true end
  if q.cook then out[q.cook.id] = true; out[q.cook.reagent] = true end
  if q.tool then out[q.tool] = true end
  return out
end

function CD.IsCookingDialog()
  return CD.AtNPC() or (questOpen() and byTitle(VP.Safe(GetTitleText)) ~= nil) or false
end

function CD.AtNPC()
  local interacting = questOpen() or shown(GossipFrame)
  if not interacting then return false end
  local n = VP.Safe(UnitName, "npc")
  if n == CD.npc or n == "Katherine Lee" then return true end
  local qid = CD.ActiveQuest()
  local q = qid and CD.quests[qid]
  return q ~= nil and (n == q.endNpc or n == q.endEn)
end

local function stored(id, inv)
  if inv.mail > 0 then return { click = "window", label = "Забери с почты: " .. name(id) .. " x" .. inv.mail } end
  if inv.bank > 0 then return { click = "window", label = "Забери из банка: " .. name(id) .. " x" .. inv.bank } end
  if inv.transit > 0 or inv.pending > 0 then
    return { click = "window", label = "Дождись письма и забери с почты: " .. name(id) .. " x" .. (inv.transit + inv.pending) }
  end
end

function CD.Decide(plan)
  if not plan or not CD.Enabled() or not CD.Alliance() then return nil end
  if not (VP.Earn and VP.Earn.On()) then return nil end
  local learned, skill = CD.Skill()
  if not learned then return nil end
  local qid, complete = CD.ActiveQuest()
  local tokens = tonumber((VP.Safe(GetItemCount, CD.token, false))) or 0
  local tok = CD.tokenName .. ": " .. tokens

  if not qid then
    if db().cookDailyDone == today() or skill < CD.skill then return nil end
    local enabled = false
    for _, id in ipairs(CD.QuestOrder) do if CD.QuestEnabled(id) then enabled = true end end
    if not enabled then return nil end
    if questOpen() then
      local offered = byTitle(VP.Safe(GetTitleText))
      if offered then
        local isDetail = (not QuestFrameDetailPanel) or shown(QuestFrameDetailPanel)
        if isDetail then
          if not CD.QuestEnabled(offered) then
            local text = "Ежедневка кулинарии «" .. CD.quests[offered].name .. "»: пропущено по настройке. Не бери это задание."
            return { click = "window", daily = true, cookDaily = true, dailySkipped = true, label = text, todo = text }
          end
          local text = "ЛКМ: взять ежедневку кулинарии «" .. CD.quests[offered].name .. "» (" .. tok .. ")"
          return { click = "dailyaccept", daily = true, cookDaily = true, cookQuest = offered, label = text, todo = text }
        end
      end
    end
    local text = "Ежедневка кулинарии на сегодня: возьми у NPC " .. CD.where .. " (" .. tok .. ")"
    return { click = "window", daily = true, cookDaily = true, dailyReminder = true, label = text, todo = text }
  end

  local q = CD.quests[qid]
  if not CD.QuestEnabled(qid) then
    local text = "Ежедневка кулинарии «" .. q.name .. "»: пропущено по настройке"
    return { click = "window", daily = true, cookDaily = true, dailySkipped = true, activeDaily = true, label = text, todo = text }
  end

  local parts, listed = {}, {}
  local function addPart(id, need)
    if listed[id] then return end
    listed[id] = true
    local inv = inventory(plan, id)
    parts[#parts + 1] = name(id) .. " x" .. need .. " (в сумках " .. inv.bags .. ")"
  end
  local function finish(dec)
    dec.daily = true
    dec.cookDaily = true
    dec.cookQuest = qid
    dec.activeDaily = true
    dec.dailyAction = dec.label
    dec.dailyReagents = (#parts > 0 and ("Нужно: " .. table.concat(parts, ", ") .. ". ") or "")
      .. "Награда: " .. CD.tokenName .. " x" .. q.reward
    dec.label = dec.dailyAction
    dec.todo = dec.label
    return dec
  end
  local function hint(text) return finish({ click = "window", label = text }) end

  if complete or allProducts(q, plan) then
    local npc = VP.Safe(UnitName, "npc")
    local title = questOpen() and VP.Safe(GetTitleText) or nil
    local rightTitle = title == nil or byTitle(title) == qid
    if questOpen() and (npc == q.endNpc or npc == q.endEn) and rightTitle then
      if shown(QuestFrameRewardPanel) or (not QuestFrameRewardPanel and not QuestFrameProgressPanel) then
        return finish({ click = "dailyturnin", dailyTurnIn = true, label = "ЛКМ: сдать «" .. q.name .. "» - " .. q.endNpc .. " (" .. tok .. ")" })
      elseif shown(QuestFrameProgressPanel) then
        return finish({ click = "dailyturnin", dailyTurnIn = true, label = "ЛКМ: продолжить сдачу «" .. q.name .. "» - " .. q.endNpc })
      end
    end
    return finish({ click = "window", dailyTurnIn = true, label = "Сдай «" .. q.name .. "»: " .. q.endWhere .. " (" .. tok .. ")" })
  end

  local buys = purchases(q, plan)
  for _, p in ipairs(buys) do addPart(p.id, p.count) end
  if q.cook then addPart(q.cook.id, q.cook.count) end
  for _, g in ipairs(q.gather) do addPart(g.id, g.count) end

  local A = VP.Auction
  local function buyDecision(p, forcedOff)
    local inv = p.inv or inventory(plan, p.id)
    local missing = p.missing or math.max(0, p.count - inv.total)
    local cap = q.name
    if A.IsOpen() and not forcedOff then
      local kind = A.NextClickKind(p.id)
      if kind == "unavailable" then
        local u = A.UnavailableInfo(p.id)
        local status = (u and u.status) or ("На аукционе нет подходящего лота: " .. name(p.id))
        return finish({ click = "unavailable", buy = { id = p.id, count = missing }, unavailable = u,
          label = status .. ". Дождись лота в пределах потолка цены или добудь сам: " .. name(p.id) .. " x" .. missing .. " - " .. p.where })
      end
      local text = "я найду на аукционе " .. name(p.id) .. " x" .. missing .. " для ежедневки «" .. cap .. "» (в пределах потолка цены)"
      if kind == "buy" and A.results and A.results[1] then
        local lot = A.results[1]
        text = "я куплю " .. name(p.id) .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout) .. " для ежедневки «" .. cap .. "» (в пределах потолка цены)"
      end
      return finish({ click = kind == "buy" and "buy" or "search", buy = { id = p.id, count = missing }, label = text })
    end
    local off = hint("Иди к аукционеру и открой аукцион. Я найду и куплю " .. name(p.id) .. " x" .. missing .. " для ежедневки «" .. cap .. "» в пределах потолка цены, или добудь сам - " .. p.where)
    off.plannedBuy = { id = p.id, count = missing }
    return off
  end

  local function gathering()
    for _, g in ipairs(q.gather) do
      local inv = inventory(plan, g.id)
      if inv.bags < g.count then
        local s = stored(g.id, inv)
        if s then return finish(s) end
        return hint("Собери: " .. name(g.id) .. " x" .. (g.count - inv.bags) .. " - " .. g.where .. " (" .. inv.bags .. "/" .. g.count .. ")")
      end
    end
  end

  -- Final products stored outside the bags.
  for _, p in ipairs(q.products) do
    local inv = inventory(plan, p.id)
    if inv.bags < p.count then
      if q.tool and inv.total > inv.bags then
        local s = stored(p.id, inv)
        if s then return finish(s) end
      elseif q.cook and p.id == q.cook.id then
        local s = stored(p.id, inv)
        if s then return finish(s) end
      end
    end
  end

  if q.tool and inventory(plan, q.tool).bags < 1 then
    local s = stored(q.tool, inventory(plan, q.tool))
    if s then return finish(s) end
    return hint("В сумках нет предмета задания: " .. name(q.tool) .. ". Проверь банк и сумки; если предмета нет, откажись от задания и возьми его снова у NPC " .. CD.where)
  end

  -- At the auction house, buy everything needed before sending the player elsewhere.
  if A.IsOpen() then
    for _, p in ipairs(buys) do
      if p.missing > 0 and not (A.IsUnavailable and A.IsUnavailable(p.id)) then
        return buyDecision(p)
      end
    end
  end

  local c = q.cook
  if c then
    local food = inventory(plan, c.id)
    if food.bags < c.count then
      local r = recipe(c)
      if not r.known then
        if c.buyFood then
          for _, p in ipairs(buys) do if p.missing > 0 then return buyDecision(p) end end
        end
        return hint("Выучи рецепт «" .. name(c.id) .. "» (кулинария), затем открой окно кулинарии для ежедневки «" .. q.name .. "»")
      end
      local need = c.count - food.total
      if need > 0 then
        for _, p in ipairs(buys) do
          if p.missing > 0 then
            -- Away from the auction house, gather quest items first.
            local g = gathering()
            if g then return g end
            return buyDecision(p)
          end
          if p.inv.bags < p.count then
            local s = stored(p.id, p.inv)
            if s then return finish(s) end
          end
        end
        local raw = inventory(plan, c.reagent)
        local crafts = math.min(math.ceil(need / r.made), math.floor(raw.bags / r.per))
        if crafts > 0 then
          local idx = recipeIndex(c)
          if idx then
            return finish({ click = "cookdaily", cookCount = crafts,
              label = "ЛКМ: приготовить у открытого огня " .. name(c.id) .. " x" .. crafts })
          end
          return finish({ click = "cookdaily", cookOpen = true,
            label = "ЛКМ: открыть кулинарию и приготовить у открытого огня " .. name(c.id) .. " x" .. crafts })
        end
      end
    end
  end

  if q.direct then
    for _, p in ipairs(buys) do
      if p.inv.bags < p.count then
        local s = stored(p.id, p.inv)
        if s and p.missing == 0 then return finish(s) end
        if p.missing > 0 then
          local g = gathering()
          if g then return g end
          return buyDecision(p)
        end
        if s then return finish(s) end
      end
    end
  end

  local g = gathering()
  if g then return g end

  -- Deliver gathered items together with cooked food (no combining tool).
  if not q.tool then
    return finish({ click = "window", dailyTurnIn = true, label = "Сдай «" .. q.name .. "»: " .. q.endWhere .. " (" .. tok .. ")" })
  end

  local st = findSlot(q.tool)
  if st then
    return finish({ click = "dailycombine", combine = { bag = st.bag, slot = st.slot, id = q.tool },
      label = "ЛКМ: используй «" .. name(q.tool) .. "»" .. (q.fire and (" " .. FIRE) or "") .. " и сделай «" .. name(q.products[1].id) .. "»" })
  end
  return hint("Предмет «" .. name(q.tool) .. "» в сумках занят. Подожди и нажми ЛКМ ещё раз.")
end

local lastAction = {}
function CD.Perform(d)
  if VP.IsActive and not VP.IsActive() then return nil end
  local now = GetTime and GetTime() or 0
  -- Recompute so a stale or repeated click cannot use the wrong quest or item.
  local fresh = CD.Decide(VP.plan)
  if not fresh or fresh.click ~= d.click or fresh.cookQuest ~= d.cookQuest then
    return "Задание изменилось. Посмотри новую подсказку и нажми ЛКМ ещё раз."
  end
  if d.click == "dailyaccept" then
    if lastAction.accept and now - lastAction.accept < 1 then return "Жду принятия задания." end
    if AcceptQuest then AcceptQuest() end
    lastAction.accept = now
    return "Беру ежедневку кулинарии."
  elseif d.click == "dailyturnin" then
    if lastAction.turnin and now - lastAction.turnin < 1 then return "Жду окна задания." end
    lastAction.turnin = now
    if shown(QuestFrameProgressPanel) and not shown(QuestFrameRewardPanel) then
      if CompleteQuest then CompleteQuest() end
      return "Продолжаю сдачу ежедневки кулинарии."
    end
    if GetNumQuestChoices and (GetNumQuestChoices() or 0) > 0 then return "Выбери награду в окне задания." end
    if GetQuestReward then GetQuestReward(1)
    elseif CompleteQuest then CompleteQuest() end
    return "Сдаю ежедневку кулинарии."
  elseif d.click == "cookdaily" then
    if fresh.cookOpen then return "Открываю кулинарию." end
    if type(UnitCastingInfo) == "function" and VP.Safe(UnitCastingInfo, "player") then return "Уже готовлю. Дождись окончания." end
    if lastAction.cook and now - lastAction.cook < 1 then return "Уже готовлю. Дождись окончания." end
    local q = CD.quests[fresh.cookQuest]
    local idx = q and q.cook and recipeIndex(q.cook)
    if not idx then return "Открой окно кулинарии." end
    lastAction.cook = now
    VP.Safe(DoTradeSkill, idx, fresh.cookCount or 1)
    return "Готовлю: " .. name(q.cook.id) .. " x" .. tostring(fresh.cookCount or 1) .. "."
  elseif d.click == "dailycombine" then
    return "Использую предмет задания. Если ничего не произошло, нажми ЛКМ ещё раз."
  end
end

function CD.Macro(d)
  if d and d.click == "cookdaily" and d.cookOpen then
    local loc = VP.Safe(GetLocale)
    if loc and loc ~= "ruRU" then return "/cast Cooking" end
    return "/cast Кулинария"
  end
  return nil
end

VP.On("QUEST_TURNED_IN", function(_, questID)
  questID = tonumber(questID)
  if questID and CD.quests[questID] then db().cookDailyDone = today() end
end)
end
