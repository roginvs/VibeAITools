-- VibeProf - UI
-- Draggable launcher button with an action label, compact main window,
-- auction house and trade skill panels. Purchases, crafts and learning only happen
-- from hardware clicks on these buttons.

local VP = _G.VibeProf
local UI = {}
VP.UI = UI

local BUTTON_SIZE = 32
-- Default: just left of VibeExport's bottom-right button (-20, 40).
local DEFAULT_BUTTON = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -62, y = 40 }

local function applyPos(frame, saved, def)
  frame:ClearAllPoints()
  if type(saved) == "table" and saved.point and tonumber(saved.x) and tonumber(saved.y) then
    local ok = pcall(frame.SetPoint, frame, saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
    if ok then return end
    frame:ClearAllPoints()
  end
  frame:SetPoint(def.point, UIParent, def.relPoint, def.x, def.y)
end

local function savePos(frame, key)
  local db = VP.InitDB()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  if point and x and y then
    db[key] = { point = point, relPoint = relPoint or point, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

local function backdrop(f, alpha)
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0, 0, 0, alpha or 0.9)
end

-- Decision ------------------------------------------------------------------
-- Computes what the left click does now and what the label says.

local function buyListSorted(plan, list)
  local out = {}
  for id, n in pairs(list or {}) do
    if n > 0 then table.insert(out, { id = id, count = n }) end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end
UI.SortedList = buyListSorted

-- Next item to buy for the current step: first missing item (by list order).
function UI.NextBuy(plan)
  if not plan or not plan.current then return nil end
  local list = buyListSorted(plan, plan.buyNow)
  return list[1]
end

function UI.Decide(plan)
  local prof = plan.prof
  local P = VP.Planner
  local A = VP.Auction
  local C = VP.Craft
  local d = { click = "window" }

  if plan.state == "learn" then
    if C.TrainerOpen() then
      local i, label = C.NextTrainerService(plan)
      if i then
        d.click = "learn"; d.label = "ЛКМ: выучить " .. tostring(label)
      else
        d.label = "У тренера: выучить " .. prof.name
      end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. prof.name
    end
    d.todo = "Выучи " .. prof.name .. " " .. prof.trainerText .. "."
    return d
  end

  if plan.state == "done" then
    local f = prof.finish
    d.label = "Ювелирка " .. prof.target .. ": " .. (f and f.quest or "готово")
    d.todo = f and f.text or "Цель достигнута."
    return d
  end

  if plan.rankNeeded then
    local r = plan.rankNeeded
    if C.TrainerOpen() then
      local i = C.NextTrainerService(plan)
      if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. r.name
      else d.label = "У тренера: выучить " .. r.name end
    else
      d.label = "Иди " .. prof.trainerText .. ": выучить " .. r.name
    end
    d.todo = "Навык " .. plan.skill .. "/" .. plan.maxRank .. ": выучи ранг «" .. r.name .. "» " .. prof.trainerText .. "."
    return d
  end

  local step = plan.current
  local part = plan.part
  local buy = UI.NextBuy(plan)

  if buy then
    local name = P.ItemName(prof, buy.id)
    if A.IsOpen() then
      local kind = A.NextClickKind(buy.id)
      if kind == "buy" then
        local lot = A.results[1]
        d.click = "buy"
        local prefix = A.confirm and "ЛКМ: подтвердить покупку " or "ЛКМ: купить "
        d.label = prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. " (" .. VP.Money(lot.unit) .. "/шт)"
      else
        d.click = "search"
        d.label = "ЛКМ: найти " .. name .. " ×" .. buy.count
      end
    else
      d.label = "Иди к аукционеру: купить " .. name .. " ×" .. buy.count
    end
    d.todo = "Купи " .. name .. " ×" .. buy.count .. "."
    if part then d.todo = d.todo .. " Потом сделай «" .. part.recipe.name .. "» ×" .. part.crafts .. "." end
    return d
  end

  -- Nothing to buy: craft.
  local spell, needed = C.TargetRecipe(plan)
  local recipe = spell and prof.recipes[spell]
  if recipe then
    local known = P.KnowsRecipe(prof, spell)
    if known == nil and recipe.source ~= "auto" then
      if C.TrainerOpen() and recipe.source == "trainer" then
        local i = C.NextTrainerService(plan)
        if i then d.click = "learn"; d.label = "ЛКМ: выучить " .. recipe.name
        else d.label = "Открой окно профессии: сделать " .. recipe.name end
      elseif recipe.source == "trainer" then
        d.label = "Иди " .. prof.trainerText .. ": выучить " .. recipe.name
      else
        d.label = "Нужен рецепт: " .. recipe.name
      end
      d.todo = "Рецепт «" .. recipe.name .. "»: " .. (recipe.designWhere or ("выучи " .. prof.trainerText)) .. "."
      if C.TradeSkillOpen(prof) then
        -- The window is open, so the recipe list is authoritative.
        local idx = C.FindRecipe(spell)
        if idx then
          d.click = "craft"
          d.label = "ЛКМ: сделать " .. recipe.name .. " ×" .. tostring(needed)
          d.todo = "Сделай «" .. recipe.name .. "» ×" .. tostring(needed) .. " (до навыка " .. tostring(part and part.to or step.step.to) .. ")."
        end
      end
      return d
    end
    if C.TradeSkillOpen(prof) then
      d.click = "craft"
      d.label = "ЛКМ: сделать " .. recipe.name .. " ×" .. tostring(needed)
    else
      d.label = "Открой окно профессии: сделать " .. recipe.name .. " ×" .. tostring(needed)
    end
    d.todo = "Сделай «" .. recipe.name .. "» ×" .. tostring(needed) .. " (до навыка " .. tostring(step.step.to) .. ")."
    return d
  end

  d.label = "VibeProf"
  d.todo = ""
  return d
end

-- Refresh -------------------------------------------------------------------

local function fmtHave(plan, id)
  local b = plan.bags[id] or 0
  local k = plan.bank[id] or 0
  if k > 0 then return b .. "+" .. k .. "б" end
  return tostring(b)
end

function VP.Refresh()
  if not VP.IsActive() then return end
  local db = VP.InitDB()
  local prof = VP.professions[db.prof] or VP.professions.jc
  if VP.Craft.TradeSkillOpen(prof) then VP.Planner.CacheTradeSkill(prof) end
  local plan = VP.Planner.Build(prof.key)
  VP.plan = plan

  -- AH results
  local buy = UI.NextBuy(plan)
  if buy and VP.Auction.IsOpen() then
    if VP.Auction.itemID ~= buy.id then
      VP.Auction.results = nil
    end
    VP.Auction.CollectResults(prof, buy.count)
  end

  local d = UI.Decide(plan)
  -- At a vendor: left click sells finished leveling products.
  plan.sellList, plan.sellItems, plan.sellValue, plan.sellStacks = VP.Sell.BuildList(plan)
  if VP.Sell.IsOpen() and plan.sellStacks > 0 then
    d = { click = "sell", todo = d.todo,
      label = "ЛКМ: продать " .. plan.sellItems .. " вещей от прокачки (~" .. VP.Money(plan.sellValue) .. ")" }
    if plan.sellStacks > VP.Sell.MAX_PER_CLICK then
      d.label = d.label .. ", за раз до " .. VP.Sell.MAX_PER_CLICK .. " стопок"
    end
  end
  VP.decision = d
  UI.UpdateLauncher(d, plan)
  if UI.window and UI.window:IsShown() then UI.UpdateWindow(d, plan) end
  UI.UpdatePanels(d, plan)
end

-- Perform the decided action. Only called from OnClick handlers.
function UI.Perform(d)
  if not VP.IsActive() then return end
  local plan = VP.plan
  if not d or not plan then UI.ToggleWindow(); return end
  local prof = plan.prof
  local msg
  if d.click == "search" then
    local buy = UI.NextBuy(plan)
    if buy then VP.Auction.Search(prof, buy.id) end
  elseif d.click == "buy" then
    local buy = UI.NextBuy(plan)
    VP.Auction.Buy(prof, buy and buy.count or nil)
  elseif d.click == "craft" then
    msg = VP.Craft.DoCraft(plan)
  elseif d.click == "learn" then
    msg = VP.Craft.Learn(plan)
  elseif d.click == "sell" then
    msg = VP.Sell.Sell(plan)
  else
    UI.ToggleWindow()
  end
  if msg then VP.Print(msg) end
  VP.RequestUpdate()
end

-- Action label: word-wrapped, at most 3 lines.
local LABEL_MAX_WIDTH = 220
local LABEL_PAD_X = 6
local LABEL_PAD_Y = 4
local LABEL_MAX_LINES = 3
local LABEL_TEXT_WIDTH = LABEL_MAX_WIDTH - LABEL_PAD_X * 2

local function utf8chars(s)
  local out = {}
  for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
  return out
end

function UI.LabelSegments(text)
  text = tostring(text or "")
  -- Shorten the long trainer location in the compact label; full text is in the tooltip.
  text = text:gsub("Иди к тренеру ювелиров %(Даларан, Тимоти Джонс%)", "К тренеру ювелиров (Даларан)")
  local segs = {}
  if text:find("\n", 1, true) then
    for line in (text .. "\n"):gmatch("(.-)\n") do segs[#segs + 1] = line end
    return segs
  end
  for line in (text .. "\n"):gmatch("(.-)\n") do
    local action = line:match("^ЛКМ: (.*)$")
    if action then
      local main, rest = action:match("^(.-), (за раз до .*)$")
      local cmd, tail = action:match("^(купить %d+ шт%. за .- %d+[%S]*) (.*)$")
      if main then
        segs[#segs + 1] = "ЛКМ: " .. main
        segs[#segs + 1] = rest
      elseif cmd and tail:sub(1, 1) == "(" then
        segs[#segs + 1] = "ЛКМ: " .. cmd
        segs[#segs + 1] = tail
      else
        segs[#segs + 1] = line
      end
    else
      local a, b = line:match("^(.-): (.+)$")
      if a and b then
        segs[#segs + 1] = a
        segs[#segs + 1] = b
      else
        segs[#segs + 1] = line
      end
    end
  end
  return segs
end

function UI.WrapLabel(text, measure, maxWidth, maxLines)
  maxWidth = maxWidth or LABEL_TEXT_WIDTH
  maxLines = maxLines or LABEL_MAX_LINES
  local lines = {}
  for _, seg in ipairs(UI.LabelSegments(text)) do
    local cur = ""
    for word in seg:gmatch("%S+") do
      local candidate = cur == "" and word or (cur .. " " .. word)
      if measure(candidate) <= maxWidth then
        cur = candidate
      else
        if cur ~= "" then lines[#lines + 1] = cur; cur = "" end
        if measure(word) > maxWidth then
          local piece = ""
          for _, c in ipairs(utf8chars(word)) do
            if piece ~= "" and measure(piece .. c) > maxWidth then
              lines[#lines + 1] = piece
              piece = c
            else
              piece = piece .. c
            end
          end
          cur = piece
        else
          cur = word
        end
      end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
  end
  if #lines > maxLines then
    local cs = utf8chars(lines[maxLines])
    while #cs > 0 and measure(table.concat(cs) .. "...") > maxWidth do cs[#cs] = nil end
    local trimmed = table.concat(cs):gsub("%s+$", "")
    for i = #lines, maxLines + 1, -1 do lines[i] = nil end
    lines[maxLines] = trimmed .. "..."
  end
  if #lines == 0 then lines[1] = "" end
  return lines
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

-- Re-anchor the label relative to the button, keeping it inside the screen.
function UI.AnchorLabel()
  local btn = UI.button
  if not btn or not btn.label then return end
  local lab = btn.label

  local right = true -- default position is the bottom-right corner
  local cx, cy = btn:GetCenter()
  local screenW = UIParent:GetWidth() or 0
  local screenH = UIParent:GetHeight() or 0
  local bs = btn:GetEffectiveScale() or 1
  local us = UIParent:GetEffectiveScale() or 1
  local ratio = (us > 0) and (bs / us) or 1

  if type(cx) == "number" and type(cy) == "number" and screenW > 0 then
    cx, cy = cx * ratio, cy * ratio
    right = cx >= screenW / 2
  else
    cx, cy = nil, nil
    local p = VP.InitDB().button
    if type(p) == "table" and type(p.point) == "string" and p.point:find("LEFT", 1, true) then
      right = false
    end
  end

  local lw = lab.layoutWidth or LABEL_MAX_WIDTH
  local lh = lab.layoutHeight or 20
  local below = false
  local dx = 0
  if cx then
    local halfW = ((btn:GetWidth() or BUTTON_SIZE) * ratio) / 2
    local halfH = ((btn:GetHeight() or BUTTON_SIZE) * ratio) / 2
    local top, bottom = cy + halfH, cy - halfH
    if screenH > 0 and top + 4 + lh > screenH and bottom - 4 - lh >= 0 then below = true end
    local left = right and (cx + halfW - lw) or (cx - halfW)
    local fixedLeft = math.max(2, math.min(left, math.max(2, screenW - lw - 2)))
    dx = (fixedLeft - left) / ratio
  end

  lab:ClearAllPoints()
  if below then
    if right then lab:SetPoint("TOPRIGHT", btn, "BOTTOMRIGHT", dx, -4)
    else lab:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", dx, -4) end
  else
    if right then lab:SetPoint("BOTTOMRIGHT", btn, "TOPRIGHT", dx, 4)
    else lab:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", dx, 4) end
  end
  lab.text:SetJustifyH(right and "RIGHT" or "LEFT")
  lab.side = right and "RIGHT" or "LEFT"
end

function UI.SetLauncherText(text)
  local btn = UI.button
  if not btn or not btn.label then return end
  local lab = btn.label
  local function measure(s)
    lab.measure:SetText(s)
    local w = lab.measure:GetStringWidth()
    if type(w) ~= "number" then w = #utf8chars(s) * 6 end
    return w
  end
  local lines = UI.WrapLabel(text, measure)
  local w = 0
  for _, l in ipairs(lines) do w = math.max(w, measure(l)) end
  local tw = math.min(LABEL_TEXT_WIDTH, math.max(28, math.ceil(w) + 2))
  lab.text:SetWidth(LABEL_TEXT_WIDTH)
  lab.text:SetText(table.concat(lines, "\n"))
  lab.text:SetWidth(tw + 2 > LABEL_TEXT_WIDTH and LABEL_TEXT_WIDTH or tw)
  local _, size = lab.text:GetFont()
  local lineH = (type(size) == "number" and size > 0) and (size + 2) or 12
  lab.layoutWidth = math.min(LABEL_MAX_WIDTH, tw + LABEL_PAD_X * 2)
  lab.layoutHeight = #lines * lineH + LABEL_PAD_Y * 2
  lab:SetSize(lab.layoutWidth, lab.layoutHeight)
  UI.AnchorLabel()
end

-- Fill the launcher tooltip. Called on hover and refreshed while hovering.
function UI.ShowLauncherTooltip(self)
  if not VP.IsActive() then return end
  self = self or UI.button
  if not self then return end
  if UI.button and UI.button.label and UI.button.label.side == "LEFT" then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  else
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  end
  GameTooltip:AddLine("VibeProf", 1, 0.7, 0.28)
  local plan, d = VP.plan, VP.decision
  if plan then
    if plan.learned then
      GameTooltip:AddLine(plan.prof.name .. ": " .. plan.skill .. "/" .. plan.maxRank, 1, 1, 1)
    else
      GameTooltip:AddLine(plan.prof.name .. " не изучено", 1, 1, 1)
    end
    if d and d.label then GameTooltip:AddLine(d.label, 1, 0.82, 0, true) end
    if d and d.todo and d.todo ~= "" then GameTooltip:AddLine(d.todo, 1, 1, 1, true) end
    local ctx = UI.ContextLines(d, plan)
    for _, l in ipairs(ctx) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    if not VP.Auction.IsOpen() then
      if VP.Auction.status and d and (d.click == "search" or d.click == "buy") then
        GameTooltip:AddLine(VP.Auction.status, 1, 0.82, 0, true)
      end
      if VP.Auction.spent > 0 then
        GameTooltip:AddLine("Потрачено на аукционе за сессию: " .. VP.Money(VP.Auction.spent), 1, 1, 1)
      end
    end
    if VP.Sell and (VP.Sell.IsOpen() or (plan.sellList and #plan.sellList > 0)) then
      GameTooltip:AddLine("Продажа торговцу:", 1, 0.7, 0.28)
      if plan.sellList and #plan.sellList > 0 then
        for _, e in ipairs(plan.sellList) do
          GameTooltip:AddLine("  " .. e.name .. " ×" .. e.count .. " — " .. VP.Money(e.total), 1, 1, 1)
        end
        GameTooltip:AddLine("Всего: " .. plan.sellItems .. " шт., ~" .. VP.Money(plan.sellValue), 1, 1, 1)
      else
        GameTooltip:AddLine("Нечего продавать из вещей от прокачки.", 1, 1, 1)
      end
    end
  end
  GameTooltip:AddLine("ПКМ: открыть окно. Перетащить: переместить.", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

-- Launcher created below.

-- Launcher ------------------------------------------------------------------

function UI.CreateButton()
  if UI.button then return UI.button end
  local db = VP.InitDB()
  local btn = CreateFrame("Button", "VibeProfButton", UIParent)
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_02")
  icon:SetSize(BUTTON_SIZE - 8, BUTTON_SIZE - 8)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(BUTTON_SIZE + 20, BUTTON_SIZE + 20)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  -- Action label above the button
  local lab = CreateFrame("Frame", "VibeProfLabel", btn)
  lab:SetFrameStrata("MEDIUM")
  lab:SetClampedToScreen(true)
  lab:SetSize(60, 20)
  lab:EnableMouse(false)
  local bg = lab:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(lab)
  bg:SetTexture(0, 0, 0, 0.65)
  lab.bg = bg
  local measure = lab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  measure:SetPoint("TOPLEFT", lab, "TOPLEFT", 0, 0)
  measure:SetAlpha(0)
  measure:SetText("")
  lab.measure = measure
  local fs = lab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER", lab, "CENTER", 0, 0)
  fs:SetWidth(LABEL_TEXT_WIDTH)
  if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
  fs:SetJustifyV("MIDDLE")
  fs:SetText("VibeProf")
  lab.text = fs
  btn.label = lab

  btn:SetScript("OnDragStart", function(self) self:StartMoving() end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePos(self, "button")
    UI.AnchorLabel()
    self.justDragged = true
  end)
  btn:SetScript("OnClick", function(self, mouseButton)
    if self.justDragged then self.justDragged = nil; return end
    if mouseButton == "RightButton" then
      UI.ToggleWindow()
    else
      UI.Perform(VP.decision)
    end
  end)
  btn:SetScript("OnEnter", function(self)
    self.hovered = true
    UI.ShowLauncherTooltip(self)
  end)
  btn:SetScript("OnLeave", function(self)
    self.hovered = false
    GameTooltip:Hide()
  end)

  applyPos(btn, db.button, DEFAULT_BUTTON)
  UI.button = btn
  UI.SetLauncherText("VibeProf")
  return btn
end

function UI.LauncherText(d, plan)
  local text = d and d.label or "VibeProf"
  local trainer, rest = text:match("^(Иди к тренеру ювелиров) %(Даларан, Тимоти Джонс%): (.+)$")
  if trainer then return trainer .. " (Даларан)\n" .. rest end
  local A = VP.Auction
  if not plan then return text end
  if d and (d.click == "search" or d.click == "buy") and A.IsOpen() then
    local buy = UI.NextBuy(plan)
    if buy and A.itemID == buy.id then
      local info = A.scanInfo
      local o = info and info.over
      if not (A.results and #A.results > 0) and o then
        local cmd = o.needPercent <= 1000 and ("/vibeprof cap " .. o.needPercent) or "выше максимума /vibeprof cap 1000"
        return "Дешевле всего: " .. VP.Money(o.unit) .. "/шт\nНа " .. VP.Money(o.excess) .. " выше потолка (+" .. o.excessPercent .. "%)\n" .. cmd
      end
      if d.click == "buy" and A.results and A.results[1] then
        local lot = A.results[1]
        local prefix = A.confirm and "ЛКМ: подтвердить " or "ЛКМ: купить "
        return prefix .. lot.count .. " шт. за " .. VP.Money(lot.buyout) .. "\n" .. lot.name .. ", " .. VP.Money(lot.unit) .. "/шт\nЕщё нужно " .. buy.count .. " шт."
      end
      if A.status and not A.waiting and not A.lastSearchOK then
        return text .. "\n" .. A.status
      end
    end
    if VP.Auction.spent > 0 and d.click == "search" then
      return text .. "\nПотрачено: " .. VP.Money(A.spent)
    end
  end
  if d and d.click == "sell" and plan.sellList and #plan.sellList > 0 then
    local first = plan.sellList[1]
    local second = first.name .. " ×" .. first.count
    if #plan.sellList > 1 then second = second .. " и ещё " .. (#plan.sellList - 1) end
    return "ЛКМ: продать " .. plan.sellItems .. " вещей от прокачки\n~" .. VP.Money(plan.sellValue) .. ": " .. second
  end
  return text
end

function UI.UpdateLauncher(d, plan)
  local btn = UI.button
  if not btn then return end
  UI.SetLauncherText(UI.LauncherText(d, plan))
  if btn.hovered then UI.ShowLauncherTooltip(btn) end
end

-- Main window ---------------------------------------------------------------

local function makeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(text)
  return b
end

function UI.CreateWindow()
  if UI.window then return UI.window end
  local db = VP.InitDB()
  local f = CreateFrame("Frame", "VibeProfFrame", UIParent)
  f:SetSize(420, 540)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, "window") end)
  backdrop(f, 0.95)
  applyPos(f, db.window, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 })

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
  title:SetText("|cffffb347VibeProf|r")
  f.title = title

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

  local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  body:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -30)
  body:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  body:SetJustifyH("LEFT")
  body:SetJustifyV("TOP")
  f.body = body

  local act = makeButton(f, "Действие", 150, 22)
  act:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 10)
  act:SetScript("OnClick", function() UI.Perform(VP.decision) end)
  f.act = act

  local alt = makeButton(f, "Другой рецепт", 120, 22)
  alt:SetPoint("LEFT", act, "RIGHT", 6, 0)
  alt:SetScript("OnClick", function()
    local plan = VP.plan
    if plan and plan.current and #plan.current.step.options > 1 then
      VP.Planner.CycleOption(plan.prof, plan.current.step.id)
      VP.Refresh()
    end
  end)
  f.alt = alt

  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "VibeProfFrame") end
  UI.window = f
  return f
end

local function stepName(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

local function listText(plan, list, title)
  local rows = buyListSorted(plan, list)
  if #rows == 0 then return title .. ": ничего\n" end
  local s = title .. ":\n"
  local sum = 0
  local unknown = false
  for _, r in ipairs(rows) do
    local price = VP.Planner.Price(plan.prof, r.id)
    local ptxt
    if price then
      sum = sum + price * r.count
      ptxt = VP.Money(price) .. "/шт"
    else
      unknown = true
      ptxt = "цена ?"
    end
    s = s .. "  " .. VP.Planner.ItemName(plan.prof, r.id) .. ": докупить " .. r.count .. " (есть " .. fmtHave(plan, r.id) .. "), " .. ptxt .. "\n"
  end
  s = s .. "  Примерно: " .. VP.Money(sum) .. (unknown and " + ?" or "") .. "\n"
  return s
end

function UI.UpdateWindow(d, plan)
  local f = UI.window
  if not f then return end
  local prof = plan.prof
  local s = ""
  if plan.learned then
    s = s .. prof.name .. ": |cffffffff" .. plan.skill .. "/" .. plan.maxRank .. "|r\n"
  else
    s = s .. prof.name .. ": |cffffffffне изучено|r\n"
  end
  if plan.current then
    local st = plan.current
    s = s .. "Шаг " .. st.index .. ": навык " .. st.step.from .. "–" .. st.step.to .. ", " .. stepName(st)
    if #st.step.options > 1 then
      s = s .. "  |cffaaaaaa(вариант " .. st.optionIndex .. "/" .. #st.step.options .. (st.reason == "manual" and ", выбран" or ", авто") .. ")|r"
    end
    s = s .. "\n"
  end
  s = s .. "\n|cffffd100Сейчас:|r " .. (d.todo or "") .. "\n"
  if VP.Auction.IsOpen() then
    local ctx = UI.ContextLines(d, plan)
    for i, l in ipairs(ctx) do
      s = s .. (i == 1 and "|cffffd100" .. l .. "|r" or "  " .. l) .. "\n"
    end
    if d and d.click == "search" and VP.Auction.scanInfo and VP.Auction.scanInfo.over then
      s = s .. "  " .. UI.LauncherText(d, plan):gsub("\n", "\n  ") .. "\n"
    end
  elseif VP.Auction.status then
    s = s .. "|cffffd100Аукцион:|r " .. VP.Auction.status .. "\n"
  end
  s = s .. "\n" .. listText(plan, plan.buyNow, "|cffffd100Купить для этого шага|r ")
  s = s .. "\n" .. listText(plan, plan.buyTotal, "|cffffd100Купить до " .. prof.target .. "|r")
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then s = s .. "Дополнительно сделать: " .. VP.Planner.ItemName(prof, id) .. " ×" .. n .. "\n" end
    end
  end
  if plan.next then
    s = s .. "\n|cffffd100Дальше:|r шаг " .. plan.next.index .. " (" .. plan.next.step.from .. "–" .. plan.next.step.to .. "): " .. stepName(plan.next) .. "\n"
  end
  if (prof.tool) and (plan.owned[prof.tool] or 0) == 0 then
    s = s .. "\n|cffff4040Нет предмета:|r " .. VP.Planner.ItemName(prof, prof.tool) .. " (продаёт торговец товаров для ювелиров)\n"
  end
  if plan.bankCachedAt then
    s = s .. "\n|cff888888Банк учтён по последнему открытию (+Nб).|r"
  else
    s = s .. "\n|cff888888Банк ещё не открывался: вещи в банке не учтены.|r"
  end
  s = s .. "\n|cffffd100Можно продать торговцу|r (готовые вещи от прокачки):\n"
  if plan.sellList and #plan.sellList > 0 then
    for _, e in ipairs(plan.sellList) do
      s = s .. "  " .. e.name .. " ×" .. e.count .. "  " .. VP.Money(e.total) .. "\n"
    end
    s = s .. "  Всего: " .. plan.sellItems .. " шт. примерно за " .. VP.Money(plan.sellValue) .. "\n"
  else
    s = s .. "  ничего\n"
  end
  if VP.Auction.spent > 0 then
    s = s .. "\n|cff888888Потрачено на аукционе: " .. VP.Money(VP.Auction.spent) .. "|r"
  end
  f.body:SetText(s)
  f.act:SetText(d.click == "window" and "Обновить" or (d.label:gsub("^ЛКМ: ", ""):sub(1, 40)))
  if plan.current and #plan.current.step.options > 1 then f.alt:Show() else f.alt:Hide() end
end

function UI.ShowWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  VP.Refresh()
end

function UI.ToggleWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  if f:IsShown() then f:Hide() else UI.ShowWindow() end
end

-- Side panels ---------------------------------------------------------------

local function makePanel(name, anchor, title)
  local p = CreateFrame("Frame", name, UIParent)
  p:SetSize(250, 92)
  p:SetFrameStrata("HIGH")
  backdrop(p, 0.92)
  p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, -10)
  local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -6)
  t:SetText(title)
  local info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -4)
  info:SetPoint("RIGHT", p, "RIGHT", -8, 0)
  info:SetJustifyH("LEFT")
  p.info = info
  local b = makeButton(p, "Действие", 110, 22)
  b:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 8)
  b:SetScript("OnClick", function() UI.Perform(VP.decision) end)
  p.btn = b
  p:Hide()
  return p
end

function UI.UpdatePanels(d, plan)
  if VP.Craft.TradeSkillOpen(plan.prof) and TradeSkillFrame then
    if not UI.tsPanel then UI.tsPanel = makePanel("VibeProfTSPanel", TradeSkillFrame, "|cffffb347VibeProf|r - профессия") end
    local p = UI.tsPanel
    p.info:SetText(d.todo or "")
    p.btn:SetText(d.click == "craft" and "Сделать" or "Окно")
    p:Show()
  elseif UI.tsPanel then
    UI.tsPanel:Hide()
  end

  if VP.Craft.TrainerOpen() and ClassTrainerFrame then
    if not UI.trPanel then UI.trPanel = makePanel("VibeProfTrainerPanel", ClassTrainerFrame, "|cffffb347VibeProf|r - тренер") end
    local p = UI.trPanel
    p.info:SetText(d.todo or "")
    p.btn:SetText(d.click == "learn" and "Выучить нужное" or "Окно")
    p:Show()
  elseif UI.trPanel then
    UI.trPanel:Hide()
  end

end

-- State ---------------------------------------------------------------------

function UI.ApplyState()
  local db = VP.InitDB()
  local active = VP.IsActive()
  if not active then
    if UI.button then UI.button.hovered = false; UI.button:Hide() end
    if UI.window then UI.window:Hide() end
    if UI.tsPanel then UI.tsPanel:Hide() end
    if UI.trPanel then UI.trPanel:Hide() end
    return
  end
  if not UI.button then
    if VP.InCombat() then return end
    UI.CreateButton()
  end
  if db.hidden then UI.button:Hide() else UI.button:Show() end
  VP.RequestUpdate()
end

function UI.ResetPositions()
  local db = VP.InitDB()
  db.button = nil
  db.window = nil
  db.hidden = false
  if UI.button then applyPos(UI.button, nil, DEFAULT_BUTTON); UI.AnchorLabel() end
  if UI.window then applyPos(UI.window, nil, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }) end
end

function UI.Init()
  if VP.InCombat() then return end
  UI.CreateButton()
  UI.CreateWindow()
  UI.ApplyState()
  VP.RequestUpdate()
end
