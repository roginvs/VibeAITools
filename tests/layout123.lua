-- VibeProf 0.12.3: compact jewelcrafting options layout
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. tostring(msg)) end
end
MOCK.skills = { { name = "Ювелирное дело", rank = 375, max = 450 }, { name = "Наложение чар", rank = 300, max = 375 } }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
UI.Init(); UI.ShowWindow(); UI.SelectTab("jc"); VP.Refresh()
local f = UI.window
local W = UI.CONTENT_W
local function rect(w)
  local _, _, _, x, y = w:GetPoint()
  return x or 0, -(y or 0), w:GetWidth() or 0, w:GetHeight() or 0
end
local function overlap(a, b)
  local ax, ay, aw, ah = rect(a)
  local bx, by, bw, bh = rect(b)
  return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

local tipLines = {}
GameTooltip.AddLine = function(_, t) tipLines[#tipLines + 1] = t end

for _, bulk in ipairs({ false, true }) do
  VP.Planner.BulkOn = function() return bulk end
  for _, disabled in ipairs({ false, true }) do
    VP.Daily.SetQuestEnabled(12958, not disabled)
    UI.SelectTab("jc")
    UI.RefreshOptions()
    local tag = " (bulk=" .. tostring(bulk) .. ", disabled=" .. tostring(disabled) .. ")"
    local first = bulk and f.bulkReauth or f.bulkMode
    local ax, ay, aw = rect(first)
    local bx, by, bw = rect(f.materialsToggle)
    check(first:IsShown() and f.materialsToggle:IsShown(), "purchase buttons shown" .. tag)
    check(ay == by, "purchase buttons share a row" .. tag)
    check(ax + aw <= bx and bx + bw <= W, "purchase buttons do not overlap and fit" .. tag)

    local widgets = { f.dailyToggle.cb, f.dailyToggle.fs }
    local s1, s2 = f.sections[2], f.sections[3]
    check(s2 ~= nil, "daily section exists" .. tag)
    check(s1 and ay + 22 == s1.bottom, "purchase buttons end their section without a gap" .. tag)
    for i, qid in ipairs(VP.Daily.QuestOrder) do
      local cb, lbl = f.dailyChecks[qid], f.dailyLabels[qid]
      local x, y, w, h = rect(cb)
      local lx, ly, lw = rect(lbl)
      check(cb:IsShown() and lbl:IsShown(), "daily visible " .. qid .. tag)
      local _, y1 = rect(f.dailyChecks[VP.Daily.QuestOrder[1]])
      local col = (i - 1) % 3
      local row = math.floor((i - 1) / 3)
      check(y == y1 + row * 26, "daily row " .. qid .. tag)
      local xcol = rect(f.dailyChecks[VP.Daily.QuestOrder[col + 1]])
      check(x == xcol, "daily column " .. qid .. tag)
      if col > 0 then
        local prev = rect(f.dailyChecks[VP.Daily.QuestOrder[col]])
        check(x > prev, "daily columns increase" .. tag)
      else
        check(x == 0, "first daily column at left" .. tag)
      end
      check(lx >= x + w and lx + lw <= W, "daily label inside window " .. qid .. tag)
      check(UI.TextWidth(lbl:GetText(), 7) <= lw, "daily label text fits " .. qid .. tag)
      if s2 then
        local _, my = rect(f.dailyToggle.cb)
        check(y >= my + 24 and y + h <= s2.bottom, "daily inside section " .. qid .. tag)
      end
      widgets[#widgets + 1] = cb
      widgets[#widgets + 1] = lbl
    end
    for i = 1, #widgets do
      for j = i + 1, #widgets do
        check(not overlap(widgets[i], widgets[j]), "daily widgets overlap: " .. i .. "," .. j .. tag)
      end
    end
    local last = f.dailyChecks[VP.Daily.QuestOrder[#VP.Daily.QuestOrder]]
    local _, lastY, _, lastH = rect(last)
    check(s2 and s2.bottom == lastY + lastH, "daily section ends after last row" .. tag)
    check(s2 and f.optionsHeight == s2.bottom, "options height follows layout" .. tag)
    for _, qid in ipairs(VP.Daily.QuestOrder) do
      tipLines = {}
      local cb = f.dailyChecks[qid]
      cb:GetScript("OnEnter")(cb)
      check(tipLines[1] == VP.JCDaily.quests[qid].name, "tooltip full name " .. qid .. tag)
    end
  end
  for _, tab in ipairs({ "earn", "ench", "general" }) do
    UI.SelectTab(tab)
    UI.RefreshOptions()
    for _, qid in ipairs(VP.Daily.QuestOrder) do
      check(not f.dailyChecks[qid]:IsShown() and not f.dailyLabels[qid]:IsShown(), "JC daily hidden on " .. tab)
    end
    check(not f.materialsToggle:IsShown(), "JC materials button hidden on " .. tab)
  end
end
VP.Daily.SetQuestEnabled(12958, true)
VP.Planner.BulkOn = function() return false end
UI.SelectTab("jc")
MOCK.skills[1].rank = 374
UI.RefreshOptions()
check(not f.dailyChecks[12958]:IsShown(), "daily grid hidden below 375")
if fails == 0 then print("OK layout123: " .. checks) else os.exit(1) end
