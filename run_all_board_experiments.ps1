<#
.SYNOPSIS
    End-to-end ESP32-S3 hardware upload, benchmark, and Day 1 / Day 2 evaluation script for Team 11 (GigaChad).
.EXAMPLE
    .\run_all_board_experiments.ps1 -Port COM5
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$Port,
    [string]$A1Dir = "c:\Users\lalan\Desktop\edge ai\GigaChad-1",
    [string]$ArduinoCli = "C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe",
    [switch]$SkipUpload
)

$ErrorActionPreference = "Stop"
$ProjDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjDir

Write-Host "=== 1. Compiling and uploading doorbell_system.ino to $Port ===" -ForegroundColor Cyan
if (-not $SkipUpload) {
    & $ArduinoCli compile --fqbn "esp32:esp32:esp32s3:CDCOnBoot=cdc,PSRAM=opi" "$ProjDir\doorbell_system"
    & $ArduinoCli upload -p $Port --fqbn "esp32:esp32:esp32s3:CDCOnBoot=cdc,PSRAM=opi" "$ProjDir\doorbell_system"
    Start-Sleep -Seconds 3
}

Write-Host "=== 2. Checking board INFO ===" -ForegroundColor Cyan
python board_link.py --port $Port info

Write-Host "=== 3. Running board_check.py (all placements x kernels) -> board_check.json ===" -ForegroundColor Cyan
python board_check.py --port $Port

Write-Host "=== 4. Setting optimal placement (SRAM) and kernel (ESP-NN SIMD) ===" -ForegroundColor Cyan
python board_link.py --port $Port send "PLACE word sram"
python board_link.py --port $Port send "PLACE gesture sram"
python board_link.py --port $Port send "KERNEL word simd"
python board_link.py --port $Port send "KERNEL gesture simd"
python board_link.py --port $Port info

Write-Host "=== 5. Starting Assignment 1 battery server (port 8001) and Hub (port 8000) ===" -ForegroundColor Cyan
$a1Proc = Start-Process -FilePath "python" -ArgumentList "-m","uvicorn","app.main:app","--host","127.0.0.1","--port","8001" -WorkingDirectory $A1Dir -PassThru -WindowStyle Hidden
$env:A1_URL = "http://127.0.0.1:8001"
$env:HUB_LM = "none"
$hubProc = Start-Process -FilePath "python" -ArgumentList "-m","uvicorn","hub.app:app","--host","127.0.0.1","--port","8000" -WorkingDirectory $ProjDir -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 4

try {
    Write-Host "=== 6. Running Day 1 BASELINE (5 min) ===" -ForegroundColor Yellow
    python play_scene.py --team 11 --port $Port --day 1 --tag baseline --note "Defaults: thr=0.80, tilt_settle=0" --set word_thr=0.80 gest_thr=0.80 gest_need=2 tilt_settle=0

    Write-Host "=== 7. Running Day 1 FINAL with Hub (5 min) ===" -ForegroundColor Green
    python play_scene.py --team 11 --port $Port --day 1 --tag final --hub http://localhost:8000 --note "Improved: thr=0.90 + 3s post-tilt settle + improved reply.py" --set word_thr=0.90 gest_thr=0.90 gest_need=2 tilt_settle=3.0

    Write-Host "=== 8. Running Day 2 BASELINE (5 min) ===" -ForegroundColor Yellow
    python play_scene.py --team 11 --port $Port --day 2 --tag baseline --note "Unseen Day 2 defaults: thr=0.80, tilt_settle=0" --set word_thr=0.80 gest_thr=0.80 gest_need=2 tilt_settle=0

    Write-Host "=== 9. Running Day 2 FINAL with Hub (5 min) ===" -ForegroundColor Green
    python play_scene.py --team 11 --port $Port --day 2 --tag final --hub http://localhost:8000 --note "Unseen Day 2 frozen final: thr=0.90 + 3s post-tilt settle" --set word_thr=0.90 gest_thr=0.90 gest_need=2 tilt_settle=3.0

    Write-Host "=== 10. Regenerating report PDF with real board measurements ===" -ForegroundColor Cyan
    python generate_report.py
}
finally {
    Write-Host "=== Stopping background servers ===" -ForegroundColor Cyan
    if ($hubProc -and -not $hubProc.HasExited) { Stop-Process -Id $hubProc.Id -Force }
    if ($a1Proc -and -not $a1Proc.HasExited) { Stop-Process -Id $a1Proc.Id -Force }
}

Write-Host "DONE! All board runs saved. Commit and push run_11_*.json, board_check.json, and GigaChad_Team11_Project_Report.pdf." -ForegroundColor Green
