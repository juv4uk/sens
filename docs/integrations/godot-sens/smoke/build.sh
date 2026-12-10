#!/usr/bin/env bash
# Build the smoke GDExtension. Requires a C compiler (gcc/clang, or `pip install ziglang`).
set -e
CC="${CC:-cc}"
[ -n "$ZIG" ] && CC="$ZIG cc"
mkdir -p bin
$CC -shared -fPIC -O1 -o bin/libsmoke.so smoke.c
echo "built bin/libsmoke.so"
