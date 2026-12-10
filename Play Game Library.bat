@echo off
title Game Library
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve.ps1" %*
