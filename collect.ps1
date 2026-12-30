# 離線唯讀蒐證腳本（Windows PowerShell 5.1）
# 不連網、不執行樣本、不解壓縮、不刪改系統；只在 OutDir 寫入報告。
param(
    [string]$Sample,
    [int]$Days = 30,
    [string]$ProcessName = '*',   # 02 只檢查名稱符合的程序
    [string]$Roots,   # 12 只掃描指定資料夾，多個用分號分隔
    [string[]]$Only,   # 只跑指定區段，例如 -Only 01,12
    [string]$OutDir = (Join-Path $PSScriptRoot ("evidence_{0}_{1:yyyyMMdd_HHmmss}" -f $env:COMPUTERNAME, (Get-Date)))
)

$ErrorActionPreference = 'Continue'
$Only = @($Only -split ',' | Where-Object { $_ })
$since = (Get-Date).AddDays(-$Days)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Warning '目前不是系統管理員，部分資料會缺漏。建議改用「以系統管理員身分執行」。' }
if (-not $PSBoundParameters.ContainsKey('Sample')) {
    $Sample = Read-Host '請貼上可疑檔案的完整路徑（已被隔離或不知道就直接按 Enter）'
}
$Sample = "$Sample".Trim().Trim('"')
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$script:sectionErrors = New-Object Collections.Generic.List[string]
function Save-Section([string]$Name, [scriptblock]$Block, [switch]$Text) {
    if ($Only -and $Only -notcontains $Name.Substring(0, 2)) { return }
    Write-Host "收集 $Name ..."
    # 逐筆收進 List：中途發生終止錯誤時，已收集的資料仍會寫出
    $data = New-Object Collections.Generic.List[object]
    try {
        & $Block 2>&1 | ForEach-Object {
            if ($_ -is [Management.Automation.ErrorRecord]) { $script:sectionErrors.Add("[$Name] $_ (行 $($_.InvocationInfo.ScriptLineNumber))") } else { $data.Add($_) }
        }
    } catch { $script:sectionErrors.Add("[$Name] 區段中斷，資料不完整: $_ (行 $($_.InvocationInfo.ScriptLineNumber))") }
    if ($Text) { $data | Out-String -Width 4096 | Set-Content -LiteralPath (Join-Path $OutDir "$Name.txt") -Encoding UTF8 }
    else { $data | Export-Csv -LiteralPath (Join-Path $OutDir "$Name.csv") -NoTypeInformation -Encoding UTF8 }
}

