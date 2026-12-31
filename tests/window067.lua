dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function len(s)
  local n = 0
  for _ in plain(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  return n
end

local regions = {}
local origCreate = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local r = origCreate(kind, name, parent, template)
  r.parent, r.template = parent, template
  regions[#regions + 1] = r
  local function track(k)
    return function(self)
      local c = MOCK.newRegion(k, nil)
      c.parent = self
      regions[#regions + 1] = c
      c.SetJustifyH = function(c2, v) c2.align = v end
      return c
    end
  end
  r.CreateTexture = track("tex")
  r.CreateFontString = track("fs")
  if template == "UIPanelScrollFrameTemplate" and name then
    local bar = MOCK.newRegion("Slider", name .. "ScrollBar")
    bar.parent = r
    bar.SetMinMaxValues = function(self, a, b) self.min, self.max = a, b end
    bar.SetValue = function(self, v) self.value = v end
  end
  return r
end

MOCK.skills = { { name = "Ювелирное дело", rank = 267, max = 300 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local UI = VP.UI
UIParent:SetSize(1920, 1080)
UI.Init()
UI.ShowWindow()
local f = UI.window
local db = VP.InitDB()

-- Bounds relative to the top-left corner of the main window.
local function bounds(w)
  if w == f.child then
    local b = bounds(f.scroll)
    return b and { x = b.x, y = b.y, w = f.child:GetWidth(), h = f.child:GetHeight() }
  end
  if w == f then return { x = 0, y = 0, w = f:GetWidth(), h = f:GetHeight() } end
  local point, rel, relPoint, x, y = w:GetPoint(1)
  if not rel then return nil end
  local base = bounds(rel)
  if not base then return nil end
  x, y = x or 0, y or 0
  local ww, hh = w:GetWidth(), w:GetHeight()
  if not hh then
    local lines = 0
    for line in (plain(w:GetText()) .. "\n"):gmatch("(.-)\n") do
      lines = lines + math.max(1, math.ceil(len(line) * 7 / math.max(20, ww or UI.INNER)))
    end
    hh = lines * 13
  end
  ww = ww or UI.TextWidth(w:GetText(), 7)
  local bx, by
  if point == "TOPLEFT" and relPoint == "TOPLEFT" then
    bx, by = base.x + x, base.y - y
  elseif point == "BOTTOMLEFT" and relPoint == "BOTTOMLEFT" then
    bx, by = base.x + x, base.y + base.h - y - hh
  elseif point == "CENTER" and relPoint == "CENTER" then
    bx, by = base.x + (base.w - ww) / 2 + x, base.y + (base.h - hh) / 2 - y
  elseif point == "LEFT" and relPoint == "LEFT" then
    bx, by = base.x + x, base.y + (base.h - hh) / 2 - y
  else
    return nil
  end
  return { x = bx, y = by, w = ww, h = hh }
end

local function visible(w)
  while w and w ~= f do
    if not w:IsShown() then return false end
    w = w.parent
  end
  return w == f
end
local function desc(w)
  return tostring(w._kind) .. ":" .. plain(w:GetText())
end
local function inside(a, b, tol)
  tol = tol or 0.01
  return a.x >= b.x - tol and a.y >= b.y - tol
    and a.x + a.w <= b.x + b.w + tol and a.y + a.h <= b.y + b.h + tol
end
local function overlap(a, b)
  return a.x < b.x + b.w - 0.01 and b.x < a.x + a.w - 0.01
    and a.y < b.y + b.h - 0.01 and b.y < a.y + a.h - 0.01
end

local function verify(case)
  local W, H = f:GetWidth(), f:GetHeight()
  check(f.scroll._kind == "ScrollFrame" and f.scroll.template == "UIPanelScrollFrameTemplate", case .. ": template scroll frame")
  check(f.child.parent == f.scroll, case .. ": scroll child parent")
  check(f.scrollBar ~= nil, case .. ": scrollbar exists")

  local opts = bounds(f.options)
  local sc = bounds(f.scroll)
  check(opts and sc, case .. ": main bounds resolved")
  if not opts or not sc then return end

  local title = bounds(f.title)
  check(title ~= nil, case .. ": title bound")
  local previous
  for _, mode in ipairs(f.tabList) do
    local tab = f.tabs[mode.id]
    local b = bounds(tab)
    check(tab.parent == f and visible(tab), case .. ": fixed tab " .. mode.id)
    check(b ~= nil, case .. ": tab bound " .. mode.id)
    if b then
      check(title and title.y + title.h <= b.y, case .. ": title above tab " .. mode.id)
      check(b.y + b.h <= sc.y, case .. ": tab above content " .. mode.id)
      check(inside(b, { x = 10, y = 0, w = W - 20, h = H }), case .. ": tab inside window " .. mode.id)
      check(b.w >= len(tab:GetText()) * 7 + 16, case .. ": tab fits text " .. mode.id)
      if previous then check(previous.x + previous.w <= b.x and previous.y == b.y, case .. ": tabs in one row") end
      previous = b
    end
    local active = UI.ViewTab() == mode.id
    check(tab.mark:IsShown() == active and tab.fill:IsShown() == active, case .. ": active highlight " .. mode.id)
  end

  local header = { f.statusTitle, f.headSkill, f.headNow, f.headMoney, f.headAuction, f.statusExtra }
  local last
  for _, w in ipairs(header) do
    if visible(w) then
      local b = bounds(w)
      check(b ~= nil, case .. ": header bound " .. desc(w))
      if b then
        check(w.parent == f.child and b.y >= sc.y, case .. ": status below tabs " .. desc(w))
        check(b.y + b.h <= opts.y + 0.01, case .. ": status above settings " .. desc(w))
        if last then check(last.y + last.h <= b.y + 0.01, case .. ": status order " .. desc(w)) end
        if not f.detail or true then
          if f.alt:IsShown() then
            local al = bounds(f.alt)
            check(al and not overlap(b, al), case .. ": alternate recipe overlap " .. desc(w))
          end
        end
        last = b
      end
    end
  end

  check(f.options.parent == f.child, case .. ": settings scroll with content")
  check(sc.x >= 10 and sc.x + sc.w + 6 + 16 <= W - 10, case .. ": scrollbar inside window")
  check(math.abs(sc.h - f.viewHeight) < 0.01 and sc.h > 0, case .. ": fixed scroll height")
  check(inside(sc, { x = 10, y = 10, w = W - 20, h = H - 20 }), case .. ": scroll inside window")
  check(inside(opts, bounds(f.child)), case .. ": options inside content")
  check(f.scrollBar:IsShown() == (f.contentHeight - f.viewHeight > 0.5), case .. ": scrollbar only for long content")

  local expected = {
    jc = { "bulkMode", "materialsToggle" },
    earn = { "earnMinus", "earnPlus", "cutToggle", "prospectToggle", "enchMatsToggle", "emblemToggle", "emblemMinus" },
    ench = { "junkBtn", "deToggle", "deBuyToggle" },
    general = { "optCap", "sellPriceMode", "bagToggle", "optHelp", "optDebug" },
  }
  for id, keys in pairs(expected) do
    for _, key in ipairs(keys) do
      check(f[key]:IsShown() == (UI.ViewTab() == id), case .. ": " .. key .. " visibility")
    end
  end
  for _, list in ipairs({ f.blocks, f.grid, f.toggles }) do
    for _, w in pairs(list) do
      if visible(w) then
        local b = bounds(w)
        check(b and b.y >= opts.y + opts.h - 0.01, case .. ": details after settings " .. desc(w))
      end
    end
  end

  for i = 1, #f.sections do
    local sec = f.sections[i]
    check(sec.top < sec.bottom, case .. ": section has height " .. i)
    if i < #f.sections then
      check(sec.bottom <= f.sections[i + 1].top, case .. ": section " .. i .. " ends before next")
    else
      check(sec.bottom <= opts.h + 0.01, case .. ": last section inside options")
    end
  end

  local controls = {}
  for _, w in ipairs(regions) do
    if w.parent == f.options and visible(w) and w ~= f.capTimer then
      local b = bounds(w)
      check(b ~= nil, case .. ": option bound " .. desc(w))
      if b then
        check(inside(b, opts), case .. ": option inside panel " .. desc(w)
          .. string.format(" [%.1f,%.1f %.1fx%.1f]", b.x, b.y, b.w, b.h))
        local top = b.y - opts.y
        local home
        for i, sec in ipairs(f.sections) do
          if top >= sec.top - 0.01 and top + b.h <= sec.bottom + 0.01 then home = i end
        end
        check(home ~= nil, case .. ": control stays in one section " .. desc(w)
          .. string.format(" [%.1f..%.1f]", top, top + b.h))
        if w._kind == "Button" then
          local need = len(w:GetText()) * 7
          local small = w == f.bulkMinus or w == f.bulkPlus or w == f.capMinus or w == f.capPlus
          check(b.w >= need + (small and 0 or 16), case .. ": button fits text " .. desc(w) .. " width " .. b.w)
          check(b.x >= 10 and b.x + b.w <= W - 10, case .. ": button inside window " .. desc(w))
        end
        if w._kind ~= "tex" then controls[#controls + 1] = { w = w, b = b } end
      end
    end
  end
  for i = 1, #controls do
    for j = i + 1, #controls do
      local a, b = controls[i], controls[j]
      check(not overlap(a.b, b.b), case .. ": overlapping controls " .. desc(a.w) .. " / " .. desc(b.w))
    end
  end

  for _, w in ipairs(regions) do
    if w.parent == f.child and visible(w) then
      local _, _, _, x, y = w:GetPoint(1)
      check((x or 0) >= 0 and (x or 0) + (w:GetWidth() or 0) <= f.scroll:GetWidth() + 0.01,
        case .. ": content fits scroll width " .. desc(w))
      check(-(y or 0) <= f.contentHeight + 0.01, case .. ": content fits scroll height " .. desc(w))
    end
    if visible(w) and w._kind == "Button" and (w.parent == f or w.parent == f.options) then
      local text = plain(w:GetText())
      check(text ~= "OK" and text ~= "Другой рецепт" and text ~= "Действие", case .. ": removed button absent: " .. text)
    end
  end

  local bulk = VP.Planner.BulkOn()
  for _, w in ipairs({ f.bulkLabel, f.bulkMinus, f.bulkEdit, f.bulkPlus }) do
    check(w:IsShown() == (UI.ViewTab() == "jc" and bulk), case .. ": bulk target visibility")
  end
end

verify("step")
check(f.act == nil, "bottom action button removed")
local _, skillCount = 0, 0
local all = plain(f.fullText)
for _ in all:gmatch("Ювелирное дело: 267/300") do skillCount = skillCount + 1 end
check(skillCount == 1, "skill shown once: " .. skillCount)
check(plain(f.headSkill:GetText()):find("Шаг", 1, true) ~= nil, "header contains step")
check(plain(f.headNow:GetText()):find("Сейчас:", 1, true) == 1, "current action follows header")

local function gridText()
  local out = {}
  for _, c in ipairs(f.grid) do if c:IsShown() then out[#out + 1] = plain(c:GetText()) end end
  return table.concat(out, "\n")
end
local function headerCount()
  local n = 0
  for _, c in ipairs(f.grid) do if c:IsShown() and plain(c:GetText()) == "Материал" then n = n + 1 end end
  return n
end
check(f.toggles.total and f.toggles.total:IsShown() and not f.toggles.total.expanded, "full route collapsed by default")
check(headerCount() == 1, "only current materials shown initially")
f.toggles.total:GetScript("OnClick")(f.toggles.total)
check(f.toggles.total.expanded and headerCount() == 2, "full route expands: " .. gridText())
verify("expanded")
f.toggles.total:GetScript("OnClick")(f.toggles.total)
check(not f.toggles.total.expanded, "full route collapses again")

local coloredOK, aligned = true, true
for i, c in ipairs(f.grid) do
  if c:IsShown() and c:GetText() ~= nil then
    local txt = c:GetText()
    -- Header rows are gold labels.
    if not txt:find("|cffffd100", 1, true) then
      if (txt:find("|cffff4040", 1, true) or txt:find("|cff40ff40", 1, true)) then
        local _, _, _, x = c:GetPoint(1)
        if x ~= UI.MATERIAL_COLS[5].x + 6 then coloredOK = false end
      end
    end
    for k = 2, #UI.MATERIAL_COLS do
      local _, _, _, x = c:GetPoint(1)
      if x == UI.MATERIAL_COLS[k].x + 6 and c.align ~= "RIGHT" then aligned = false end
    end
  end
end
check(coloredOK, "only buy column is red or green")
check(aligned, "numeric columns are right aligned")

-- Sale table and conditional controls.
local sales = {
  { id = 1, name = "Рубиновая подвеска огня", count = 10, sell = 10, vendor = 6420, market = 18600, where = "ah" },
  { id = 2, name = "Простое опаловое кольцо", count = 7, sell = 7, vendor = 8375, market = 40300, where = "ah" },
  { id = 3, name = "Простое малахитовое кольцо", count = 2, sell = 2, vendor = 100, where = "vendor" },
  { id = 4, name = "Бронзовая оправа", count = 3, sell = 3, vendor = 200, where = "vendor" },
}
for i, st in ipairs(sales) do st.bag, st.slot = 0, i end
VP.Sell.Surplus = function() return { sales[1], sales[2] }, { sales[3], sales[4] } end
UI.SelectTab("general")
VP.Refresh()
check(#f.sellRows == 4, "sale rows collected")
check(plain(f.sellCells[1]:GetText()) == "Предмет" and plain(f.sellCells[5]:GetText()) == "куда", "sale table headers")
check(plain(f.sellCells[7]:GetText()) == "10" and f.sellCells[7].align == "RIGHT", "sale quantity right aligned")
verify("sales")

AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
AuctionFrame:Show()
MOCK.fire("AUCTION_HOUSE_SHOW")
VP.Refresh()
VP.Auction.itemID = 3577
VP.Auction.results = nil
VP.Auction.scanInfo = { over = { needPercent = 1000, unit = 100000 } }
-- Keep the suggested cap visible for the layout check.
local realCapRefresh = UI.RefreshOptions
UI.RefreshOptions = function()
  realCapRefresh()
  f.optRaise.value = 1000
  f.optRaise:SetText("Поднять потолок до 1000%")
  f.optRaise:Show()
end
VP.Refresh()
check(f.optRaise:IsShown(), "raise cap visible")
verify("auction")
UI.SelectTab("jc")
check(plain(f.headAuction:GetText()):find("Аукцион", 1, true) ~= nil, "auction info in header")
verify("auction jc")

f.bulkMode:GetScript("OnClick")(f.bulkMode)
check(VP.Planner.BulkOn(), "switch to bulk")
verify("bulk")
check(f.toggles.total.expanded and plain(f.toggles.total.text:GetText()):find("Материалы до", 1, true) ~= nil,
  "bulk materials shown to target")

local running = true
VP.Mail.OpenAllRunning = function() return running end
VP.Mail.OpenAllProgress = function() return 0, 1 end
UI.UpdateWindow(VP.decision, VP.plan)
verify("bulk and mail")
f.bulkMode:GetScript("OnClick")(f.bulkMode)
UI.UpdateWindow(VP.decision, VP.plan)
verify("step and mail")
running = false
UI.RefreshOptions = realCapRefresh
AuctionFrame:Hide()
MOCK.fire("AUCTION_HOUSE_CLOSED")

UIParent:SetHeight(600)
VP.Refresh()
verify("small screen")
UIParent:SetHeight(1080)
VP.Refresh()

UI.ShowDetail("debug")
verify("detail")
local d, o = bounds(f.detail), bounds(f.scroll)
check(d and d.y == o.y and d.y + d.h <= f:GetHeight(), "detail panel stays below tabs and inside window")
UI.CloseDetail()

-- Service buttons wrap when the available width is smaller.
local savedInner = UI.INNER
UI.SelectTab("general")
UI.INNER = 400
local endY = UI.FlowButtons(f.options, f.serviceButtons, 0)
check(endY > 22, "buttons wrap to another row in a narrow area")
UI.INNER = savedInner
VP.Refresh()

-- Cap saves automatically.
VP.Print = function() end
local edit = f.optEdit
local focus = false
edit.HasFocus = function() return focus end
edit.ClearFocus = function(self)
  if focus then
    focus = false
    self:GetScript("OnEditFocusLost")(self)
  end
end
local function typeText(v)
  focus = true
  edit:SetText(v)
  edit:GetScript("OnTextChanged")(edit)
end
local function tick(dt)
  local h = f.capTimer:GetScript("OnUpdate")
  if h then h(f.capTimer, dt) end
end

UI.ApplyCapFromOptions(200)
f.capPlus:GetScript("OnClick")(f.capPlus)
check(db.capPercent == 250, "plus saves immediately")
f.capMinus:GetScript("OnClick")(f.capMinus)
check(db.capPercent == 200, "minus saves immediately")

typeText("350")
check(db.capPercent == 200, "typing waits for debounce")
tick(0.2)
check(db.capPercent == 200, "not saved before delay")
tick(0.4)
check(db.capPercent == 350, "typed value saved after delay")
check(focus, "debounced save keeps focus")

typeText("400")
edit:GetScript("OnEnterPressed")(edit)
check(db.capPercent == 400 and not focus, "Enter saves and leaves field")

typeText("450")
edit:ClearFocus()
check(db.capPercent == 450, "focus lost saves")

typeText("5000")
tick(1)
check(db.capPercent == 1000, "over maximum clamped")
typeText("20")
edit:ClearFocus()
check(db.capPercent == 100, "under minimum clamped")

typeText("abc")
edit:ClearFocus()
check(db.capPercent == 100 and edit:GetText() == "100", "invalid text restores saved value")

typeText("700")
edit:GetScript("OnEscapePressed")(edit)
tick(1)
check(db.capPercent == 100, "escape cancels pending edit")

typeText("600")
f:Hide()
f:GetScript("OnHide")(f)
check(db.capPercent == 600, "closing window saves pending edit")

-- Every tab, including long content and persisted selection.
UI.ShowWindow()
UI.SelectTab("jc")
local dbTabs = VP.InitDB()
for _, id in ipairs({ "jc", "earn", "ench" }) do
  f.tabs[id]:GetScript("OnClick")(f.tabs[id])
  check(dbTabs.tab == id and UI.ViewTab() == id, "tab selects mode " .. id)
  VP.Refresh()
  verify("tab " .. id)
end
f.tabs.general:GetScript("OnClick")(f.tabs.general)
check(dbTabs.tab == "ench" and dbTabs.optionsGeneral == true, "general tab keeps active mode and is saved")
check(UI.ViewTab() == "general", "saved general tab is shown")
verify("general")
VP.Mail.AddRecord(36929, 2, "layout-test")
VP.Refresh()
local mailText = ""
for _, t in ipairs(f.extraTexts) do if visible(t) then mailText = mailText .. plain(t:GetText()) end end
check(mailText:find("x2", 1, true) ~= nil and f.clearTransit:IsShown(), "general shows in-transit mail and clear button")
verify("general mail")
f.tabs.earn:GetScript("OnClick")(f.tabs.earn)
local cut = VP.Earn.StrategyOn("cuts")
f.cutToggle:GetScript("OnClick")(f.cutToggle)
check(VP.Earn.StrategyOn("cuts") == not cut, "cutting strategy toggles")
f.cutToggle:GetScript("OnClick")(f.cutToggle)
f.tabs.ench:GetScript("OnClick")(f.tabs.ench)
f.deToggle:GetScript("OnClick")(f.deToggle)
check(dbTabs.enchDEOff == true and #VP.Enchant.DisenchantCandidates(VP.plan) == 0, "disenchanting can be disabled")
f.deToggle:GetScript("OnClick")(f.deToggle)
f.tabs.jc:GetScript("OnClick")(f.tabs.jc)
local original = VP.decision
local longDecision = {}
for k, v in pairs(original) do longDecision[k] = v end
longDecision.nextActions = { string.rep("длинное действие ", 60) }
UIParent:SetHeight(600)
UI.UpdateWindow(longDecision, VP.plan)
verify("long content")
check(f.scrollBar:IsShown(), "long content enables scrolling")
UIParent:SetHeight(1080)
VP.Refresh()

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
