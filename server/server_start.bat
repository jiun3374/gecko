@echo off
cd /d "%~dp0"

echo [현재 위치]
cd

if exist "venv\Scripts\python.exe" (
    echo venv python exists
) else (
    echo venv python NOT found
    pause
    exit /b
)

"venv\Scripts\python.exe" -m uvicorn app.main:app --reload

pause