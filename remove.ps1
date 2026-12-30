# 檢查並移除偽裝成「稅務通告／稽查名單」的遠控木馬（特徵見 README）。
# 預設只檢查；加 -Apply 才會清除。沒找到已知特徵時不做任何變更。檔案只移到隔離區，不直接刪除。
param(
    [switch]$Apply,
    [string]$SetupDir = 'C:\ProgramData\Microsoft OneDrive\setup',
    [string]$RunExe = 'C:\Program Files (x86)\Microsoft OneNote\Pldilmn6p.exe',
    [string]$Quarantine = ('C:\Quarantine_IR_{0:yyyyMMdd_HHmmss}' -f (Get-Date))
)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($Apply) { throw '請以系統管理員身分執行。' }
    Write-Warning '目前不是系統管理員，可能看不到隱藏的排程，檢查結果不完整。'
}

# ---- 檢查 ----
$setupPattern = [regex]::Escape($SetupDir + '\')
$tasks = @(Get-ScheduledTask | Where-Object { ($_.Actions.Execute -join ' ') -match $setupPattern })
$services = @(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\*' -ErrorAction SilentlyContinue | Where-Object { $_.ImagePath -match $setupPattern })
$runs = @(Get-ChildItem Registry::HKEY_USERS -ErrorAction SilentlyContinue | ForEach-Object {
    $key = "Registry::$($_.Name)\Software\Microsoft\Windows\CurrentVersion\Run"
    $item = Get-ItemProperty $key -ErrorAction SilentlyContinue
    if ($item) { $item.PSObject.Properties | Where-Object { $_.Name -eq 'DVATARVXE43' -or "$($_.Value)" -match 'Pldilmn6p\.exe' } |
        ForEach-Object { [pscustomobject]@{ Key = $key; Name = $_.Name; Value = $_.Value } } }
})
# OneDrive 本身也會使用 setup 資料夾，所以要看到已知木馬檔案才算
$badFiles = @('P1MUS023051proc.exe', 'TSMgrSvc.exe', 'plugins\NSecRpter.exe', 'plugins\NvSmartMax64.dll' |
    ForEach-Object { Join-Path $SetupDir $_ } | Where-Object { Test-Path -LiteralPath $_ })
$moves = @()
if ($badFiles) { $moves += $SetupDir }
if (Test-Path -LiteralPath $RunExe) { $badFiles += $RunExe; $moves += $RunExe }

foreach ($t in $tasks) { Write-Host "[發現] 排程：$($t.TaskPath)$($t.TaskName)" -ForegroundColor Red }
foreach ($s in $services) { Write-Host "[發現] 服務：$($s.PSChildName) => $($s.ImagePath)" -ForegroundColor Red }
foreach ($r in $runs) { Write-Host "[發現] 登入啟動：$($r.Name) => $($r.Value)" -ForegroundColor Red }
foreach ($f in $badFiles) { Write-Host "[發現] 檔案：$f`n       SHA256 $((Get-FileHash -LiteralPath $f).Hash)" -ForegroundColor Red }

if (-not ($tasks -or $services -or $runs -or $badFiles)) {
    Write-Host '沒有找到這一版木馬的已知特徵，未做任何變更。' -ForegroundColor Green
    Write-Host '這不代表電腦一定安全：木馬的檔名和位置可能會換。'
    return
}
if (-not $Apply) { Write-Host "`n以上只是檢查結果，尚未變更任何東西。" -ForegroundColor Yellow; return }

# ---- 清除 ----
function Step([string]$What, [scriptblock]$Do) {
    try { & $Do; Write-Host "[完成] $What" -ForegroundColor Green }
    catch { $script:failed++; Write-Host "[失敗] $What : $_" -ForegroundColor Red }
}
$failed = 0
New-Item -ItemType Directory $Quarantine -Force -ErrorAction Stop | Out-Null
Start-Transcript (Join-Path $Quarantine 'remove.log') | Out-Null

# 1. 先拔除自動啟動，避免重新啟動
$n = 0
foreach ($t in $tasks) {
    $n++
    Step "移除排程 $($t.TaskName)" {
        Export-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop | Set-Content (Join-Path $Quarantine "task_$n.xml") -Encoding Unicode
        Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop
    }
}
foreach ($s in $services) {
    Step "移除服務 $($s.PSChildName)" {
        reg.exe export "HKLM\SYSTEM\CurrentControlSet\Services\$($s.PSChildName)" (Join-Path $Quarantine "$($s.PSChildName).reg") /y | Out-Null
        Stop-Service $s.PSChildName -Force -ErrorAction SilentlyContinue
        sc.exe delete $s.PSChildName | Out-Null
        if ($LASTEXITCODE) { throw "sc.exe 錯誤碼 $LASTEXITCODE" }
    }
}
foreach ($r in $runs) {
    Step "移除登入啟動 $($r.Name)" {
        "$($r.Key)`r`n$($r.Name) = $($r.Value)" | Add-Content (Join-Path $Quarantine 'run.txt') -Encoding UTF8
        Remove-ItemProperty $r.Key -Name $r.Name -ErrorAction Stop
    }
}

# 2. 結束由「工作排程器」啟動、且沒有 -s 服務名稱的 svchost（正常 svchost 的父程序是 services.exe）
$procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
$sched = @($procs | Where-Object { $_.Name -eq 'svchost.exe' -and $_.CommandLine -match '-s Schedule\b' } | ForEach-Object ProcessId)
foreach ($p in $procs | Where-Object { $_.Name -eq 'svchost.exe' -and $sched -contains $_.ParentProcessId -and $_.CommandLine -and $_.CommandLine -notmatch '\s-s\s' }) {
    Step "結束異常 svchost PID $($p.ProcessId)" { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop }
}

# 3. 隔離檔案，並改副檔名避免誤點
foreach ($src in $moves) {
    Step "隔離 $src" {
        $dst = Join-Path $Quarantine (Split-Path $src -Leaf)
        Move-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
        Get-ChildItem -LiteralPath $dst -Recurse -Force -File | Where-Object { $_.Extension -match '^\.(exe|dll|sys|bat|cmd|ps1|vbs|js)$' } |
            ForEach-Object { $_.Attributes = 'Normal'; Rename-Item -LiteralPath $_.FullName -NewName ($_.Name + '.quarantined') -ErrorAction Stop }
    }
}

# 4. 移除木馬加入的 Defender 排除（安裝其他防毒時 Defender 未執行，會顯示失敗）
Step '移除 Defender 排除 C:\ProgramData' { Remove-MpPreference -ExclusionPath 'C:\ProgramData', "$SetupDir\plugins" -ErrorAction Stop }

Stop-Transcript | Out-Null
Write-Host "`n隔離區：$Quarantine（請勿打開裡面的檔案）"
if ($failed) { Write-Host "有 $failed 個步驟失敗，請看上方訊息。" -ForegroundColor Red }
Write-Host '請保持斷網並立刻重新開機，再檢查一次。' -ForegroundColor Yellow
