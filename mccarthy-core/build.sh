#!/usr/bin/env bash
# Перевірити початкові дві траси через окремі модулі ядра й обчислювача.
set -euo pipefail
cd "$(dirname "$0")"
bash linux/build.sh mccarthy-kernel
./mccarthy-kernel tests/eval-module/smoke.lisp
