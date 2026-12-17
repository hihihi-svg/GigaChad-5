<#
.SYNOPSIS
    Starts Team 11's Assignment 1 Battery Server (port 8001) and Home Hub (port 8000) for Demo Day.
.EXAMPLE
    .\start_demo_hub.ps1
#>
param(
    [string]$A1Dir = "c:\Users\lalan\Desktop\edge ai\GigaChad-1",
    [string]$HubLm = "none"
)

$ProjDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host "Starting Assignment 1 Battery Server on http://127.0.0.1:8001 ..." -ForegroundColor Cyan
Start-Process -FilePath "powershell" -ArgumentList "-NoExit","-Command","Set-Location '$A1Dir'; python -m uvicorn app.main:app --host 127.0.0.1 --port 8001"

Start-Sleep -Seconds 2
Write-Host "Starting Home Hub on http://127.0.0.1:8000 (A1_URL=http://127.0.0.1:8001, HUB_LM=$HubLm) ..." -ForegroundColor Green
Start-Process -FilePath "powershell" -ArgumentList "-NoExit","-Command","Set-Location '$ProjDir'; `$env:A1_URL='http://127.0.0.1:8001'; `$env:HUB_LM='$HubLm'; python -m uvicorn hub.app:app --host 127.0.0.1 --port 8000"

Write-Host ""
Write-Host "Demo Day commands (replace <PORT> and <N>):" -ForegroundColor Yellow
Write-Host "  python board_link.py --port <PORT> send `"PLACE word sram`""
Write-Host "  python board_link.py --port <PORT> send `"PLACE gesture sram`""
Write-Host "  python board_link.py --port <PORT> send `"KERNEL word simd`""
Write-Host "  python board_link.py --port <PORT> send `"KERNEL gesture simd`""
Write-Host "  python door_scene.py --team 11 --day <N>"
Write-Host "  python play_scene.py --team 11 --port <PORT> --day <N> --hub http://localhost:8000 --tag demo"
