-- Open windows keep useful work ahead of travel hints, across profession modes.
dofile("tests/mock.lua")
MOCK.skills = {
  { name = "Ювелирное дело", rank = 450, max = 450 },
  { name = "Кузнечное дело", rank = 1, max = 75 },
  { name = "Наложение чар", rank = 1, max = 75 },
}
MOCK.bags = { [0] = { slots = 20 } }
MOCK.load()
local VP, UI = VibeProf, VibeProf.UI
UI.Init()
local travel = { click = "window", label = "Иди к учителю" }
local plan = { prof = VP.professions.jc }
local here
local originalPlace = VP.Planner.OpenPlace
VP.Planner.OpenPlace = function() return here end
for _, pair in ipairs({ {"mail", "mail"}, {"auction", "post"}, {"vendor", "sell"},
  {"trainer", "learn"}, {"jc", "craft"}, {"jc", "bscraft"}, {"jc", "enchcraft"} }) do
  here = pair[1]
  local localAction = { click = pair[2], label = "Действие здесь" }
  assert(UI.KeepLocalDecision(travel, plan, localAction).click == pair[2])
  assert(UI.KeepLocalDecision({click="wait"}, plan, localAction).click == "wait")
end
here = "auction"
assert(UI.KeepLocalDecision({click="buy"}, plan, {click="post"}).click == "buy",
  "mode keeps priority among actions in the same window")
here = nil
assert(UI.KeepLocalDecision(travel, plan, {click="craft"}) == travel)
VP.Planner.OpenPlace = originalPlace

-- Active daily asking for travel used to displace mail in earn mode.
VP.Daily.Decide = function() return {click="window", daily=true, activeDaily=true,
  label="Иди к Тимоти Джонсу", dailyAction="Иди к Тимоти Джонсу", dailyReagents=""} end
VP.Daily.DoableHere = function() return false end
MailFrame = MOCK.newRegion("frame", "MailFrame")
MOCK.mail = {{items={}, money=10000, sender="Друг", subject="Деньги"}}
MOCK.fire("MAIL_SHOW")
MOCK.fire("MAIL_INBOX_UPDATE")
for _, mode in ipairs({"jc", "earn", "bs", "ench"}) do
  VP.Modes.Set(mode)
  VP.Refresh()
  assert(VP.decision.click == "mail", mode .. ": collect incoming mail before travel")
end
MOCK.mail = {}
MOCK.fire("MAIL_INBOX_UPDATE")
local originalSend = VP.Account.SendDecision
VP.Account.SendDecision = function() return {click="sendowl", label="Отправить материалы"} end
for _, mode in ipairs({"jc", "earn", "bs", "ench"}) do
  VP.Modes.Set(mode)
  VP.Refresh()
  assert(VP.decision.click == "sendowl", mode .. ": empty inbox allows outgoing mail")
end
VP.Account.SendDecision = originalSend
print("OK: context priority, local mode order, incoming and outgoing mail in all four modes")
