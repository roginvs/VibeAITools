#!/usr/bin/env python3
"""Короткая карта задачи или точный фрагмент Lua: без чтения больших файлов."""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TASKS = [
    (("професс", "режим", "profession", "mode"), "Профессия / режим",
     ("docs/EXTENDING.md", "Modes.lua:M.Attach", "ModeRuntime.lua:R.Refresh", "Blacksmith.lua", "RouteMode.lua:C.Build")),
    (("действ", "action", "клик", "click"), "Новое действие ЛКМ",
     ("docs/EXTENDING.md", "ActionRegistry.lua:A.Register", "Actions.lua:UI.Perform", "UI.lua:UI.UpdateSecure")),
    (("маршрут", "route", "рецепт", "recipe"), "Маршрут и рецепты",
     ("Data_JC.lua", "Data_Enchant.lua", "Data_Blacksmith.lua", "Planner.lua:P.ChooseOption", "Recipes.lua:P.KnowsRecipe")),
    (("покуп", "аукцион", "закуп", "auction", "buy"), "Закупка",
     ("Planner.lua:P.ShoppingTarget", "Auction.lua:A.RemainingNeed", "Shopping.lua:S.AhBuy", "Auction.lua:A.Buy", "Mail.lua:M.BeginPurchase")),
    (("прод", "sell", "неликвид"), "Продажа",
     ("Sell.lua:S.Surplus", "SellRules.lua:SR.LevelingAllowed", "Decision.lua:UI.FinishSales")),
    (("сумк", "bag", "место"), "Сумки и инструменты",
     ("Space.lua:B.Items", "Space.lua:nextMove", "Space.lua:blocked")),
    (("почт", "mail", "transit"), "Почта",
     ("Mail.lua:M.BeginPurchase", "Mail.lua:confirm", "Mail.lua:M.Counts")),
    (("подсказ", "tooltip", "hover", "текст"), "Подсказка",
     ("Text.lua:instruction", "Tooltip.lua:T.BuildStable", "Blacksmith.lua:BS.CacheTooltip")),
    (("настрой", "опци", "setting", "option"), "Настройки",
     ("Core.lua:VP.RegisterSettings", "Modes.lua:M.Attach", "Options.lua:UI.LayoutOptions")),
    (("экспорт", "export", "талант", "talent"), "Экспорт / таланты",
     ("Start.lua:S.ShowExport", "Export_Collectors.lua", "Export_Formatter.lua", "Talents.lua")),
    (("лог", "ошиб", "perf", "bug"), "Баг или скорость",
     ("tools/vplog.py", "Debug.lua", "Decision.lua:VP.Refresh", "tests/review_correctness.lua")),
]
DECL = re.compile(r"^(?:local\s+)?function\s+([\w.:]+)\s*\(")


def symbols(path):
    lines = path.read_text().splitlines()
    return lines, [(m.group(1), i) for i, line in enumerate(lines) if (m := DECL.match(line))]


def location(spec):
    file, sep, symbol = spec.partition(":")
    path = ROOT / file
    if sep and path.exists():
        _, defs = symbols(path)
        for name, line in defs:
            if name == symbol:
                return f"  {file}:{line + 1}  {symbol}"
    return f"  {file}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--task", default="", help="например: новая профессия / почта / tooltip")
    parser.add_argument("--symbol", help="точное имя функции, например BS.Build или VP.Refresh")
    parser.add_argument("--lines", type=int, default=60, help="лимит фрагмента, 1..160 строк")
    args = parser.parse_args()
    if args.symbol:
        found = False
        limit = max(1, min(160, args.lines))
        for path in sorted(ROOT.glob("*.lua")):
            lines, defs = symbols(path)
            for i, (name, start) in enumerate(defs):
                if name != args.symbol:
                    continue
                found = True
                end = defs[i + 1][1] if i + 1 < len(defs) else len(lines)
                stop = min(end, start + limit)
                print(f"{path.name}:{start + 1}–{end} ({end - start} строк, показано {stop - start})")
                for n in range(start, stop):
                    print(f"{n + 1:4}: {lines[n]}")
                if stop < end:
                    print(f"  Продолжение: sed -n '{stop + 1},{min(end, stop + limit)}p' {path.name}")
        if not found:
            parser.error(f"функция не найдена: {args.symbol}")
        return
    query = args.task.lower()
    matches = [task for task in TASKS if not query or any(word in query for word in task[0])]
    if not matches:
        parser.error("неизвестная задача; запусти без --task для краткой карты")
    for _, title, specs in matches:
        print(title + ":")
        for spec in specs:
            print(location(spec))
    print("\nЧитать функцию: python3 tools/vpcontext.py --symbol ИМЯ --lines 60")
    print("Новая профессия: данные + модуль с регистрациями + .toc + тест. Общие файлы не расширять ветками по ID.")


if __name__ == "__main__":
    main()
