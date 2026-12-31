-- VibeProf - jewelcrafting daily quests (Timothy Jones, Dalaran).
-- Reminds once a day, guides to take the daily, buy/get the gems, combine the dropped item, turn in.

local VP = _G.VibeProf
local DL = {}
VP.Daily = DL

local function db() return VP.InitDB() end
local function today() return date and date("%Y-%m-%d") or "" end

local function count(plan, id)
  return (tonumber(plan.bags and plan.bags[id]) or 0)
end

function DL.Tokens()
  local D = VP.JCDaily
  local n = tonumber((VP.Safe(GetItemCount, D.token, true))) or 0
  return n
end

-- Active daily in the quest log: quest id, isComplete.
function DL.ActiveQuest()
  if not GetNumQuestLogEntries or not GetQuestLogTitle then return nil end
  local n = GetNumQuestLogEntries() or 0
  for i = 1, n do
    local _, _, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
    if not isHeader and questID and VP.JCDaily.quests[questID] then
      return questID, isComplete and isComplete == 1, i
    end
  end
  return nil
end

function DL.Eligible(plan)
  local D = VP.JCDaily
  local jc = VP.professions.jc
  local learned, skill = VP.Planner.GetSkill(jc)
  if not learned or (skill or 0) < D.skill then return false end
  if IsQuestFlaggedCompleted and not VP.Safe(IsQuestFlaggedCompleted, D.prereq) then return false, "prereq" end
  return true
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

-- Returns a decision or nil.
function DL.Decide(plan)
  if not plan or plan.prof ~= VP.professions.jc and not plan.earnMode then return nil end
  local D = VP.JCDaily
  local d = db()
  local qid, complete = DL.ActiveQuest()
  local tokens = DL.Tokens()
  local tok = D.tokenName .. ": " .. tokens

  if qid then
    local q = D.quests[qid]
    if complete or count(plan, q.product) > 0 then
      if questOpen() then
        return { click = "dailyturnin", daily = true, label = "ЛКМ: сдать «" .. q.name .. "» (" .. tok .. ")", todo = "Сдай ежедневку." }
      end
      local text = "Иди к " .. D.where .. ": сдай «" .. q.name .. "» (" .. tok .. ")"
      return { click = "window", daily = true, label = text, todo = text }
    end
    -- Need the combined product: drop + 2 gems.
    local missing = {}
    for _, g in ipairs(q.gems) do
      if count(plan, g) < 1 then missing[#missing + 1] = g end
    end
    if #missing > 0 then
      local g = missing[1]
      local gname = VP.ProspectNames[g] or VP.Planner.ItemName(VP.professions.jc, g)
      if (tonumber(plan.bank and plan.bank[g]) or 0) > 0 then
        local text = "Забери из банка " .. gname .. " x1 для ежедневки «" .. q.name .. "»"
        return { click = "window", daily = true, label = text, todo = text }
      end
      if VP.Auction.IsOpen() then
        local kind = VP.Auction.NextClickKind(g)
        local text = "ЛКМ: найти на аукционе " .. gname .. " x1 для ежедневки"
        if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
          text = "ЛКМ: купить " .. gname .. " x" .. VP.Auction.results[1].count .. " за " .. VP.Money(VP.Auction.results[1].buyout)
        end
        return { click = kind == "buy" and "buy" or "search", buy = { id = g, count = 1 }, daily = true, label = text, todo = text }
      end
      local text = "Купи " .. gname .. " x1 на аукционе для ежедневки «" .. q.name .. "»"
      return { click = "window", daily = true, label = text, todo = text }
    end
    if count(plan, q.drop) > 0 then
      local st = findSlot(q.drop)
      if st then
        local text = "ЛКМ: объединить " .. q.dropName .. " с камнями: сделать «" .. q.productName .. "»"
        return { click = "dailycombine", daily = true, combine = { bag = st.bag, slot = st.slot, id = q.drop }, label = text, todo = text }
      end
    end
    local text = "Ежедневка «" .. q.name .. "»: " .. q.farm .. ", пока не выпадет «" .. q.dropName .. "»"
    return { click = "window", daily = true, label = text, todo = text }
  end

  -- No active daily.
  if d.jcDailyDone == today() then return nil end
  local ok, why = DL.Eligible(plan)
  if not ok then
    if why == "prereq" and d.jcDailyReminded ~= today() and VP.Modes and VP.Modes.Current() == "jc" then
      -- mention once in tooltip only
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
