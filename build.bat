@echo off
:: Shortcut: build.bat [debug|release] [--force] is towertool build (tools\towertool; GT=<folder> another toolkit, OUT=<file>).
:: Every other step: odin run tools\towertool -collection:gt=ext/gui_toolkit/src -out:build\towertool.exe -- <command> (help lists them).
cd /D "%~dp0"
if not exist build mkdir build
odin run tools\towertool -collection:gt=ext/gui_toolkit/src -out:build\towertool.exe -keep-executable -- build %*
