#!/usr/bin/env bash
# Run every VibeProf test with an honest exit code.
# Usage: bash tests/all.sh   (from the repository root)
cd "$(dirname "$0")/.." || exit 2
fail=0
for f in *.lua tests/*.lua; do
  luac5.1 -p "$f" || { echo "SYNTAX $f"; fail=1; }
done
# mock.lua читает игровой .toc напрямую; smoke-тест проверяет загрузку всех файлов.
n=0
for t in tests/*.lua; do
  [ "$t" = tests/mock.lua ] && continue
  n=$((n + 1))
  out=$(lua5.1 "$t" 2>&1)
  rc=$?
  if [ $rc -ne 0 ] || echo "$out" | grep -q '^FAIL'; then
    fail=1
    echo "== $t (exit $rc)"
    echo "$out" | tail -n 25
  fi
done
if [ $fail -eq 0 ]; then echo "OK: $n tests passed"; else echo "FAILED"; fi
exit $fail
