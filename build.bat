@echo off
rem Shortcut: build.bat [dev|release|debug] [--force] is towertool build (tools\towertool; TRAME=<folder> another toolkit, OUT=<file>).
rem Every other step: build\towertool.exe <command> (help lists them).
cd /d "%~dp0"
if not exist build mkdir build
formula build --emit obj --target windows --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools\towertool -o build\towertool.obj
if errorlevel 1 exit /b 1
lld-link build\towertool.obj kernel32.lib user32.lib advapi32.lib shell32.lib ws2_32.lib bcrypt.lib ole32.lib winhttp.lib shlwapi.lib psapi.lib ntdll.lib /SUBSYSTEM:CONSOLE /OUT:build\towertool.exe
if errorlevel 1 exit /b 1
del /q build\towertool.obj
build\towertool.exe build %*
