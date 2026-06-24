@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1" -Port 8790 -BindAddress 0.0.0.0
