@echo off
cd /d "%~dp0"
call npm run build
if errorlevel 1 (
  echo The build failed. Copy the text above into the chat.
) else (
  echo Finished. The website is in the "dist" folder.
)
pause
