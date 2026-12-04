@echo off
setlocal
chcp 65001 >nul
set "NODE_OPTIONS="
set "NODE_PATH="
set "NODE_V8_COVERAGE="
"%~dp0runtime\node.exe" "%~dp0native\windows\preview.mjs"
if errorlevel 1 pause
