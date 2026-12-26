@echo off
rem Starts wifi-doctor. Windows asks for administrator rights.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0wifidoc.ps1"
