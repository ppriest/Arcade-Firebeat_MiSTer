#!/bin/bash
# Builds ppp_enable.exe for Windows x64 with clang (MSVC target; needs the Windows SDK and MSVC
# libraries clang finds through Visual Studio). The C runtime is linked statically, so the .exe
# needs no redistributable.
set -e
cd "$(dirname "$0")"
clang -O2 -Wall -Wextra -D_CRT_SECURE_NO_WARNINGS -fms-runtime-lib=static -o ppp_enable.exe ppp_enable_win.c -lhid -lsetupapi
ls -l ppp_enable.exe
