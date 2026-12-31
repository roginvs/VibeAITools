-- VibeProf - Data_Enchant
-- Enchanting 1-450 route for the "Наложение чар" tab.
-- Spell IDs, ruRU names, reagents, colours and formula sources checked on ru.wowhead.com/wotlk.

local VP = _G.VibeProf

local E = {
  key = "ench",
  name = "Наложение чар",
  skillNames = { ["Наложение чар"] = true, ["Enchanting"] = true },
  trainerText = "к тренеру наложения чар (Лукан Корделл, Штормград или Таладан, Дарнас)",
  target = 450,
  openSpell = 7411,
  windowText = "наложение чар",
  trainerShort = "тренер наложения чар",
  disenchant = 13262,
  crafted = {},

  ranks = {
    { spell = 7411,  name = "Ученик",          req = 0,   max = 75 },
    { spell = 7412,  name = "Подмастерье",     req = 50,  max = 150 },
    { spell = 7413,  name = "Умелец",          req = 125, max = 225 },
    { spell = 13920, name = "Искусник",        req = 200, max = 300 },
    { spell = 28029, name = "Мастер",          req = 275, max = 375, trainer = "Налтанис, Даларан" },
    { spell = 51313, name = "Великий мастер",  req = 350, max = 450, trainer = "Налтанис, Даларан" },
  },

  items = {
    [10940] = "Странная пыль", [10938] = "Простая Магическая субстанция", [10939] = "Большая магическая субстанция",
    [10998] = "Простая Астральная субстанция", [11083] = "Пыль духа", [11137] = "Пыль провидения",
    [11176] = "Сонная пыль", [14343] = "Малый сверкающий осколок", [14344] = "Большой сверкающий осколок",
    [16203] = "Великая вечная субстанция", [16204] = "Пыль иллюзий",
    [22445] = "Чародейская пыль", [22446] = "Великая планарная субстанция", [22449] = "Большой радужный осколок",
    [34054] = "Абсолютная пыль", [34055] = "Великая космическая субстанция", [34056] = "Малая космическая субстанция",
    [34057] = "Кристалл пропасти",
    [6217] = "Медный жезл", [6218] = "Рунический медный жезл", [6338] = "Серебряный жезл", [6339] = "Рунический серебряный жезл",
    [11128] = "Золотой жезл", [11130] = "Рунический золотой жезл", [11144] = "Жезл из истинного серебра",
    [11145] = "Рунический жезл из истинного серебра", [16206] = "Арканитовый жезл", [16207] = "Рунический арканитовый жезл",
    [25843] = "Жезл из оскверненного железа", [22461] = "Рунический жезл из оскверненного железа",
    [25844] = "Адамантитовый жезл", [22462] = "Рунический адамантитовый жезл",
    [25845] = "Этерниевый жезл", [22463] = "Рунический этерниевый жезл",
    [4470] = "Простая древесина", [5500] = "Радужная жемчужина", [7971] = "Черная жемчужина", [13926] = "Золотая жемчужина",
    [11082] = "Большая Астральная субстанция", [11135] = "Великая таинственная субстанция",
    [22792] = "Ползучий кошмарник", [18256] = "Укрепленная колба", [22522] = "Превосходное волшебное масло",
    [23571] = "Изначальная мощь",
    [11039] = "Формула чар для плаща: ловкость I", [11101] = "Формула чар для наручей: сила II",
    [16217] = "Формула чар для щита: выносливость IV", [16221] = "Формула чар для нагрудника: мана II",
    [16243] = "Формула: рунический арканитовый жезл", [22563] = "Формула: превосходное волшебное масло",
    [25848] = "Формула: рунический адамантитовый жезл", [25849] = "Формула: рунический этерниевый жезл",
    [38682] = "Материал для свитка брони", [37602] = "Материал для свитка брони II", [43145] = "Материал для свитка брони III",
    [39349] = "Материал для свитка оружия", [39350] = "Материал для свитка оружия II", [43146] = "Материал для свитка оружия III",
  },

  -- Vellums by kind and enchant level requirement: none -> I, 35 -> II, 60 -> III.
  vellum = {
    armor = { [0] = 38682, [35] = 37602, [60] = 43145 },
    weapon = { [0] = 39349, [35] = 39350, [60] = 43146 },
  },
  vellumPrice = { [38682] = 15, [37602] = 125, [43145] = 5000, [39349] = 15, [39350] = 1250, [43146] = 5000 },

  -- Runed rods in order; a rod works for every later tier too.
  rods = {
    { item = 6218, spell = 7421 }, { item = 6339, spell = 7795 }, { item = 11130, spell = 13628 },
    { item = 11145, spell = 13702 }, { item = 16207, spell = 20051 }, { item = 22461, spell = 32664 },
    { item = 22462, spell = 32665 }, { item = 22463, spell = 32667 },
  },

  -- Route. kind: craft (creates an item), enchant (needs a vellum), shatter (craft).
  -- rod = runed rod tier required as tool. formula = vendor formula item.
  steps = {
    { from = 1,   to = 2,   spell = 7421,  kind = "craft", item = 6218, rod = 0 },
    { from = 2,   to = 90,  spell = 7418,  kind = "enchant", slot = "armor", req = 0, rod = 1 },
    { from = 90,  to = 100, spell = 7457,  kind = "enchant", slot = "armor", req = 0, rod = 1 },
    { from = 100, to = 101, spell = 7795,  kind = "craft", item = 6339, rod = 0 },
    { from = 101, to = 110, spell = 14807, kind = "craft", item = 11288, rod = 0 },
    { from = 110, to = 135, spell = 13419, kind = "enchant", slot = "armor", req = 0, rod = 2, formula = 11039, where = "Дальрия, Ясеневый лес" },
    { from = 135, to = 155, spell = 13501, kind = "enchant", slot = "armor", req = 0, rod = 2 },
    { from = 155, to = 156, spell = 13628, kind = "craft", item = 11130, rod = 0 },
    { from = 156, to = 185, spell = 13536, kind = "enchant", slot = "armor", req = 0, rod = 2, formula = 11101, where = "Дальрия, Ясеневый лес" },
    { from = 185, to = 200, spell = 13661, kind = "enchant", slot = "armor", req = 0, rod = 3 },
    { from = 200, to = 201, spell = 13702, kind = "craft", item = 11145, rod = 0 },
    { from = 201, to = 220, spell = 13661, kind = "enchant", slot = "armor", req = 0, rod = 4 },
    { from = 220, to = 235, spell = 13746, kind = "enchant", slot = "armor", req = 0, rod = 4 },
    { from = 235, to = 265, spell = 13858, kind = "enchant", slot = "armor", req = 0, rod = 4 },
    { from = 265, to = 290, spell = 20017, kind = "enchant", slot = "armor", req = 0, rod = 4, formula = 16217, where = "Митрин'дир, Дарнас" },
    { from = 290, to = 299, spell = 20026, kind = "enchant", slot = "armor", req = 0, rod = 4, formula = 16221, where = "Кийя, Зимние Ключи" },
    { from = 299, to = 300, spell = 20051, kind = "craft", item = 16207, rod = 0, formula = 16243, where = "Лорелея Песнь Зимы, Лунная поляна" },
    { from = 300, to = 301, spell = 32664, kind = "craft", item = 22461, rod = 0 },
    { from = 301, to = 316, spell = 34002, kind = "enchant", slot = "armor", req = 35, rod = 4, alt = 27899 },
    { from = 316, to = 340, spell = 33996, kind = "enchant", slot = "armor", req = 35, rod = 6 },
    { from = 340, to = 350, spell = 28019, kind = "craft", item = 22522, rod = 0, formula = 22563, where = "Мадам Рубина, Шаттрат" },
    { from = 350, to = 351, spell = 32665, kind = "craft", item = 22462, rod = 0, formula = 25848, where = "Водесиин, Храм Телхамат" },
    { from = 351, to = 360, spell = 60609, kind = "enchant", slot = "armor", req = 60, rod = 7 },
    { from = 360, to = 375, spell = 60616, kind = "enchant", slot = "armor", req = 60, rod = 7 },
    { from = 375, to = 376, spell = 32667, kind = "craft", item = 22463, rod = 0, formula = 25849, where = "Мадам Рубина, Шаттрат" },
    { from = 376, to = 380, spell = 60616, kind = "enchant", slot = "armor", req = 60, rod = 8 },
    { from = 380, to = 395, spell = 60621, kind = "enchant", slot = "weapon", req = 60, rod = 8 },
    { from = 395, to = 410, spell = 44492, kind = "enchant", slot = "armor", req = 60, rod = 8 },
    { from = 410, to = 420, spell = 44488, kind = "enchant", slot = "armor", req = 60, rod = 8 },
    { from = 420, to = 445, spell = 44509, kind = "enchant", slot = "armor", req = 60, rod = 8 },
    { from = 445, to = 450, spell = 69412, kind = "shatter", rod = 8 },
  },

  recipes = {
    [7421]  = { name = "Рунический медный жезл", colors = { 1, 5, 7, 10 }, reagents = { { 6217, 1 }, { 10940, 1 }, { 10938, 1 } }, source = "auto" },
    [7418]  = { name = "Чары для браслетов: здоровье I", colors = { 1, 70, 90, 110 }, reagents = { { 10940, 1 } }, source = "auto" },
    [7457]  = { name = "Чары для браслетов: выносливость I", colors = { 50, 100, 120, 140 }, reagents = { { 10940, 3 } }, source = "trainer" },
    [7795]  = { name = "Рунический серебряный жезл", colors = { 100, 130, 150, 170 }, reagents = { { 6338, 1 }, { 10940, 6 }, { 10939, 3 }, { 6218, 1 } }, source = "trainer" },
    [14807] = { name = "Большой магический жезл", colors = { 70, 110, 130, 150 }, reagents = { { 4470, 1 }, { 10939, 1 } }, source = "trainer" },
    [13419] = { name = "Чары для плаща: ловкость II", colors = { 110, 135, 155, 175 }, reagents = { { 10998, 1 } }, source = "formula" },
    [13501] = { name = "Чары для браслетов: выносливость II", colors = { 130, 155, 175, 195 }, reagents = { { 11083, 2 } }, source = "trainer" },
    [13628] = { name = "Рунический золотой жезл", colors = { 150, 175, 195, 215 }, reagents = { { 11128, 1 }, { 5500, 1 }, { 11082, 2 }, { 11083, 2 }, { 6339, 1 } }, source = "trainer" },
    [13536] = { name = "Чары для браслетов: сила II", colors = { 140, 165, 185, 205 }, reagents = { { 11083, 2 } }, source = "formula" },
    [13661] = { name = "Чары для браслетов: сила III", colors = { 180, 200, 220, 240 }, reagents = { { 11137, 1 } }, source = "trainer" },
    [13702] = { name = "Рунический жезл из истинного серебра", colors = { 200, 220, 240, 260 }, reagents = { { 11144, 1 }, { 7971, 1 }, { 11135, 2 }, { 11137, 2 }, { 11130, 1 } }, source = "trainer" },
    [13746] = { name = "Чары для плаща: защита IV", colors = { 205, 225, 245, 265 }, reagents = { { 11137, 3 } }, source = "trainer" },
    [13858] = { name = "Чары для нагрудника: здоровье V", colors = { 220, 240, 260, 280 }, reagents = { { 11137, 6 } }, source = "trainer" },
    [20017] = { name = "Чары для щита: выносливость III", colors = { 265, 285, 305, 325 }, reagents = { { 11176, 5 } }, source = "formula" },
    [20026] = { name = "Чары для нагрудника: здоровье V", colors = { 275, 295, 315, 335 }, reagents = { { 14343, 2 } }, source = "formula" },
    [20051] = { name = "Рунический арканитовый жезл", colors = { 290, 305, 322, 340 }, reagents = { { 16206, 1 }, { 13926, 1 }, { 16204, 10 }, { 16203, 4 }, { 11145, 1 }, { 14344, 2 } }, source = "formula" },
    [32664] = { name = "Рунический жезл из оскверненного железа", colors = { 300, 310, 325, 340 }, reagents = { { 25843, 1 }, { 16203, 4 }, { 14344, 6 }, { 16207, 1 } }, source = "trainer" },
    [34002] = { name = "Чары для наручей - штурм II", colors = { 300, 310, 325, 340 }, reagents = { { 22445, 6 } }, source = "trainer" },
    [27899] = { name = "Чары для наручей - грубая сила", colors = { 305, 315, 330, 345 }, reagents = { { 22445, 6 } }, source = "trainer" },
    [33996] = { name = "Чары для перчаток - штурм I", colors = { 310, 320, 335, 350 }, reagents = { { 22445, 8 } }, source = "trainer" },
    [28019] = { name = "Превосходное волшебное масло", colors = { 340, 340, 350, 360 }, reagents = { { 22445, 3 }, { 22792, 1 }, { 18256, 1 } }, source = "formula" },
    [32665] = { name = "Рунический адамантитовый жезл", colors = { 350, 370, 375, 380 }, reagents = { { 25844, 1 }, { 22446, 8 }, { 22449, 8 }, { 23571, 1 }, { 22461, 1 } }, source = "formula" },
    [60609] = { name = "Чары для плаща - скорость I", colors = { 350, 360, 370, 380 }, reagents = { { 34054, 6 } }, source = "trainer" },
    [60616] = { name = "Чары для наручей - удар III", colors = { 360, 370, 380, 390 }, reagents = { { 34054, 6 } }, source = "trainer" },
    [32667] = { name = "Рунический этерниевый жезл", colors = { 375, 375, 377, 385 }, reagents = { { 25845, 1 }, { 22446, 6 }, { 22445, 6 }, { 22462, 1 } }, source = "formula" },
    [60621] = { name = "Чары для оружия - могущество II", colors = { 380, 390, 400, 410 }, reagents = { { 34054, 2 }, { 34056, 4 } }, source = "trainer" },
    [44492] = { name = "Чары для нагрудника - здоровье VIII", colors = { 395, 405, 415, 425 }, reagents = { { 34055, 3 } }, source = "trainer" },
    [44488] = { name = "Чары для перчаток - точность", colors = { 410, 420, 430, 440 }, reagents = { { 34055, 4 } }, source = "trainer" },
    [44509] = { name = "Чары для нагрудника - восстановление маны", colors = { 420, 430, 440, 450 }, reagents = { { 34054, 4 }, { 34055, 4 } }, source = "trainer" },
    [69412] = { name = "Обледенение Бездны", colors = { 445, 445, 447, 450 }, reagents = { { 34057, 1 } }, source = "trainer" },
  },

  -- Disenchant yield by item level: dust id, average dust, extra id, average extra.
  yields = {
    { min = 16,  max = 25,  dust = 10940, n = 1.5 },
    { min = 26,  max = 35,  dust = 11083, n = 1.5 },
    { min = 36,  max = 45,  dust = 11137, n = 2.5 },
    { min = 46,  max = 55,  dust = 11176, n = 2.5 },
    { min = 56,  max = 65,  dust = 16204, n = 1.5, extra = 16203, en = 0.3 },
    { min = 66,  max = 99,  dust = 16204, n = 2.5 },
    { min = 100, max = 120, dust = 22445, n = 2.5 },
    { min = 121, max = 151, dust = 22445, n = 3 },
    { min = 152, max = 200, dust = 34054, n = 3.4, extra = 34055, en = 0.25 },
  },
}

E.protectedItems = {}
for _, r in ipairs(E.rods) do E.protectedItems[r.item] = true end
for _, t in pairs(E.vellum) do for _, id in pairs(t) do E.protectedItems[id] = true end end

VP.RegisterProfession(E)
