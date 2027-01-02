-- VibeAITools - actions: perform the decided action (hardware clicks only)
local VP = _G.VibeProf
local UI = VP.UI

-- A stale launcher decision must not search for or buy an item that is already covered.
local function staleSearch(d)
  if d.necklaceShop then return false end
  if d.click ~= "search" and d.click ~= "buy" then return false end
  if VP.Enchant and VP.Enchant.On() then return false end
  if VP.Blacksmith and VP.Blacksmith.On and VP.Blacksmith.On() then return false end
  if d.earn or d.daily or (VP.Earn and VP.Earn.On()) then
    local want = d.buy
    if want and want.id and VP.Auction and VP.Auction.RemainingNeed then
      local prof = (VP.plan and VP.plan.prof) or VP.professions.jc
      if VP.Auction.RemainingNeed(prof, want.id) > 0 then return false end
      VP.Auction.StopScan()
      VP.Refresh()
      UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
      return true
    end
    return false
  end
  local old = VP.plan
  local profKey = VP.InitDB().prof or "jc"
  local fresh = VP.Planner.Build(profKey)
  if VP.Planner.BulkOn() and fresh.learned and fresh.state == "level" then
    fresh.bulk = VP.Planner.BulkPlan(fresh)
  end
  local buy = UI.NextBuy(fresh)
  local want = d.buy or UI.NextBuy(old)
  local est = not buy and UI.EstimateBuy(fresh) or nil
  if est and VP.Mail and VP.Mail.buyOverride == est.id and want and want.id == est.id then return false end
  if buy then
    if not want or buy.id == want.id then return false end
    -- Another still-needed item is allowed (designs).
    if (fresh.buyNow and fresh.buyNow[want.id] or 0) > 0 then return false end
  elseif d.designRecipe and want and want.id == d.designRecipe.design
      and (fresh.owned[want.id] or 0) == 0 then
    return false
  end
  VP.Auction.StopScan()
  VP.Refresh()
  UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
  return true
end

local performAction
function UI.Perform(...)
  local d = ...
  if VP.Blacksmith and VP.Blacksmith.On() and not VP.Blacksmith.CanAct() then
    UI.ShowHint("Кузнечное дело: пауза в бою, группе, рейде или подземелье")
    return
  end
  if VP.Start and VP.Start.On() then
    UI.ShowHint(VP.Start.TEXT)
    return
  end
  if VP.Bags and VP.IsActive and VP.IsActive() then
    if d and (d.click == "window") and VP.Bags.CanOrganizeOnClick(d) then
      local plan = VP.plan
      local message = plan and UI.Instruction(d, plan) or "Раскладываю ювелирку"
      message = message:gsub(" | ЛКМ: разложить ювелирку в сумку с набором$", "")
      VP.Bags.OnClick(d)
      UI.ShowHint(message)
      VP.RequestUpdate()
      return
    end
    -- Give other launcher actions time to finish using the current bag slots.
    if d and d.click ~= "window" then VP.Bags.Pause(1) end
  end
  return performAction(d)
end

