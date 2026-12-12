@echo off
rem Open the Gunprint project in the bundled Godot 4.7.2 editor.
rem Launching Godot without --path shows the Project Manager and its recent
rem projects; this script always points it at the folder that contains it.
setlocal
rem Resolve the folder containing this script without a trailing separator.
for %%I in ("%~dp0.") do set "ROOT=%%~fI"
set "GODOT=%ROOT%\tools\godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" (
	echo Could not find the bundled Godot editor at:
	echo   %GODOT%
	echo.
	echo Use Godot 4.7.x manually and open project.godot in this folder.
	pause
	exit /b 1
)
start "" "%GODOT%" --editor --path "%ROOT%"
