-- VibeAITools - UI
-- Draggable launcher button, compact main window.
-- Purchases, crafts and learning only happen from hardware clicks.

local VP = _G.VibeProf
VP.UI = VP.UI or {}
local UI = VP.UI

local BUTTON_SIZE = 45 -- 2x area of old 32
-- Default: just left of VibeExport's bottom-right button (-20, 40).
UI._DEFAULT_BUTTON = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -62, y = 40 }

function UI._applyPos(frame, saved, def)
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

function UI._backdrop(f, alpha)
  f:SetBackdrop({
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropColor(0.05, 0.05, 0.07, alpha or 0.97)
end

-- Launcher ------------------------------------------------------------------

function UI.CreateButton()
  if UI.button then return UI.button end
  local db = VP.InitDB()
  local btn = CreateFrame("Button", "VibeAIToolsButton", UIParent, "SecureActionButtonTemplate")
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetMovable(true)
  btn:SetClampedToScreen(true)
  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local icon = btn:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(BUTTON_SIZE * 0.72, BUTTON_SIZE * 0.72)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  -- round icon so square corners don't stick out of the round border
  if not (SetPortraitToTexture and pcall(SetPortraitToTexture, icon, "Interface\\Icons\\INV_Misc_Gem_02")) then
    icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_02")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(BUTTON_SIZE * 52 / 32, BUTTON_SIZE * 52 / 32)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  btn.icon = icon
  btn.border = border

  btn:SetScript("OnDragStart", function(self) self:StartMoving() end)
  btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePos(self, "button")
    self.justDragged = true
  end)
  -- Before the secure click: if the profession window is already open, do not
  -- cast the profession spell again. A stale spell attribute survives until /reload
  -- if the button was not refreshed after the window opened.
  btn:SetScript("PreClick", function(self, mouseButton)
    self._preClickRan = nil
    self._wasOpenBeforeClick = nil
    if mouseButton ~= "LeftButton" then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if VP.InCombat and VP.InCombat() then return end
    self._preClickRan = true
    if VP.IsActive() then VP.Refresh() end
    local plan = VP.plan
    local prof = plan and plan.prof
    self._wasOpenBeforeClick = prof and VP.Craft.TradeSkillOpen(prof) or false
    local mailOpen = MailFrame and MailFrame.IsShown and MailFrame:IsShown()
    if mailOpen and (self.secureOpen or self.secureDesign or self:GetAttribute("type1") ~= nil) then
      self:SetAttribute("type1", nil)
      self:SetAttribute("spell1", nil)
      self:SetAttribute("item1", nil)
      self.secureOpen = false
      self.secureSpell = nil
      self.secureDesign = nil
      if VP.Debug then VP.Debug.Add("cleared secure attribute while mailbox is open") end
    end
    if self._wasOpenBeforeClick and (self.secureOpen or self:GetAttribute("type1") == "spell") then
      self:SetAttribute("type1", nil)
      self:SetAttribute("spell1", nil)
      self.secureOpen = false
      self.secureSpell = nil
      if VP.Debug then VP.Debug.Add("cleared stale open-profession attribute") end
    end
  end)

  -- PostClick keeps the secure template's own click handler intact.
  btn:SetScript("PostClick", function(self, mouseButton)
    if self.justDragged then self.justDragged = nil; return end
    local clickType1 = self.GetAttribute and self:GetAttribute("type1")
    local clickMacro = self.GetAttribute and self:GetAttribute("macrotext1")
    local clickTBag = self.GetAttribute and self:GetAttribute("target-bag1")
    local clickTSlot = self.GetAttribute and self:GetAttribute("target-slot1")
    local ok, err = pcall(function()
      if mouseButton == "RightButton" then
        UI.ToggleWindow()
      elseif self.secureDesign and not (MailFrame and MailFrame.IsShown and MailFrame:IsShown()) then
        local use = self.secureDesign
        local plan = VP.plan
        UI.DesignPending = { id = use.id, spell = use.spell }
        local name = plan and VP.Planner.ItemName(plan.prof, use.id) or "эскиз"
        UI.ShowHint("Дождись сообщения об изучении: " .. name .. ", затем нажми ЛКМ по VibeAITools")
        VP.RequestUpdate()
        return
      elseif self.secureOpen and VP.decision and VP.decision.openJC
          and not (MailFrame and MailFrame.IsShown and MailFrame:IsShown())
          and (self._preClickRan and not self._wasOpenBeforeClick
            or (not self._preClickRan and not (VP.plan and VP.Craft.TradeSkillOpen(VP.plan.prof)))) then
        -- The secure attribute opens the profession window.
        local plan = VP.plan
        if plan and plan.part then
          local part = plan.part
          if VP.Planner.KnowsRecipe(plan.prof, part.spell) then
            UI.ShowHint("В окне ювелирного дела: нажми ЛКМ по VibeAITools, чтобы сделать " .. part.recipe.name .. " x" .. part.crafts)
          else
            UI.ShowHint("В окне ювелирного дела: проверь, изучен ли рецепт " .. part.recipe.name)
          end
        else
          UI.ShowHint(UI.Instruction(VP.decision, plan))
        end
        return
      else
        if VP.IsActive() then VP.Refresh() end
        local d = VP.decision
        if VP.Debug then
          if clickType1 or clickMacro then
            local extra = (clickTSlot ~= nil) and (" target=" .. tostring(clickTBag or "inv") .. ":" .. tostring(clickTSlot)) or ""
            VP.Debug.Add("клик атрибуты: type1=" .. tostring(clickType1) .. " macrotext1=" .. tostring(clickMacro and tostring(clickMacro):gsub("\n", " | ")) .. extra)
          end
          VP.Debug.Add("клик " .. tostring(mouseButton) .. ": " .. tostring(d and d.click)
            .. (d and d.openJC and " openJC" or "")
            .. " " .. tostring(d and d.label or ""))
        end
        UI.Perform(d)
        if VP.Debug then
          VP.Debug.Add("клик результат: " .. tostring(VP.decision and VP.decision.click)
            .. " " .. tostring(VP.decision and VP.decision.label or ""))
        end
      end
    end)
    if not ok then
      VP.RecordError("клик", err)
      VP.Print("|cffff4040Ошибка клика:|r " .. tostring(err))
      UI.ShowHint("Ошибка клика: " .. tostring(err))
    end
  end)
  btn:SetScript("OnEnter", function(self)
    local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
    if VP.Debug and VP.Debug.NoteEnter then VP.Debug.NoteEnter() end
    self.hovered = true
    -- 0.13.2: hover does O(1) cached display; events drive VP.Refresh(), never hover.
    if VP.IsActive() and not VP.decision and VP.Refresh then VP.Refresh() end
    UI.ShowLauncherTooltip(self)
    if t0 and VP.Debug and VP.Debug.NoteSlow then
      VP.Debug.NoteSlow("OnEnter", VP.Debug.NowMs() - t0)
    end
  end)
  btn:SetScript("OnLeave", function(self)
    if UI.HideLauncherTooltip then UI.HideLauncherTooltip() end
    self.hovered = false
    GameTooltip:Hide()
  end)
  btn:SetScript("OnHide", function(self)
    if UI.HideLauncherTooltip and self.hovered then UI.HideLauncherTooltip() end
    self.hovered = false
  end)

  for _, name in ipairs({ "PreClick", "PostClick" }) do
    local handler = btn:GetScript(name)
    btn:SetScript(name, function(...) return VP.WithClick(handler, ...) end)
  end

  UI._applyPos(btn, db.button, UI._DEFAULT_BUTTON)
  UI.button = btn
  UI.UpdateLauncher(VP.decision, VP.plan)
  return btn
end

function UI.LauncherText(d, plan)
  local text = d and d.label or "VibeAITools"
  local trainer, rest = text:match("^(Иди к тренеру ювелиров) %(Даларан, Тимоти Джонс%): (.+)$")
  if trainer then return trainer .. " (Даларан)\n" .. rest end
  local A = VP.Auction
  if not plan then return text end
  if d and d.click == "unavailable" and A.IsOpen() then
    local u = d.unavailable or (d.buy and A.UnavailableInfo and A.UnavailableInfo(d.buy.id))
    local o = u and u.info and u.info.over
    if o then
      local cmd = o.needPercent <= 1000 and ("Поднять потолок до " .. o.needPercent .. "%: ПКМ по кнопке -> Общие") or "Цена выше максимального потолка 1000%: ПКМ по кнопке -> Общие"
      return "Дешевле всего: " .. VP.Money(o.unit) .. "/шт\nНа " .. VP.Money(o.excess) .. " выше потолка (+" .. o.excessPercent .. "%)\n" .. cmd
    end
    return (u and u.status) or text
  end
  if d and (d.click == "search" or d.click == "buy") and A.IsOpen() then
    local buy = UI.NextBuy(plan)
    if buy and A.itemID == buy.id then
      local info = A.scanInfo
      local o = info and info.over
      if not (A.results and #A.results > 0) and o then
        local cmd = o.needPercent <= 1000 and ("Поднять потолок до " .. o.needPercent .. "%: ПКМ по кнопке -> Общие") or "Цена выше максимального потолка 1000%: ПКМ по кнопке -> Общие"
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
    local second = first.name .. " x" .. first.count
    if #plan.sellList > 1 then second = second .. " и ещё " .. (#plan.sellList - 1) end
    return "ЛКМ: продать " .. plan.sellItems .. " " .. VP.Plural(plan.sellItems, "вещь", "вещи", "вещей") .. " от прокачки\n~" .. VP.Money(plan.sellValue) .. ": " .. second
  end
  return text
end

function UI.HasAction(d)
  local c = d and d.click
  return c == "search" or c == "buy" or c == "craft" or c == "learn" or c == "sell" or c == "mail"
    or c == "bscraft" or c == "bslearn" or c == "bsvendor"
    or (d and d.openJC) or c == "estimate" or c == "design"
end

-- Secure attributes: left click opens Jewelcrafting only when that is the next action.
function UI.UpdateSecure(d, plan)
  local btn = UI.button
  if not btn or not btn.SetAttribute then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if VP.InCombat() then return end
  if VP.Start and VP.Start.On() then
    -- 0.13.0: passive mode, no secure action on LMB.
    btn:SetAttribute("type1", nil)
    btn:SetAttribute("macrotext1", nil)
    btn:SetAttribute("spell1", nil)
    btn:SetAttribute("item1", nil)
    btn:SetAttribute("target-bag1", nil)
    btn:SetAttribute("target-slot1", nil)
    btn.secureMacro, btn.secureOpen, btn.secureDesign = false, false, nil
    return
  end

  -- 0.10.0: prospecting and combining daily quest items via a secure macro.
  if d and (d.click == "prospect" or d.click == "dailycombine" or (d.click == "cookdaily" and d.cookOpen)) and VP.IsActive() then
    local macro
    if d.click == "cookdaily" then macro = VP.CookDaily and VP.CookDaily.Macro(d)
    elseif d.click == "prospect" then macro = VP.Prospect and VP.Prospect.Macro(d)
    else macro = VP.Daily and VP.Daily.Macro(d) end
    if macro then
      btn:SetAttribute("item1", nil)
      btn:SetAttribute("spell1", nil)
      btn:SetAttribute("type1", "macro")
      btn:SetAttribute("macrotext1", macro)
      btn:SetAttribute("target-bag1", nil)
      btn:SetAttribute("target-slot1", nil)
      btn.secureMacro = true
      btn.secureOpen = false
      btn.secureDesign = nil
      return
    end
  end
  -- Enchanting: targeted spells via a secure macro, applied to a bag or inventory slot.
  if d and (d.click == "enchde" or d.click == "enchenchant" or d.click == "enchown") and VP.IsActive() and VP.Enchant then
    local macro, tBag, tSlot = VP.Enchant.Macro(d)
    if macro then
      btn:SetAttribute("item1", nil)
      btn:SetAttribute("spell1", nil)
      btn:SetAttribute("type1", "macro")
      btn:SetAttribute("macrotext1", macro)
      btn:SetAttribute("target-bag1", tBag)
      btn:SetAttribute("target-slot1", tSlot)
      btn.secureMacro = true
      btn.secureOpen = false
      btn.secureDesign = nil
      -- Arm REPLACE_ENCHANT auto-confirm before the click: the macro runs before PostClick.
      if VP.Enchant.ArmReplace then VP.Enchant.ArmReplace(d) end
      local sig = macro .. "|" .. tostring(tBag) .. "|" .. tostring(tSlot)
      if VP.Debug and btn.loggedMacro ~= sig then
        btn.loggedMacro = sig
        local extra = (tSlot ~= nil) and (" target=" .. tostring(tBag or "inv") .. ":" .. tostring(tSlot)) or ""
        VP.Debug.Add("secure macro " .. tostring(d.click) .. ": " .. macro:gsub("\n", " | ") .. extra)
      end
      return
    end
  end
  if VP.Enchant and VP.Enchant.ArmReplace then VP.Enchant.ArmReplace(nil) end
  if btn.secureMacro then
    btn:SetAttribute("macrotext1", nil)
    btn:SetAttribute("target-bag1", nil)
    btn:SetAttribute("target-slot1", nil)
    btn:SetAttribute("type1", nil)
    btn.secureMacro = nil
  end
  local use = d and d.click == "design" and d.useDesign and VP.IsActive() and d.useDesign
  if use then
    local bag, slot = UI.FindDesign(use.id)
    if bag then
      btn:SetAttribute("spell1", nil)
      btn:SetAttribute("type1", "item")
      btn:SetAttribute("item1", tostring(bag) .. " " .. tostring(slot))
      btn.secureOpen = false
      btn.secureSpell = nil
      btn.secureDesign = { id = use.id, spell = use.spell, bag = bag, slot = slot }
      return
    end
  end
  if btn.secureDesign or btn:GetAttribute("item1") ~= nil then
    btn:SetAttribute("item1", nil)
    btn:SetAttribute("type1", nil)
    btn.secureDesign = nil
  end

  local want = d and d.openJC and VP.IsActive()
  if want then
    local openProf = (plan and plan.prof) or VP.professions.jc
    local name = VP.Safe(GetSpellInfo, (openProf and openProf.openSpell) or 25229)
    if type(name) ~= "string" or name == "" then
      name = (plan and plan.prof and plan.prof.name) or "Ювелирное дело"
    end
    if btn.secureOpen and btn.secureSpell == name then return end
    btn:SetAttribute("type1", "spell")
    btn:SetAttribute("spell1", name)
    btn.secureOpen = true
    btn.secureSpell = name
  elseif btn.secureOpen or btn:GetAttribute("type1") ~= nil then
    btn:SetAttribute("type1", nil)
    btn:SetAttribute("spell1", nil)
    btn.secureOpen = false
    btn.secureSpell = nil
  end
end

function UI.WaitState(d)
  if VP.Mail and VP.Mail.OpenAllRunning and VP.Mail.OpenAllRunning() then
    local done, total = VP.Mail.OpenAllProgress()
    return { left = tostring(done) .. "/" .. tostring(total), why = "забираю почту" }
  end
  local wait = VP.Auction and VP.Auction.WaitState and VP.Auction.WaitState()
  if wait then return wait end
  if d and d.designLocked then
    return { left = "...", why = "слот с эскизом заблокирован" }
  end
  return nil
end

function UI.UpdateLauncher(d, plan)
  local btn = UI.button
  if not btn then return end
  local wait = UI.WaitState(d)
  if wait then
    btn.actionAvailable = false
    btn.waiting = true
    if not btn.waitText then
      local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
      btn.waitText = fs
    end
    btn.waitText:SetText(tostring(wait.left))
    btn.waitText:Show()
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    local pulse = 0.55 + 0.45 * math.abs(math.sin((GetTime and GetTime() or 0) * 4))
    btn.border:SetVertexColor(1, 0.55 * pulse + 0.25, 0.05)
    if not btn.waitPulse then
      btn.waitPulse = true
      btn:SetScript("OnUpdate", function(self)
        local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
        if VP.InGroupInstance() then
          self.waitPulse = nil
          self.waiting = nil
          self:SetScript("OnUpdate", nil)
          if self.waitText then self.waitText:Hide() end
          return
        end
        if not self.waiting then
          self.waitPulse = nil
          self:SetScript("OnUpdate", nil)
          return
        end
        local w = UI.WaitState(VP.decision)
        if not w then
          self.waiting = nil
          self.waitPulse = nil
          self:SetScript("OnUpdate", nil)
          if self.waitText then self.waitText:Hide() end
          UI.UpdateLauncher(VP.decision, VP.plan)
          return
        end
        if self.waitText then self.waitText:SetText(tostring(w.left)) end
        local pulse2 = 0.55 + 0.45 * math.abs(math.sin((GetTime and GetTime() or 0) * 4))
        self.border:SetVertexColor(1, 0.45 * pulse2 + 0.2, 0.05)
        if t0 and VP.Debug and VP.Debug.NoteSlow then
          VP.Debug.NoteSlow("Launcher.OnUpdate", VP.Debug.NowMs() - t0)
        end
      end)
    end
    return
  end
  btn.waiting = nil
  if btn.waitPulse then
    btn.waitPulse = nil
    btn:SetScript("OnUpdate", nil)
  end
  if btn.waitText then btn.waitText:Hide() end
  local shown = UI.Instruction(d, plan)
  local done = UI.DoneHere(d, plan, UI._baseInstruction and shown or shown)
  if done and type(shown) == "string" and shown:find("^Хватит:", 1) then
    if not btn.doneFlash then
      btn.doneFlash = (GetTime and GetTime() or 0) + 1.2
    end
  else
    btn.doneFlash = nil
  end
  if btn.doneFlash and (GetTime and GetTime() or 0) < btn.doneFlash then
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    btn.border:SetVertexColor(0.2, 1, 0.25)
    if not btn.doneFlashTimer then
      btn.doneFlashTimer = true
      btn:SetScript("OnUpdate", function(self)
        local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
        if VP.InGroupInstance() then
          self.doneFlashTimer = nil
          self.doneFlash = nil
          self:SetScript("OnUpdate", nil)
          return
        end
        if not self.doneFlash or (GetTime and GetTime() or 0) >= self.doneFlash then
          self.doneFlashTimer = nil
          self:SetScript("OnUpdate", nil)
          UI.UpdateLauncher(VP.decision, VP.plan)
        end
        if t0 and VP.Debug and VP.Debug.NoteSlow then
          VP.Debug.NoteSlow("Launcher.OnUpdate", VP.Debug.NowMs() - t0)
        end
      end)
    end
    return
  end
  if btn.doneFlashTimer then
    btn.doneFlashTimer = nil
    btn:SetScript("OnUpdate", nil)
  end
  local available = UI.HasAction(d)
  btn.actionAvailable = available
  if available then
    btn.icon:SetAlpha(1)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
    btn.border:SetAlpha(1)
    btn.border:SetVertexColor(1, 0.88, 0.4)
  else
    btn.icon:SetAlpha(0.55)
    if btn.icon.SetDesaturated then btn.icon:SetDesaturated(true) end
    btn.border:SetAlpha(0.65)
    btn.border:SetVertexColor(0.65, 0.65, 0.65)
  end
end

-- Main window ---------------------------------------------------------------

function UI._makeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(text)
  return b
end

UI.WIN_W = 720
UI.PAD = 14
UI.INNER = UI.WIN_W - UI.PAD * 2
local CONTENT_W = 668
UI.CONTENT_W = CONTENT_W
UI.SCROLL_TOP = 80

function UI.TextWidth(text, px)
  text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local n = 0
  for _ in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  return n * (px or 7)
end

function UI.ButtonWidth(b)
  local w = UI.TextWidth(b:GetText(), 7)
  local fs = b.GetFontString and b:GetFontString()
  if type(fs) == "table" and fs.GetStringWidth then
    local actual = fs:GetStringWidth()
    if type(actual) == "number" and actual > w then w = actual end
  end
  return math.ceil(w + 24)
end

function UI.Place(widget, parent, x, y, w, h)
  widget:ClearAllPoints()
  widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  if w and h then widget:SetSize(w, h)
  elseif w then widget:SetWidth(w) end
end

function UI.FlowButtons(parent, list, y)
  local x, any = 0, false
  local limit = UI.INNER
  if UI.window and parent == UI.window.options then limit = math.min(limit, CONTENT_W) end
  for _, b in ipairs(list) do
    if b:IsShown() then
      local w = math.min(limit, UI.ButtonWidth(b))
      if x > 0 and x + w > limit then
        x = 0
        y = y + 28
      end
      UI.Place(b, parent, x, y, w, 22)
      x = x + w + 6
      any = true
    end
  end
  if any then return y + 22 end
  return y
end

local function wheelContent(_, delta)
  local f = UI.window
  if not f then return end
  local cur = f.scroll.GetVerticalScroll and f.scroll:GetVerticalScroll()
  if type(cur) ~= "number" then cur = f.offset or 0 end
  UI.ScrollWindow(cur - (delta or 0) * 42)
end
UI.WheelContent = wheelContent

function UI.CreateWindow()
  if UI.window then return UI.window end
  local db = VP.InitDB()
  local f = CreateFrame("Frame", "VibeAIToolsFrame", UIParent)
  f:SetSize(UI.WIN_W, 640)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, "window") end)
  UI._backdrop(f, 0.95)
  UI._applyPos(f, db.window, { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 })

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  UI.Place(close, f, UI.WIN_W - 34, 6, 28, 28)
  f.close = close

  local scroll = CreateFrame("ScrollFrame", "VibeAIToolsScrollFrame", f, "UIPanelScrollFrameTemplate")
  scroll:SetSize(668, 160)
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", UI.PAD, -120)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(668, 160)
  scroll:SetScrollChild(child)
  scroll:EnableMouseWheel(true)
  f.scroll = scroll
  f.child = child
  f.offset = 0
  f.scrollBar = _G["VibeAIToolsScrollFrameScrollBar"]
  scroll:SetScript("OnMouseWheel", wheelContent)
  if scroll.HookScript then
    scroll:HookScript("OnVerticalScroll", function(_, offset)
      if type(offset) == "number" then f.offset = offset end
    end)
  end

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.title:SetJustifyH("LEFT")
  f.title:SetText("|cffffb347VibeAITools|r" .. (VP.version and (" |cffaaaaaa" .. tostring(VP.version) .. "|r") or ""))
  UI.Place(f.title, f, UI.PAD, 12, UI.INNER - 36, 22)

  local function headerLine(font)
    local fs = child:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWidth(CONTENT_W)
    return fs
  end
  f.headSkill = headerLine("GameFontNormal")
  f.headMoney = headerLine("GameFontHighlightSmall")
  f.headNow = headerLine("GameFontHighlight")
  f.headAuction = headerLine("GameFontHighlightSmall")

  local alt = CreateFrame("Button", nil, child)
  local altText = alt:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  altText:SetPoint("CENTER", alt, "CENTER", 0, 0)
  altText:SetText("|cff66ccff[другой рецепт]|r")
  alt.text = altText
  alt:SetScript("OnClick", function()
    local ok, err = pcall(function()
      local plan = VP.plan
      if VP.IsActive() and plan and plan.current and #plan.current.step.options > 1 then
        VP.Planner.CycleOption(plan.prof, plan.current.step.id)
        VP.Refresh()
      end
    end)
    if not ok then VP.RecordError("клик", err) end
  end)
  alt:Hide()
  f.alt = alt

  f.blocks = {}
  f.grid = {}
  f.toggles = {}

  UI.window = f
  UI.CreateOptions(f)

  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", wheelContent)
  f:SetScript("OnHide", function()
    if UI.CommitCapEdit then UI.CommitCapEdit() end
    if f.detail then UI.CloseDetail() end
  end)
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "VibeAIToolsFrame") end
  return f