function UI.BusyStatus(d)
  local A = VP.Auction
  local splitting = VP.Sell and VP.Sell.SplitStatus and VP.Sell.SplitStatus()
  if splitting then
    if VP.Sell.splitting or not d or d.click == "sell" or d.click == "post" or d.click == "sellscan" or d.click == "wait" then
      return splitting
    end
  end
  if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
    local done, total = VP.Mail.OpenAllProgress()
    return "Забираю почту: " .. tostring(done) .. "/" .. tostring(total)
  end
  if A and A.posting then
    if A.CheckPosting() then
      return "Выставляю " .. tostring(A.posting.stacks or 1) .. " лот(ов)"
    end
  end
  local casting = false
  if UnitCastingInfo then
    local castName = UnitCastingInfo("player")
    casting = castName ~= nil and castName ~= false
  end
  if UI.craftBusyUntil then
    local now = GetTime and GetTime() or 0
    if casting then
      return "Делаю " .. tostring(UI.craftBusyName or "предмет")
    end
    if now >= UI.craftBusyUntil then UI.craftBusyUntil = nil end
  end
  if A and A.IsOpen() then
    if A.safetyRequest then
      return "Подтверди покупку кнопкой в окне рядом с VibeAITools"
    end
    local sell = A.sell
    if sell and (sell.waiting or sell.queued) then
      return "Ищу цену продажи: " .. tostring(sell.name or A.itemName or "")
    end
    -- Posting on the AH does not use the browse throttle, so allow interleaved posting.
    if not (d and d.click == "post") then
      if A.queued then
        return "Ищу " .. tostring(A.itemName or "") .. " на аукционе: жду, пока аукцион будет готов"
      end
      if A.waiting or A.resultsReady then
        return "Ищу " .. tostring(A.itemName or "") .. " на аукционе, стр. " .. tostring((A.page or 0) + 1)
      end
      if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
        return "Покупка подтверждается"
      end
    end
  end
  return nil
end

