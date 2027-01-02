# ARCHITECTURE.md — VibeAITools 0.9.1

## Файлы (порядок загрузки = .toc)

| Файл | Назначение | Публичное API |
|---|---|---|
| Core.lua | пространство имён, SV, проверка, события, блокировка в бою | `VP.InitDB`, `VP.On`, `VP.IsActive`, `VP.RequestUpdate`, `VP.RegisterProfession` |
| Store.lua | владелец spent/bulk по профессиям | `VP.Store.Spent/Bulk/Bind/ResetSpent/OWNERS` |
| Prices.lua | чтение цен Аукционатора | `VP.Prices.ByName/ByID/MeanSamples/Median` |
| Inventory.lua | обход сумок, разбор ссылок | `VP.Inventory.EachSlot/BagCounts/ItemID/LinkParts` |
| Trade.lua | окно профессии | `VP.Trade.EachRecipe/FindSpell/FindName` |
| Debug.lua | кольцевой журнал | `VP.Debug.Add` |
| Data_JC.lua | данные ювелирки | `VP.professions.jc` |
| Data_Earn.lua | огранки для заработка | `VP.EarnCuts` |
| Data_Enchant.lua | маршрут наложения чар 1–450 | `VP.professions.ench` |
| Data_Blacksmith.lua | маршрут кузнечного дела 1–450, источники, торговцы | `VP.professions.bs` |
| Modes.lua | вкладки и режимы | `VP.Modes.Current/Set/Get/Profession/list` |
| Enchant.lua | режим «Наложение чар» | `VP.Enchant.On/Build/Decide/Perform/Macro` |
| Blacksmith.lua | режим «Кузнечное», общие покупки/крафт/почта | `VP.Blacksmith.On/Build/Decide/Perform/ChooseOption/CacheTooltip` |
| Account.lua | общие для аккаунта нужды совы, отправка почтой | `VP.Account.*` |
| Mail.lua | почта, покупки в пути | `VP.Mail.*` |
| Planner.lua | план прокачки ювелирки, инвентарь, задачи | `VP.Planner.Build/Tasks/GetInventory/GetSkill/ItemName` |
| Auction.lua | поиск, покупка, выставление, цены продажи | `VP.Auction.*` |
| Craft.lua | крафт и тренер | `VP.Craft.DoCraft/Learn/TradeSkillOpen` |
| Earn.lua | режим зарабатывания, стратегии | `VP.Earn.On/Plan/Decide/RegisterStrategy/AllCuts` |
| Recipes.lua | изученные рецепты | `VP.Recipes.*`, `P.KnowsRecipe` |
| Sell.lua | что и куда продавать | `VP.Sell.*` |
| Spend.lua | учёт расходов | `VP.Spend.*` |
| Space.lua | место в сумках, раскладка | `VP.Space`, `VP.Bags` |
| Decision.lua | выбор действия ювелирки, `VP.Refresh` | `UI.Decide`, `UI.NextBuy` |
| Text.lua | тексты инструкций | `UI.Instruction`, `UI.TaskView` |
| Actions.lua | выполнение клика, занятость | `UI.Perform`, `UI.BusyStatus` |
| UI.lua | кнопка, защищённые атрибуты, главное окно | `UI.UpdateSecure`, `UI.CreateButton` |
| Options.lua | окно ПКМ и настройки | `UI.CreateOptions`, `UI.LayoutOptions` |
| Tooltip.lua | стабильная подсказка | `VP.Tooltip.Build` |

## Поток

Событие → `VP.RequestUpdate` → `VP.Refresh` (Decision.lua): если вкладка «Наложение чар» → `Enchant.Build/Decide`; иначе план ювелирки → `UI.Decide` → почта/продажа/место → в режиме зарабатывания `Earn.Decide` → `VP.decision` → кнопка, окно, подсказка. ЛКМ → `UI.Perform`.

## Сохранённые данные и владельцы

`VibeAIToolsDB` — на персонажа; `VibeAIToolsAccountDB` — на аккаунт.

| Поле | Владелец |
|---|---|
| `tab`, `workMode` | Modes |
| `capPercent`, `prof`, `button`, `window`, `hidden`, `sellAH`, `sellPriceMode`, `autoBags`, `schema` | Core |
| `choices`, `bank`, `milestones` | Planner |
| `recipes`, `recipesUnknown`, `recipesScanned` | Recipes |
| `mail*`, `moneyMail` | Mail |
| `spentByProf[prof]`, `bulkByProf[prof]` (legacy `spent`/`bulk` указывают на текущую профессию) | Store |
| `earnLimit`, `earnStats` | Earn |
| `enchBought`, `enchJunk`, `enchDEConfirmed` | Enchant |
| `debug` | Debug |
| `VibeAIToolsAccountDB.enchNeeds` | Account |

Миграция: при первом запуске старые `spent`/`bulk` переносятся в `spentByProf.jc`/`bulkByProf.jc` (`perProfMigrated`). Настройки не теряются.


### 0.12.2: что хранится на персонажа, а что на аккаунт

`VibeAIToolsDB` объявлен в .toc как `SavedVariablesPerCharacter`, поэтому всё в нём своё у каждого персонажа. `VibeAIToolsAccountDB` (`SavedVariables`) общий для аккаунта.