$sigCache = @{}; $hashCache = @{}
function Get-Sig([string]$Path) {
    if (-not $Path) { return $null }
    if (-not $sigCache.ContainsKey($Path)) {
        $sig = try { Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop } catch { $null }
        $sigCache[$Path] = [pscustomobject]@{ Signature = $(if ($sig) { "$($sig.Status)" } else { '無法讀取' }); Signer = "$($sig.SignerCertificate.Subject)" }
    }
    $sigCache[$Path]
}
function Get-Hash([string]$Path) {
    if (-not $Path) { return $null }
    if (-not $hashCache.ContainsKey($Path)) {
        $hashCache[$Path] = try { (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash } catch { '無法讀取' }
    }
    $hashCache[$Path]
}

Save-Section '00_system' -Text {
    "收集時間: $(Get-Date -Format o)"; "系統管理員: $isAdmin"; "使用者: $(whoami)"; "回溯天數: $Days"
    Get-CimInstance Win32_OperatingSystem | Format-List Caption, Version, InstallDate, LastBootUpTime
    '--- 本機帳號 ---'; Get-LocalUser | Format-Table Name, Enabled, LastLogon, PasswordLastSet -AutoSize
    '--- 本機管理員 ---'; net.exe localgroup ((Get-LocalGroup -SID 'S-1-5-32-544').Name)
}

Save-Section '01_processes' {
    $all = try { @(Get-CimInstance Win32_Process -ErrorAction Stop) } catch {
        Write-Error "WMI 無法使用，改用 Get-Process（缺少父程序與命令列）: $_" -ErrorAction Continue
        @(Get-Process | ForEach-Object { [pscustomobject]@{ ProcessId = $_.Id; Name = $_.ProcessName; ParentProcessId = $null; CreationDate = $_.StartTime; ExecutablePath = $_.Path; CommandLine = $null } })
    }
    $names = @{}; $all | ForEach-Object { $names[[int]$_.ProcessId] = $_.Name }
    foreach ($p in $all) {
        $f = Get-Sig $p.ExecutablePath
        [pscustomobject]@{ PID = $p.ProcessId; Name = $p.Name; PPID = $p.ParentProcessId; Parent = $(if ($p.ParentProcessId) { $names[[int]$p.ParentProcessId] })
            Started = $p.CreationDate; Path = $p.ExecutablePath; CommandLine = $p.CommandLine
            Signature = $f.Signature; Signer = $f.Signer; SHA256 = Get-Hash $p.ExecutablePath }
    }
}

# DLL 側載：列出從 Windows / Program Files 以外載入，或簽章無效的模組
Save-Section '02_modules' {
    foreach ($p in Get-Process -Name $ProcessName -ErrorAction SilentlyContinue) {
        $mods = try { $p.Modules } catch { @() }
        foreach ($m in $mods) {
            if (-not $m.FileName) { continue }
            $outside = $m.FileName -notmatch '^[A-Z]:\\(Windows|Program Files( \(x86\))?)\\'
            $f = Get-Sig $m.FileName
            if ($outside -or $f.Signature -ne 'Valid') {
                [pscustomobject]@{ PID = $p.Id; Process = $p.ProcessName; Module = $m.FileName; Signature = $f.Signature; Signer = $f.Signer; SHA256 = Get-Hash $m.FileName }
            }
        }
    }
}

Save-Section '03_network' {
    $pn = @{}; Get-Process | ForEach-Object { $pn[[int]$_.Id] = $_.ProcessName }
    Get-NetTCPConnection | ForEach-Object {
        [pscustomobject]@{ State = $_.State; Local = "$($_.LocalAddress):$($_.LocalPort)"; Remote = "$($_.RemoteAddress):$($_.RemotePort)"
            PID = $_.OwningProcess; Process = $pn[[int]$_.OwningProcess]; Created = $_.CreationTime }
    }
}
Save-Section '04_dns_cache' { Get-DnsClientCache | Select-Object Entry, RecordName, Type, Data }

Save-Section '05_registry_autoruns' -Text {
    $roots = @('Registry::HKEY_LOCAL_MACHINE') + @(Get-ChildItem Registry::HKEY_USERS -ErrorAction SilentlyContinue |
        Where-Object Name -notmatch '_Classes$' | ForEach-Object { "Registry::$($_.Name)" })
    $keys = 'Software\Microsoft\Windows\CurrentVersion\Run', 'Software\Microsoft\Windows\CurrentVersion\RunOnce',
        'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce',
        'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run', 'Software\Microsoft\Windows NT\CurrentVersion\Winlogon',
        'Software\Microsoft\Windows NT\CurrentVersion\Windows', 'Environment',
        'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    foreach ($r in $roots) { foreach ($k in $keys) {
        if (Test-Path "$r\$k") { "### $r\$k"; Get-ItemProperty "$r\$k" | Select-Object * -ExcludeProperty PS* | Format-List }
    } }
    '### Image File Execution Options (Debugger / SilentProcessExit)'
    Get-ChildItem 'HKLM:\Software\Microsoft\Windows NT\CurrentVersion\Image File Execution Options', 'HKLM:\Software\Microsoft\Windows NT\CurrentVersion\SilentProcessExit' -ErrorAction SilentlyContinue |
        ForEach-Object { $v = Get-ItemProperty $_.PSPath; if ($v.Debugger -or $v.MonitorProcess) { "$($_.Name) => $($v.Debugger) $($v.MonitorProcess)" } }
}

