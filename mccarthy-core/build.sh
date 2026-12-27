#!/usr/bin/env bash
# Зібрати й запустити історичне початкове насіння eval/apply лише засобами TinyCC.
# Очікуваний вивід: «(A . B)» і «(A . A)».
#   bash mccarthy-core/build.sh
set -euo pipefail
cd "$(dirname "$0")"

cc="${CC:-tcc}"
case "$(basename "$cc")" in
  tcc|tcc.exe) ;;
  *) echo "ПОМИЛКА: приклад McCarthy потребує TinyCC (TCC); отримано CC=$cc" >&2; exit 2 ;;
esac
command -v "$cc" >/dev/null 2>&1 || {
  echo "ПОМИЛКА: TinyCC не знайдено: $cc" >&2
  exit 2
}

"$cc" -O0 -o mccarthy-eval mccarthy-eval.s
./mccarthy-eval
