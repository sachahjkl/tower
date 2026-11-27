#!/usr/bin/env bash
# Shortcut: ./build.sh [debug|release] [--force] is towertool build (tools/towertool; GT=<folder> another toolkit, OUT=<file>).
# Every other step: odin run tools/towertool -collection:gt=ext/gui_toolkit/src -out:build/towertool -- <command> (help lists them).
cd "$(dirname "$0")" && mkdir -p build && exec odin run tools/towertool -collection:gt=ext/gui_toolkit/src -out:build/towertool -keep-executable -- build "$@"
