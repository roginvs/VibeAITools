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
        local text = "ЛКМ: найти на аукционе " .. gname .. " x1 для ежедневки «" .. q.name .. "»"
        if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
          text = "ЛКМ: купить " .. gname .. " x" .. VP.Auction.results[1].count .. " за " .. VP.Money(VP.Auction.results[1].buyout)
        end
        return finish({ click = kind == "buy" and "buy" or "search", buy = { id = g, count = 1 }, label = text })
      end
      return finish({ click = "window", plannedBuy = { id = g, count = 1 }, label = "Иди к аукционеру: купи " .. gname .. " x1 для ежедневки «" .. q.name .. "»" })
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
          text = "ЛКМ: купить " .. gname .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
            .. " для «" .. D.prereqName .. "» (" .. DL.PREREQ_WHERE .. ")"
        else
          text = "ЛКМ: найти на аукционе " .. gname .. " x1 для «" .. D.prereqName .. "» (" .. DL.PREREQ_WHERE .. ")"
        end
        return { click = kind == "buy" and "buy" or "search", buy = { id = g, count = 1 }, daily = true, prereq = true, label = text, todo = text }
      end
      local text = "«" .. D.prereqName .. "»: возьми у " .. DL.PREREQ_WHERE .. ", купи " .. gname .. " x1 на аукционе"
      return { click = "window", daily = true, dailyReminder = true, prereq = true, plannedBuy = { id = g, count = 1 }, label = text, todo = text }
    end
    return nil
  end
  if questOpen() then
    return { click = "dailyaccept", daily = true, label = "ЛКМ: взять ежедневку ювелира (" .. tok .. ")", todo = "Возьми ежедневку." }
  end
  local text = "Ежедневка ювелира на сегодня: иди к " .. D.where .. " и возьми её (" .. tok .. ")"
  return { click = "window", daily = true, dailyReminder = true, label = text, todo = text }
end

function DL.Perform(d)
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
