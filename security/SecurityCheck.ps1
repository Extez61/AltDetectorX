param(
    [ValidateSet('TR', 'EN')]
    [string]$Lang,
    [ValidateSet('Quick', 'Normal', 'Deep')]
    [string]$Mode = 'Normal',
    [string]$Export,
    [switch]$NoElevate
)
# AltDetectorX Security Check (standalone)
# Yalnızca okur; hiçbir dosyayı, kaydı ya da ayarı değiştirmez ve ağa bağlanmaz.
# Read-only: changes no file, registry key or setting and makes no network connection.

$ErrorActionPreference = 'SilentlyContinue'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Microsoft.PowerShell.Utility\Write-Host 'AltDetectorX Security Check only runs on Windows. Use security-check.sh on Linux.' -ForegroundColor Red
    return
}
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$script:StartTime = [DateTime]::Now
$script:Lang = $Lang
if (-not $script:Lang) {
    $script:Lang = 'EN'
    try { if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'tr' -or [Globalization.CultureInfo]::CurrentCulture.TwoLetterISOLanguageName -eq 'tr') { $script:Lang = 'TR' } } catch { }
}
$script:Alerts = Microsoft.PowerShell.Utility\New-Object System.Collections.Generic.List[object]
$script:AbSelfPath = $PSCommandPath

function Add-Alert {
    param([ValidateSet('Yüksek', 'Orta', 'Bilgi')][string]$Level, [string]$Title, [string]$Detail)
    $script:Alerts.Add([pscustomobject]@{ Level = $Level; Title = $Title; Detail = $Detail })
}
function Show-Progress {
    param([string]$Activity, [string]$Status, [int]$Percent = -1, [string]$Recent, [switch]$Force)
    if ($Status -and $Force) { Microsoft.PowerShell.Utility\Write-Host ('  ' + $Status) -ForegroundColor DarkGray }
}

#region ADX-SECURITY
$script:AbTag = $null
$script:AbCount = 0
if ($null -eq $script:AbUsnDel) { $script:AbUsnDel = @{} }
$script:AbSkipDirs = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($d in 'node_modules', '.git', '.gradle', '.m2', '.nuget', '.cargo', '.rustup', '.npm', '__pycache__', 'site-packages', 'Cache', 'Code Cache',
    'GPUCache', 'CacheStorage', 'Service Worker', 'IndexedDB', 'WindowsApps', 'steamapps', 'Epic Games', '$Recycle.Bin') { [void]$script:AbSkipDirs.Add($d) }

function ABT([string]$Tr, [string]$En) { if ($script:Lang -eq 'EN') { return $En }; return $Tr }

function Add-AbAlert([string]$Level, [string]$Title, [string]$Detail) {
    $script:AbCount++
    if (-not $script:AbTag) { $script:AbTag = ABT '[Güvenlik] ' '[Security] ' }
    Add-Alert $Level ($script:AbTag + $Title) $Detail
}

function Show-AbStatus([string]$Text) { try { Show-Progress -Status $Text -Force } catch { } }

function Get-AbStart {
    if ($script:StartTime) { return $script:StartTime }
    return [DateTime]::Now
}

function Get-AbProfiles {
    $set = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        foreach ($d in [IO.Directory]::GetDirectories((Microsoft.PowerShell.Management\Join-Path $env:SystemDrive 'Users'))) {
            $n = [IO.Path]::GetFileName($d)
            if ($n -notin 'All Users', 'Default', 'Default User', 'Public', 'defaultuser0') { [void]$set.Add($d) }
        }
    } catch { }
    if ($env:USERPROFILE) { [void]$set.Add($env:USERPROFILE) }
    return , @($set)
}

function Get-AbEntries([string]$Root, [int]$MaxDepth, [int]$Max = 20000) {
    $out = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.List[System.IO.FileSystemInfo]'
    if (-not $Root -or -not [IO.Directory]::Exists($Root)) { return , $out }
    $stack = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.Stack[object]'
    $stack.Push(@($Root, 0))
    while ($stack.Count -gt 0 -and $out.Count -lt $Max) {
        $e = $stack.Pop(); $dir = [string]$e[0]; $depth = [int]$e[1]
        $items = $null
        try { $items = (Microsoft.PowerShell.Utility\New-Object IO.DirectoryInfo($dir)).GetFileSystemInfos() } catch { continue }
        foreach ($it in $items) {
            if ($out.Count -ge $Max) { break }
            $out.Add($it)
            if ($it -is [IO.DirectoryInfo] -and $depth -lt $MaxDepth -and ([int]$it.Attributes -band 0x400) -eq 0 -and -not $script:AbSkipDirs.Contains($it.Name)) {
                $stack.Push(@($it.FullName, ($depth + 1)))
            }
        }
    }
    return , $out
}

function Read-AbText([string]$Path, [long]$Cap = 4MB) {
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try {
            $len = [Math]::Min($fs.Length, $Cap)
            if ($len -le 0) { return '' }
            $buf = Microsoft.PowerShell.Utility\New-Object byte[] ([int]$len)
            $read = 0
            while ($read -lt $len) { $n = $fs.Read($buf, $read, [int]($len - $read)); if ($n -le 0) { break }; $read += $n }
        } finally { $fs.Dispose() }
        $enc = [Text.Encoding]::UTF8
        if ($read -ge 2 -and $buf[0] -eq 0xFF -and $buf[1] -eq 0xFE) { $enc = [Text.Encoding]::Unicode }
        return $enc.GetString($buf, 0, $read)
    } catch { return $null }
}

function Add-AbSnippets([string]$Text, [string]$Needle, [bool]$Spaces, $Seen, $Res, [int]$Max) {
    $i = 0; $guard = 0
    $lo = 0x21; if ($Spaces) { $lo = 0x20 }
    while ($Res.Count -lt $Max -and $guard -lt 400) {
        $i = $Text.IndexOf($Needle, $i, [StringComparison]::OrdinalIgnoreCase)
        if ($i -lt 0) { return }
        $guard++
        $s = $i; $lim = [Math]::Max(0, $i - 200)
        while ($s -gt $lim) {
            $c = [int]$Text[$s - 1]
            if (($c -ge $lo -and $c -le 0x7E) -or ($Spaces -and $c -ge 0x80)) { $s-- } else { break }
        }
        $e = $i + $Needle.Length; $lim2 = [Math]::Min($Text.Length, $e + 200)
        while ($e -lt $lim2) {
            $c = [int]$Text[$e]
            if (($c -ge $lo -and $c -le 0x7E) -or ($Spaces -and $c -ge 0x80)) { $e++ } else { break }
        }
        $snip = $Text.Substring($s, $e - $s).Trim()
        $i = $e
        if ($snip -and $Seen.Add($snip)) { $Res.Add($snip) }
    }
}