| Ключ | Где | Область |
|---|---|---|
| `tab`, `workMode`, `optionsGeneral` | VibeAIToolsDB | персонаж (выбранная вкладка/режим) |
| `choices`, `milestones`, `bank` | VibeAIToolsDB | персонаж (выбор плана, вехи, кэш банка) |
| `recipes`, `recipesUnknown`, `recipesScanned` | VibeAIToolsDB | персонаж |
| `mail`, `mailMeta`, `mailPending`, `mailBuys`, `mailBuysMigrated`, `moneyMail`, `mailScannedAt` | VibeAIToolsDB | персонаж |
| `spentByProf`, `bulkByProf`, `spent`, `bulk` | VibeAIToolsDB | персонаж |
| `earnLimit`, `earnStats`, `earnStrategies` | VibeAIToolsDB | персонаж |
| `ahPosted`, `enchBought`, `enchJunk`, `enchDEConfirmed`, `enchDEOff`, `enchBuyGreensOff` | VibeAIToolsDB | персонаж |
| `daily`, `jcDaily*`, `cookDaily*` | VibeAIToolsDB | персонаж |
| `emblemOn` | VibeAIToolsDB | персонаж |
| `debug`, `lastError`, `lastErrorAt`, `lastErrorStack` | VibeAIToolsDB | персонаж |
| `capPercent`, `prof`, `sellAH`, `sellFirst`, `sellPriceMode`, `autoBags`, `autoBagsEvict`, `enchOwnGear`, `sellKeep`, `button`, `window`, `hidden` | VibeAIToolsDB | персонаж (настройки и положение окна тоже свои у каждого) |
| `schema`, флаги `*Migrated*`, `*Default1xx`, `launcherShown041`, `capHintShown`, `perProfMigrated`, `tradeFilterRepair025` | VibeAIToolsDB | персонаж (служебные) |
| `enchNeedsByChar["Имя-Реалм"]` | VibeAIToolsAccountDB | аккаунт, запись на каждого персонажа |

Утечек состояния персонажа через таблицу аккаунта не найдено. В сохранённых данных Булкобабы видно, что вкладку «Наложение чар» он выбрал сам (журнал 00:16:01). С 0.12.2 при первом обращении к вкладке после входа, когда список навыков загружен, вкладка профессии, которой у персонажа нет, заменяется на профессию, которая у него есть, иначе на «Зарабатывание». Отдельная миграция не нужна: данные и так лежат по персонажам, настройки не меняются.

## Как добавить

- **Профессию:** `Data_<Prof>.lua` с `key, name, skillNames, trainerText, target, ranks, items, recipes, steps, openSpell, protectedItems`, `VP.RegisterProfession`.
- **Режим/вкладку:** `VP.Modes.Register({ id, title, prof })`; если у режима своя логика — ветка в `VP.Refresh` (как `Enchant.On()`) и в `UI.Instruction` по флагу решения.
- **Стратегию заработка:** `VP.Earn.RegisterStrategy({ id, title, Cuts = function() return {...} end })`. Покупка, почта, крафт и продажа общие.
- **Действие клика:** новый `d.click` обработать в `Actions.lua` и в текстах.

## 0.10.0

Новые модули: `Data_Extra.lua` (данные просеивания, ежедневок, эмблем), `Prospect.lua`, `Daily.lua`, `Emblem.lua`, `Repost.lua`, `Summary.lua`. Они подключаются в конце `VP.Refresh` в `Decision.lua`: в режиме зарабатывания после «Хватит» пробуются просеивание, перевыставление и эмблемы; ежедневки ювелира — на вкладках ювелирки и зарабатывания. Защищённые макросы просеивания и объединения предметов ежедневки задаются в `UI.UpdateSecure`. Настройки эмблем и сводка — внизу окна ПКМ (`Options.lua`).

Ежедневки кулинарии Даларана для Альянса: VP.CookDaily в конце Daily.lua. Работают только в режиме зарабатывания; настраиваются в окне ПКМ, вкладка «Зарабатывание», и показываются только персонажам с кулинарией. Продажа излишков и проверка золота имеют приоритет (UI.EarnPriority); предметы активной ежедневки не продаются.

## 0.12.6

Приоритет зарабатывания задаётся одним упорядоченным списком UI.EarnRules в Decision.lua: продажа излишков, обмен эмблем у соответствующего торговца, покупка для заработка. Вдали от торговца эмблемы показываются только дополнительной подсказкой «Можно заодно».


## 0.14.0: кузнечное дело и глубина закупки

`shoppingSteps` — общая настройка прокачки трёх профессий на персонаже: 1 — текущий шаг, N — N шагов с текущим, 0 — весь оставшийся маршрут. Ползунок в окне ПКМ на вкладках профессий; `nil` сохраняет прежний режим до первого изменения. `Planner.ShoppingTarget/SetShoppingSteps` определяют горизонт; чары считают материалы через `Enchant.ApplyShoppingSteps`, кузнечное — через `Blacksmith.Build`.

Кузнечное дело использует `Planner`, `Craft`, штатный аукцион через `Enchant.AhBuy`, почту и правила продажи. Только подтверждённые сервером покупки попадают в transit; расходы фиксируются в `spentByProf.bs.steps`. Флюсы, уголь, краска и молот покупаются у торговца, молот защищён от продажи и сортировки. Чертежи 9937/29568: сначала аукцион, затем ограниченный запас торговца; при распродаже маршрут берёт обучаемый запасной рецепт. Автоматического заработка кузнецом нет.

Экспорт уже собирает все основные профессии и рецепты открытого окна, включая кузнечное дело; отдельного формата не требуется. После 400 подсказка объясняет гнёзда для обоих сетов Outfitter; применение гнёзд ручное. Режим не выполняет действия в бою, группе, рейде и подземелье. После добавления файлов требуется полный перезапуск клиента.
