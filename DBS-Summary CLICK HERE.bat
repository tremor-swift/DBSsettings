@echo off
REM Drag one or more Percept .json files (or a folder) onto this file.
REM Double-click with nothing dropped to get a file picker.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0DBS-Summary.ps1" %*
pause
