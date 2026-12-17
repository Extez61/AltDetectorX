$repo = 'Extez61/AltDetectorX'
$dir  = Join-Path ([IO.Path]::GetTempPath()) 'AltDetectorX'
$curl = Join-Path $env:SystemRoot 'System32\curl.exe'

function Stop-WithError([string]$Message) {
    Write-Host ''
    Write-Host "  AltDetectorX: $Message" -ForegroundColor Red
    Write-Host '  Run the command again. If the problem persists, check your internet connection.' -ForegroundColor DarkGray
    Write-Host '  Komutu tekrar calistirin. Sorun devam ederse internet baglantinizi kontrol edin.' -ForegroundColor DarkGray
    Write-Host ''
    pause
    exit 1
}

function Get-GitBlobSha([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $head = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)`0")
    $all = New-Object byte[] ($head.Length + $bytes.Length)
    [Array]::Copy($head, $all, $head.Length)
    [Array]::Copy($bytes, 0, $all, $head.Length, $bytes.Length)
    $sha1 = [Security.Cryptography.SHA1]::Create()
    try { return (-join ($sha1.ComputeHash($all) | ForEach-Object { $_.ToString('x2') })) } finally { $sha1.Dispose() }
}

if (-not (Test-Path -LiteralPath $curl)) {
    Stop-WithError 'curl.exe not found (Windows 10 1803 or later required) / curl.exe bulunamadi (Windows 10 1803 ve sonrasi gerekir).'
}

Write-Host '  AltDetectorX: downloading / indiriliyor...' -ForegroundColor Cyan

$sha = (& $curl -q -fsS --max-time 15 -H 'Accept: application/vnd.github.sha' "https://api.github.com/repos/$repo/commits/main" 2>$null)
if (-not $sha -or $sha -notmatch '^[0-9a-f]{40}$') { $sha = 'main' }

$tree = @{}
if ($sha -ne 'main') {
    $json = (& $curl -q -fsS --max-time 20 "https://api.github.com/repos/$repo/git/trees/$sha`?recursive=1" 2>$null) -join "`n"
    try { foreach ($e in (ConvertFrom-Json -InputObject $json).tree) { if ($e.type -eq 'blob') { $tree[$e.path] = $e.sha } } } catch { }
}

[void](New-Item -ItemType Directory -Force -Path (Join-Path $dir 'lang'))
foreach ($name in 'AltDetectorX.ps1', 'AltDetectorX.bat') {
    $out = Join-Path $dir $name
    Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    & $curl -q -fsSL --connect-timeout 10 --max-time 60 --retry 3 -o $out "https://raw.githubusercontent.com/$repo/$sha/$name" 2>$null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $out) -or (Get-Item -LiteralPath $out).Length -eq 0) {
        Stop-WithError "$name could not be downloaded / indirilemedi."
    }
    if ($tree.ContainsKey($name) -and (Get-GitBlobSha $out) -ne $tree[$name]) {
        Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        Stop-WithError "$name failed the integrity check: the download was altered (proxy, hosts or curlrc) / butunluk dogrulamasi basarisiz: indirme degistirilmis (proxy, hosts ya da curlrc)."
    }
}
if ($tree.Count -eq 0) {
    Write-Host '  AltDetectorX: integrity could not be verified (GitHub API unreachable) / butunluk dogrulanamadi (GitHub API erisilemedi).' -ForegroundColor Yellow
    Start-Sleep -Seconds 2
}

$lang = Join-Path $dir 'lang\en.json'
& $curl -q -fsSL --connect-timeout 10 --max-time 30 --retry 2 -o "$lang.part" "https://raw.githubusercontent.com/$repo/$sha/lang/en.json" 2>$null
if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath "$lang.part") -and (-not $tree.ContainsKey('lang/en.json') -or (Get-GitBlobSha "$lang.part") -eq $tree['lang/en.json'])) { Move-Item -LiteralPath "$lang.part" -Destination $lang -Force }
else { Remove-Item -LiteralPath "$lang.part" -Force -ErrorAction SilentlyContinue }

& (Join-Path $dir 'AltDetectorX.bat') @args
exit $LASTEXITCODE