$shell = New-Object -ComObject WScript.Shell
Save-Section '06_startup_folders' {
    $dirs = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup") +
        @(Get-ChildItem "$env:SystemDrive\Users" -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup' })
    Get-ChildItem -LiteralPath ($dirs | Where-Object { Test-Path -LiteralPath $_ }) -File -Force | ForEach-Object {
        # CreateShortcut 對既有 .lnk 只是讀取；沒有呼叫 Save()
        $l = if ($_.Extension -eq '.lnk') { $shell.CreateShortcut($_.FullName) }
        [pscustomobject]@{ File = $_.FullName; Created = $_.CreationTime; Target = $l.TargetPath; Arguments = $l.Arguments; SHA256 = Get-Hash $_.FullName }
    }
}

Save-Section '07_scheduled_tasks' {
    foreach ($t in Get-ScheduledTask) {
        [pscustomobject]@{ Task = $t.TaskPath + $t.TaskName; State = $t.State; Author = $t.Author; Date = $t.Date; RunAs = $t.Principal.UserId; Level = $t.Principal.RunLevel; Hidden = $t.Settings.Hidden
            Action = (($t.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments) $($_.ClassId)" }) -join ' | ') }
    }
}

Save-Section '08_services_drivers' {
    $items = try { @(Get-CimInstance Win32_Service -ErrorAction Stop) + @(Get-CimInstance Win32_SystemDriver -ErrorAction Stop) } catch {
        Write-Error "WMI 無法使用，改讀登錄檔: $_" -ErrorAction Continue
        $st = @{}; Get-Service | ForEach-Object { $st[$_.Name] = $_.Status }
        @(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\*' -ErrorAction SilentlyContinue | Where-Object ImagePath | ForEach-Object {
            [pscustomobject]@{ Name = $_.PSChildName; DisplayName = $_.DisplayName; State = $st[$_.PSChildName]; StartMode = $_.Start; StartName = $_.ObjectName; PathName = $_.ImagePath } })
    }
    foreach ($s in $items) {
        $path = "$($s.PathName)" -replace '^\\\?\?\\', '' -replace '^\\?SystemRoot', $env:SystemRoot -replace '^System32\\', "$env:SystemRoot\System32\"
        $exe = if ($path -match '^"([^"]+)"') { $Matches[1] } elseif ($path -match '^(.+?\.(exe|sys|dll))') { $Matches[1] } else { $path }
        $f = if ($exe -and (Test-Path -LiteralPath $exe)) { Get-Sig $exe }
        $dll = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)\Parameters" -Name ServiceDll -ErrorAction SilentlyContinue).ServiceDll
        [pscustomobject]@{ Name = $s.Name; Display = $s.DisplayName; State = $s.State; Start = $s.StartMode; Account = $s.StartName; Path = $s.PathName; ServiceDll = $dll
            Signature = $f.Signature; Signer = $f.Signer; SHA256 = $(if ($f) { Get-Hash $exe }) }
    }
}

Save-Section '09_wmi_persistence' -Text {
    foreach ($c in '__EventFilter', '__EventConsumer', '__FilterToConsumerBinding') {
        "### $c"; Get-CimInstance -Namespace root\subscription -ClassName $c | Format-List *
    }
}

Save-Section '10_defender' -Text {
    '### 狀態'; Get-MpComputerStatus | Format-List AMRunningMode, AntivirusEnabled, RealTimeProtectionEnabled, IsTamperProtected, AntivirusSignatureLastUpdated
    '### 排除項目（木馬常自行加入）'; Get-MpPreference | Format-List Exclusion*, Disable*
    '### 偵測到的威脅'; Get-MpThreat | Format-List *
    '### 偵測紀錄'; Get-MpThreatDetection | Format-List *
}

Save-Section '11_events' {
    $filters = @{ LogName = 'System'; Id = 7045; StartTime = $since },
        @{ LogName = 'Microsoft-Windows-Windows Defender/Operational'; Id = 1006, 1007, 1008, 1015, 1116, 1117, 1118, 1119, 5001, 5007, 5010, 5012; StartTime = $since },
        @{ LogName = 'Microsoft-Windows-PowerShell/Operational'; Id = 4104; Level = 3; StartTime = $since },
        @{ LogName = 'Security'; Id = 4697, 4698, 4720, 4732, 1102; StartTime = $since }
    foreach ($q in $filters) {
        try { Get-WinEvent -FilterHashtable $q -MaxEvents 500 -ErrorAction Stop |
            Select-Object TimeCreated, LogName, Id, @{ n = 'Message'; e = { $m = "$($_.Message)"; $m.Substring(0, [Math]::Min(4000, $m.Length)) } }
        } catch { if ($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound') { Write-Error "$($q.LogName): $_" -ErrorAction Continue } }
    }
}

Save-Section '12_recent_files' {
    $ext = '.exe', '.dll', '.scr', '.com', '.pif', '.sys', '.bat', '.cmd', '.ps1', '.vbs', '.vbe', '.js', '.jse', '.wsf', '.hta', '.lnk', '.msi', '.zip', '.rar', '.7z', '.iso', '.img', '.vhd', '.vhdx', '.chm'
    $dirs = if ($Roots) { $Roots -split ';' } else { "$env:SystemDrive\Users", $env:ProgramData, "$env:SystemRoot\Temp", "$env:SystemRoot\Tasks" }
    $dirs = @($dirs | Where-Object { Test-Path -LiteralPath $_ })
    $stack = New-Object Collections.Generic.Stack[string]; $dirs | ForEach-Object { $stack.Push($_) }
    while ($stack.Count) {
        $d = $stack.Pop()
        try { $entries = (New-Object IO.DirectoryInfo $d).GetFileSystemInfos() } catch { Write-Error "無法讀取資料夾 ${d}: $($_.Exception.Message)" -ErrorAction Continue; continue }
        foreach ($e in $entries) {
            $reparse = [bool]($e.Attributes -band [IO.FileAttributes]::ReparsePoint)
            if ($e -is [IO.DirectoryInfo]) {
                # 不跟隨 junction / symlink，避免無限迴圈；OneDrive 資料夾仍會進入
                $sysLink = $reparse -and ($e.Attributes -band [IO.FileAttributes]::System) -and ($e.Attributes -band [IO.FileAttributes]::Hidden)
                if ($sysLink) { continue }
                if (-not $reparse -or -not (Get-Item -LiteralPath $e.FullName -Force -ErrorAction SilentlyContinue).LinkType) { $stack.Push($e.FullName) }
                continue
            }
            if ($ext -notcontains $e.Extension.ToLower() -or ($e.CreationTime -lt $since -and $e.LastWriteTime -lt $since)) { continue }
            $cloud = [int]$e.Attributes -band 0x401000   # 僅存在雲端的檔案，讀取會觸發下載
            $f = if (-not $cloud) { Get-Sig $e.FullName }
            [pscustomobject]@{ Path = $e.FullName; Size = $e.Length; Created = $e.CreationTime; Modified = $e.LastWriteTime; Attributes = $e.Attributes
                Signature = $f.Signature; Signer = $f.Signer; SHA256 = $(if ($cloud) { '僅存在雲端' } else { Get-Hash $e.FullName })
                Source = $(try { (Get-Content -LiteralPath $e.FullName -Stream Zone.Identifier -ErrorAction Stop) -join ' ' } catch { '' }) }
        }
    }
}

Save-Section '13_installed_programs' {
    Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'Registry::HKEY_USERS\*\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate, InstallLocation
}

Save-Section '14_hosts_proxy' -Text {
    '### hosts'; Get-Content "$env:SystemRoot\System32\drivers\etc\hosts"
    '### WinHTTP proxy'; netsh.exe winhttp show proxy
    '### 使用者 proxy'; Get-ItemProperty 'Registry::HKEY_USERS\*\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue | Format-List PSPath, ProxyEnable, ProxyServer, AutoConfigURL
}

if ($Sample) {
    Save-Section '20_sample' -Text {
        $i = Get-Item -LiteralPath $Sample -Force -ErrorAction Stop
        if (-not $i) { throw "找不到檔案: $Sample" }
        if ($i.PSIsContainer) { throw '這是資料夾，請提供檔案路徑' }
        $i | Format-List FullName, Length, CreationTime, LastWriteTime, Attributes
        "檔名字元碼（202E 代表用反轉字元偽裝副檔名）: $(($i.Name.ToCharArray() | ForEach-Object { '{0:X4}' -f [int]$_ }) -join ' ')"
        foreach ($a in 'MD5', 'SHA1', 'SHA256') { "${a}: $((Get-FileHash -LiteralPath $i.FullName -Algorithm $a).Hash)" }
        '### 簽章'; Get-AuthenticodeSignature -LiteralPath $i.FullName | Format-List Status, StatusMessage, SignerCertificate
        '### 版本資訊'; $i.VersionInfo | Format-List CompanyName, ProductName, OriginalFilename, FileDescription, FileVersion
        '### 下載來源'; Get-Content -LiteralPath $i.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue
        if ($i.Extension -eq '.lnk') { '### 捷徑目標'; $shell.CreateShortcut($i.FullName) | Format-List TargetPath, Arguments, WorkingDirectory, IconLocation }

        # ponytail: 只讀前 64 MB；更大的檔案（常見灌水規避掃描）需另用專用工具
        $fs = [IO.File]::Open($i.FullName, 'Open', 'Read', 'ReadWrite')
        try {
            $buf = New-Object byte[] ([int][Math]::Min($fs.Length, 64MB)); $n = 0
            while ($n -lt $buf.Length) { $r = $fs.Read($buf, $n, $buf.Length - $n); if ($r -le 0) { break }; $n += $r }
        } finally { $fs.Close() }
        '### 檔頭（4D5A = 執行檔，504B = ZIP，52617221 = RAR，377ABCAF = 7z）'
        if ($n) { [BitConverter]::ToString($buf, 0, [Math]::Min(512, $n)) }

        if ($n -gt 4 -and $buf[0] -eq 0x50 -and $buf[1] -eq 0x4B) {
            '### ZIP 內容清單（只讀目錄，未解壓縮）'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $z = $null
            try { $z = [IO.Compression.ZipFile]::OpenRead($i.FullName); $z.Entries | Format-Table FullName, Length, CompressedLength, LastWriteTime -AutoSize }
            catch { "無法讀取 ZIP 目錄: $_" } finally { if ($z) { $z.Dispose() } }
        }
        $ascii = [Text.Encoding]::GetEncoding(28591).GetString($buf, 0, $n)
        $strings = @([regex]::Matches($ascii, '[\x20-\x7E]{6,}') | ForEach-Object Value) +
            @([regex]::Matches($ascii, '(?:[\x20-\x7E]\x00){6,}') | ForEach-Object { $_.Value.Replace("`0", '') })
        '### 可疑字串'
        $strings | Where-Object { $_ -match 'https?://|\b\d{1,3}(\.\d{1,3}){3}\b|powershell|cmd\.exe|rundll32|regsvr32|schtasks|CurrentVersion\\Run|AppData|ProgramData|\\Temp|LINE\.exe|Exclusion|VirtualAlloc|WriteProcessMemory|CreateRemoteThread|URLDownload|WinHttp|InternetOpen' } |
            Select-Object -Unique -First 1000 | ForEach-Object { $_.Substring(0, [Math]::Min(500, $_.Length)) }
        '### 所有字串（前 5000 筆）'
        $strings | Select-Object -Unique -First 5000 | ForEach-Object { $_.Substring(0, [Math]::Min(300, $_.Length)) }
    }
}

$script:sectionErrors | Set-Content -LiteralPath (Join-Path $OutDir '99_errors.txt') -Encoding UTF8
Write-Host "`n完成。報告位置：$OutDir" -ForegroundColor Green