performAction = function(d)
  if VP.Blacksmith and VP.Blacksmith.On() and not VP.Blacksmith.CanAct() then
    UI.ShowHint("Кузнечное дело: пауза в бою, группе, рейде или подземелье")
    return
  end
  -- A stale purchase button must not run ahead of a pending scanned sale.
  if d and (d.click == "buy" or d.click == "search") and VP.Auction.pendingPost
      and VP.Auction.IsOpen() and VP.IsActive() and UI.PendingScannedPost then
    local p = UI.PendingScannedPost(d, VP.plan)
    if p then
      VP.Refresh()
      UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
      return
    end
  end
  if d and not d.necklaceShop and (d.click == "buy" or d.click == "search") and VP.Earn and VP.Earn.On() and VP.plan and VP.Earn.Funds then
    local funds = VP.Earn.Funds(d, VP.plan)
    if funds then
      VP.Auction.StopScan()
      VP.Refresh()
      UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
      return
    end
  end
  if d and d.cookDaily and (d.click == "search" or d.click == "buy") then
    local want = d.buy
    if not want or not VP.CookDaily or VP.CookDaily.Need(want.id) <= 0 then
      VP.Auction.StopScan()
      VP.Refresh()
      UI.ShowHint(UI.Instruction(VP.decision, VP.plan))
      return
    end
  end
  local busy = UI.BusyStatus(d)
  if busy and VP.IsActive() then
    -- Repeated clicks while the addon is busy are absorbed: no cancel, no second action.
    UI.ShowHint(busy)
    return
  end
  if not VP.IsActive() then
    local paused = UI.PausedInstruction()
    if paused then UI.ShowHint(paused) end
    return
  end
  local plan = VP.plan
  if not d or not plan then UI.ShowHint(UI.Instruction(d, plan)); return end
  local prof = plan.prof
  local msg
  if d.ench and d.click and d.click:sub(1, 4) == "ench" and VP.Enchant then
    msg = VP.Enchant.Perform(d)
    if msg then UI.ShowHint(msg) end
    VP.RequestUpdate()
    return
  end
  if d.bs and d.click and d.click:sub(1, 2) == "bs" and VP.Blacksmith then
    msg = VP.Blacksmith.Perform(d)
    if msg then UI.ShowHint(msg) end
    VP.RequestUpdate()
    return
  end
  if d.necklaceShop then
    UI.ShowHint(VP.Necklace.PerformShop(d))
    VP.RequestUpdate()
    return
  end
  if staleSearch(d) then return end
  UI.ShowHint(UI.Instruction(d, plan))
  if (d.click == "search" or d.click == "buy") and not d.earn and not d.daily and VP.Auction.IsOpen() and UI.BulkShopping(plan) then
    if VP.Auction.BulkNeedsConfirm(plan) then
      UI.ShowHint("Подтверди закупку всех реагентов в окне")
      return
    end
  end
  if d.click == "sellscan" then
    local st = d.sell
    if st then VP.Auction.SellScan(prof, st.id) end
    UI.ShowHint(VP.Auction.status or "Ищу цену продажи")
    return
  end
  if d.click == "post" then
    local st = d.sell
    if st then
      local ok, msg = VP.Auction.PostBatch(prof, st)
      if msg == "skip" then
        VP.Refresh()
        local nd = VP.decision
        UI.ShowHint((nd and nd.label) or "")
        return
      end
      UI.ShowHint(msg or "")
      VP.Refresh()
    end
    return
  end
  if d.click == "design" then
    local use = d.useDesign
    if use then
      local name = VP.Planner.ItemName(prof, use.id)
      if VP.Planner.KnowsRecipe(prof, use.spell) then
        UI.ShowHint("Открой окно ювелирного дела: " .. prof.recipes[use.spell].name .. " уже изучено")
      else
        local bag, slot = UI.FindDesign(use.id)
        if not bag then
          UI.ShowHint("Проверь сумки, банк и почту: найди " .. name .. " x1, чтобы выучить рецепт")
        else
          UseContainerItem(bag, slot)
          UI.ShowHint("Дождись сообщения об изучении: " .. name .. ", затем нажми ЛКМ по VibeAITools")
        end
      end
    end
  elseif d.click == "unavailable" then
    -- Hint with the exact reason was already shown above via UI.Instruction(d, plan).
  elseif d.click == "search" then
    local buy = d.buy or UI.NextBuy(plan)
    if buy then
      if VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(buy.id) then
        local u = VP.Auction.UnavailableInfo(buy.id)
        UI.ShowHint((u and u.status) or VP.Auction.status or "На аукционе нет подходящих лотов")
        return
      end
      VP.Auction.CheckTimeout()
      local ok = VP.Auction.Search(prof, buy.id)
      local name = VP.Planner.ItemName(prof, buy.id)
      if ok == false then
        local ws = VP.Auction.WaitState and VP.Auction.WaitState()
        UI.ShowHint("Ищу " .. name .. " на аукционе: " .. (ws and ws.why or "жду, пока аукцион будет готов"))
      else
        UI.ShowHint("Ищу " .. name .. " на аукционе, стр. " .. tostring((VP.Auction.page or 0) + 1))
      end
    end
  elseif d.click == "buy" then
    local buy = d.buy or UI.NextBuy(plan)
    if not buy then
      UI.ShowHint("Нажми ЛКМ ещё раз на аукционе: найди нужные материалы")
    else
      local A = VP.Auction
      local name = VP.Planner.ItemName(prof, buy.id)
      if A.itemID ~= buy.id then
        VP.Refresh()
        UI.ShowHint("Предмет для покупки изменился. Нажми ЛКМ ещё раз: найди на аукционе " .. name)
        return
      end
      local ok = A.Buy(prof, buy.count)
      if ok then
        UI.ShowHint("Куплено: " .. name .. ". Письмо придёт на почту")
      elseif A.safetyRequest then
        UI.ShowHint(A.status)
      elseif A.RemainingNeed(prof, buy.id) <= 0 then
        VP.Refresh()
        UI.ShowHint(VP.Planner.ItemName(prof, buy.id) .. ": покупать больше не нужно. Проверь сумки, банк и почту")
      elseif A.confirm and A.results and A.results[1] then
        local lot = A.results[1]
        UI.ShowHint("Нажми ЛКМ ещё раз: подтверди покупку на аукционе - " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout))
      elseif VP.Mail and VP.Mail.HasPending() then
        local left = VP.Mail.PendingRemaining and VP.Mail.PendingRemaining() or 0
        UI.ShowHint("Покупка подтверждается")
      elseif A.results and #A.results > 0 then
        local lot = A.results[1]
        local money = VP.Safe(GetMoney)
        if type(money) == "number" and money < lot.buyout then
          UI.ShowHint("Возьми из банка или заработай ещё " .. VP.Money(lot.buyout - money) .. ", затем купи на аукционе " .. name .. " x" .. lot.count)
        else
          UI.ShowHint("Проверь новый лот на аукционе и нажми ЛКМ: купи " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout))
        end
      else
        UI.ShowHint("Нажми ЛКМ ещё раз: найди на аукционе " .. name .. " x" .. buy.count)
      end
    end
  elseif d.click == "estimate" then
    VP.Mail.buyOverride = d.buy and d.buy.id or nil
    if d.buy then
      local action = (d.designRecipe and "купи эскиз: " .. d.designRecipe.name) or ("купи " .. VP.Planner.ItemName(prof, d.buy.id))
      UI.ShowHint("Проверь почтовый ящик: " .. VP.Planner.ItemName(prof, d.buy.id) .. " x" .. d.buy.count
        .. ". Если хочешь купить снова, нажми ЛКМ ещё раз и " .. action .. " на аукционе")
    end
  elseif d.click == "craft" then
    if d.earn and d.earnRow then msg = VP.Earn.Craft(plan, d.earnRow) else msg = VP.Craft.DoCraft(plan) end
  elseif d.click == "cook" then
    msg = VP.Cook.Craft(d.cookBest)
  elseif d.click == "learn" then
    msg = VP.Craft.Learn(plan)
  elseif d.click == "sendowl" then
    msg = VP.Account.SendToOwl(d.stacks, d.to)
  elseif d.click == "emblemexchange" or d.click == "emblemgem" then
    msg = VP.Emblem.Perform(d)
  elseif d.click == "cookdaily" then
    msg = VP.CookDaily.Perform(d)
  elseif d.click == "dailyaccept" or d.click == "dailyturnin" or d.click == "dailycombine" then
    msg = VP.Daily.Perform(d)
  elseif d.click == "prospect" then
    msg = "Просеиваю. Если ничего не произошло, нажми ЛКМ ещё раз."
  elseif d.click == "repost" then
    msg = VP.Repost.Perform(d)
  elseif d.click == "repostpost" then
    msg = VP.Repost.PlacePending()
  elseif d.click == "earnvendor" then
    msg = VP.Earn.SellVendor(d.vendorStacks)
  elseif d.click == "sell" then
    msg = VP.Sell.Sell(plan)
  elseif d.click == "mail" or (VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() and MailFrame and MailFrame.IsShown and MailFrame:IsShown()) then
    msg = VP.Mail.TakeAllAtMailbox()
  elseif d.click == "wait" then
    UI.ShowHint(UI.Instruction(d, plan))
  else
    UI.ShowHint(UI.Instruction(d, plan))
  end
  if msg then
    VP.Print(msg)
    UI.ShowHint(msg)
  end
  VP.RequestUpdate()
end

function UI._utf8chars(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end

-- Shared details for the launcher tooltip and the main window.
function UI.ContextLines(d, plan)
  local out = {}
  if not plan then return out end
  local A = VP.Auction
  if A.IsOpen() then
    local buy = UI.NextBuy(plan)
    if buy then
      local name = VP.Planner.ItemName(plan.prof, buy.id)
      out[#out + 1] = "Аукцион: " .. name .. ", ещё нужно " .. buy.count .. " шт."
      if A.itemID == buy.id and A.results and A.results[1] then
        local lot = A.results[1]
        out[#out + 1] = "Текущий лот: " .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      end
      local cap = A.Cap(plan.prof, buy.id)
      local pct = VP.InitDB().capPercent or 130
      if cap then
        out[#out + 1] = "Потолок цены (" .. pct .. "%): " .. VP.Money(cap) .. "/шт"
      else
        out[#out + 1] = "Потолок цены: нет цены Аукционатора, покупка с подтверждением"
      end
    else
      out[#out + 1] = "Аукцион: для этого шага докупать ничего не нужно"
    end
    if A.status then out[#out + 1] = A.status end
    out[#out + 1] = "Потрачено на аукционе за сессию: " .. VP.Money(A.spent)
  end
  return out
end