end

local function stepName(sp)
  local names = {}
  for _, p in ipairs(sp.parts) do table.insert(names, p.recipe.name) end
  return table.concat(names, " + ")
end

UI.PANEL_H = 320
local COLS = {
  { title = "Материал", x = 0,   w = 280, align = "LEFT" },
  { title = "нужно",    x = 280, w = 56,  align = "RIGHT" },
  { title = "есть",     x = 336, w = 52,  align = "RIGHT" },
  { title = "на почте", x = 388, w = 112, align = "RIGHT" },
  { title = "купить",   x = 500, w = 60,  align = "RIGHT" },
  { title = "цена/шт",  x = 560, w = 108, align = "RIGHT" },
}
UI.MATERIAL_COLS = COLS

local function tableRows(plan, total)
  local out = {}
  if not VP.Tooltip then return out end
  for _, r in ipairs(VP.Tooltip.MaterialRows(plan, total)) do
    if not r.crafted then out[#out + 1] = r end
  end
  return out
end

function UI.ScrollWindow(offset)
  local f = UI.window
  if not f then return end
  local max = math.max(0, (f.contentHeight or 0) - (f.viewHeight or 160))
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  f.offset = offset
  f.scroll:SetVerticalScroll(offset)
  if f.scrollBar then
    f.scrollBar:SetMinMaxValues(0, max)
    f.scrollBar:SetValue(offset)
    if max > 0.5 then f.scrollBar:Show() else f.scrollBar:Hide() end
  end
end

local function heightOf(fs, text)
  local h = fs.GetStringHeight and fs:GetStringHeight()
  local width = fs._w or CONTENT_W
  local lines = 0
  for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
    local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local n = #UI._utf8chars(plain)
    lines = lines + math.max(1, math.ceil(n * 6 / math.max(20, width)))
  end
  if type(h) == "number" and h > 0 then return h end
  return lines * 13
end

local function cellText(f, cells, x, y, w, align, value)
  local fs = f.grid[cells]
  if not fs then
    fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.grid[cells] = fs
  end
  value = VP.Clean(value or "")
  UI.Place(fs, f.child, x, y, w)
  fs._w = w
  fs:SetJustifyH(align)
  fs:SetJustifyV("TOP")
  fs:SetText(value)
  fs:Show()
  return heightOf(fs, value)
end

local function toggleButton(f, key, y, text, expanded)
  local b = f.toggles[key]
  if not b then
    b = CreateFrame("Button", nil, f.child)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.text:SetJustifyH("LEFT")
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", UI.WheelContent)
    b:SetScript("OnClick", function(self)
      f.open = f.open or {}
      f.open[self.stateKey] = not self.expanded
      if VP.IsActive() then VP.Refresh() end
    end)
    f.toggles[key] = b
  end
  b.stateKey = f.toggleKey or key
  b.expanded = expanded
  UI.Place(b, f.child, 0, y, CONTENT_W, 18)
  b.text:SetText(VP.Clean((expanded and "|cffffd100[-] " or "|cffffd100[+] ") .. text .. "|r"))
  b:Show()
  return 22
end

function UI.PlaceScroll(f)
  local pad = UI.PAD
  local top = f.scrollTop or UI.SCROLL_TOP
  local h = tonumber((f:GetHeight())) or 640
  local view = math.max(1, h - top - pad)
  UI.Place(f.scroll, f, pad, top, CONTENT_W, view)
  f.viewHeight = view
  if f.detail then
    UI.Place(f.detail, f, pad, top, UI.INNER, math.max(1, h - top - pad))
  end
end

local function layoutWindow(f, content, tables)
  local y = f.statusBottom or 0
  local optH = math.max(1, f.optionsHeight or 1)
  UI.Place(f.options, f.child, 0, y, CONTENT_W, optH)
  y = y + optH
  if content:gsub("%s", "") ~= "" then y = y + 16 end
  local blocks, cells = 0, 0
  for _, b in pairs(f.toggles) do b:Hide() end

  local function textBlock(text)
    text = VP.Clean(text):gsub("^\n+", ""):gsub("\n+$", "")
    if text == "" then return end
    blocks = blocks + 1
    local fs = f.blocks[blocks]
    if not fs then
      fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetJustifyH("LEFT")
      fs:SetJustifyV("TOP")
      fs:SetWidth(CONTENT_W)
      f.blocks[blocks] = fs
    end
    UI.Place(fs, f.child, 0, y, CONTENT_W)
    fs._w = CONTENT_W
    fs:SetText(text)
    fs:Show()
    y = y + heightOf(fs, text) + 10
  end

  local function tableRow(values)
    local rowH = 13
    for c, spec in ipairs(COLS) do
      cells = cells + 1
      local w = c == 1 and spec.w or (spec.w - 6)
      local x = spec.x
      -- Right-aligned numeric columns end a little before the next column.
      rowH = math.max(rowH, cellText(f, cells, x + (c == 1 and 0 or 6), y, w, spec.align, values[c]))
    end
    f.renderedRows = f.renderedRows + 1
    y = y + rowH + 3
  end

  f.renderedRows = 0
  local plain = { f.headerText or "" }
  local pos = 1
  while pos <= #content do
    local a, b, key = content:find("\1(%w+)\1", pos)
    local chunk = content:sub(pos, a and (a - 1) or #content)
    textBlock(chunk)
    plain[#plain + 1] = chunk
    if not a then break end
    local t = tables[key]
    if t then
      local expanded = true
      if t.title then
        local stateKey = t.stateKey or key
        expanded = t.defaultOpen and true or false
        if f.open and f.open[stateKey] ~= nil then expanded = f.open[stateKey] end
        f.toggleKey = stateKey
        y = y + toggleButton(f, key, y, t.title, expanded)
        f.toggleKey = nil
        plain[#plain + 1] = t.title .. "\n"
      end
      if not expanded then
        y = y + 6
        if t.closedText then
          plain[#plain + 1] = t.closedText .. "\n"
        end
      elseif t.text then
        textBlock(t.text)
        plain[#plain + 1] = t.text .. "\n"
      else
        local header = {}
        for c, spec in ipairs(COLS) do header[c] = "|cffffd100" .. spec.title .. "|r" end
        if #t.rows > 0 then
          tableRow(header)
          for _, r in ipairs(t.rows) do
            local price = r.price and (VP.Money(r.price)) or "цена ?"
            local buyColor = (r.buy or 0) > 0 and "|cffff4040" or "|cff40ff40"
            local mail = tostring(r.mail or 0)
            if (r.transit or 0) > 0 then mail = mail .. " + " .. r.transit .. " в пути" end
            tableRow({
              "|cffffffff" .. tostring(r.name) .. "|r",
              tostring(r.need), tostring(r.have), mail,
              buyColor .. tostring(r.buy) .. "|r",
              price,
            })
            plain[#plain + 1] = VP.Tooltip.RowText(r, true) .. "\n"
          end
          local sum, unknown = 0, false
          for _, r in ipairs(t.rows) do
            if r.buy > 0 then
              if r.price then sum = sum + r.price * r.buy else unknown = true end
            end
          end
          if sum > 0 or unknown then
            local foot = "Примерно: " .. VP.Money(sum) .. (unknown and " + ?" or "")
            cells = cells + 1
            local h = cellText(f, cells, 0, y, CONTENT_W, "RIGHT", "|cffaaaaaa" .. foot .. "|r")
            y = y + h + 10
            plain[#plain + 1] = foot .. "\n"
          else
            y = y + 8
          end
        else
          textBlock("|cffaaaaaaничего|r")
          plain[#plain + 1] = "  ничего\n"
        end
      end
    end
    pos = b + 1
  end
  for i = blocks + 1, #f.blocks do f.blocks[i]:Hide() end
  for i = cells + 1, #f.grid do f.grid[i]:Hide() end
  f.fullText = VP.Clean(table.concat(plain))

  local screenH = tonumber((UIParent:GetHeight())) or 700
  if screenH <= 0 then screenH = 700 end
  local maxH = math.max(420, math.min(780, screenH - 60))
  local chrome = (f.scrollTop or UI.SCROLL_TOP) + UI.PAD
  local desired = math.max(y, 36) + chrome
  if f.detail and f.detail:IsShown() then desired = math.max(desired, 640) end
  local winH = math.min(maxH, math.max(300, desired))
  f:SetSize(UI.WIN_W, winH)
  f.contentHeight = y
  f.child:SetSize(CONTENT_W, math.max(1, y))
  UI.PlaceScroll(f)
  if f.scroll.UpdateScrollChildRect then f.scroll:UpdateScrollChildRect() end
  UI.ScrollWindow(f.offset or 0)
end

local function putHeader(f, fs, text, y, width)
  text = VP.Clean(text or ""):gsub("\n+$", "")
  if text == "" then
    fs:SetText("")
    fs:Hide()
    return y
  end
  width = width or CONTENT_W
  UI.Place(fs, f.child, 0, y, width)
  fs._w = width
  fs:SetText(text)
  fs:Show()
  local h = heightOf(fs, text)
  if fs == f.headNow then
    local lines = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      local n, row = 0, 1
      for word in plain:gmatch("%S+") do
        local w = #UI._utf8chars(word) * 7
        if n > 0 and n + 7 + w > width then row = row + 1; n = w
        else n = n + (n > 0 and 7 or 0) + w end
      end
      lines = lines + row
    end
    h = math.max(h, lines * 14)
  end
  return y + h
end

function UI.UpdateWindow(d, plan)
  local f = UI.window
  if not f then return end
  f.updatingWindow = true
  UI.RefreshOptions()
  local prof = plan.prof

  if f.rebuy then
    local est = UI.RebuyItem(plan)
    if est and VP.Auction.IsOpen() and VP.Mail and VP.Mail.buyOverride ~= est.id and not VP.Mail.HasPending() then
      f.rebuy:Show()
    else
      f.rebuy:Hide()
    end
  end
  if f.clearTransit then
    local hasTransit = next(plan.transit or {}) ~= nil or #(VP.InitDB().mailPending or {}) > 0
    if hasTransit then f.clearTransit:Show() else f.clearTransit:Hide() end
  end
  if f.mailStop then
    if VP.Mail and VP.Mail.OpenAllRunning() then f.mailStop:Show() else f.mailStop:Hide() end
  end
  UI.LayoutOptions(f)

  -- Fixed header: skill and step, money, current action, auction.
  local skill
  if plan.learned then
    skill = prof.name .. ": |cffffffff" .. tostring(plan.skill or 0) .. "/" .. tostring(plan.maxRank or 0) .. "|r"
  else
    skill = prof.name .. ": |cffffffffне изучено|r"
  end
  f.headSkillTop = "|cffffb347VibeAITools|r"
  local first = skill
  if plan.current then
    local st = plan.current
    first = first .. "    Шаг " .. st.index .. " (" .. st.step.from .. "-" .. st.step.to .. "): " .. stepName(st)
    if #st.step.options > 1 then
      first = first .. "  |cffaaaaaa(вариант " .. st.optionIndex .. "/" .. #st.step.options .. (st.reason == "manual" and ", выбран" or ", авто") .. ")|r"
    end
  elseif plan.state == "done" then
    first = first .. "    прокачка завершена"
  end

  local t = VP.Spend and VP.Spend.Totals()
  local second = "Золото: " .. VP.MoneyFull(VP.Safe(GetMoney) or 0)
    .. "    Потрачено на покупки: " .. (t and VP.MoneyFull(t.purchases) or "0")
  if t then
    second = second .. "    |cffffd100Итого на прокачку: " .. VP.MoneyFull(t.net) .. "|r"
  end

  local general = UI.ViewTab and UI.ViewTab() == "general"
  local tab = VP.Modes.Current()
  f.scrollTop = UI.SCROLL_TOP
  f.detailTop = UI.SCROLL_TOP
  local y = 0
  if not f.statusTitle then
    f.statusTitle = f.child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.statusTitle:SetJustifyH("LEFT")
    f.statusExtra = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.statusExtra:SetJustifyH("LEFT")
    f.statusExtra:SetJustifyV("TOP")
  end
  local mode = VP.Modes.Get()
  local now = "|cffffd100Сейчас:|r " .. UI.Instruction(d, plan)
  if d.designRecipe and d.designRecipe.designVendor then
    now = now .. "\n" .. d.designRecipe.designVendor
  end
  if general then
    putHeader(f, f.headSkill, "", 0)
    putHeader(f, f.headMoney, "", 0)
    putHeader(f, f.headNow, "", 0)
    putHeader(f, f.statusTitle, "", 0)
    f.alt:Hide()
  else
    local modeNames = {
      jc = "Прокачка ювелирного дела",
      earn = "Зарабатывание",
      ench = "Прокачка наложения чар",
      bs = "Прокачка кузнечного дела",
    }
    local modeName = modeNames[VP.Modes.Current()] or (mode and mode.title) or ""
    y = putHeader(f, f.statusTitle, "|cffffb347Режим: " .. modeName .. "|r", y) + 8
    y = putHeader(f, f.headSkill, first, y) + 6
    local nowWidth = CONTENT_W
    if plan.current and #plan.current.step.options > 1 then
      local linkW = UI.TextWidth("[другой рецепт]", 7) + 8
      UI.Place(f.alt, f.child, CONTENT_W - linkW, y - 1, linkW, 16)
      f.alt:Show()
      nowWidth = CONTENT_W - linkW - 8
    else
      f.alt:Hide()
    end
    y = putHeader(f, f.headNow, now, y, nowWidth) + 6
    -- Keep the alternate-recipe link inside the status area.
    local _, _, _, _, altY = f.alt:GetPoint(1)
    if f.alt:IsShown() and type(altY) == "number" then y = math.max(y, -altY + 20) end
    y = putHeader(f, f.headMoney, second, y) + 6
  end

  local auction = {}
  if VP.Auction.IsOpen() then
    local ctx = UI.ContextLines(d, plan)
    for i, l in ipairs(ctx) do
      if i == 1 then
        auction[#auction + 1] = "|cffffd100" .. l .. "|r"
      else
        auction[#auction + 1] = l
      end
    end
    if d and d.click == "search" and VP.Auction.scanInfo and VP.Auction.scanInfo.over then
      auction[#auction + 1] = UI.LauncherText(d, plan)
    end
  elseif VP.Auction.status then
    auction[#auction + 1] = "|cffffd100Аукцион:|r " .. VP.Auction.status
  end
  local auctionText = ""
  if #auction > 0 then
    auctionText = auction[1]
    local rest = {}
    for i = 2, #auction do
      local line = auction[i]
      -- Zero session spending adds nothing to the header.
      if line ~= ("Потрачено на аукционе за сессию: " .. VP.Money(0)) then
        rest[#rest + 1] = line
      end
    end
    if #rest > 0 then auctionText = auctionText .. "\n" .. table.concat(rest, "   |   ") end
    y = putHeader(f, f.headAuction, auctionText, y) + 5
  else
    putHeader(f, f.headAuction, "", y)
  end
  if general then
    putHeader(f, f.headAuction, "", 0)
    putHeader(f, f.statusExtra, "", 0)
    f.statusBottom = 0
  else
    local extra = {}
    local tasks = plan.tasks or {}
    local nextActions = d.nextActions or {}
    if #nextActions > 0 then
      local list = {}
      for i, action in ipairs(nextActions) do
        if i > 3 then break end
        if type(action) == "string" then list[#list + 1] = action end
      end
      if #list > 0 then local caption = tab == "earn" and "Дальше для заработка:|r " or "Основные действия:|r "
        extra[#extra + 1] = "|cffffd100" .. caption .. table.concat(list, "; ") end
    end
    local optional = {}
    for _, task in ipairs(tasks.optional or {}) do
      if #optional >= 3 then break end
      if type(task.action) == "string" and task.action ~= "" then optional[#optional + 1] = task.action end
    end
    if d.optionalSend and d.optionalSend.label then optional[#optional + 1] = d.optionalSend.label end
    if #optional > 0 then extra[#extra + 1] = "|cffffd100Можно заодно:|r " .. table.concat(optional, "; ") end
    local target = tonumber(prof.target) or 450
    if tab ~= "earn" and plan.learned then
      local skillNow = tonumber(plan.skill) or 0
      extra[#extra + 1] = "|cffffd100Прогресс:|r " .. skillNow .. " из " .. target .. " (" .. math.min(100, math.floor(skillNow / target * 100)) .. "%)"
    elseif tab == "earn" and VP.Earn and VP.Earn.Stats then
      local st = VP.Earn.Stats()
      extra[#extra + 1] = "|cffffd100Прогресс:|r потрачено " .. VP.MoneyFull(st.spent or 0) .. ", получено " .. VP.MoneyFull(st.earned or 0)
    end
    local endY = putHeader(f, f.statusExtra, table.concat(extra, "\n"), y)
    if #extra > 0 then y = endY end
    f.statusBottom = y + 16
  end
  f.headerText = table.concat({ first, second, now, auctionText }, "\n") .. "\n"

  local s = ""
  local milestone = UI.Milestone(plan)
  if milestone then
    s = s .. "|cff40ff40" .. milestone .. "|r\n"
  end
  if plan.state == "done" and plan.prof.milestone then
    s = s .. "|cff40ff40" .. prof.name .. " прокачано до " .. prof.target .. "|r\n"
  end

  local tables = {
    now = { rows = tableRows(plan, false) },
    total = { rows = tableRows(plan, true), title = "Материалы до " .. prof.target, defaultOpen = false, stateKey = "total" },
  }
  if VP.Planner.BulkOn() and plan.bulk and plan.bulk.plan then
    tables.total = {
      rows = tableRows(plan.bulk.plan, true),
      title = "Материалы до " .. tostring(plan.bulk.target),
      defaultOpen = true,
      stateKey = "bulk",
    }
  end
  s = s .. "\n|cffffd100Материалы для этого шага|r\n\1now\1"
  s = s .. "\n\1total\1"
  if plan.extraCrafts then
    for id, n in pairs(plan.extraCrafts) do
      if n > 0 then s = s .. "Дополнительно сделать: " .. VP.Planner.ItemName(prof, id) .. " x" .. n .. "\n" end
    end
  end
  if plan.next then
    s = s .. "\n|cffffd100Дальше:|r шаг " .. plan.next.index .. " (" .. plan.next.step.from .. "-" .. plan.next.step.to .. "): " .. stepName(plan.next) .. "\n"
  end
  if (prof.tool) and (plan.owned[prof.tool] or 0) == 0 then
    s = s .. "\n|cffff4040Нет предмета:|r " .. VP.Planner.ItemName(prof, prof.tool) .. " (продаёт торговец товаров для ювелиров)\n"
  end
  if plan.bankCachedAt then
    s = s .. "\n|cff888888Есть = сумки + банк. Банк учтён по последнему открытию.|r"
  else
    s = s .. "\n|cff888888Банк ещё не открывался: вещи в банке не учтены.|r"
  end
  if VP.Spend and t then
    local m = ""
    m = m .. "Потрачено на обучение: " .. VP.MoneyFull(t.training) .. "\n"
    m = m .. "Получено от продаж: " .. VP.MoneyFull(t.sales) .. "\n"
    local profSteps = prof.steps or {}
    local any = false
    for _, st in ipairs(profSteps) do
      local e = t.steps[st.id]
      if type(e) == "table" and ((e.purchases or 0) + (e.training or 0) + (e.sales or 0)) > 0 then
        if not any then m = m .. "По шагам:\n"; any = true end
        local names = {}
        for _, o in ipairs(st.options) do
          for _, part in ipairs(o.parts) do
            local r = prof.recipes[part[1]]
            if r then names[#names + 1] = r.name end
          end
          if #st.options > 1 then break end
        end
        local net = (e.purchases or 0) + (e.training or 0) - (e.sales or 0)
        m = m .. "  " .. st.from .. "-" .. st.to .. " " .. table.concat(names, " / ") .. ": " .. VP.MoneyFull(net) .. "\n"
      end
    end
    local other = t.steps.other
    if type(other) == "table" and ((other.purchases or 0) + (other.training or 0) + (other.sales or 0)) > 0 then
      local net = (other.purchases or 0) + (other.training or 0) - (other.sales or 0)
      m = m .. "  без шага: " .. VP.MoneyFull(net) .. "\n"
    end
    tables.money = { text = m, title = "Подробности о деньгах", defaultOpen = false, stateKey = "money" }
    s = s .. "\n\n\1money\1"
  end
  if VP.Auction.spent > 0 and not VP.Auction.IsOpen() then
    s = s .. "\n|cff888888Потрачено на аукционе за сессию: " .. VP.Money(VP.Auction.spent) .. "|r"
  end
  if plan.bankCachedAt and time and time() - plan.bankCachedAt > 7 * 86400 then
    s = s .. "\n|cffffd100банк: давно не открывали|r"
  end
  if VP.lastError then
    s = s .. "\n|cffff4040Последняя ошибка:|r " .. tostring(VP.lastError)
  end
  if general then
    s = ""
    if tables.money then s = "\1money\1" end
    if VP.lastError then s = s .. "\n|cffff4040Последняя ошибка:|r " .. tostring(VP.lastError) end
  elseif tab == "ench" then
    local lines = VP.Enchant and VP.Enchant.TooltipLines and VP.Enchant.TooltipLines(plan) or {}
    s = "|cffffb347Ход прокачки наложения чар|r\n" .. table.concat(lines, "\n")
  elseif tab == "earn" then
    local ok, lines = pcall(VP.Earn.TooltipLines, plan)
    s = "|cffffb347План заработка|r"
    if ok and type(lines) == "table" then
      for i, line in ipairs(lines) do
        if i > 1 then s = s .. "\n" .. tostring(line) end
      end
    end
  else
    s = "|cffffb347Материалы и прокачка|r\n" .. s
  end
  f.lastDecision, f.lastPlan = d, plan
  f.updatingWindow = nil
  layoutWindow(f, s, tables)
  if VP.IsPassive() then UI.BindWindowClicks() end
end

-- Controls in the options window also wake the addon only when the user uses them.
local clickWrappers = setmetatable({}, { __mode = "k" })
local windowScripts = { "OnClick", "OnEnterPressed", "OnEditFocusLost", "OnMouseDown" }

local function bindClicks(f)
  if not f then return end
  for _, name in ipairs(windowScripts) do
    local ok, handler = pcall(f.GetScript, f, name)
    if ok and type(handler) == "function" and not clickWrappers[handler] then
      local wrapper = function(...)
        local function run(...)
          local result = handler(...)
          if VP.IsPassive() and UI.window and UI.window:IsShown() then UI.BindWindowClicks() end
          return result
        end
        return VP.WithClick(run, ...)
      end
      clickWrappers[wrapper] = true
      f:SetScript(name, wrapper)
    end
  end
  local ok, children = pcall(function() return { f:GetChildren() } end)
  if ok and children then
    for _, child in ipairs(children) do bindClicks(child) end
  end
end

function UI.BindWindowClicks()
  bindClicks(UI.window)
end

function UI.ShowWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  f:Show()
  VP.Refresh()
  if VP.IsPassive() then UI.BindWindowClicks() end
end

function UI.ToggleWindow()
  if not VP.IsActive() then return end
  local f = UI.CreateWindow()
  if f:IsShown() then f:Hide() else UI.ShowWindow() end
end

-- State ---------------------------------------------------------------------

local wasPassive = false
function UI.ApplyState()
  local db = VP.InitDB()
  local active = VP.IsActive()
  if VP.IsPassive() then
    local entering = not wasPassive
    if entering and UI.window then UI.window:Hide() end
    wasPassive = true
    if not UI.button then UI.CreateButton() end
    if db.hidden then UI.button:Hide() else UI.button:Show() end
    local btn = UI.button
    if btn:GetScript("OnUpdate") then
      btn:SetScript("OnUpdate", nil)
      btn.waitPulse = nil
      btn.waiting = nil
      btn.doneFlashTimer = nil
      btn.doneFlash = nil
      if btn.waitText then btn.waitText:Hide() end
    end
    if UI.designPoll then UI.designPoll:Hide() end
    if VP.Auction and VP.Auction.poll then VP.Auction.poll:Hide() end
    if entering then UI.UpdateSecure(nil, nil) end
    return
  end
  wasPassive = false
  if not active then
    if UI.hint then UI.hint:Hide() end
    if UI.button then
      if UI.HideLauncherTooltip and UI.button.hovered then UI.HideLauncherTooltip() end
      UI.button.hovered = false
      UI.button:Hide()
    end
    if UI.window then UI.window:Hide() end
    return
  end
  if not UI.button then
    if VP.InCombat() then return end
    UI.CreateButton()
  end
  if db.hidden then UI.button:Hide() else UI.button:Show() end
  VP.RequestUpdate()
end

-- VibeAITools 0.12.14: non-modal question next to the launcher.
-- Other items continue to be posted while this question is open.
function UI.UpdateIlliquid(id, more)
  local f = UI.illiquid
  if not id or not VP.IsActive() then
    if f then f:Hide(); f.id = nil end
    return
  end
  if not f then
    f = CreateFrame("Frame", "VibeAIToolsIlliquid", UIParent)
    f:SetSize(420, 146)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    UI._backdrop(f)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    fs:SetWidth(392)
    fs:SetJustifyH("LEFT")
    f.text = fs

    f.retry = UI._makeButton(f, "Выставить ещё 3 раза", 190, 26)
    f.retry:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 14)
    f.other = UI._makeButton(f, "Продать торговцу", 190, 26)
    f.other:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)

    local function choose(self, choice)
      local current = f.id
      if not current or not VP.IsActive() then return end
      local now = GetTime and GetTime() or 0
      if f.changedAt and now - f.changedAt < 0.5 then return end
      if current ~= self.itemID then return end
      if choice == "other" then
        choice = VP.SellRules.HasVendorPrice(current) and "vendor" or "hold"
      end
      f.lastAnswer = now
      local name = VP.SellRules.ItemLabel(current)
      if VP.SellRules.DecideIlliquid(current, choice) then
        if choice == "vendor" then UI.ShowHint(tostring(name) .. ": добавлено в продажу торговцу. Иди к любому торговцу и нажми ЛКМ по VibeAITools.")
        elseif choice == "hold" then UI.ShowHint(tostring(name) .. ": больше не выставляю. Вернуть можно: ПКМ по VibeAITools -> Общие -> Продажа и сумки.")
        else UI.ShowHint(tostring(name) .. ": выставляю ещё раз. Нажми ЛКМ по VibeAITools у аукциониста.") end
      end
    end
    f.retry:SetScript("OnClick", function(self) choose(self, "retry") end)
    f.other:SetScript("OnClick", function(self) choose(self, "other") end)
    f:SetScript("OnUpdate", function(self)
      if not VP.IsActive() or not VP.Auction.IsOpen() then self:Hide() end
    end)
    UI.illiquid = f
  end
  local text = VP.SellRules.IlliquidText(id)
  local vendor = VP.SellRules.HasVendorPrice(id)
  local okA, ah = pcall(VP.Prices.ByID, nil, id)
  ah = okA and tonumber(ah) or nil
  local vp = tonumber(VP.Sell.VendorPrice(id)) or 0
  text = text .. ".\nАукцион: " .. (ah and ah > 0 and VP.Money(ah) or "нет данных") .. ", торговец: " .. (vp > 0 and VP.Money(vp) or "не купит") .. " (за штуку)"
  text = text .. "\n" .. (vendor and "Выставить ещё раз или продать торговцу?" or "Торговец его не купит. Выставить ещё раз или оставить в сумках?")
  text = text .. "\nОстальные предметы можно выставлять как обычно."
  if more and more > 0 then text = text .. " Ещё таких предметов: " .. more .. "." end
  f.text:SetText(text)
  f.other:SetText(vendor and "Продать торговцу" or "Не выставлять")
  if f.id ~= id or not f:IsShown() then
    f.changedAt = GetTime and GetTime() or 0
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    if UI.AnchorPopup then
      f._vpSaved = nil
      UI.AnchorPopup(f)
      f._vpSaved = nil
    end
  end
  f.id = id
  f.retry.itemID = id
  f.other.itemID = id
  f:Show()
end
