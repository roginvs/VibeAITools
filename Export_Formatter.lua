-- VibeExport - Formatter
-- Turns collected data into structured Markdown. No prompts, only character data.

local VE = _G.VibeExport
local F = {}
VE.Formatter = F

local function add(lines, s)
  table.insert(lines, s or "")
end

local function idTag(label, id)
  if id == nil or id == "" then return "" end
  return " [" .. label .. ": " .. tostring(id) .. "]"
end

local function pct(v)
  if v == nil then return nil end
  return VE.Fmt(v, 2) .. "%"
end

local function ratingLine(label, rating, bonus, bonusLabel)
  if rating == nil and bonus == nil then return nil end
  local s = "- " .. label .. ": " .. VE.Fmt(rating or 0)
  if bonus ~= nil then
    s = s .. " (" .. VE.Fmt(bonus, 2) .. "%" .. (bonusLabel and (" " .. bonusLabel) or "") .. ")"
  end
  return s
end

local function specLabel(group, active)
  local s = "Spec " .. tostring(group)
  if group == active then s = s .. " (ACTIVE)" end
  return s
end

local SOCKET_LABELS = {
  red = "Красное гнездо / Red",
  yellow = "Желтое гнездо / Yellow",
  blue = "Синее гнездо / Blue",
  meta = "Особое гнездо / Meta",
  prismatic = "Бесцветное гнездо / Prismatic",
  unknown = "unknown",
}

