@echo off
setlocal
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  where py >nul 2>nul
  if errorlevel 1 (python -m venv .venv) else (py -3.12 -m venv .venv)
  if errorlevel 1 goto failed
)
set "PY=.venv\Scripts\python.exe"
"%PY%" -c "import numpy,pyarrow" >nul 2>nul
if errorlevel 1 (
  "%PY%" -m pip install --only-binary=:all: numpy pyarrow
  if errorlevel 1 goto failed
)
echo 1. Pilot: Jan 2025 from MSS_Ticks_2025.zip
echo 2. Pilot: Jan 2025 from free public sources
echo 3. Export months from annual ZIP files
echo 4. Download and audit 2021-2025 from public sources (3.51 GB)
choice /c 1234 /n /m "Select [1-4]: "
if errorlevel 5 goto failed
if errorlevel 4 goto full
if errorlevel 3 goto dates
if errorlevel 2 goto online
"%PY%" offline.py
goto done
:online
"%PY%" bank.py --export
goto done
:dates
"%PY%" choose.py
goto done
:full
"%PY%" bank.py --start 2021-01 --end 2025-12
:done
if errorlevel 1 goto failed
echo Done.
pause
exit /b 0
:failed
echo Incomplete. Review errors above.
pause
exit /b 1
