#!/usr/bin/env bash
# Зібрати mccarthy-kernel.s і запустити на .lisp-файлі (за замовчуванням
# demo.lisp). Kernel читає програму з argv[1] -- розширення означає
# писати новий .lisp-файл, не чіпаючи цей скрипт чи асемблер.
# Спробуй: ./build-kernel.sh listutils.lisp
# MCCARTHY_KERNEL_OUT може задати окремий шлях для виконуваного файла.
set -euo pipefail
cd "$(dirname "$0")"
kernel_out="${MCCARTHY_KERNEL_OUT:-mccarthy-kernel}"
if [[ "$kernel_out" != /* ]]; then
  kernel_out="$PWD/$kernel_out"
fi
bash linux/build.sh "$kernel_out"
"$kernel_out" "${1:-demo.lisp}"
