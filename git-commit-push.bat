@echo off
set "GITPATH=C:\Program Files\Git\bin"
set "REPO=C:\Users\juv4u\Documents\GitHub\sens"
cd "%REPO%"
"%GITPATH%\git.exe" config --global --add safe.directory %REPO%
"%GITPATH%\git.exe" add --all
"%GITPATH%\git.exe" commit -m "W0: Windows host audit 2026-12-10 — 8 Ukrainian reports + coordination with web agents"
"%GITPATH%\git.exe" push origin main
echo Done.
pause