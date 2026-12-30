# VibeExport

Аддон для **World of Warcraft 3.3.5a (Wrath of the Lich King)**, который в один клик выгружает всё, что клиент знает о персонаже, в структурированный Markdown. Текст удобно скопировать и вставить в любой чат с нейросетью (LLM), а потом спросить, например: «как мне проще всего поднять шмот?».

В выгрузке **нет никаких промптов** — только данные персонажа. Везде, где это возможно, рядом с названием указан ID (itemID, enchantID, gemID, talentID, spellID, instanceID).

A WoW 3.3.5a addon that exports everything the client knows about your character as structured Markdown for AI/LLM analysis. No prompts, data only, with IDs next to names wherever available.

## Установка

Скопируйте папку `VibeExport` в `World of Warcraft/Interface/AddOns/` и включите аддон в списке модификаций на экране выбора персонажа.

## Использование

- На экране появляется маленькая круглая кнопка **AI**. По умолчанию она в правом нижнем углу. Её можно перетаскивать левой кнопкой мыши, положение запоминается между сессиями.
- **Левый клик** по кнопке открывает окно экспорта. **Правый клик** возвращает кнопку в правый нижний угол.
- В окне текст уже выделен: нажмите **Ctrl+C**, чтобы скопировать.
- Кнопки окна: **Select All** (выделить всё), **Refresh** (обновить данные), **Close** (закрыть). Окно можно перетаскивать, **Esc** его закрывает.
- Команды чата:
  - `/vibeexport` или `/vibeexport` — открыть/закрыть окно экспорта
  - `/vibeexport reset` — вернуть кнопку в правый нижний угол
  - `/vibeexport bank` — показать, когда банк кэшировался последний раз
  - `/vibeexport recipes` — показать, рецепты каких профессий сохранены и когда
  - `/vibeexport save` — сохранить полный экспорт для записи в файл
  - `/vibeexport help` — справка

## Сохранение в файл

Аддон автоматически сохраняет полный текст последнего экспорта каждого персонажа: при открытии окна экспорта, при нажатии **Refresh**, при смене мира и перед выходом из игры. Команда `/vibeexport save` принудительно формирует и сохраняет экспорт прямо сейчас.

Файл общий для всего аккаунта:
`World of Warcraft/WTF/Account/<ACCOUNT>/SavedVariables/VibeExport.lua`

Экспорт находится в `VibeExportExports[реалм][персонаж].text`, рядом записаны время экспорта (`exportedAt`, `exportedAtText`), причина сохранения (`saveReason`), класс, уровень и версия аддона. В шапке Markdown есть строка `- Saved to file: YYYY-MM-DD HH:MM:SS (reason: ...)`. Новый экспорт персонажа заменяет только его предыдущий экспорт.

WoW 3.3.5a записывает этот файл на диск **только при выходе в выбор персонажа, полном выходе из игры или `/reload`**. До этого момента `/vibeexport save` сохраняет данные только в памяти игры.

Начиная с версии 0.5.0 аддон заранее формирует экспорт в памяти, пока данные персонажа доступны: через несколько секунд после входа в мир, а затем не чаще раза в 3 секунды после изменения экипировки, сумок, талантов или символов, а также при открытии окна и `/vibeexport save`. При выходе из игры или `/reload` записывается этот последний корректный снимок, без повторного сбора данных: в этот момент API игры иногда уже возвращают нули, и раньше хороший экспорт мог быть заменён пустым (все характеристики 0, все слоты empty). Пустой или некорректный экспорт (уровень 0, максимум здоровья 0, нет экипировки и характеристик) никогда не заменяет сохранённый ранее. Строка `- Exported:` показывает время, когда снимок был сформирован, а `- Saved to file:` — время и причину записи.

VibeExport 0.5.1: в бою автоматическая пересборка снимка откладывается до окончания боя; `/vibeexport save` и открытие окна по-прежнему формируют новый экспорт. При выходе из игры во время боя записывается последний корректный снимок.

## Saving to a file

The addon automatically saves the full latest export of every character when the export window is opened or refreshed, when leaving the world, and before logging out. `/vibeexport save` forces a save immediately. All characters on the account are stored in
`World of Warcraft/WTF/Account/<ACCOUNT>/SavedVariables/VibeExport.lua`, under `VibeExportExports[realm][character].text`, together with `exportedAt`, `exportedAtText`, `saveReason`, class, level and addon version. The Markdown header includes a `- Saved to file: YYYY-MM-DD HH:MM:SS (reason: ...)` line.

WoW 3.3.5a writes this file to disk **only when logging out to character select, exiting the game, or running `/reload`**. Before that, `/vibeexport save` only stores the data in memory.

