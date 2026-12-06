#!/usr/bin/env bash
# Shortcut: ./build.sh [dev|release|debug] [--force] is towertool build (tools/towertool; TRAME=<folder> another toolkit, OUT=<file>).
# Every other step: ./build/towertool <command> (help lists them).
cd "$(dirname "$0")" && mkdir -p build && formula build --emit-obj --collection trame=ext/gui_toolkit/src --collection vendor=ext/gui_toolkit/vendor tools/towertool -o build/towertool.o && cc -no-pie build/towertool.o -lm -ldl -lpthread -o build/towertool && rm -f build/towertool.o && exec ./build/towertool build "$@"
