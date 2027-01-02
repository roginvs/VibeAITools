-- Общий конвейер самостоятельных режимов. Контракт: Modes.Attach(id, {...}).
-- Здесь порядок почты, продаж и отрисовки; предметные решения остаются в модуле.
local VP = _G.VibeProf
local R = {}
VP.ModeRuntime = R

local function mark(mode, d)
  if not d then return nil end
  d.mode = mode.id
  if mode.flag then d[mode.flag] = true end
  return d
end

function R.Publish(mode, plan, d)
  local UI = VP.UI
  d = mark(mode, d)
  VP.plan, VP.decision = plan, d
  VP.refreshSeq = (VP.refreshSeq or 0) + 1
  if mode.cacheTooltip then mode.cacheTooltip(plan, d) end
  UI.UpdateLauncher(d, plan)
  UI.UpdateSecure(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  if UI.RefreshLauncherTooltip then UI.RefreshLauncherTooltip() end
end

function R.Refresh(mode, plan, postDecision)
  local UI, A, M = VP.UI, VP.Auction, VP.Mail
  if not VP.Modes.Allowed(mode) then
    local text = plan.prof.name .. ": пауза. Заверши бой, выйди из группы или подземелья."
    R.Publish(mode, plan, { click = "window", label = text, todo = text })
    return
  end
  if not plan.learned and mode.missingProfession then
    local text = mode.missingProfession
    R.Publish(mode, plan, { click = "window", done = true, label = text, todo = text })
    return
  end
  if mode.recordNeeds then mode.recordNeeds(plan) end
  if A.IsOpen() and A.itemID then
    local need = A.RemainingNeed(plan.prof, A.itemID)
    if need > 0 then A.CollectResults(plan.prof, need) end
  end
  local d = mark(mode, mode.decide(plan))
  local placeDecision = d
  local function hold() return mode.holdSales and mode.holdSales(plan) end
  if A.IsOpen() and VP.Sell.SellFirst() and VP.Sell.AHEnabled() and not hold() then
    d = mark(mode, postDecision(d, plan)) or d
  end
  if mode.sendMail and VP.Account and d.click ~= "mail" and not hold() then
    local sd = VP.Account.SendDecision()
    if sd and d.click == "window" then d = mark(mode, sd) end
  end
  if M.IsOpen() then
    local n, hidden = 0, 0
    if M.OpenAllCount then n, hidden = M.OpenAllCount() end
    local outgoing = VP.Account and VP.Account.SendDecision()
    if (M.OpenAllRunning and M.OpenAllRunning()) or M.autoTake or (n or 0) + (hidden or 0) > 0
      or outgoing or d.click == "mail" then
      d = mark(mode, UI.MailDecision(d, plan))
    end
  end
  plan.tasks = { required = {}, later = {}, optional = {} }
  if VP.Daily and VP.Daily.Enabled() and VP.Planner.GetSkill(VP.professions.jc) and VP.Daily.ActiveQuest() then
    local dd = VP.Daily.Decide(plan)
    if dd and dd.activeDaily then
      d.optionalDaily = dd
      local text = dd.dailyAction .. ". " .. dd.dailyReagents
      plan.tasks.optional[1] = { kind = "extra", priority = "optional", action = text, text = text, label = text, available = true }
    end
  end
  if mode.optionalNecklace and not d.optionalDaily and VP.Necklace then
    local nd = VP.Necklace.Decide(plan)
    if nd then
      d.optionalDaily = nd
      plan.tasks.optional[1] = { kind = "extra", priority = "optional", action = nd.label, text = nd.label, label = nd.label, available = true }
    end
  end
  if not hold() then
    d = UI.ApplyPendingScannedPost(d, plan)
    d = UI.FinishSales(d, plan)
  end
  d = UI.KeepLocalDecision(d, plan, placeDecision)
  if mode.space then d = UI.SpaceDecision(d, plan) end
  if mode.organize and VP.Bags and VP.Bags.CanOrganizeOnClick(d) then d.organize = true end
  d.nextActions = {}
  R.Publish(mode, plan, d)
end