function Find-AbInFile([string]$Path, [string[]]$Needles, [bool]$Spaces, [long]$Cap = 512MB, [int]$Max = 80) {
    $res = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.List[string]'
    $seen = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $latin = [Text.Encoding]::GetEncoding(28591)
    $fs = $null
    try { $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete') } catch { return $null }
    try {
        $chunk = 8MB; $ov = 1024
        $buf = Microsoft.PowerShell.Utility\New-Object byte[] ($chunk + $ov)
        $carry = 0; $total = 0
        while ($total -lt $Cap) {
            $n = $fs.Read($buf, $carry, $chunk)
            if ($n -le 0) { break }
            $total += $n
            $len = $carry + $n
            $text = $latin.GetString($buf, 0, $len)
            foreach ($nd in $Needles) { Add-AbSnippets $text $nd $Spaces $seen $res $Max }
            if ($res.Count -ge $Max) { break }
            $carry = [Math]::Min($ov, $len)
            [Array]::Copy($buf, $len - $carry, $buf, 0, $carry)
        }
    } catch { } finally { $fs.Dispose() }
    return , $res
}

function ConvertTo-AbReadable([string]$s, [int]$Max = 150) {
    if (-not $s) { return '' }
    try { $s = [Text.Encoding]::UTF8.GetString([Text.Encoding]::GetEncoding(28591).GetBytes($s)) } catch { }
    try { $s = [Uri]::UnescapeDataString($s.Replace('+', ' ')) } catch { }
    $s = ($s -replace '[\x00-\x1F]', ' ').Trim()
    if ($s.Length -gt $Max) { $s = $s.Substring(0, $Max) + '...' }
    return $s
}

$script:AbCtxRx = '(?i)((^|[^a-z])ss([^a-z]|$)|screen ?share|alt ?detect|ss ?tool|prefetch|usn|journal|minecraft|anti ?cheat|echo ?ac|log ?clean|hwid|event ?log|recycle|shadow ?cop|lastactivity|string ?clean|self ?destruct|inject|ghost ?client|vape|doomsday|whiteout|cleaner|\bbam\b)'
$script:AbToolNameRx = '(?i)(cleaner|bypas|baypas|destruct|self-?delete|spoofer|injector|cheat ?engine|xenos|anti-?ss|timestomp|wiper|eraser|shredder|privazer|bleachbit|sdelete|vape|doomsday|whiteout)'
$script:AbExecPolicyRx = '(?i)(-ExecutionPolicy|-ep|-exec\w*|Set-ExecutionPolicy(\s+-ExecutionPolicy)?)\s+Bypass'

function Test-AbPriorUse {
    Show-AbStatus (ABT 'Önceki kullanım izleri aranıyor...' 'Looking for traces of earlier use...')
    $cut = (Get-AbStart).AddMinutes(-30)
    $self = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($p in @($PSCommandPath, $env:ALTDETECTORX_SELF, $script:AbSelfPath, $Export)) { if ($p) { [void]$self.Add($p) } }
    $temps = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    [void]$temps.Add([IO.Path]::GetTempPath().TrimEnd('\'))
    $profiles = Get-AbProfiles
    foreach ($pr in $profiles) { [void]$temps.Add((Microsoft.PowerShell.Management\Join-Path $pr 'AppData\Local\Temp')) }
    $runDirs = @($temps | Microsoft.PowerShell.Core\ForEach-Object { (Microsoft.PowerShell.Management\Join-Path $_ 'AltDetectorX') + '\' })

    foreach ($t in $temps) {
        $d = Microsoft.PowerShell.Management\Join-Path $t 'AltDetectorX'
        if ([IO.Directory]::Exists($d)) {
            $ct = [IO.Directory]::GetCreationTime($d)
            if ($ct -lt $cut) {
                Add-AbAlert 'Orta' (ABT 'AltDetectorX bu bilgisayarda daha önce çalıştırılmış' 'AltDetectorX was run on this PC before') ((ABT '{0}  (ilk indirme: {1:yyyy-MM-dd HH:mm})  (önceki bir SS ya da SS öncesi deneme olabilir)' '{0}  (first download: {1:yyyy-MM-dd HH:mm})  (may be an earlier SS or a test run before the SS)') -f $d, $ct)
            }
        }
        try {
            foreach ($f in [IO.Directory]::GetFiles($t, 'AltDetectorX_*.ps1')) {
                $lw = [IO.File]::GetLastWriteTime($f)
                if ($lw -lt $cut) { Add-AbAlert 'Bilgi' (ABT 'Önceki çalıştırmadan kalan geçici dosya' 'Temporary file left over from an earlier run') ('{0}  ({1:yyyy-MM-dd HH:mm})' -f $f, $lw) }
            }
        } catch { }
    }

    $depth = 3; if ($Mode -eq 'Quick') { $depth = 2 }
    $hits = 0
    foreach ($pr in $profiles) {
        $roots = @(
            @((Microsoft.PowerShell.Management\Join-Path $pr 'Downloads'), $depth),
            @((Microsoft.PowerShell.Management\Join-Path $pr 'Desktop'), $depth),
            @((Microsoft.PowerShell.Management\Join-Path $pr 'Documents'), $depth),
            @((Microsoft.PowerShell.Management\Join-Path $pr 'OneDrive'), ($depth + 1)),
            @($pr, 0)
        )
        foreach ($r in $roots) {
            foreach ($it in (Get-AbEntries $r[0] $r[1] 30000)) {
                if ($hits -ge 25) { break }
                if ($it.Name -notmatch '(?i)alt-?detector') { continue }
                $full = $it.FullName
                if ($self.Contains($full)) { continue }
                $skip = $false; foreach ($rd in $runDirs) { if ($full.StartsWith($rd, [StringComparison]::OrdinalIgnoreCase)) { $skip = $true } }
                if ($skip) { continue }
                if ($it.LastWriteTime -ge $cut -and $it.Name -match '(?i)^AltDetectorX_\d{8}_\d{4}\.txt$') { continue }
                $hits++
                $when = '{0:yyyy-MM-dd HH:mm}' -f $it.LastWriteTime
                if ($it -is [IO.FileInfo] -and $it.Extension -ieq '.txt') {
                    $head = Read-AbText $full 64KB
                    if ($head -and $head -match '(?m)^\s*#\s*AltDetectorX') {
                        Add-AbAlert 'Orta' (ABT 'Önceki AltDetectorX tarama raporu bulundu' 'Earlier AltDetectorX scan report found') ((ABT '{0}  (tarih: {1})  (bilgisayar daha önce taranmış ya da SS öncesi denenmiş)' '{0}  (date: {1})  (the PC was scanned before or tested before the SS)') -f $full, $when)
                        continue
                    }
                }
                if ($it -is [IO.FileInfo] -and $it.Extension -match '(?i)^\.(ps1|bat|cmd|sh|psm1)$') {
                    $txt = Read-AbText $full 8MB
                    $lvl = 'Orta'; $note = ''
                    if ($txt -and $txt -match 'Initialize-Runtime|initialize_runtime' -and $txt -notmatch 'Invoke-SecurityChecks|ab_run_all') { $note = ABT '  (eski sürüm)' '  (old version)' }
                    if ($txt -and $txt -match '(?i)function\s+(Add-Alert|Add-AbAlert|Invoke-SecurityChecks)\s*(\([^)]*\))?\s*\{\s*(param\s*\([^)]*\)\s*)?(return)?\s*\}|(add_alert|ab_alert|ab_run_all)\s*\(\)\s*\{\s*(:|return\s*\d*)?\s*;?\s*\}') { $lvl = 'Yüksek'; $note = ABT '  (uyarı fonksiyonu etkisizleştirilmiş: değiştirilmiş kopya)' '  (alert function neutralised: modified copy)' }
                    Add-AbAlert $lvl (ABT 'AltDetectorX script kopyası bulundu' 'AltDetectorX script copy found') ((ABT '{0}  (son değişiklik: {1}){2}' '{0}  (last modified: {1}){2}') -f $full, $when, $note)
                    continue
                }
                Add-AbAlert 'Orta' (ABT 'AltDetectorX daha önce indirilmiş' 'AltDetectorX was downloaded before') ('{0}  ({1})' -f $full, $when)
            }
        }

        $recent = Microsoft.PowerShell.Management\Join-Path $pr 'AppData\Roaming\Microsoft\Windows\Recent'
        try {
            foreach ($l in ([IO.DirectoryInfo]$recent).GetFiles('*.lnk')) {
                if ($l.Name -notmatch '(?i)alt-?detector|bypas') { continue }
                if ($l.LastWriteTime -ge $cut -and $l.Name -notmatch '(?i)bypas') { continue }
                $lvl = 'Orta'; $title = ABT 'AltDetectorX dosyası daha önce açılmış (Son kullanılanlar)' 'An AltDetectorX file was opened before (Recent items)'
                if ($l.Name -match '(?i)bypas') { $lvl = 'Yüksek'; $title = ABT 'Adında "bypass" geçen dosya açılmış (Son kullanılanlar)' 'A file named "bypass" was opened (Recent items)' }
                Add-AbAlert $lvl $title ('{0}  ({1:yyyy-MM-dd HH:mm})' -f $l.Name, $l.LastWriteTime)
            }
        } catch { }
    }
}

$script:AbCmdRules = @(
    @('(?i)vssadmin(\.exe)?\s+delete\s+shadows|wmic(\.exe)?\s+shadowcopy\s+delete|Win32_ShadowCopy.*Delete', 'Yüksek', 'Gölge kopya silme komutu', 'Shadow copy delete command'),
    @('(?i)fsutil(\.exe)?\s+usn\s+deletejournal', 'Yüksek', 'USN günlüğü silme komutu', 'USN journal delete command'),
    @('(?i)wevtutil(\.exe)?\s+(cl|clear-log)\b|Clear-EventLog|Remove-EventLog|Limit-EventLog', 'Yüksek', 'Olay günlüğü temizleme komutu', 'Event log clearing command'),
    @('(?i)Clear-History|(Remove-Item|\bdel\b|\bri\b|\brm\b).*(ConsoleHost_history|PSReadLine)|HistorySaveStyle\s+SaveNothing|HistorySavePath', 'Yüksek', 'PowerShell geçmişi silme/kapatma komutu', 'PowerShell history delete/disable command'),
    @('(?i)(Remove-Item|\bdel\b|\berase\b|\brd\b|\brmdir\b|\bri\b|\brm\b).*(\\Prefetch|\.pf\b)', 'Yüksek', 'Prefetch silme komutu', 'Prefetch delete command'),
    @('(?i)(Remove-Item|\bdel\b|\berase\b|\brd\b|\brmdir\b|\bri\b|\brm\b|Clear-Content|Set-Content|Out-File).*(\.minecraft|\\logs\b|latest\.log|lunarclient|tlauncher|\.feather|badlion|prismlauncher|launcher_accounts|\.log\.gz)', 'Yüksek', 'Minecraft dosyası/logu silme komutu', 'Command deleting Minecraft files/logs'),
    @('(?i)(icacls|Set-Acl|attrib(\.exe)?\s+\+).*(minecraft|\\logs\b|lunarclient|tlauncher|feather|prismlauncher)', 'Yüksek', 'Oyun klasörünün izin/özniteliği değiştirilmiş', 'Game folder permission/attribute changed'),
    @('(?i)reg(\.exe)?\s+delete.*(\\bam\\|UserAssist|ShellBags|BagMRU|RecentDocs|MuiCache|AppCompatCache|RunMRU|TypedPaths)|Remove-Item(Property)?.*(\\bam\\|UserAssist|BagMRU|RecentDocs|MuiCache|AppCompatCache)', 'Yüksek', 'Çalıştırma kayıtları (BAM/UserAssist/ShellBags) silme komutu', 'Command deleting execution records (BAM/UserAssist/ShellBags)'),
    @('(?i)(sc(\.exe)?\s+(stop|config|delete)|Stop-Service|Set-Service|net\s+stop).*(SysMain|EventLog|\bbam\b|PcaSvc|DPS)', 'Yüksek', 'İz kaydeden servisi durdurma/kapatma komutu', 'Command stopping/disabling a logging service'),
    @('(?i)Set-Date|^\s*date\s+\d|^\s*time\s+\d|w32tm.*(/config|/unregister)|Set-TimeZone', 'Orta', 'Sistem saati değiştirme komutu', 'System time change command'),
    @('(?i)(Set-Alias|New-Alias|\bsal\b|\bnal\b)\s+.*(Write-Host|Get-ChildItem|Get-Content|Test-Path|Out-Default|Write-Progress)|function\s+(global:)?(Write-Host|Get-ChildItem|Get-Content|Test-Path|Out-Default|Write-Progress)\b', 'Yüksek', 'PowerShell komutunu ezme girişimi', 'Attempt to override a PowerShell command'),
    @('(?i)(Stop-Process|taskkill|\bkill\b|\bspps\b).*(powershell|pwsh|conhost|altdetector)', 'Yüksek', 'PowerShell/AltDetectorX kapatma komutu', 'Command killing PowerShell/AltDetectorX'),
    @('(?i)drivers\\etc\\hosts|netsh\s+winhttp\s+set\s+proxy|_curlrc|\.curlrc|mitmproxy|mitmdump|SSLKEYLOGFILE', 'Orta', 'İndirmeyi yönlendirme denemesi (hosts/proxy/curlrc)', 'Attempt to redirect the download (hosts/proxy/curlrc)'),
    @('(?i)(notepad|\bcode\b|\bvim?\b|nano|powershell_ise|\bise\b|Get-Content|\bgc\b|\btype\b|Set-Content|Out-File|-replace|Select-String|\bsls\b).*altdetectorx[^\s"'']*\.(ps1|bat|sh)', 'Yüksek', 'AltDetectorX script içeriği açılmış/düzenlenmiş', 'AltDetectorX script content opened/edited'),
    @('(?i)bcdedit.*(testsigning|nointegritychecks|debug\s+on)', 'Orta', 'İmza denetimini kapatma komutu', 'Command disabling signature checks'),
    @('(?i)cipher(\.exe)?\s+/w|sdelete|bleachbit|privazer', 'Yüksek', 'Boş alan/iz silme aracı komutu', 'Free-space/trace wiping tool command'),
    @('(?i)^\s*subst\s+[a-z]:|mountvol.*\s/[dp]\b|Remove-PartitionAccessPath|Set-Partition.*-NoDefaultDriveLetter|diskpart', 'Orta', 'Sürücü gizleme/bağlantı kaldırma komutu', 'Drive hiding/unmount command'),
    @('(?i)bypas|baypas', 'Yüksek', 'Komut geçmişinde "bypass" geçiyor', 'Command history contains "bypass"')
)

function Test-AbCommandLines([string[]]$Lines, [string]$Source, [ref]$Budget) {
    foreach ($rule in $script:AbCmdRules) {
        $n = 0
        foreach ($ln in $Lines) {
            if ($Budget.Value -le 0) { return }
            if ($n -ge 3) { break }
            if (-not $ln -or $ln -notmatch $rule[0]) { continue }
            if ($rule[0] -like '*bypas*' -and $ln -match $script:AbExecPolicyRx) {
                if (($ln -replace $script:AbExecPolicyRx, '') -notmatch '(?i)bypas|baypas') { continue }
            }
            $n++; $Budget.Value--
            $t = $ln.Trim(); if ($t.Length -gt 160) { $t = $t.Substring(0, 160) + '...' }
            Add-AbAlert $rule[1] ((ABT 'Komut geçmişi: {0}' 'Command history: {0}') -f (ABT $rule[2] $rule[3])) ('{0}  ({1})' -f $t, $Source)
        }
    }
}

function Test-AbShellHistory {
    Show-AbStatus (ABT 'Komut geçmişi inceleniyor...' 'Checking command history...')
    $budget = 30
    foreach ($pr in Get-AbProfiles) {
        $dir = Microsoft.PowerShell.Management\Join-Path $pr 'AppData\Roaming\Microsoft\Windows\PowerShell\PSReadLine'
        $files = @()
        try { $files = ([IO.DirectoryInfo]$dir).GetFiles('*history*.txt') } catch { }
        foreach ($f in $files) {
            $txt = Read-AbText $f.FullName 32MB
            if ($null -eq $txt) { continue }
            $lines = @($txt -split "`r?`n")
            if ($f.Length -eq 0) {
                Add-AbAlert 'Orta' (ABT 'PowerShell komut geçmişi boş' 'PowerShell command history is empty') ((ABT '{0}  (son değişiklik: {1:yyyy-MM-dd HH:mm})  (geçmiş temizlenmiş olabilir)' '{0}  (last modified: {1:yyyy-MM-dd HH:mm})  (history may have been wiped)') -f $f.FullName, $f.LastWriteTime)
                continue
            }
            $prior = 0; $sample = $null
            $limit = [Math]::Max(0, $lines.Count - 6)
            for ($i = 0; $i -lt $limit; $i++) {
                if ($lines[$i] -match '(?i)altdetector') { $prior++; if (-not $sample) { $sample = $lines[$i].Trim() } }
            }
            if ($prior -gt 0) {
                if ($sample.Length -gt 140) { $sample = $sample.Substring(0, 140) + '...' }
                Add-AbAlert 'Orta' (ABT 'PowerShell geçmişinde daha önceki AltDetectorX komutları var' 'PowerShell history contains earlier AltDetectorX commands') ((ABT '{0} komut, ilki: {1}  ({2})' '{0} commands, first: {1}  ({2})') -f $prior, $sample, $f.FullName)
            }
            Test-AbCommandLines $lines $f.FullName ([ref]$budget)
        }
    }
    foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths') {
        try {
            $item = Microsoft.PowerShell.Management\Get-Item -LiteralPath $k -ErrorAction Stop
            $vals = @($item.GetValueNames() | Microsoft.PowerShell.Core\Where-Object { $_ -ne 'MRUList' } | Microsoft.PowerShell.Core\ForEach-Object { [string]$item.GetValue($_) })
            $src = ABT 'Çalıştır (Win+R) / adres çubuğu geçmişi' 'Run (Win+R) / address bar history'
            foreach ($v in $vals) {
                if ($v -match '(?i)altdetector') { Add-AbAlert 'Orta' (ABT 'AltDetectorX daha önce Çalıştır/Gezgin ile açılmış' 'AltDetectorX was opened earlier via Run/Explorer') ('{0}  ({1})' -f ($v -replace '\\1$', ''), $src) }
            }
            Test-AbCommandLines $vals $src ([ref]$budget)
        } catch { }
    }
}

function Get-AbBrowserProfiles {
    $list = Microsoft.PowerShell.Utility\New-Object System.Collections.Generic.List[object]
    $chromium = @(
        @('Local', 'Google\Chrome\User Data', 'Chrome'), @('Local', 'Google\Chrome Beta\User Data', 'Chrome Beta'), @('Local', 'Google\Chrome SxS\User Data', 'Chrome Canary'),
        @('Local', 'Microsoft\Edge\User Data', 'Edge'), @('Local', 'Microsoft\Edge Beta\User Data', 'Edge Beta'), @('Local', 'BraveSoftware\Brave-Browser\User Data', 'Brave'),
        @('Local', 'Vivaldi\User Data', 'Vivaldi'), @('Local', 'Yandex\YandexBrowser\User Data', 'Yandex'), @('Local', 'Chromium\User Data', 'Chromium'),
        @('Local', 'Thorium\User Data', 'Thorium'), @('Local', 'CentBrowser\User Data', 'Cent Browser'), @('Local', 'Comodo\Dragon\User Data', 'Comodo Dragon'),
        @('Roaming', 'Opera Software\Opera Stable', 'Opera'), @('Roaming', 'Opera Software\Opera GX Stable', 'Opera GX'), @('Roaming', 'Opera Software\Opera Neon\User Data', 'Opera Neon')
    )
    $gecko = @(
        @('Mozilla\Firefox\Profiles', 'Firefox'), @('librewolf\Profiles', 'LibreWolf'), @('Waterfox\Profiles', 'Waterfox'), @('Floorp\Profiles', 'Floorp'),
        @('zen\Profiles', 'Zen'), @('Moonchild Productions\Pale Moon\Profiles', 'Pale Moon'), @('Mozilla\SeaMonkey\Profiles', 'SeaMonkey')
    )
    foreach ($pr in Get-AbProfiles) {
        foreach ($c in $chromium) {
            $base = Microsoft.PowerShell.Management\Join-Path $pr ("AppData\{0}\{1}" -f $c[0], $c[1])
            if (-not [IO.Directory]::Exists($base)) { continue }
            $dirs = @()
            if ([IO.File]::Exists((Microsoft.PowerShell.Management\Join-Path $base 'History')) -or [IO.File]::Exists((Microsoft.PowerShell.Management\Join-Path $base 'Preferences'))) { $dirs += $base }
            try {
                foreach ($d in [IO.Directory]::GetDirectories($base)) {
                    $n = [IO.Path]::GetFileName($d)
                    if ($n -eq 'Default' -or $n -like 'Profile *' -or $n -eq 'Guest Profile') { $dirs += $d }
                }
                $side = Microsoft.PowerShell.Management\Join-Path $base '_side_profiles'
                if ([IO.Directory]::Exists($side)) { $dirs += [IO.Directory]::GetDirectories($side) }
            } catch { }
            foreach ($d in $dirs) {
                $cache = Microsoft.PowerShell.Management\Join-Path $d 'Cache\Cache_Data'
                if ($c[0] -eq 'Roaming') { $cache = Microsoft.PowerShell.Management\Join-Path $pr ("AppData\Local\{0}\Cache\Cache_Data" -f $c[1]) }
                $list.Add([pscustomobject]@{ Kind = 'chromium'; Browser = $c[2]; Dir = $d; Cache = $cache })
            }
        }
        foreach ($g in $gecko) {
            $base = Microsoft.PowerShell.Management\Join-Path $pr ("AppData\Roaming\{0}" -f $g[0])
            try { foreach ($d in [IO.Directory]::GetDirectories($base)) { $list.Add([pscustomobject]@{ Kind = 'gecko'; Browser = $g[1]; Dir = $d; Cache = $null }) } } catch { }
        }
    }
    return , $list
}

function Get-AbUrlCategory([string]$u) {
    if ($u -match '(?i)raw\.githubusercontent\.com/extez61/altdetectorx|/blob/|/raw/|\.ps1\b|\.bat\b|\.sh\b') { return @('Orta', (ABT 'AltDetectorX kaynak kodu tarayıcıda açılmış' 'AltDetectorX source code was opened in the browser')) }
    if ($u -match '(?i)/archive/|\.zip\b|/zipball|/tarball|/releases') { return @('Orta', (ABT 'AltDetectorX tarayıcıdan indirilmiş' 'AltDetectorX was downloaded with the browser')) }
    if ($u -match '(?i)/fork|/issues|/pulls|/commits?/|/compare|/network|/blame|/tree/') { return @('Orta', (ABT 'AltDetectorX deposu ayrıntılı incelenmiş' 'The AltDetectorX repository was examined in detail')) }
    if ($u -match '(?i)github\.com/extez61/altdetectorx') { return @('Bilgi', (ABT 'AltDetectorX GitHub sayfası ziyaret edilmiş' 'The AltDetectorX GitHub page was visited')) }
    return @('Orta', (ABT 'AltDetectorX ile ilgili arama/sayfa' 'Search or page about AltDetectorX'))
}

function Test-AbBrowsers {
    Show-AbStatus (ABT 'Tarayıcı geçmişi inceleniyor...' 'Checking browser history...')
    $now = [DateTime]::Now
    foreach ($bp in (Get-AbBrowserProfiles)) {
        $label = '{0}: {1}' -f $bp.Browser, $bp.Dir
        Show-Progress -Status (ABT 'Tarayıcı geçmişi inceleniyor...' 'Checking browser history...') -Recent $label
        $files = @()
        if ($bp.Kind -eq 'chromium') {
            foreach ($n in 'History', 'History-journal', 'Favicons', 'Top Sites', 'Shortcuts', 'Network Action Predictor', 'Current Session', 'Last Session', 'Current Tabs', 'Last Tabs') {
                $p = Microsoft.PowerShell.Management\Join-Path $bp.Dir $n; if ([IO.File]::Exists($p)) { $files += $p }
            }
            try { $files += [IO.Directory]::GetFiles((Microsoft.PowerShell.Management\Join-Path $bp.Dir 'Sessions')) } catch { }
            $hist = Microsoft.PowerShell.Management\Join-Path $bp.Dir 'History'
        } else {
            foreach ($n in 'places.sqlite', 'places.sqlite-wal', 'favicons.sqlite', 'favicons.sqlite-wal', 'formhistory.sqlite', 'formhistory.sqlite-wal') {
                $p = Microsoft.PowerShell.Management\Join-Path $bp.Dir $n; if ([IO.File]::Exists($p)) { $files += $p }
            }
            $hist = Microsoft.PowerShell.Management\Join-Path $bp.Dir 'places.sqlite'
        }
        try {
            $pAge = ($now - [IO.Directory]::GetCreationTime($bp.Dir)).TotalDays
            if ([IO.File]::Exists($hist)) {
                $hc = [IO.File]::GetCreationTime($hist)
                if ($pAge -gt 14 -and ($now - $hc).TotalDays -lt 3) {
                    Add-AbAlert 'Orta' (ABT 'Tarayıcı geçmiş dosyası yakın zamanda yeniden oluşturulmuş' 'Browser history file was recreated recently') ((ABT '{0}  (geçmiş dosyası: {1:yyyy-MM-dd HH:mm}, profil: {2:yyyy-MM-dd})  (geçmiş silinmiş olabilir)' '{0}  (history file: {1:yyyy-MM-dd HH:mm}, profile: {2:yyyy-MM-dd})  (history may have been deleted)') -f $label, $hc, [IO.Directory]::GetCreationTime($bp.Dir))
                }
            } elseif ($pAge -gt 14 -and $bp.Kind -eq 'chromium' -and [IO.File]::Exists((Microsoft.PowerShell.Management\Join-Path $bp.Dir 'Preferences'))) {
                Add-AbAlert 'Orta' (ABT 'Tarayıcı profilinde geçmiş dosyası yok' 'Browser profile has no history file') ((ABT '{0}  (geçmiş dosyası silinmiş olabilir)' '{0}  (the history file may have been deleted)') -f $label)
            }
        } catch { }

        $tool = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $byp = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($f in $files) {
            Update-AbTick
            $r = Find-AbInFile $f @('altdetector', 'alt-detector') $false 512MB 60
            foreach ($s in $r) {
                $k = $s.ToLowerInvariant().IndexOf('altdetector'); if ($k -lt 0) { $k = $s.ToLowerInvariant().IndexOf('alt-detector') }
                $h = $s.LastIndexOf('http', [Math]::Max(0, $k), [StringComparison]::OrdinalIgnoreCase)
                if ($h -ge 0) { $s = $s.Substring($h) }
                [void]$tool.Add((ConvertTo-AbReadable $s 160))
            }
            $q = Find-AbInFile $f @('bypas', 'baypas') $true 512MB 80
            foreach ($s in $q) {
                $t = ConvertTo-AbReadable $s 140
                if ($t -match $script:AbCtxRx -and ($t -replace $script:AbExecPolicyRx, '') -match '(?i)bypas|baypas') { [void]$byp.Add($t) }
            }
        }
        if ($bp.Cache -and $Mode -ne 'Quick') {
            foreach ($n in 'data_0', 'data_1', 'data_2', 'data_3', 'index') {
                $p = Microsoft.PowerShell.Management\Join-Path $bp.Cache $n
                if (-not [IO.File]::Exists($p)) { continue }
                foreach ($s in (Find-AbInFile $p @('extez61/altdetectorx') $false 128MB 20)) {
                    $h = $s.LastIndexOf('http', [StringComparison]::OrdinalIgnoreCase); if ($h -ge 0) { $s = $s.Substring($h) }
                    [void]$tool.Add((ConvertTo-AbReadable $s 160))
                }
            }
        }
        $cats = @{}
        foreach ($u in $tool) {
            if (-not $u -or $u -match '(?i)^[a-z0-9_.-]*/?alt-?detectorx?$') { continue }
            $c = Get-AbUrlCategory $u
            $key = $c[0] + '|' + $c[1]
            if (-not $cats.ContainsKey($key)) { $cats[$key] = Microsoft.PowerShell.Utility\New-Object System.Collections.Generic.List[string] }
            if ($cats[$key].Count -lt 3) { $cats[$key].Add($u) }
        }
        foreach ($key in $cats.Keys) {
            $lv, $ti = $key -split '\|', 2
            Add-AbAlert $lv $ti ('{0}  ({1})' -f ($cats[$key] -join '  |  '), $label)
        }
        if ($byp.Count -gt 0) {
            $smp = @($byp | Microsoft.PowerShell.Utility\Select-Object -First 5)
            Add-AbAlert 'Yüksek' (ABT 'Tarayıcıda SS/bypass ile ilgili arama veya sayfa' 'SS/bypass related search or page in the browser') ('{0}  ({1})' -f ($smp -join '  |  '), $label)
        }
    }
}

function Update-AbTick { try { Update-UiTick } catch { } }

function Test-AbDownloads {
    Show-AbStatus (ABT 'İndirilen dosyaların kaynağı (Zone.Identifier) inceleniyor...' 'Checking where downloaded files came from (Zone.Identifier)...')
    $max = 4000; $depth = 2
    if ($Mode -eq 'Quick') { $max = 800; $depth = 1 }
    $extRx = '(?i)^\.(zip|rar|7z|gz|tar|ps1|psm1|bat|cmd|vbs|js|exe|msi|sh|txt|json|jar|dll)$'
    $count = 0; $hits = 0
    foreach ($pr in Get-AbProfiles) {
        foreach ($sub in 'Downloads', 'Desktop', 'Documents') {
            foreach ($it in (Get-AbEntries (Microsoft.PowerShell.Management\Join-Path $pr $sub) $depth 20000)) {
                if ($count -ge $max -or $hits -ge 20) { break }
                if ($it -isnot [IO.FileInfo] -or $it.Extension -notmatch $extRx) { continue }
                $count++
                if (($count % 50) -eq 0) { Update-AbTick }
                $z = $null
                try { $z = Microsoft.PowerShell.Management\Get-Content -LiteralPath $it.FullName -Stream Zone.Identifier -Raw -ErrorAction Stop } catch { continue }
                if (-not $z) { continue }
                $src = ''
                if ($z -match '(?im)^HostUrl=(.+)$') { $src = $Matches[1].Trim() }
                $ref = ''
                if ($z -match '(?im)^ReferrerUrl=(.+)$') { $ref = $Matches[1].Trim() }
                $both = "$src $ref"
                if ($both -match '(?i)alt-?detector') {
                    $hits++
                    $lvl = 'Orta'; $title = ABT 'AltDetectorX sitesinden indirilmiş dosya' 'File downloaded from AltDetectorX'
                    if ($it.Name -notmatch '(?i)alt-?detector') { $lvl = 'Yüksek'; $title = ABT 'AltDetectorX dosyası indirilmiş ve adı değiştirilmiş' 'AltDetectorX file downloaded and renamed' }
                    Add-AbAlert $lvl $title ((ABT '{0}  (indirme: {1:yyyy-MM-dd HH:mm}, kaynak: {2})' '{0}  (downloaded: {1:yyyy-MM-dd HH:mm}, source: {2})') -f $it.FullName, $it.CreationTime, (ConvertTo-AbReadable ($src + ' ' + $ref).Trim() 140))
                } elseif ($both -match '(?i)bypas|baypas|ss-?tool|anti-?ss|self-?destruct' -or $it.Name -match '(?i)bypas|baypas') {
                    $hits++
                    Add-AbAlert 'Yüksek' (ABT 'Bypass aracı olabilecek indirilmiş dosya' 'Downloaded file that may be a bypass tool') ((ABT '{0}  (indirme: {1:yyyy-MM-dd HH:mm}, kaynak: {2})' '{0}  (downloaded: {1:yyyy-MM-dd HH:mm}, source: {2})') -f $it.FullName, $it.CreationTime, (ConvertTo-AbReadable ($src + ' ' + $ref).Trim() 140))
                }
            }
        }
    }
}

function Test-AbNetwork {
    Show-AbStatus (ABT 'İndirme yolu (hosts, proxy, curl) kontrol ediliyor...' 'Checking the download path (hosts, proxy, curl)...')
    $etc = Microsoft.PowerShell.Management\Join-Path $env:SystemRoot 'System32\drivers\etc'
    try {
        $db = (Microsoft.PowerShell.Management\Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -ErrorAction Stop).DataBasePath
        if ($db) {
            $dbx = [Environment]::ExpandEnvironmentVariables($db).TrimEnd('\')
            if ($dbx -ine $etc) {
                Add-AbAlert 'Yüksek' (ABT 'hosts dosyasının konumu değiştirilmiş' 'The hosts file location was changed') ((ABT 'DataBasePath = {0}  (beklenen: {1})' 'DataBasePath = {0}  (expected: {1})') -f $db, $etc)
                $etc = $dbx
            }
        }
    } catch { }
    $hosts = Microsoft.PowerShell.Management\Join-Path $etc 'hosts'
    $ht = Read-AbText $hosts 2MB
    if ($ht) {
        foreach ($ln in ($ht -split "`r?`n")) {
            $l = ($ln -replace '#.*$', '').Trim()
            if ($l -match '(?i)(^|\s)(\S*\.)?(github\.com|githubusercontent\.com|github\.io|githubassets\.com)(\s|$)') {
                Add-AbAlert 'Yüksek' (ABT 'hosts dosyasında GitHub yönlendirmesi' 'GitHub redirection in the hosts file') ('{0}  ({1})' -f $l, $hosts)
            }
        }
    }

    try {
        $is = Microsoft.PowerShell.Management\Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($is.ProxyEnable -eq 1 -and $is.ProxyServer) { Add-AbAlert 'Orta' (ABT 'Sistem proxy ayarı açık' 'System proxy is enabled') ((ABT 'ProxyServer = {0}  (indirmeler araya giren bir sunucudan geçiyor olabilir)' 'ProxyServer = {0}  (downloads may pass through an intercepting server)') -f $is.ProxyServer) }
        if ($is.AutoConfigURL) { Add-AbAlert 'Orta' (ABT 'Otomatik proxy betiği (PAC) ayarlı' 'Automatic proxy script (PAC) is set') ('AutoConfigURL = {0}' -f $is.AutoConfigURL) }
    } catch { }
    try {
        $wh = (Microsoft.PowerShell.Management\Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections' -ErrorAction Stop).WinHttpSettings
        if ($wh -and $wh.Length -ge 16 -and ($wh[8] -band 2) -ne 0) {
            $plen = [BitConverter]::ToInt32($wh, 12)
            $px = ''; if ($plen -gt 0 -and $wh.Length -ge 16 + $plen) { $px = [Text.Encoding]::ASCII.GetString($wh, 16, $plen) }
            Add-AbAlert 'Orta' (ABT 'WinHTTP proxy ayarlı' 'WinHTTP proxy is set') $px
        }
    } catch { }

    $envNames = 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy', 'CURL_HOME', 'CURL_CA_BUNDLE', 'SSL_CERT_FILE', 'SSL_CERT_DIR', 'SSLKEYLOGFILE'
    $seenEnv = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($scope in 'Process', 'User', 'Machine') {
        foreach ($n in $envNames) {
            $v = $null
            try { $v = [Environment]::GetEnvironmentVariable($n, $scope) } catch { }
            if (-not $v -or -not $seenEnv.Add("$n=$v")) { continue }
            $lvl = 'Orta'; if ($n -ieq 'SSLKEYLOGFILE' -or $n -like 'CURL_*') { $lvl = 'Yüksek' }
            Add-AbAlert $lvl ((ABT 'Ağ trafiğini etkileyen ortam değişkeni: {0}' 'Environment variable affecting network traffic: {0}') -f $n) ('{0} = {1}  ({2})' -f $n, $v, $scope)
        }
    }

    $rc = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($pr in Get-AbProfiles) {
        foreach ($rel in 'AppData\Roaming\_curlrc', 'AppData\Roaming\.curlrc', '_curlrc', '.curlrc', '.config\.curlrc', '.config\curlrc') { [void]$rc.Add((Microsoft.PowerShell.Management\Join-Path $pr $rel)) }
    }
    $ch = [Environment]::GetEnvironmentVariable('CURL_HOME'); if ($ch) { [void]$rc.Add((Microsoft.PowerShell.Management\Join-Path $ch '.curlrc')); [void]$rc.Add((Microsoft.PowerShell.Management\Join-Path $ch '_curlrc')) }
    foreach ($f in $rc) {
        if (-not [IO.File]::Exists($f)) { continue }
        $c = Read-AbText $f 256KB
        $lvl = 'Orta'
        if ($c -match '(?im)^\s*-{0,2}(proxy|x|resolve|connect-to|output|o|url|config|K|insecure|k|cacert|capath|preproxy|socks\w*|doh-url|dns-servers)\b') { $lvl = 'Yüksek' }
        $prev = (($c -split "`r?`n" | Microsoft.PowerShell.Core\Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' } | Microsoft.PowerShell.Utility\Select-Object -First 3) -join '; ')
        Add-AbAlert $lvl (ABT 'curl yapılandırma dosyası (curlrc) bulundu' 'curl configuration file (curlrc) found') ((ABT '{0}  (içerik: {1})  (AltDetectorX indirmesi başka yere yönlendirilmiş olabilir)' '{0}  (content: {1})  (the AltDetectorX download may have been redirected)') -f $f, $prev)
    }

    $sysCurl = Microsoft.PowerShell.Management\Join-Path $env:SystemRoot 'System32\curl.exe'
    try {
        $first = Microsoft.PowerShell.Core\Get-Command -Name 'curl.exe' -CommandType Application -ErrorAction Stop | Microsoft.PowerShell.Utility\Select-Object -First 1
        if ($first -and $first.Source -and $first.Source -ine $sysCurl) {
            Add-AbAlert 'Yüksek' (ABT 'Sahte curl.exe: PATH içinde System32''den önce başka bir curl var' 'Fake curl.exe: another curl comes before System32 in PATH') ((ABT '{0}  (beklenen: {1})' '{0}  (expected: {1})') -f $first.Source, $sysCurl)
        }
    } catch { }
    foreach ($bin in @($sysCurl, (Microsoft.PowerShell.Management\Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'))) {
        if (-not [IO.File]::Exists($bin)) { continue }
        try {
            $sig = Microsoft.PowerShell.Security\Get-AuthenticodeSignature -LiteralPath $bin -ErrorAction Stop
            if ($sig.Status -ne 'Valid' -or ($sig.SignerCertificate -and $sig.SignerCertificate.Subject -notmatch '(?i)O=Microsoft Corporation')) {
                Add-AbAlert 'Yüksek' (ABT 'Sistem dosyasının imzası geçersiz' 'System file signature is invalid') ('{0}  ({1})' -f $bin, $sig.Status)
            }
        } catch { }
    }

    $mitmRx = '(?i)mitmproxy|fiddler|DO_NOT_TRUST|charles|portswigger|burp|http ?toolkit|proxyman|telerik|mitm|sslsplit|bettercap|zscaler-mitm'
    foreach ($loc in 'CurrentUser', 'LocalMachine') {
        foreach ($sn in 'Root', 'CA', 'AuthRoot') {
            try {
                $st = Microsoft.PowerShell.Utility\New-Object Security.Cryptography.X509Certificates.X509Store($sn, $loc)
                $st.Open('ReadOnly')
                foreach ($c in $st.Certificates) {
                    if ("$($c.Subject) $($c.Issuer) $($c.FriendlyName)" -match $mitmRx) {
                        Add-AbAlert 'Yüksek' (ABT 'Trafiği çözmeye yarayan (MITM) kök sertifika kurulu' 'Root certificate used to intercept traffic (MITM) is installed') ('{0}  ({1}\{2}, {3:yyyy-MM-dd})' -f $c.Subject, $loc, $sn, $c.NotBefore)
                    }
                }
                $st.Close()
            } catch { }
        }
    }
}

function Test-AbProcessTamper {
    Show-AbStatus (ABT 'Süreç ve kanca (hook) kontrolleri...' 'Checking processes and hooks...')
    $crit = 'powershell.exe', 'pwsh.exe', 'curl.exe', 'cmd.exe', 'conhost.exe', 'openconsole.exe', 'windowsterminal.exe', 'java.exe', 'javaw.exe', 'fsutil.exe', 'wsl.exe', 'findstr.exe', 'sudo.exe'
    foreach ($base in 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options') {
        try {
            foreach ($k in Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $base -ErrorAction Stop) {
                $dbg = $k.GetValue('Debugger')
                if (-not $dbg) { continue }
                $exe = $k.PSChildName.ToLowerInvariant()
                $lvl = 'Orta'
                if ($crit -contains $exe) { $lvl = 'Yüksek' }
                elseif ($exe -eq 'taskmgr.exe' -and $dbg -match '(?i)procexp|systeminformer|processhacker') { $lvl = 'Bilgi' }
                Add-AbAlert $lvl ((ABT 'IFEO yönlendirmesi: {0} başka bir programla açılıyor' 'IFEO redirect: {0} is launched through another program') -f $k.PSChildName) ('Debugger = {0}' -f $dbg)
            }
        } catch { }
    }
    try {
        foreach ($k in Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SilentProcessExit' -ErrorAction Stop) {
            $mp = $k.GetValue('MonitorProcess')
            if ($mp) { Add-AbAlert 'Yüksek' ((ABT 'Süreç kapanınca program çalıştırılıyor (SilentProcessExit): {0}' 'A program runs when a process exits (SilentProcessExit): {0}') -f $k.PSChildName) ('MonitorProcess = {0}' -f $mp) }
        }
    } catch { }

    $psHome = $PSHOME.TrimEnd('\')
    foreach ($m in 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Security', 'Microsoft.PowerShell.Diagnostics', 'CimCmdlets') {
        foreach ($mp in ($env:PSModulePath -split ';' | Microsoft.PowerShell.Core\Where-Object { $_ })) {
            $dir = Microsoft.PowerShell.Management\Join-Path $mp $m
            $mpt = $mp.TrimEnd('\')
            if ($mpt.StartsWith($psHome, [StringComparison]::OrdinalIgnoreCase) -or $mpt -match '(?i)^[a-z]:\\Windows\\(System32|SysWOW64)\\WindowsPowerShell\\v1\.0\\Modules$|\\PowerShell\\7[^\\]*\\Modules$') { continue }
            if ([IO.Directory]::Exists($dir)) { Add-AbAlert 'Yüksek' ((ABT 'Sahte PowerShell modülü: {0}' 'Fake PowerShell module: {0}') -f $m) ((ABT '{0}  (çekirdek modülün yerine geçebilir)' '{0}  (may take the place of the core module)') -f $dir) }
        }
        try {
            foreach ($lm in @(Microsoft.PowerShell.Core\Get-Module -Name $m)) {
                if ($lm.ModuleBase -and -not $lm.ModuleBase.StartsWith($psHome, [StringComparison]::OrdinalIgnoreCase) -and $lm.ModuleBase -notmatch '(?i)\\Windows\\(System32|SysWOW64)\\|\\Windows\\Microsoft\.NET\\|\\Windows\\assembly\\') {
                    Add-AbAlert 'Yüksek' ((ABT 'Yüklü PowerShell modülü standart konumda değil: {0}' 'Loaded PowerShell module is not in its standard location: {0}') -f $m) $lm.ModuleBase
                }
            }
        } catch { }
    }
    if ($env:__PSLockdownPolicy) { Add-AbAlert 'Orta' (ABT '__PSLockdownPolicy ortam değişkeni ayarlı' '__PSLockdownPolicy environment variable is set') ('__PSLockdownPolicy = {0}' -f $env:__PSLockdownPolicy) }

    $me = $null
    try { $me = [Diagnostics.Process]::GetCurrentProcess() } catch { }
    if ($me) {
        try {
            $exe = $me.MainModule.FileName
            if ($exe -and $exe -notmatch '(?i)^[a-z]:\\Windows\\(System32|SysWOW64)\\WindowsPowerShell\\v1\.0\\powershell(_ise)?\.exe$|\\PowerShell\\7[^\\]*\\pwsh\.exe$|\\WindowsApps\\Microsoft\.PowerShell') {
                Add-AbAlert 'Yüksek' (ABT 'PowerShell standart dışı bir konumdan çalışıyor' 'PowerShell is running from a non-standard location') $exe
            }
        } catch { }
        try {
            $bad = @()
            foreach ($mod in $me.Modules) {
                $fn = [string]$mod.FileName
                if ($fn -match '(?i)^[a-z]:\\Users\\|\\Temp\\|\\Downloads\\|\\Desktop\\' -and $fn -notmatch '(?i)\\AppData\\Local\\Microsoft\\(OneDrive|Teams|Edge)\\|\\Documents\\(Windows)?PowerShell\\Modules\\') { $bad += $fn }
            }
            foreach ($b in ($bad | Microsoft.PowerShell.Utility\Select-Object -Unique -First 8)) { Add-AbAlert 'Yüksek' (ABT 'PowerShell sürecine yabancı DLL yüklenmiş' 'Foreign DLL loaded into the PowerShell process') ((ABT '{0}  (çıktıyı değiştiren bir kanca olabilir)' '{0}  (may be a hook that alters the output)') -f $b) }
        } catch { }
    }
    if ([Diagnostics.Debugger]::IsAttached) { Add-AbAlert 'Yüksek' (ABT 'PowerShell sürecine hata ayıklayıcı bağlı' 'A debugger is attached to the PowerShell process') ('PID {0}' -f $PID) }

    $procs = @()
    try { $procs = @(CimCmdlets\Get-CimInstance -ClassName Win32_Process -ErrorAction Stop) } catch { }
    $byPid = @{}
    foreach ($p in $procs) { $byPid[[int]$p.ProcessId] = $p }
    $anc = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[int]'
    $cur = [int]$PID; $guard = 0
    while ($cur -and $guard -lt 40 -and $anc.Add($cur)) { $guard++; if ($byPid.ContainsKey($cur)) { $cur = [int]$byPid[$cur].ParentProcessId } else { break } }
    $toolRules = @(
        @('(?i)^(cheatengine|cheat engine)', 'Yüksek', 'Cheat Engine'), @('(?i)^(x64dbg|x32dbg|x96dbg|ollydbg|ida(64|t|t64)?|windbg|dnspy|dnspyex)\.exe$', 'Yüksek', (ABT 'hata ayıklayıcı' 'debugger')),
        @('(?i)^(fiddler|fiddler everywhere|mitmproxy|mitmdump|mitmweb|charles|burpsuite\w*|burp\w*|httptoolkit|http toolkit|proxyman|proxifier)', 'Yüksek', (ABT 'trafik yakalama/yönlendirme aracı' 'traffic interception/redirect tool')),
        @('(?i)^(extreme ?injector|xenos(64)?|injector|apimonitor\w*|frida\w*)', 'Yüksek', (ABT 'enjeksiyon/kanca aracı' 'injection/hook tool')),
        @('(?i)^(processhacker|systeminformer|procexp(64)?)\.exe$', 'Bilgi', (ABT 'süreç düzenleme aracı' 'process editing tool')),
        @('(?i)^(sbiesvc|sandboxierpcss|sandboxiedcomlaunch|sandman)\.exe$', 'Orta', 'Sandboxie'),
        @('(?i)^(wireshark|procmon(64)?|tcpview(64)?)\.exe$', 'Bilgi', (ABT 'izleme aracı' 'monitoring tool'))
    )
    $seenTool = @{}
    foreach ($p in $procs) {
        $n = [string]$p.Name
        foreach ($tr in $toolRules) {
            if ($n -match $tr[0] -and -not $seenTool.ContainsKey($n)) {
                $seenTool[$n] = 1
                Add-AbAlert $tr[1] ((ABT 'Çalışan {0}: {1}' 'Running {0}: {1}') -f $tr[2], $n) ('PID {0}  {1}' -f $p.ProcessId, $p.ExecutablePath)
            }
        }
        if ($anc.Contains([int]$p.ProcessId)) { continue }
        if ($n -notmatch '(?i)^(powershell|pwsh|cmd|wscript|cscript|mshta|python\w*|pythonw|node|autohotkey\w*|ahk\w*)\.exe$') { continue }
        $cl = [string]$p.CommandLine
        if (-not $cl) { continue }
        if ($cl -match '(?i)AltDetectorX\.(ps1|bat)|\\adx\.ps1|AltDetectorX/main/start\.ps1|SecurityCheck\.ps1') { continue }
        $why = $null
        if ($cl -match '(?i)altdetector') { $why = ABT 'AltDetectorX''i hedef alıyor' 'targets AltDetectorX' }
        elseif ($cl -match '(?i)(Stop-Process|taskkill|\bkill\b|Wait-Process|Get-Process\s+(powershell|pwsh)|Register-(Wmi|Cim)Event|Win32_ProcessStartTrace)') { $why = ABT 'başka süreçleri izliyor/kapatıyor' 'watches/kills other processes' }
        elseif ($cl -match '(?i)(Remove-Item|\bdel\b|\brd\b|\brmdir\b).*(minecraft|\\logs|lunarclient|tlauncher|prefetch)') { $why = ABT 'Minecraft/iz dosyalarını siliyor' 'deletes Minecraft/trace files' }
        elseif ($cl -match '(?i)-w(indowstyle)?\s+h(idden)?\b' -and $n -match '(?i)^(powershell|pwsh)') { $why = ABT 'gizli pencerede çalışıyor' 'runs in a hidden window' }
        if ($why) {
            $lvl = 'Yüksek'; if ($why -match '(?i)gizli|hidden') { $lvl = 'Orta' }
            $t = $cl; if ($t.Length -gt 180) { $t = $t.Substring(0, 180) + '...' }
            Add-AbAlert $lvl ((ABT 'Arka planda şüpheli script ({0})' 'Suspicious background script ({0})') -f $why) ('PID {0} {1}: {2}' -f $p.ProcessId, $n, $t)
        }
    }

    $sbx = $false
    foreach ($s in 'SbieSvc', 'SbieDrv') { if (Microsoft.PowerShell.Management\Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$s") { $sbx = $true } }
    if ($sbx) {
        $root = Microsoft.PowerShell.Management\Join-Path $env:SystemDrive 'Sandbox'
        $ini = Read-AbText (Microsoft.PowerShell.Management\Join-Path $env:SystemRoot 'Sandboxie.ini') 1MB
        if ($ini -and $ini -match '(?im)^\s*FileRootPath\s*=\s*(.+)$') { $root = $Matches[1].Trim() }
        Add-AbAlert 'Orta' (ABT 'Sandboxie kurulu: oyun yalıtılmış ortamda çalıştırılmış olabilir' 'Sandboxie is installed: the game may have been run in an isolated sandbox') ((ABT 'Kum havuzu klasörü: {0}  (içindeki Minecraft dosyaları ayrıca kontrol edilmeli)' 'Sandbox folder: {0}  (Minecraft files inside it should be checked separately)') -f $root)
    }
}

function Test-AbSystemTamper {
    Show-AbStatus (ABT 'Olay günlükleri, saat ve servisler kontrol ediliyor...' 'Checking event logs, clock and services...')
    $since = [DateTime]::Now.AddDays(-30)
    try {
        foreach ($e in @(Microsoft.PowerShell.Diagnostics\Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 104; StartTime = $since } -MaxEvents 20 -ErrorAction Stop)) {
            $ch = ''; try { $ch = [string]$e.Properties[2].Value } catch { }
            $u = ''; try { $u = [string]$e.Properties[0].Value } catch { }
            Add-AbAlert 'Yüksek' ((ABT 'Olay günlüğü temizlenmiş: {0}' 'Event log cleared: {0}') -f $ch) ('{0:yyyy-MM-dd HH:mm}  ({1})' -f $e.TimeCreated, $u)
        }
    } catch { }
    if ($script:IsAdmin) {
        try {
            foreach ($e in @(Microsoft.PowerShell.Diagnostics\Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 1102; StartTime = $since } -MaxEvents 10 -ErrorAction Stop)) {
                $u = ''; try { $u = [string]$e.Properties[1].Value } catch { }
                Add-AbAlert 'Yüksek' ((ABT 'Olay günlüğü temizlenmiş: {0}' 'Event log cleared: {0}') -f 'Security') ('{0:yyyy-MM-dd HH:mm}  ({1})' -f $e.TimeCreated, $u)
            }
        } catch { }
        try {
            $n = 0
            foreach ($e in @(Microsoft.PowerShell.Diagnostics\Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4616; StartTime = [DateTime]::Now.AddDays(-14) } -MaxEvents 200 -ErrorAction Stop)) {
                $proc = ''; $old = $null; $new = $null
                try { $old = [datetime]$e.Properties[4].Value; $new = [datetime]$e.Properties[5].Value; $proc = [string]$e.Properties[7].Value } catch { continue }
                if ($proc -match '(?i)\\svchost\.exe$|^System$|^$|vmtoolsd|VBoxService') { continue }
                $delta = [Math]::Abs(($new - $old).TotalMinutes)
                if ($delta -lt 1) { continue }
                $n++; if ($n -gt 5) { break }
                Add-AbAlert 'Yüksek' (ABT 'Sistem saati bir program tarafından değiştirilmiş' 'The system clock was changed by a program') ((ABT '{0:yyyy-MM-dd HH:mm}: {1:yyyy-MM-dd HH:mm} -> {2:yyyy-MM-dd HH:mm}  ({3})  (dosya tarihleri yanıltıcı olabilir)' '{0:yyyy-MM-dd HH:mm}: {1:yyyy-MM-dd HH:mm} -> {2:yyyy-MM-dd HH:mm}  ({3})  (file dates may be misleading)') -f $e.TimeCreated, $old, $new, $proc)
            }
        } catch { }
    }
    try {
        $n = 0
        foreach ($e in @(Microsoft.PowerShell.Diagnostics\Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 1; StartTime = [DateTime]::Now.AddDays(-14) } -MaxEvents 300 -ErrorAction Stop)) {
            $old = $null; $new = $null
            try { $new = [datetime]$e.Properties[0].Value; $old = [datetime]$e.Properties[1].Value } catch { continue }
            $delta = ($new - $old).TotalMinutes
            if ([Math]::Abs($delta) -lt 10) { continue }
            $n++; if ($n -gt 5) { break }
            Add-AbAlert 'Orta' (ABT 'Sistem saatinde büyük değişiklik' 'Large system clock change') ((ABT '{0:yyyy-MM-dd HH:mm}: {1:yyyy-MM-dd HH:mm} -> {2:yyyy-MM-dd HH:mm}  ({3:N0} dk)  (saat geri alınırsa dosya tarihleri yanıltıcı olur)' '{0:yyyy-MM-dd HH:mm}: {1:yyyy-MM-dd HH:mm} -> {2:yyyy-MM-dd HH:mm}  ({3:N0} min)  (if the clock is set back, file dates are misleading)') -f $e.TimeCreated, $old, $new, $delta)
        }
    } catch { }

    $svcs = @(
        @('EventLog', 'Yüksek', (ABT 'Windows olay günlüğü' 'Windows event log')), @('bam', 'Yüksek', (ABT 'BAM (program çalıştırma kaydı)' 'BAM (program execution record)')),
        @('SysMain', 'Orta', (ABT 'SysMain (Prefetch)' 'SysMain (Prefetch)')), @('PcaSvc', 'Orta', (ABT 'Program Uyumluluk Yardımcısı' 'Program Compatibility Assistant')),
        @('DPS', 'Bilgi', (ABT 'Tanılama İlkesi Hizmeti' 'Diagnostic Policy Service'))
    )
    foreach ($s in $svcs) {
        try {
            $start = (Microsoft.PowerShell.Management\Get-ItemProperty -LiteralPath ("HKLM:\SYSTEM\CurrentControlSet\Services\{0}" -f $s[0]) -ErrorAction Stop).Start
            if ([int]$start -eq 4) { Add-AbAlert $s[1] ((ABT 'İz kaydeden servis kapatılmış: {0}' 'Logging service disabled: {0}') -f $s[2]) ('{0}: Start = 4 (Disabled)' -f $s[0]) }
        } catch { }
    }
    try {
        $el = Microsoft.PowerShell.Management\Get-Service -Name 'EventLog' -ErrorAction Stop
        if ($el.Status -ne 'Running') { Add-AbAlert 'Yüksek' (ABT 'Windows olay günlüğü servisi çalışmıyor' 'The Windows event log service is not running') ('EventLog: {0}' -f $el.Status) }
    } catch { }

    if ($script:IsAdmin) {
        $drives = @([IO.DriveInfo]::GetDrives() | Microsoft.PowerShell.Core\Where-Object { $_.IsReady } | Microsoft.PowerShell.Core\ForEach-Object { $_.Name.Substring(0, 2) })
        $cutBam = [DateTime]::Now.AddDays(-7)
        $nTool = 0; $nGone = 0
        foreach ($bk in 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\State\UserSettings', 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\UserSettings') {
            try {
                foreach ($sid in Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $bk -ErrorAction Stop) {
                    foreach ($vn in $sid.GetValueNames()) {
                        if ($vn -notmatch '^\\Device\\HarddiskVolume\d+(\\.+)$') { continue }
                        $rest = $Matches[1]
                        $b = $sid.GetValue($vn)
                        if ($b -isnot [byte[]] -or $b.Length -lt 8) { continue }
                        $t = $null; try { $t = [DateTime]::FromFileTime([BitConverter]::ToInt64($b, 0)) } catch { continue }
                        if ($t -lt $cutBam) { continue }
                        $leaf = [IO.Path]::GetFileName($rest)
                        $exists = $false
                        foreach ($dl in $drives) { if ([IO.File]::Exists($dl + $rest)) { $exists = $true; break } }
                        if ($leaf -match $script:AbToolNameRx -and $nTool -lt 10) {
                            $nTool++
                            $st = ''; if (-not $exists) { $st = ABT '  (dosya artık yok)' '  (file no longer exists)' }
                            Add-AbAlert 'Yüksek' (ABT 'BAM: iz silme/bypass aracı olabilecek program çalıştırılmış' 'BAM: a program that may be a wiping/bypass tool was run') ('{0}  ({1:yyyy-MM-dd HH:mm}){2}' -f $rest, $t, $st)
                        } elseif (-not $exists -and ([DateTime]::Now - $t).TotalHours -lt 48 -and $rest -match '(?i)\\(Downloads|Desktop|Documents|OneDrive)\\|^\\[^\\]+\.exe$' -and $nGone -lt 10) {
                            $nGone++
                            Add-AbAlert 'Orta' (ABT 'BAM: son 48 saatte çalıştırılıp silinmiş program' 'BAM: program run in the last 48 hours and then deleted') ('{0}  ({1:yyyy-MM-dd HH:mm})' -f $rest, $t)
                        }
                    }
                }
            } catch { }
        }
    }

    foreach ($hk in 'HKCU:', 'HKLM:') {
        try {
            $pol = Microsoft.PowerShell.Management\Get-ItemProperty -LiteralPath "$hk\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer" -ErrorAction Stop
            foreach ($vn in 'NoDrives', 'NoViewOnDrive') {
                $v = $pol.$vn
                if ($v -and [int64]$v -ne 0) {
                    $letters = -join (0..25 | Microsoft.PowerShell.Core\Where-Object { ([int64]$v -band ([int64]1 -shl $_)) -ne 0 } | Microsoft.PowerShell.Core\ForEach-Object { [char](65 + $_) })
                    Add-AbAlert 'Yüksek' ((ABT 'Sürücüler Gezgin''den gizlenmiş ({0})' 'Drives hidden from Explorer ({0})') -f $vn) ('{0}\...\Policies\Explorer  {1} = {2}  ({3})' -f $hk, $vn, $v, $letters)
                }
            }
        } catch { }
    }
    try {
        $dd = Microsoft.PowerShell.Management\Get-Item -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\DOS Devices' -ErrorAction Stop
        foreach ($vn in $dd.GetValueNames()) {
            if ($vn -match '^[A-Z]:$') { Add-AbAlert 'Bilgi' ((ABT 'Kalıcı sanal sürücü (subst): {0}' 'Persistent virtual drive (subst): {0}') -f $vn) ([string]$dd.GetValue($vn)) }
        }
    } catch { }
    try {
        foreach ($v in @(CimCmdlets\Get-CimInstance -ClassName Win32_Volume -ErrorAction Stop)) {
            if ($v.DriveLetter -or [int]$v.DriveType -ne 3) { continue }
            if ($v.FileSystem -notin 'NTFS', 'exFAT', 'FAT32', 'ReFS') { continue }
            if ([int64]$v.Capacity -lt 8GB) { continue }
            if ($v.Label -match '(?i)recovery|kurtarma|system|reserved|winre|restore|oem') { continue }
            if ($v.Name -match '^[A-Z]:\\') { continue }
            Add-AbAlert 'Orta' (ABT 'Sürücü harfi olmayan bölüm (gizlenmiş olabilir)' 'Partition without a drive letter (may be hidden)') ((ABT '{0}  ({1}, {2:N1} GB, etiket: {3})  (içinde Minecraft dosyaları olabilir, taranmadı)' '{0}  ({1}, {2:N1} GB, label: {3})  (may contain Minecraft files, not scanned)') -f $v.DeviceID, $v.FileSystem, ([int64]$v.Capacity / 1GB), $v.Label)
        }
    } catch { }
}

function Test-AbSelf {
    $p = $PSCommandPath
    if (-not $p) { return }
    $tmpRun = (Microsoft.PowerShell.Management\Join-Path ([IO.Path]::GetTempPath()) 'AltDetectorX') + '\'
    if ($p -match '(?i)\\AltDetectorX\.ps1$' -and -not $p.StartsWith($tmpRun, [StringComparison]::OrdinalIgnoreCase)) {
        Add-AbAlert 'Bilgi' (ABT 'Script resmi başlatıcı dışında çalıştırıldı' 'The script was run outside the official launcher') ((ABT '{0}  (dosya değiştirilmiş olabilir; sonuçtan emin olmak için tek satırlık komutla yeniden çalıştırın)' '{0}  (the file may be modified; to be sure, run it again with the one-line command)') -f $p)
    }
}

function Test-AbUsn {
    if (-not $script:AbUsnDel -or $script:AbUsnDel.Count -eq 0) { return }
    $n = 0
    foreach ($kv in ($script:AbUsnDel.GetEnumerator() | Microsoft.PowerShell.Utility\Sort-Object Value -Descending)) {
        $n++; if ($n -gt 10) { break }
        $parts = $kv.Key -split '\|', 2
        Add-AbAlert 'Orta' (ABT 'USN günlüğü: AltDetectorX dosyası daha önce silinmiş' 'USN journal: an AltDetectorX file was deleted earlier') ((ABT '{0}  ({1}, {2:yyyy-MM-dd HH:mm})  (daha önce indirilip silinmiş; önceki bir SS de olabilir)' '{0}  ({1}, {2:yyyy-MM-dd HH:mm})  (downloaded and deleted earlier; may also be an earlier SS)') -f $parts[1], $parts[0], $kv.Value)
    }
}

function Invoke-SecurityChecks {
    $script:AbCount = 0
    foreach ($step in 'Test-AbSelf', 'Test-AbUsn', 'Test-AbPriorUse', 'Test-AbShellHistory', 'Test-AbBrowsers', 'Test-AbDownloads', 'Test-AbNetwork', 'Test-AbProcessTamper', 'Test-AbSystemTamper') {
        try { & $step } catch { }
        Update-AbTick
    }
}
#endregion ADX-SECURITY

function Test-AbIsAdmin {
    try { return (Microsoft.PowerShell.Utility\New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { return $false }
}

$script:IsAdmin = Test-AbIsAdmin
if (-not $script:IsAdmin -and -not $NoElevate -and $PSCommandPath) {
    Microsoft.PowerShell.Utility\Write-Host (ABT '  Güvenlik kontrolü yönetici izni istiyor (olay günlüğü ve BAM için gerekli)...' '  The security check is asking for administrator permission (needed for event logs and BAM)...') -ForegroundColor Cyan
    $fa = @('-NoProfile', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-NoElevate', '-Lang', $script:Lang, '-Mode', $Mode)
    if ($Export) { $fa += @('-Export', ('"{0}"' -f $Export)) }
    try {
        $exe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        Microsoft.PowerShell.Management\Start-Process -FilePath $exe -Verb RunAs -ArgumentList $fa -ErrorAction Stop | Microsoft.PowerShell.Core\Out-Null
        Microsoft.PowerShell.Utility\Write-Host (ABT '  Tarama yönetici penceresinde çalışıyor.' '  The scan is running in the administrator window.') -ForegroundColor Green
        return
    } catch {
        Microsoft.PowerShell.Utility\Write-Host (ABT '  Yönetici izni verilmedi; sınırlı modda devam ediliyor.' '  Administrator permission was not granted; continuing in limited mode.') -ForegroundColor Yellow
    }
}

Microsoft.PowerShell.Utility\Write-Host ''
Microsoft.PowerShell.Utility\Write-Host '  AltDetectorX Security Check' -ForegroundColor Cyan
Invoke-SecurityChecks

$sb = Microsoft.PowerShell.Utility\New-Object System.Text.StringBuilder
function Out-AbLine([string]$Text = '', [string]$Color = 'Gray') {
    Microsoft.PowerShell.Utility\Write-Host $Text -ForegroundColor $Color
    [void]$sb.AppendLine($Text)
}
$levelName = @{ 'Yüksek' = (ABT 'YÜKSEK' 'HIGH'); 'Orta' = (ABT 'ORTA' 'MEDIUM'); 'Bilgi' = (ABT 'BİLGİ' 'INFO') }
$rank = @{ 'Yüksek' = 0; 'Orta' = 1; 'Bilgi' = 2 }
$seen = Microsoft.PowerShell.Utility\New-Object 'System.Collections.Generic.HashSet[string]'
$alerts = @($script:Alerts | Microsoft.PowerShell.Core\Where-Object { $seen.Add("$($_.Level)|$($_.Title)|$($_.Detail)") } | Microsoft.PowerShell.Utility\Sort-Object @{ Expression = { $rank[$_.Level] } }, Title)
Out-AbLine ''
Out-AbLine '# AltDetectorX Security Check' 'Cyan'
Out-AbLine ((ABT '  Tarih     : {0:yyyy-MM-dd HH:mm:ss}' '  Date      : {0:yyyy-MM-dd HH:mm:ss}') -f $script:StartTime) 'DarkGray'
Out-AbLine ((ABT '  Yönetici  : {0}' '  Admin     : {0}') -f $(if ($script:IsAdmin) { ABT 'Evet' 'Yes' } else { ABT 'Hayır' 'No' })) 'DarkGray'
Out-AbLine ''
Out-AbLine (ABT '# UYARILAR' '# WARNINGS') 'Cyan'
if ($alerts.Count -eq 0) { Out-AbLine (ABT '  Şüpheli bir bulgu yok.' '  Nothing suspicious was found.') 'Green' }
foreach ($a in $alerts) {
    $col = switch ($a.Level) { 'Yüksek' { 'Red' } 'Orta' { 'Yellow' } default { 'DarkGray' } }
    Out-AbLine ('  [{0}]' -f $levelName[$a.Level]) $col
    Out-AbLine ('    ' + $a.Title) 'White'
    if ($a.Detail) { foreach ($part in ($a.Detail -split '\s{2,}(?=\()')) { if ($part.Trim()) { Out-AbLine ('    ' + $part.Trim()) 'DarkGray' } } }
    Out-AbLine ''
}
$hi = @($alerts | Microsoft.PowerShell.Core\Where-Object { $_.Level -eq 'Yüksek' }).Count
$md = @($alerts | Microsoft.PowerShell.Core\Where-Object { $_.Level -eq 'Orta' }).Count
Out-AbLine (ABT '# ÖZET' '# SUMMARY') 'Cyan'
Out-AbLine ((ABT '  Yüksek: {0}   Orta: {1}   Toplam: {2}   Süre: {3:N1} sn' '  High: {0}   Medium: {1}   Total: {2}   Time: {3:N1} s') -f $hi, $md, $alerts.Count, ([DateTime]::Now - $script:StartTime).TotalSeconds) 'DarkGray'
Out-AbLine ''
Out-AbLine ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('bWFkZSBieSB+ZXh0ZXo2MTA='))) 'DarkGray'
if ($Export) {
    try {
        $Export = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Export)
        [IO.File]::WriteAllText($Export, $sb.ToString(), (Microsoft.PowerShell.Utility\New-Object Text.UTF8Encoding($true)))
        Microsoft.PowerShell.Utility\Write-Host ((ABT 'Rapor kaydedildi: {0}' 'Report saved: {0}') -f $Export) -ForegroundColor Green
    } catch { Microsoft.PowerShell.Utility\Write-Host ((ABT 'Rapor kaydedilemedi: {0}' 'Report could not be saved: {0}') -f $_.Exception.Message) -ForegroundColor Red }
}