-- Equipped item line details
local function formatItemDetails(lines, it, indent)
  indent = indent or "  "
  local parts = {}
  if it.ilvl then table.insert(parts, "ilvl " .. tostring(it.ilvl)) end
  if it.qualityName then table.insert(parts, it.qualityName) end
  if it.subType then table.insert(parts, tostring(it.subType)) end
  if #parts > 0 then add(lines, indent .. "- " .. table.concat(parts, ", ")) end

  local enchantLines = {}
  for _, text in ipairs(it.enchantLines or {}) do
    local clean = VE.RemoveSocketHint(text)
    if clean and clean ~= "" then table.insert(enchantLines, clean) end
  end
  if it.enchantID and it.enchantID ~= 0 then
    local names = #enchantLines > 0 and table.concat(enchantLines, "; ") or nil
    add(lines, indent .. "- Enchant: " .. (names or "(name unavailable)") .. idTag("enchantID", it.enchantID))
  elseif #enchantLines > 0 then
    add(lines, indent .. "- Enchant/Effect: " .. table.concat(enchantLines, "; "))
  end

  if it.gems and #it.gems > 0 then
    local g = {}
    for _, gem in ipairs(it.gems) do
      local id = gem.gemID ~= nil and idTag("gemID", gem.gemID) or idTag("gemEnchantID", gem.gemEnchantID)
      table.insert(g, tostring(gem.name) .. id)
    end
    add(lines, indent .. "- Gems: " .. table.concat(g, "; "))
  end
  if it.emptySockets and #it.emptySockets > 0 then
    local sockets = {}
    for _, color in ipairs(it.emptySockets) do
      table.insert(sockets, SOCKET_LABELS[color] or tostring(color))
    end
    add(lines, indent .. "- Empty sockets: " .. #it.emptySockets .. " (" .. table.concat(sockets, ", ") .. ")")
  end
  if it.socketBonus then
    add(lines, indent .. "- " .. it.socketBonus)
  end
  if it.durability and it.durabilityMax and it.durability < it.durabilityMax then
    add(lines, indent .. "- Durability: " .. it.durability .. "/" .. it.durabilityMax)
  end
end

local function formatItemList(lines, items)
  for _, it in ipairs(items or {}) do
    local s = "- " .. tostring(it.count or 1) .. "x " .. tostring(it.name) .. idTag("itemID", it.itemID)
    local extra = {}
    if it.equipLoc and it.equipLoc ~= "" then
      if it.ilvl then table.insert(extra, "ilvl " .. tostring(it.ilvl)) end
      table.insert(extra, it.equipLoc)
    end
    if it.qualityName and (it.quality or 0) >= 2 then table.insert(extra, it.qualityName) end
    if it.itemType and not (it.equipLoc and it.equipLoc ~= "") then table.insert(extra, tostring(it.itemType)) end
    if #extra > 0 then s = s .. " (" .. table.concat(extra, ", ") .. ")" end
    add(lines, s)
    if it.details then formatItemDetails(lines, it.details, "  ") end
  end
end

function F.Format(data)
  local L = {}
  local o = data.overview or {}

  add(L, "# VibeExport: " .. tostring(o.name or "?") .. (o.realm and (" - " .. tostring(o.realm)) or ""))
  add(L, "")
  add(L, "- Game: World of Warcraft 3.3.5a (Wrath of the Lich King)" .. (o.clientBuild and (", client build " .. tostring(o.clientBuild)) or ""))
  add(L, "- Exported: " .. VE.Timestamp(o.exportedAt or time()) .. " (local client time)")
  add(L, "- Client locale: " .. tostring(o.locale or "?"))
  add(L, "- Addon: VibeExport " .. tostring(o.version or VE.version))
  add(L, "")

  -- 1. Overview
  add(L, "## 1. Character Overview")
  add(L, "")
  add(L, "- Name: " .. tostring(o.name or "?"))
  add(L, "- Realm: " .. tostring(o.realm or "?"))
  add(L, "- Level: " .. tostring(o.level or "?"))
  add(L, "- Race: " .. tostring(o.race or "?") .. (o.raceToken and (" (" .. tostring(o.raceToken) .. ")") or ""))
  add(L, "- Class: " .. tostring(o.class or "?") .. (o.classToken and (" (" .. tostring(o.classToken) .. ")") or ""))
  add(L, "- Faction: " .. tostring(o.factionLocalized or o.faction or "?"))
  if o.guild then
    add(L, "- Guild: " .. tostring(o.guild) .. (o.guildRank and (" (" .. tostring(o.guildRank) .. ")") or ""))
  end
  if o.zone then
    add(L, "- Location: " .. tostring(o.zone) .. ((o.subzone and o.subzone ~= "" and o.subzone ~= o.zone) and (" - " .. tostring(o.subzone)) or ""))
  end
  local as = o.activeSpec
  if as then
    add(L, "- Active spec: " .. specLabel(o.activeGroup, o.activeGroup) .. ", " .. tostring(as.primaryName or "?") .. " " .. tostring(as.split or ""))
  end
  add(L, "- Inferred role: " .. tostring(o.role or "Unknown"))
  add(L, "- Talent groups (dual spec): " .. tostring(o.talentGroups or 1))
  for g, sp in ipairs(o.specs or {}) do
    add(L, "  - " .. specLabel(g, o.activeGroup) .. ": " .. tostring(sp.primaryName or "?") .. " " .. tostring(sp.split or "") .. " (" .. tostring(sp.totalPoints or 0) .. " points)")
  end
  if o.money then add(L, "- Gold: " .. VE.FormatMoney(o.money) .. " (" .. tostring(o.money) .. " copper)") end
  if o.avgIlvl then
    add(L, "- Average equipped item level (excl. shirt/tabard): " .. VE.Fmt(o.avgIlvl, 1) .. " (" .. tostring(o.avgIlvlCount) .. " items)")
  end
  if o.xp and o.xpMax and (o.level or 80) < 80 then
    add(L, "- XP: " .. tostring(o.xp) .. "/" .. tostring(o.xpMax))
  end
  add(L, "")

  -- 2. Stats
  local s = data.stats or {}
  add(L, "## 2. Stats")
  add(L, "")
  add(L, "### Base Attributes")
  for _, a in ipairs(s.attributes or {}) do
    local line = "- " .. a.name .. ": " .. VE.Fmt(a.effective)
    if a.base and a.effective and a.base ~= a.effective then
      line = line .. " (base " .. VE.Fmt(a.base) .. ")"
    end
    add(L, line)
  end
  if s.health then add(L, "- Health: " .. VE.Fmt(s.health)) end
  if s.power then add(L, "- Power (" .. tostring(s.powerType or "?") .. "): " .. VE.Fmt(s.power)) end
  if s.armor then add(L, "- Armor: " .. VE.Fmt(s.armor)) end
  add(L, "")

  add(L, "### Melee")
  if s.meleeMinDmg then add(L, "- Damage: " .. VE.Fmt(s.meleeMinDmg) .. " - " .. VE.Fmt(s.meleeMaxDmg)) end
  if s.mainSpeed then
    local sp = "- Attack speed: " .. VE.Fmt(s.mainSpeed, 2)
    if s.offSpeed then sp = sp .. " / off-hand " .. VE.Fmt(s.offSpeed, 2) end
    add(L, sp)
  end
  add(L, "- Attack power: " .. VE.Fmt(s.meleeAP))
  if s.meleeCrit then add(L, "- Crit: " .. pct(s.meleeCrit) .. (s.meleeCritRating and (" (rating " .. VE.Fmt(s.meleeCritRating) .. ")") or "")) end
  local l = ratingLine("Hit rating", s.meleeHit, s.meleeHitPct); if l then add(L, l) end
  if s.expertise then
    local e = "- Expertise: " .. VE.Fmt(s.expertise) .. (s.expertisePct and (" (" .. VE.Fmt(s.expertisePct, 2) .. "%)") or "")
    if s.offhandExpertise and s.offhandExpertise > 0 and s.offhandExpertise ~= s.expertise then
      e = e .. "; off-hand " .. VE.Fmt(s.offhandExpertise) .. (s.offhandExpertisePct and (" (" .. VE.Fmt(s.offhandExpertisePct, 2) .. "%)") or "")
    end
    add(L, e)
  end
  l = ratingLine("Armor penetration rating", s.armorPen, s.armorPenPct, "armor ignored"); if l then add(L, l) end
  l = ratingLine("Haste rating", s.meleeHaste, s.meleeHastePct); if l then add(L, l) end
  add(L, "")

  add(L, "### Ranged")
  if s.rangedMinDmg then add(L, "- Damage: " .. VE.Fmt(s.rangedMinDmg) .. " - " .. VE.Fmt(s.rangedMaxDmg) .. (s.rangedSpeed and (", speed " .. VE.Fmt(s.rangedSpeed, 2)) or "")) end
  add(L, "- Attack power: " .. VE.Fmt(s.rangedAP))
  if s.rangedCrit then add(L, "- Crit: " .. pct(s.rangedCrit) .. (s.rangedCritRating and (" (rating " .. VE.Fmt(s.rangedCritRating) .. ")") or "")) end
  l = ratingLine("Hit rating", s.rangedHit, s.rangedHitPct); if l then add(L, l) end
  l = ratingLine("Haste rating", s.rangedHaste, s.rangedHastePct); if l then add(L, l) end
  add(L, "")

  add(L, "### Spell")
  add(L, "- Spell power (max): " .. VE.Fmt(s.spellPower))
  local sp = {}
  for i = 2, 7 do
    local sc = s.spellPowerBySchool and s.spellPowerBySchool[i]
    if sc then table.insert(sp, sc.name .. " " .. VE.Fmt(sc.value)) end
  end
  if #sp > 0 then add(L, "- Spell power by school: " .. table.concat(sp, ", ")) end
  if s.healing then add(L, "- Healing bonus: " .. VE.Fmt(s.healing)) end
  if s.spellCrit then add(L, "- Spell crit (max): " .. pct(s.spellCrit) .. (s.spellCritRating and (" (rating " .. VE.Fmt(s.spellCritRating) .. ")") or "")) end
  l = ratingLine("Spell hit rating", s.spellHit, s.spellHitPct); if l then add(L, l) end
  l = ratingLine("Spell haste rating", s.spellHaste, s.spellHastePct); if l then add(L, l) end
  if s.spellPen then add(L, "- Spell penetration: " .. VE.Fmt(s.spellPen)) end
  if s.mp5Base then add(L, "- Mana regen: " .. VE.Fmt(s.mp5Base) .. " MP5 (not casting), " .. VE.Fmt(s.mp5Casting) .. " MP5 (while casting)") end
  add(L, "")

  add(L, "### Defense")
  if s.defenseSkill then add(L, "- Defense skill: " .. VE.Fmt(s.defenseSkill) .. (s.defenseRating and (" (rating " .. VE.Fmt(s.defenseRating) .. ")") or "")) end
  if s.dodge then add(L, "- Dodge: " .. pct(s.dodge) .. (s.dodgeRating and (" (rating " .. VE.Fmt(s.dodgeRating) .. ")") or "")) end
  if s.parry then add(L, "- Parry: " .. pct(s.parry) .. (s.parryRating and (" (rating " .. VE.Fmt(s.parryRating) .. ")") or "")) end
  if s.block then add(L, "- Block: " .. pct(s.block) .. (s.blockRating and (" (rating " .. VE.Fmt(s.blockRating) .. ")") or "") .. (s.blockValue and (", block value " .. VE.Fmt(s.blockValue)) or "")) end
  if s.resilience then add(L, "- Resilience: " .. VE.Fmt(s.resilience) .. (s.resiliencePct and (" (" .. VE.Fmt(s.resiliencePct, 2) .. "% crit chance reduction)") or "")) end
  add(L, "")

  if s.resistances and #s.resistances > 0 then
    add(L, "### Resistances")
    for _, r in ipairs(s.resistances) do
      add(L, "- " .. r.name .. ": " .. VE.Fmt(r.value))
    end
    add(L, "")
  end

  -- 3. Equipment
  add(L, "## 3. Equipped Gear")
  add(L, "")
  local eq = data.equipment or {}
  for _, it in ipairs(eq) do
    if it.empty then
      add(L, "- **" .. it.slot .. "** (slot " .. it.slotID .. "): empty")
    else
      add(L, "- **" .. it.slot .. "** (slot " .. it.slotID .. "): " .. tostring(it.name) .. idTag("itemID", it.itemID))
      formatItemDetails(L, it, "  ")
    end
  end
  if eq.tempEnchant then
    local te = eq.tempEnchant
    if te.mainHand then
      add(L, "- Temporary enchant on main hand: yes" .. (te.mainHand.expiresIn and (", expires in " .. VE.FormatDuration(te.mainHand.expiresIn)) or "") .. ((te.mainHand.charges and te.mainHand.charges > 0) and (", charges " .. te.mainHand.charges) or ""))
    end
    if te.offHand then
      add(L, "- Temporary enchant on off hand: yes" .. (te.offHand.expiresIn and (", expires in " .. VE.FormatDuration(te.offHand.expiresIn)) or "") .. ((te.offHand.charges and te.offHand.charges > 0) and (", charges " .. te.offHand.charges) or ""))
    end
  end
  add(L, "")

  -- 4. Talents
  local t = data.talents or {}
  add(L, "## 4. Talents")
  add(L, "")
  for g, sp in ipairs(t.specs or {}) do
    add(L, "### " .. specLabel(g, t.active) .. ": " .. tostring(sp.primaryName or "?") .. " " .. tostring(sp.split or ""))
    if sp.unspent and sp.unspent > 0 then
      add(L, "- Unspent talent points: " .. tostring(sp.unspent))
    end
    for _, tree in ipairs(sp.tabs or {}) do
      add(L, "- **" .. tostring(tree.name) .. "** (tree " .. tostring(tree.index) .. "): " .. tostring(tree.points) .. " points")
      for _, tal in ipairs(tree.talents or {}) do
        local line = "  - " .. tostring(tal.name) .. " " .. tostring(tal.rank) .. "/" .. tostring(tal.maxRank)
        if tal.talentID then line = line .. idTag("talentID", tal.talentID)
        elseif tal.spellID then line = line .. idTag("spellID", tal.spellID) end
        if tal.tier and tal.column then line = line .. " (tier " .. tostring(tal.tier) .. ", col " .. tostring(tal.column) .. ")" end
        add(L, line)
      end
    end
    add(L, "")
  end

  -- 5. Glyphs
  local gl = data.glyphs or {}
  add(L, "## 5. Glyphs")
  add(L, "")
  for g, gs in ipairs(gl.specs or {}) do
    add(L, "### " .. specLabel(g, gl.active))
    for _, kind in ipairs({ "major", "minor" }) do
      local title = kind == "major" and "Major" or "Minor"
      local list = gs[kind] or {}
      if #list == 0 then
        add(L, "- " .. title .. ": none")
      else
        add(L, "- " .. title .. ":")
        for _, glyph in ipairs(list) do
          if glyph.empty then
            add(L, "  - (empty socket " .. tostring(glyph.socket) .. ")")
          else
            add(L, "  - " .. tostring(glyph.name) .. idTag("spellID", glyph.spellID))
          end
        end
      end
    end
    if gs.locked and #gs.locked > 0 then
      add(L, "- Locked sockets: " .. #gs.locked)
    end
    add(L, "")
  end

  -- 6. Skills
  local sk = data.skills or {}
  add(L, "## 6. Professions & Skills")
  add(L, "")
  local function skillSection(title, list, showHeader)
    add(L, "### " .. title)
    if not list or #list == 0 then
      add(L, "- none")
    else
      for _, e in ipairs(list) do
        local line = "- " .. tostring(e.name) .. ": " .. tostring(e.rank)
        if e.modifier and e.modifier ~= 0 then line = line .. " (+" .. tostring(e.modifier) .. ")" end
        line = line .. "/" .. tostring(e.maxRank)
        if showHeader and e.header then line = line .. " [" .. tostring(e.header) .. "]" end
        add(L, line)
      end
    end
    add(L, "")
  end
  skillSection("Primary Professions", sk.primary)
  skillSection("Secondary Skills", sk.secondary)
  skillSection("Weapon Skills", sk.weapon)
  if sk.armor and #sk.armor > 0 then skillSection("Armor Proficiencies", sk.armor) end
  if sk.class and #sk.class > 0 then skillSection("Class Skills", sk.class) end
  if sk.other and #sk.other > 0 then skillSection("Other Skills", sk.other, true) end

  -- Known recipes (cached from profession windows)
  add(L, "### Known Recipes (Cached)")
  local recipes = data.recipes or {}
  if #recipes == 0 then
    add(L, "- No profession recipes cached yet. Open each profession window once (e.g. blacksmithing, enchanting, cooking).")
  else
    for _, prof in ipairs(recipes) do
      local list = prof.recipes or {}
      local head = "- **" .. tostring(prof.name or "?") .. "**"
      if prof.rank then head = head .. " " .. tostring(prof.rank) .. "/" .. tostring(prof.maxRank or "?") end
      head = head .. ": " .. #list .. " recipes"
      if prof.updatedAt then head = head .. ", cached " .. VE.Timestamp(prof.updatedAt) end
      if prof.filtered then head = head .. " (filters were active: " .. tostring(prof.filtered) .. "; list may be incomplete)" end
      add(L, head)
      local sorted = {}
      for _, rc in ipairs(list) do table.insert(sorted, rc) end
      table.sort(sorted, function(a, b)
        local ca, cb = tostring(a.category or ""), tostring(b.category or "")
        if ca ~= cb then return ca < cb end
        return tostring(a.name) < tostring(b.name)
      end)
      local currentCat = nil
      for _, rc in ipairs(sorted) do
        local cat = rc.category
        if cat and cat ~= currentCat then
          add(L, "  - " .. tostring(cat) .. ":")
          currentCat = cat
        end
        local indent = cat and "    - " or "  - "
        local ids = {}
        if rc.spellID then table.insert(ids, "spellID: " .. tostring(rc.spellID)) end
        if rc.itemID then table.insert(ids, "itemID: " .. tostring(rc.itemID)) end
        local line = indent .. tostring(rc.name)
        if #ids > 0 then line = line .. " [" .. table.concat(ids, ", ") .. "]" end
        if rc.difficulty and rc.difficulty ~= "trivial" then line = line .. " (" .. tostring(rc.difficulty) .. ")" end
        add(L, line)
      end
    end
  end
  add(L, "")

  -- 7. Currencies
  local cu = data.currencies or {}
  add(L, "## 7. Currencies")
  add(L, "")
  if cu.money then add(L, "- Gold: " .. VE.FormatMoney(cu.money)) end
  add(L, "- Honor points: " .. tostring(cu.honor or 0))
  add(L, "- Arena points: " .. tostring(cu.arena or 0))
  for _, c in ipairs(cu.list or {}) do
    local line = "- " .. tostring(c.name) .. ": " .. tostring(c.count) .. idTag("itemID", c.itemID)
    if c.max and c.max > 0 then line = line .. " (max " .. tostring(math.floor(c.max / 100)) .. ")" end
    if c.unused then line = line .. " (marked unused)" end
    add(L, line)
  end
  add(L, "")

  -- 8. Bags
  local b = data.bags or {}
  add(L, "## 8. Bags")
  add(L, "")
  local bagDesc = {}
  for _, bg in ipairs(b.bags or {}) do
    table.insert(bagDesc, "bag " .. bg.bag .. ": " .. (bg.name and (bg.name .. idTag("itemID", bg.itemID) .. ", ") or "") .. tostring(bg.slots) .. " slots")
  end
  add(L, "- Slots: " .. tostring(b.total or 0) .. " total, " .. tostring(b.free or 0) .. " free" .. (#bagDesc > 0 and (" (" .. table.concat(bagDesc, "; ") .. ")") or ""))
  add(L, "- Equippable items are listed first, sorted by item level.")
  if not b.items or #b.items == 0 then
    add(L, "- (empty)")
  else
    formatItemList(L, b.items)
  end
  if b.keyring and #b.keyring > 0 then
    add(L, "")
    add(L, "### Keyring")
    formatItemList(L, b.keyring)
  end
  add(L, "")

  -- 9. Bank
  local bk = data.bank or {}
  add(L, "## 9. Bank (Cached)")
  add(L, "")
  if not bk.cached then
    add(L, "- Bank has not been cached yet. Open the bank once (visit a banker) and export again.")
  else
    add(L, "- Cache last updated: " .. (bk.updatedAt and VE.Timestamp(bk.updatedAt) or "?") .. (bk.isOpenNow and " (bank is open now)" or ""))
    local bd = {}
    for _, bg in ipairs(bk.bags or {}) do
      table.insert(bd, "bank bag " .. bg.bag .. ": " .. (bg.name and (bg.name .. idTag("itemID", bg.itemID) .. ", ") or "none, ") .. tostring(bg.slots) .. " slots")
    end
    add(L, "- Main bank slots: " .. tostring(bk.mainSlots or "?") .. (#bd > 0 and ("; " .. table.concat(bd, "; ")) or ""))
    if not bk.items or #bk.items == 0 then
      add(L, "- (empty)")
    else
      formatItemList(L, bk.items)
    end
  end
  add(L, "")

  -- 10. Reputations
  add(L, "## 10. Reputations")
  add(L, "")
  local anyRep = false
  for _, cat in ipairs(data.reputations or {}) do
    if cat.factions and #cat.factions > 0 then
      anyRep = true
      add(L, "### " .. tostring(cat.name or "Other"))
      for _, f in ipairs(cat.factions) do
        add(L, "- " .. tostring(f.name) .. ": " .. tostring(f.standing or ("standing " .. tostring(f.standingID))) ..
          " (" .. tostring(f.current) .. "/" .. tostring(f.max) .. ")" .. (f.isHeader and " [header]" or ""))
      end
      add(L, "")
    end
  end
  if not anyRep then add(L, "- none"); add(L, "") end

  -- 11. Lockouts
  add(L, "## 11. Raid & Dungeon Lockouts")
  add(L, "")
  local lo = data.lockouts or {}
  if #lo == 0 then
    add(L, "- none")
  else
    for _, e in ipairs(lo) do
      local line = "- " .. tostring(e.name) .. idTag("instanceID", e.instanceID)
      local extra = {}
      if e.difficultyName then table.insert(extra, tostring(e.difficultyName)) end
      if e.difficulty then table.insert(extra, "difficulty " .. tostring(e.difficulty)) end
      if e.maxPlayers then table.insert(extra, tostring(e.maxPlayers) .. " players") end
      if e.reset then table.insert(extra, "resets in " .. VE.FormatDuration(e.reset)) end
      table.insert(extra, e.locked and "locked" or "not locked")
      if e.extended then table.insert(extra, "extended") end
      add(L, line .. " (" .. table.concat(extra, ", ") .. ")")
    end
  end
  add(L, "")

  -- 12. Action bars. Each dual-spec has its own bars; inactive spec is remembered
  -- after that spec has been active while the addon was loaded.
  add(L, "## 12. Action Bars")
  add(L, "")
  add(L, "Each talent spec has its own action bars. Keys are shared.")
  add(L, "")
  local ab = data.actionBars or {}
  local groups = ab.groups or 1
  for g = 1, groups do
    local spec = ab.specs and ab.specs[g]
    local title = "### " .. specLabel(g, ab.active)
    if spec and spec.spec then title = title .. ": " .. tostring(spec.spec) end
    add(L, title)
    if not spec or spec.missing then
      add(L, "- not captured yet: activate this spec once while the addon is loaded, then log out")
      add(L, "")
    else
      if spec.capturedAt and VE.Timestamp then
        add(L, "- Captured: " .. VE.Timestamp(spec.capturedAt))
      end
      for _, bar in ipairs(spec.bars or {}) do
        add(L, "#### " .. tostring(bar.label or bar.key))
        if not bar.slots or #bar.slots == 0 then
          add(L, "- empty")
        else
          for _, slot in ipairs(bar.slots) do
            local keyText = "no key"
            if slot.keys and #slot.keys > 0 then
              keyText = table.concat(slot.keys, " / ")
            end
            local line = "- " .. keyText .. ": " .. tostring(slot.name or "?")
            line = line .. " (" .. tostring(bar.label or "") .. " " .. tostring(slot.button or "") .. ", slot " .. tostring(slot.slot) .. ")"
            if slot.actionType and slot.actionType ~= "spell" then
              line = line .. " [" .. tostring(slot.actionType) .. "]"
            end
            if slot.id and slot.actionType == "spell" then
              line = line .. idTag("spellID", slot.id)
            elseif slot.id and slot.actionType == "item" then
              line = line .. idTag("itemID", slot.id)
            end
            add(L, line)
          end
        end
      end
      add(L, "")
    end
  end

  if data.errors and #data.errors > 0 then
    add(L, "## Export Warnings")
    add(L, "")
    for _, e in ipairs(data.errors) do
      add(L, "- " .. tostring(e))
    end
    add(L, "")
  end

  return table.concat(L, "\n")
end

function F.Generate()
  if VE.FileExport then VE.FileExport.RefreshCaches() end
  local data = VE.Collectors.CollectAll()
  return F.Format(data), data.errors
end
