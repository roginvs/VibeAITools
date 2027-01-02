-- VibeAITools: кузнечное дело 1–450, клиент 3.3.5a ruRU.
-- Проверено: ru.wowhead.com/wotlk/spells/professions/blacksmithing (id, name, colors, reagents, creates).
-- AzerothCore data/sql/base/db_world/{trainer_spell,npc_vendor,item_template_locale}.sql:
-- TrainerId=59 (Алард Шмид, NPC 28694); координаты — установленный Questie Wotlk NPC DB.
-- source=auto у 2660: рецепт даётся при изучении профессии; чертежи не считаются обучением у тренера.
local VP = _G.VibeProf
local BS = {
  key = "bs", name = "Кузнечное дело", target = 450,
  skillNames = { ["Кузнечное дело"] = true, ["Blacksmithing"] = true },
  trainerText = "к Аларду Шмиду (Даларан, 45.3 27.7)", trainerShort = "учитель кузнечного дела",
  craftPlace = "У наковальни",
  tool = 5956, openSpell = 2018, windowText = "кузнечное дело", protectedItems = { [5956] = true },
  ranks = {
    { name = "Ученик", req = 0, max = 75 }, { name = "Подмастерье", req = 50, max = 150 },
    { name = "Умелец", req = 125, max = 225 }, { name = "Мастеровой", req = 200, max = 300 },
    { name = "Мастер", req = 275, max = 375 }, { name = "Великий мастер", req = 350, max = 450 },
  },
  items = {
    [1206] = "Моховой агат",
    [1210] = "Камень теней",
    [2319] = "Жесткая кожа",
    [2605] = "Зеленая краска",
    [2835] = "Грубый камень",
    [2836] = "Необработанный камень",
    [2838] = "Тяжелый камень",
    [2840] = "Медный слиток",
    [2841] = "Бронзовый слиток",
    [2842] = "Серебряный слиток",
    [2851] = "Медный плетеный пояс",
    [2857] = "Рунический медный пояс",
    [2862] = "Грубое точило",
    [2863] = "Зернистое точило",
    [2865] = "Грубые бронзовые поножи",
    [2866] = "Грубый бронзовый панцирь",
    [2868] = "Украшенные узором бронзовые наручи",
    [2880] = "Слабый плавень",
    [3466] = "Сильный плавень",
    [3470] = "Грубый шлифовальный камень",
    [3478] = "Зернистый шлифовальный камень",
    [3483] = "Посеребренные бронзовые рукавицы",
    [3486] = "Тяжелый точильный камень",
    [3491] = "Тяжелая бронзовая палица",
    [3575] = "Железный слиток",
    [3835] = "Зеленые железные наручи",
    [3842] = "Зеленые железные поножи",
    [3857] = "Уголь",
    [3859] = "Стальной слиток",
    [3860] = "Мифриловый слиток",
    [4338] = "Магическая ткань",
    [5956] = "Кузнечный молот",
    [6040] = "Золотые чешуйчатые наручи",
    [7910] = "Звездный рубин",
    [7912] = "Твердый камень",
    [7919] = "Тяжелые мифриловые латные рукавицы",
    [7920] = "Мифриловые чешуйчатые штаны",
    [7924] = "Мифриловые чешуйчатые наручи",
    [7930] = "Тяжелая мифриловая кираса",
    [7931] = "Мифриловый капюшон",
    [7963] = "Стальная кираса",
    [7964] = "Твердое точило",
    [7995] = "Чертеж: мифриловые чешуйчатые наручи",
    [8170] = "Грубая кожа",
    [12359] = "Ториевый слиток",
    [12365] = "Массивный камень",
    [12404] = "Массивное точило",
    [12408] = "Ториевые наручи",
    [12409] = "Ториевые сапоги",
    [12410] = "Ториевый шлем",
    [12643] = "Массивное грузило",
    [14047] = "Руническая ткань",
    [18567] = "Плавень стихий",
    [23445] = "Слиток оскверненного железа",
    [23446] = "Адамантитовый слиток",
    [23482] = "Латные перчатки из оскверненного железа",
    [23484] = "Латный пояс из оскверненного железа",
    [23490] = "Плетеный мундир из оскверненного железа",
    [23491] = "Плетеные перчатки из оскверненного железа",
    [23493] = "Плетеный капюшон из оскверненного железа",
    [23498] = "Молот из оскверненного железа",
    [23503] = "Адамантитовый колун",
    [23591] = "Чертеж: адамантитовый колун",
    [35624] = "Извечная земля",
    [35627] = "Извечная тьма",
    [36913] = "Слиток саронита",
    [36916] = "Слиток кобальта",
    [37663] = "Слиток титановой стали",
    [37701] = "Кристаллизованная земля",
    [37705] = "Кристаллизованная вода",
    [39083] = "Кобальтовый наплечники",
    [39084] = "Кобальтовый шлем",
    [39086] = "Кобальтовые ножные латы",
    [39087] = "Кобальтовый пояс",
    [39088] = "Кобальтовые сапоги",
    [40668] = "Кобальтовый треугольный щит",
    [40672] = "Закаленная саронитовая кираса",
    [40949] = "Шипастые кобальтовые сапоги",
    [40955] = "Рогатый кобальтовый шлем",
    [41116] = "Закаленные саронитовые наручи",
    [41240] = "Кобальтодробитель",
    [41243] = "Зубчатая кобальтовая секира",
    [41345] = "Устрашающие ножные латы",
    [41357] = "Устрашающие боевые рукавицы",
    [41394] = "Сверкающие сапоги из титановой стали",
    [42443] = "Деревянная рапира саронитовой справедливости",
    [43102] = "Ледяной шар",
  },
  crafted = {}, -- Шлифовальные камни можно покупать готовыми; горное дело не требуется.
  toolVendor = "Палья Амбосс (Даларан, 45.9 28.8) / Кайта Подземная Кузня (Штормград, 63.3 37.7)",
  vendorReagents = {
    [2880] = "Палья Амбосс (Даларан, 45.9 28.8) / Кайта Подземная Кузня (Штормград, 63.3 37.7)",
    [3466] = "Палья Амбосс (Даларан, 45.9 28.8) / Кайта Подземная Кузня (Штормград, 63.3 37.7)",
    [3857] = "Палья Амбосс (Даларан, 45.9 28.8) / Кайта Подземная Кузня (Штормград, 63.3 37.7)",
    [18567] = "Палья Амбосс (Даларан, 45.9 28.8) / Кайта Подземная Кузня (Штормград, 63.3 37.7)",
    [2605] = "Доминик Стефано (Даларан, 35.6 34.4)", -- npc_vendor 28726; Questie 28726
  },
  recipes = {
    [2660] = { name = "Грубое точило", colours = {1, 15, 35, 55}, reagents = { {2835, 1} }, source = "auto", item = 2862 }, -- Wowhead WotLK spell=2660; начальный рецепт
    [2661] = { name = "Медный плетеный пояс", colours = {35, 75, 95, 115}, reagents = { {2840, 6} }, source = "trainer", item = 2851 }, -- Wowhead WotLK spell=2661; AC trainer_spell 59
    [2665] = { name = "Зернистое точило", colours = {65, 65, 72, 80}, reagents = { {2836, 1} }, source = "trainer", item = 2863 }, -- Wowhead WotLK spell=2665; AC trainer_spell 59
    [2666] = { name = "Рунический медный пояс", colours = {70, 110, 130, 150}, reagents = { {2840, 10} }, source = "trainer", item = 2857 }, -- Wowhead WotLK spell=2666; AC trainer_spell 59
    [2668] = { name = "Грубые бронзовые поножи", colours = {105, 145, 160, 175}, reagents = { {2841, 6} }, source = "trainer", item = 2865 }, -- Wowhead WotLK spell=2668; AC trainer_spell 59
    [2670] = { name = "Грубый бронзовый панцирь", colours = {105, 145, 160, 175}, reagents = { {2841, 7} }, source = "trainer", item = 2866 }, -- Wowhead WotLK spell=2670; AC trainer_spell 59
    [2672] = { name = "Украшенные узором бронзовые наручи", colours = {120, 150, 165, 180}, reagents = { {2841, 5}, {3478, 2} }, source = "trainer", item = 2868 }, -- Wowhead WotLK spell=2672; AC trainer_spell 59
    [3296] = { name = "Тяжелая бронзовая палица", colours = {130, 160, 175, 190}, reagents = { {2841, 8}, {3466, 1}, {1206, 1}, {1210, 1}, {3478, 2}, {2319, 2} }, source = "trainer", item = 3491 }, -- Wowhead WotLK spell=3296; AC trainer_spell 59
    [3320] = { name = "Грубый шлифовальный камень", colours = {25, 45, 65, 85}, reagents = { {2835, 2} }, source = "trainer", item = 3470 }, -- Wowhead WotLK spell=3320; AC trainer_spell 59
    [3326] = { name = "Зернистый шлифовальный камень", colours = {75, 75, 87, 100}, reagents = { {2836, 2} }, source = "trainer", item = 3478 }, -- Wowhead WotLK spell=3326; AC trainer_spell 59
    [3333] = { name = "Посеребренные бронзовые рукавицы", colours = {135, 165, 180, 195}, reagents = { {2841, 8}, {2842, 1}, {3478, 2} }, source = "trainer", item = 3483 }, -- Wowhead WotLK spell=3333; AC trainer_spell 59
    [3337] = { name = "Тяжелый точильный камень", colours = {125, 125, 137, 150}, reagents = { {2838, 3} }, source = "trainer", item = 3486 }, -- Wowhead WotLK spell=3337; AC trainer_spell 59
    [3501] = { name = "Зеленые железные наручи", colours = {165, 190, 202, 215}, reagents = { {3575, 6}, {2605, 1} }, source = "trainer", item = 3835 }, -- Wowhead WotLK spell=3501; AC trainer_spell 59
    [3506] = { name = "Зеленые железные поножи", colours = {155, 180, 192, 205}, reagents = { {3575, 8}, {3486, 1}, {2605, 1} }, source = "trainer", item = 3842 }, -- Wowhead WotLK spell=3506; AC trainer_spell 59
    [7223] = { name = "Золотые чешуйчатые наручи", colours = {185, 210, 222, 235}, reagents = { {3859, 5}, {3486, 2} }, source = "trainer", item = 6040 }, -- Wowhead WotLK spell=7223; AC trainer_spell 59
    [9916] = { name = "Стальная кираса", colours = {200, 225, 237, 250}, reagents = { {3859, 16}, {3486, 3} }, source = "trainer", item = 7963 }, -- Wowhead WotLK spell=9916; AC trainer_spell 59
    [9918] = { name = "Твердое точило", colours = {200, 200, 205, 210}, reagents = { {7912, 1} }, source = "trainer", item = 7964 }, -- Wowhead WotLK spell=9918; AC trainer_spell 59
    [9928] = { name = "Тяжелые мифриловые латные рукавицы", colours = {205, 225, 235, 245}, reagents = { {3860, 6}, {4338, 4} }, source = "trainer", item = 7919 }, -- Wowhead WotLK spell=9928; AC trainer_spell 59
    [9931] = { name = "Мифриловые чешуйчатые штаны", colours = {210, 230, 240, 250}, reagents = { {3860, 12} }, source = "trainer", item = 7920 }, -- Wowhead WotLK spell=9931; AC trainer_spell 59
    [9937] = { name = "Мифриловые чешуйчатые наручи", colours = {215, 235, 245, 255}, reagents = { {3860, 8} }, source = "design", item = 7924, design = 7995, designVendor = "Харгган (Внутренние земли, 13.4 44.1)" }, -- Wowhead WotLK spell=9937; AC npc_vendor/item_template
    [9959] = { name = "Тяжелая мифриловая кираса", colours = {230, 250, 260, 270}, reagents = { {3860, 16} }, source = "trainer", item = 7930 }, -- Wowhead WotLK spell=9959; AC trainer_spell 59
    [9961] = { name = "Мифриловый капюшон", colours = {230, 250, 260, 270}, reagents = { {3860, 10}, {4338, 6} }, source = "trainer", item = 7931 }, -- Wowhead WotLK spell=9961; AC trainer_spell 59
    [16640] = { name = "Массивное грузило", colours = {250, 255, 257, 260}, reagents = { {12365, 1}, {14047, 1} }, source = "trainer", item = 12643 }, -- Wowhead WotLK spell=16640; AC trainer_spell 59
    [16641] = { name = "Массивное точило", colours = {250, 255, 257, 260}, reagents = { {12365, 1} }, source = "trainer", item = 12404 }, -- Wowhead WotLK spell=16641; AC trainer_spell 59
    [16644] = { name = "Ториевые наручи", colours = {255, 275, 285, 295}, reagents = { {12359, 8} }, source = "trainer", item = 12408 }, -- Wowhead WotLK spell=16644; AC trainer_spell 59
    [16652] = { name = "Ториевые сапоги", colours = {280, 300, 310, 320}, reagents = { {12359, 12}, {8170, 8} }, source = "trainer", item = 12409 }, -- Wowhead WotLK spell=16652; AC trainer_spell 59
    [16653] = { name = "Ториевый шлем", colours = {280, 300, 310, 320}, reagents = { {12359, 12}, {7910, 1} }, source = "trainer", item = 12410 }, -- Wowhead WotLK spell=16653; AC trainer_spell 59
    [29545] = { name = "Латные перчатки из оскверненного железа", colours = {300, 310, 320, 330}, reagents = { {23445, 4} }, source = "trainer", item = 23482 }, -- Wowhead WotLK spell=29545; AC trainer_spell 59
    [29547] = { name = "Латный пояс из оскверненного железа", colours = {305, 315, 325, 335}, reagents = { {23445, 4} }, source = "trainer", item = 23484 }, -- Wowhead WotLK spell=29547; AC trainer_spell 59
    [29551] = { name = "Плетеный капюшон из оскверненного железа", colours = {300, 310, 320, 330}, reagents = { {23445, 4} }, source = "trainer", item = 23493 }, -- Wowhead WotLK spell=29551; AC trainer_spell 59
    [29552] = { name = "Плетеные перчатки из оскверненного железа", colours = {310, 320, 330, 340}, reagents = { {23445, 5} }, source = "trainer", item = 23491 }, -- Wowhead WotLK spell=29552; AC trainer_spell 59
    [29556] = { name = "Плетеный мундир из оскверненного железа", colours = {320, 330, 340, 350}, reagents = { {23445, 9} }, source = "trainer", item = 23490 }, -- Wowhead WotLK spell=29556; AC trainer_spell 59
    [29558] = { name = "Молот из оскверненного железа", colours = {315, 325, 335, 345}, reagents = { {23445, 10} }, source = "trainer", item = 23498 }, -- Wowhead WotLK spell=29558; AC trainer_spell 59
    [29568] = { name = "Адамантитовый колун", colours = {330, 340, 350, 360}, reagents = { {23446, 8} }, source = "design", item = 23503, design = 23591, designVendor = "Аарон Холлман (Шаттрат, 64.1 72.0)" }, -- Wowhead WotLK spell=29568; AC npc_vendor/item_template
    [52567] = { name = "Кобальтовые ножные латы", colours = {370, 375, 380, 385}, reagents = { {36916, 5} }, source = "trainer", item = 39086 }, -- Wowhead WotLK spell=52567; AC trainer_spell 59
    [52568] = { name = "Кобальтовый пояс", colours = {350, 360, 370, 380}, reagents = { {36916, 4} }, source = "trainer", item = 39087 }, -- Wowhead WotLK spell=52568; AC trainer_spell 59
    [52569] = { name = "Кобальтовые сапоги", colours = {350, 360, 370, 380}, reagents = { {36916, 4} }, source = "trainer", item = 39088 }, -- Wowhead WotLK spell=52569; AC trainer_spell 59
    [52571] = { name = "Кобальтовый шлем", colours = {370, 375, 380, 385}, reagents = { {36916, 5} }, source = "trainer", item = 39084 }, -- Wowhead WotLK spell=52571; AC trainer_spell 59
    [52572] = { name = "Кобальтовый наплечники", colours = {360, 370, 375, 380}, reagents = { {36916, 4} }, source = "trainer", item = 39083 }, -- Wowhead WotLK spell=52572; AC trainer_spell 59
    [54550] = { name = "Кобальтовый треугольный щит", colours = {360, 370, 375, 380}, reagents = { {36916, 4} }, source = "trainer", item = 40668 }, -- Wowhead WotLK spell=54550; AC trainer_spell 59
    [54553] = { name = "Закаленная саронитовая кираса", colours = {400, 405, 410, 415}, reagents = { {36916, 6}, {36913, 5}, {37701, 1} }, source = "trainer", item = 40672 }, -- Wowhead WotLK spell=54553; AC trainer_spell 59
    [54918] = { name = "Шипастые кобальтовые сапоги", colours = {380, 385, 390, 395}, reagents = { {36916, 7} }, source = "trainer", item = 40949 }, -- Wowhead WotLK spell=54918; AC trainer_spell 59
    [54949] = { name = "Рогатый кобальтовый шлем", colours = {400, 405, 410, 415}, reagents = { {36916, 8} }, source = "trainer", item = 40955 }, -- Wowhead WotLK spell=54949; AC trainer_spell 59
    [55017] = { name = "Закаленные саронитовые наручи", colours = {410, 415, 420, 425}, reagents = { {36913, 13} }, source = "trainer", item = 41116 }, -- Wowhead WotLK spell=55017; AC trainer_spell 59
    [55201] = { name = "Кобальтодробитель", colours = {380, 385, 390, 395}, reagents = { {36916, 8} }, source = "trainer", item = 41240 }, -- Wowhead WotLK spell=55201; AC trainer_spell 59
    [55204] = { name = "Зубчатая кобальтовая секира", colours = {390, 395, 400, 405}, reagents = { {36916, 10} }, source = "trainer", item = 41243 }, -- Wowhead WotLK spell=55204; AC trainer_spell 59
    [55301] = { name = "Устрашающие боевые рукавицы", colours = {420, 430, 440, 450}, reagents = { {36913, 12}, {35624, 1} }, source = "trainer", item = 41357 }, -- Wowhead WotLK spell=55301; AC trainer_spell 59
    [55303] = { name = "Устрашающие ножные латы", colours = {425, 435, 445, 455}, reagents = { {36913, 14}, {35624, 1} }, source = "trainer", item = 41345 }, -- Wowhead WotLK spell=55303; AC trainer_spell 59
    [55377] = { name = "Сверкающие сапоги из титановой стали", colours = {440, 450, 460, 470}, reagents = { {36913, 4}, {37663, 3}, {43102, 1} }, source = "trainer", item = 41394 }, -- Wowhead WotLK spell=55377; AC trainer_spell 59
    [55628] = { name = "Гнездо в наручах", colours = {400, 400, 400, 400}, reagents = { {36913, 4}, {35624, 1} }, source = "trainer" }, -- Wowhead WotLK spell=55628; AC trainer_spell 59
    [55641] = { name = "Гнездо в перчатках", colours = {400, 400, 400, 400}, reagents = { {36913, 4}, {35627, 1} }, source = "trainer" }, -- Wowhead WotLK spell=55641; AC trainer_spell 59
    [56280] = { name = "Деревянная рапира саронитовой справедливости", colours = {410, 415, 420, 425}, reagents = { {36913, 15}, {37705, 2} }, source = "trainer", item = 42443 }, -- Wowhead WotLK spell=56280; AC trainer_spell 59
  },
  steps = {
    { id = "bs_1_25", from = 1, to = 25, options = { { id = "s2660", parts = { {2660, 25} } } } }, -- Wowhead WotLK spell=2660; AC trainer_spell 59 / npc_vendor
    { id = "bs_25_45", from = 25, to = 45, options = { { id = "s3320", parts = { {3320, 45} } } } }, -- Wowhead WotLK spell=3320; AC trainer_spell 59 / npc_vendor
    { id = "bs_45_65", from = 45, to = 65, options = { { id = "s2661", parts = { {2661, 65} } } } }, -- Wowhead WotLK spell=2661; AC trainer_spell 59 / npc_vendor
    { id = "bs_65_75", from = 65, to = 75, options = { { id = "s2665", parts = { {2665, 75} } } } }, -- Wowhead WotLK spell=2665; AC trainer_spell 59 / npc_vendor
    { id = "bs_75_90", from = 75, to = 90, options = { { id = "s3326", parts = { {3326, 90} } }, { id = "s2666", parts = { {2666, 90} } } } }, -- Wowhead WotLK spell=3326,2666; AC trainer_spell 59 / npc_vendor
    { id = "bs_90_105", from = 90, to = 105, options = { { id = "s2666", parts = { {2666, 105} } } } }, -- Wowhead WotLK spell=2666; AC trainer_spell 59 / npc_vendor
    { id = "bs_105_125", from = 105, to = 125, options = { { id = "s2668", parts = { {2668, 125} } }, { id = "s2670", parts = { {2670, 125} } } } }, -- Wowhead WotLK spell=2668,2670; AC trainer_spell 59 / npc_vendor
    { id = "bs_125_140", from = 125, to = 140, options = { { id = "s3337", parts = { {3337, 140} } }, { id = "s2672", parts = { {2672, 140} } } } }, -- Wowhead WotLK spell=3337,2672; AC trainer_spell 59 / npc_vendor
    { id = "bs_140_155", from = 140, to = 155, options = { { id = "s2672", parts = { {2672, 155} } }, { id = "s3333", parts = { {3333, 155} } } } }, -- Wowhead WotLK spell=2672,3333; AC trainer_spell 59 / npc_vendor
    { id = "bs_155_165", from = 155, to = 165, options = { { id = "s3506", parts = { {3506, 165} } } } }, -- Wowhead WotLK spell=3506; AC trainer_spell 59 / npc_vendor
    { id = "bs_165_190", from = 165, to = 190, options = { { id = "s3501", parts = { {3501, 190} } } } }, -- Wowhead WotLK spell=3501; AC trainer_spell 59 / npc_vendor
    { id = "bs_190_200", from = 190, to = 200, options = { { id = "s7223", parts = { {7223, 200} } } } }, -- Wowhead WotLK spell=7223; AC trainer_spell 59 / npc_vendor
    { id = "bs_200_210", from = 200, to = 210, options = { { id = "s9918", parts = { {9918, 210} } }, { id = "s9916", parts = { {9916, 210} } } } }, -- Wowhead WotLK spell=9918,9916; AC trainer_spell 59 / npc_vendor
    { id = "bs_210_225", from = 210, to = 225, options = { { id = "s9928", parts = { {9928, 225} } }, { id = "s9931", parts = { {9931, 225} } } } }, -- Wowhead WotLK spell=9928,9931; AC trainer_spell 59 / npc_vendor
    { id = "bs_225_235", from = 225, to = 235, options = { { id = "s9937", parts = { {9937, 235} } }, { id = "s9928", parts = { {9928, 235} } } } }, -- Wowhead WotLK spell=9937,9928; AC trainer_spell 59 / npc_vendor
    { id = "bs_235_250", from = 235, to = 250, options = { { id = "s9961", parts = { {9961, 250} } }, { id = "s9959", parts = { {9959, 250} } } } }, -- Wowhead WotLK spell=9961,9959; AC trainer_spell 59 / npc_vendor
    { id = "bs_250_260", from = 250, to = 260, options = { { id = "s16641", parts = { {16641, 260} } }, { id = "s16640", parts = { {16640, 260} } } } }, -- Wowhead WotLK spell=16641,16640; AC trainer_spell 59 / npc_vendor
    { id = "bs_260_275", from = 260, to = 275, options = { { id = "s16644", parts = { {16644, 275} } } } }, -- Wowhead WotLK spell=16644; AC trainer_spell 59 / npc_vendor
    { id = "bs_275_280", from = 275, to = 280, options = { { id = "s16644", parts = { {16644, 280} } } } }, -- Wowhead WotLK spell=16644; AC trainer_spell 59 / npc_vendor
    { id = "bs_280_300", from = 280, to = 300, options = { { id = "s16652", parts = { {16652, 300} } }, { id = "s16653", parts = { {16653, 300} } } } }, -- Wowhead WotLK spell=16652,16653; AC trainer_spell 59 / npc_vendor
    { id = "bs_300_310", from = 300, to = 310, options = { { id = "s29545", parts = { {29545, 310} } }, { id = "s29551", parts = { {29551, 310} } } } }, -- Wowhead WotLK spell=29545,29551; AC trainer_spell 59 / npc_vendor
    { id = "bs_310_320", from = 310, to = 320, options = { { id = "s29552", parts = { {29552, 320} } }, { id = "s29547", parts = { {29547, 320} } } } }, -- Wowhead WotLK spell=29552,29547; AC trainer_spell 59 / npc_vendor
    { id = "bs_320_330", from = 320, to = 330, options = { { id = "s29556", parts = { {29556, 330} } }, { id = "s29558", parts = { {29558, 330} } } } }, -- Wowhead WotLK spell=29556,29558; AC trainer_spell 59 / npc_vendor
    { id = "bs_330_350", from = 330, to = 350, options = { { id = "s29568", parts = { {29568, 350} } }, { id = "s29556", parts = { {29556, 350} } } } }, -- Wowhead WotLK spell=29568,29556; AC trainer_spell 59 / npc_vendor
    { id = "bs_350_360", from = 350, to = 360, options = { { id = "s52568", parts = { {52568, 360} } }, { id = "s52569", parts = { {52569, 360} } } } }, -- Wowhead WotLK spell=52568,52569; AC trainer_spell 59 / npc_vendor
    { id = "bs_360_370", from = 360, to = 370, options = { { id = "s54550", parts = { {54550, 370} } }, { id = "s52572", parts = { {52572, 370} } } } }, -- Wowhead WotLK spell=54550,52572; AC trainer_spell 59 / npc_vendor
    { id = "bs_370_380", from = 370, to = 380, options = { { id = "s52567", parts = { {52567, 380} } }, { id = "s52571", parts = { {52571, 380} } } } }, -- Wowhead WotLK spell=52567,52571; AC trainer_spell 59 / npc_vendor
    { id = "bs_380_390", from = 380, to = 390, options = { { id = "s54918", parts = { {54918, 390} } }, { id = "s55201", parts = { {55201, 390} } } } }, -- Wowhead WotLK spell=54918,55201; AC trainer_spell 59 / npc_vendor
    { id = "bs_390_400", from = 390, to = 400, options = { { id = "s55204", parts = { {55204, 400} } } } }, -- Wowhead WotLK spell=55204; AC trainer_spell 59 / npc_vendor
    { id = "bs_400_410", from = 400, to = 410, options = { { id = "s54949", parts = { {54949, 410} } }, { id = "s54553", parts = { {54553, 410} } } } }, -- Wowhead WotLK spell=54949,54553; AC trainer_spell 59 / npc_vendor
    { id = "bs_410_420", from = 410, to = 420, options = { { id = "s55017", parts = { {55017, 420} } }, { id = "s56280", parts = { {56280, 420} } } } }, -- Wowhead WotLK spell=55017,56280; AC trainer_spell 59 / npc_vendor
    { id = "bs_420_430", from = 420, to = 430, options = { { id = "s55301", parts = { {55301, 430} } } } }, -- Wowhead WotLK spell=55301; AC trainer_spell 59 / npc_vendor
    { id = "bs_430_440", from = 430, to = 440, options = { { id = "s55303", parts = { {55303, 440} } } } }, -- Wowhead WotLK spell=55303; AC trainer_spell 59 / npc_vendor
    { id = "bs_440_450", from = 440, to = 450, options = { { id = "s55377", parts = { {55377, 450} } } } }, -- Wowhead WotLK spell=55377; AC trainer_spell 59 / npc_vendor
  },
}
-- В русской локализации название услуги учителя иногда отличается от
-- названия созданного предмета (например, spell 3337 / item 3486).
-- Клиентское GetSpellInfo даёт точное имя для сопоставления услуги/рецепта.
for spell, recipe in pairs(BS.recipes) do
  local actual = VP.Safe(GetSpellInfo, spell)
  if type(actual) == "string" and actual ~= "" then recipe.name = actual end
end
VP.RegisterProfession(BS)
