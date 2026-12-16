@echo off
setlocal
if not defined DOME_AUDIO_HOME set "DOME_AUDIO_HOME=%LOCALAPPDATA%\DomeAudioWorkbench"
if not defined DOME_EARSHOT_SOURCE set "DOME_EARSHOT_SOURCE=%~dp0..\earshot"
set "DOME_AUDIO_PYTHON=%DOME_AUDIO_HOME%\venv\Scripts\python.exe"

if not exist "%DOME_AUDIO_PYTHON%" (
    python -m venv "%DOME_AUDIO_HOME%\venv"
    if errorlevel 1 goto failed
)
"%DOME_AUDIO_PYTHON%" -c "from earshot import api; import soundfile" >nul 2>&1
if errorlevel 1 (
    if not exist "%DOME_EARSHOT_SOURCE%\pyproject.toml" (
        echo Earshot checkout not found: "%DOME_EARSHOT_SOURCE%"
        goto failed
    )
    "%DOME_AUDIO_PYTHON%" -m pip --disable-pip-version-check install "%DOME_EARSHOT_SOURCE%"
    if errorlevel 1 goto failed
)
"%DOME_AUDIO_PYTHON%" "%~dp0scripts\tools\audio_workbench\server.py" --open %*
if errorlevel 1 goto failed
exit /b 0

:failed
echo Could not start the audio workbench.
pause
exit /b 1