Since 0.5.0 the addon builds the export in memory ahead of time, while character data is available: a few seconds after entering the world, then at most once every 3 seconds after equipment, bag, talent or glyph changes, and when the export window is opened or `/vibeexport save` is used. On logout or `/reload` that last valid snapshot is written without collecting data again, because at that moment the game APIs can already return zeros, which previously could replace a good export with an empty one (all stats 0, every slot empty). An empty or invalid export (level 0, max health 0, no gear and no stats) never replaces the previously saved one. The `- Exported:` line shows when the snapshot was built, and `- Saved to file:` shows when and why it was written.

VibeExport 0.5.1: automatic snapshot rebuilds are deferred during combat until combat ends; `/vibeexport save` and opening the export window can still rebuild during combat. Logging out during combat writes the last valid snapshot.

## Что попадает в экспорт

1. **Character Overview** — имя, реалм, уровень, раса, класс, фракция, гильдия, локация, активный спек и распределение очков по веткам, предполагаемая роль (Tank / Healer / Melee DPS / Ranged DPS), обе специализации при двойном спеке, золото, средний уровень надетых предметов.
2. **Stats** — базовые характеристики, здоровье, ресурс, броня; ближний бой (сила атаки, крит, меткость, мастерство, пробивание брони, скорость); дальний бой; заклинания (сила заклинаний по школам, исцеление, крит, меткость, скорость, проникающая способность, MP5); защита (навык защиты, уклонение, парирование, блок, устойчивость); сопротивления больше нуля.
3. **Equipped Gear** — все 19 слотов: название, itemID, ilvl, качество, чары (название из подсказки + enchantID), камни (название + gemID), пустые гнёзда и их цвета, бонус за цвет гнёзд, прочность; временные чары на оружии.
4. **Talents** — обе специализации, если открыт двойной спек: распределение очков, активная, все изученные таланты с рангом и talentID.
5. **Glyphs** — большие и малые символы для обеих специализаций, с spellID.
6. **Professions & Skills** — основные и вторичные профессии, верховая езда, оружейные навыки, владение бронёй. Известные рецепты профессий (включая наложение чар и кулинарию) сохраняются, когда вы открываете окно профессии, и выводятся в подразделе **Known Recipes (Cached)** с spellID и itemID. Рецепты, открытые по ссылке из чата, не сохраняются.
7. **Currencies** — золото, честь, очки арены и все ненулевые валюты из вкладки валют с itemID.
8. **Bags** — все предметы в сумках (и связке ключей) с количеством. Для экипировки выводятся те же подробности, что и для надетых вещей: чары (название + enchantID), камни (название + gemID), пустые гнёзда с цветами и бонус за соответствие цветов. Одинаковые вещи с разными чарами или камнями выводятся отдельно; остальные предметы группируются по itemID.
9. **Bank (Cached)** — содержимое банка и сумок в банке. Клиент показывает банк только когда он открыт, поэтому аддон автоматически сохраняет снимок банка при каждом открытии, изменении и закрытии банка и указывает время снимка. Если банк ещё ни разу не открывали, в экспорте будет подсказка открыть его один раз. Для экипировки в банке чары, камни и пустые гнёзда восстанавливаются из сохранённых ссылок, поэтому предыдущий кэш работает сразу.
10. **Reputations** — все известные фракции по категориям, уровень отношения и прогресс.
11. **Raid & Dungeon Lockouts** — сохранённые подземелья и рейды с instanceID, сложностью, временем до сброса и статусом.

## Файлы

| Файл | Назначение |
| --- | --- |
| `VibeExport.toc` | Описание аддона (Interface 30300) |
| `Core.lua` | Общие функции, SavedVariables, слэш-команды, события |
| `BankCache.lua` | Кэширование банка в `VibeExportDB.bank` |
| `RecipeCache.lua` | Кэширование рецептов профессий в `VibeExportDB.recipes` |
| `Collectors.lua` | Сбор данных через API 3.3.5a |
| `Formatter.lua` | Формирование Markdown |
| `FileExport.lua` | Сохранение полных экспортов всех персонажей в `VibeExportExports` |
| `UI.lua` | Кнопка и окно экспорта |

Настройки и кэш банка хранятся отдельно для каждого персонажа (`WTF/Account/<аккаунт>/<реалм>/<персонаж>/SavedVariables/VibeExport.lua`).

## Equipped, bag and bank gear

VibeExport 0.4.0 exports enchantments, socketed gems, empty socket counts and colors, and socket bonuses for equipped gear and for equippable items in bags and the cached bank. Gear with different enchantments or gems is listed separately. Other items remain aggregated by item ID. Existing bank cache entries are supported without needing to reopen the bank.

## Tests

Run `luac5.1 -p *.lua` to check Lua 5.1 syntax. Run `lua5.1 tests/items.lua` from the repository root to run the simulated-client tests for item details.

VibeExport 0.5.2: команда `/ve` убрана, осталась только `/vibeexport`.
