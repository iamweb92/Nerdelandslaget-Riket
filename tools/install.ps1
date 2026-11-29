<#
Installs Riket into WoW: Forever's AddOns folder and checks that every file arrived byte for byte.

  powershell -ExecutionPolicy Bypass -File tools\install.ps1
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -WithSuite
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -AddOns "E:\Games\World of Warcraft\_forever_\Interface\AddOns"

-WithSuite installs Xnik's suite too (Nerdelandslaget and Nerdelandslaget_LFG), as it stood at the
commit in hans.lock, fetched into build\hans. Without it only Nerdelandslaget_Riket is installed.

Each installed folder becomes an exact copy of its source: files the source no longer has are
removed from it, so nothing stale is left behind. Then every file is compared by SHA-256. The
script ends with "ALL n FILES MATCH" and exit code 0, or lists what differs, prints
"NOT INSTALLED CORRECTLY" and exits with 1. Riket is installed only after the first.
#>
param(
    [string]$AddOns = "D:\Spiill\World of Warcraft\_forever_\Interface\AddOns",
    [switch]$WithSuite
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path -LiteralPath $AddOns -PathType Container)) { Write-Error "There is no folder $AddOns" }
if ((Split-Path -Leaf $AddOns) -ne "AddOns") { Write-Error "$AddOns is not an AddOns folder; nothing was installed" }

$folders = @(@{ Name = "Nerdelandslaget_Riket"; Source = Join-Path $repo "Nerdelandslaget_Riket" })

if ($WithSuite) {
    $sha = (Get-Content -LiteralPath (Join-Path $repo "hans.lock") -Raw).Trim()
    $hans = Join-Path $repo "build\hans"
    if (-not (Test-Path -LiteralPath (Join-Path $hans ".git"))) {
        New-Item -ItemType Directory -Force -Path $hans | Out-Null
        git -C $hans init -q
    }
    git -C $hans fetch -q --depth 1 https://github.com/xn1k/nerdelandslaget-addons $sha
    if ($LASTEXITCODE -ne 0) { Write-Error "Couldn't fetch Xnik's suite at $sha" }
    git -C $hans checkout -q FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { Write-Error "Couldn't check out Xnik's suite at $sha" }
    $folders += @{ Name = "Nerdelandslaget"; Source = Join-Path $hans "Nerdelandslaget" }
    $folders += @{ Name = "Nerdelandslaget_LFG"; Source = Join-Path $hans "Nerdelandslaget_LFG" }
}

$bad = New-Object System.Collections.Generic.List[string]
$count = 0
foreach ($f in $folders) {
    $src = (Resolve-Path -LiteralPath $f.Source).Path.TrimEnd('\')
    $dst = Join-Path $AddOns $f.Name
    robocopy $src $dst /MIR /NJH /NJS /NFL /NDL /NP /R:2 /W:1 | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "Copying $($f.Name) failed (robocopy code $LASTEXITCODE)" }
    $srcFiles = @(Get-ChildItem -LiteralPath $src -Recurse -File)
    foreach ($file in $srcFiles) {
        $rel = $file.FullName.Substring($src.Length).TrimStart('\')
        $other = Join-Path $dst $rel
        $count++
        if (-not (Test-Path -LiteralPath $other -PathType Leaf)) { $bad.Add("missing: $($f.Name)\$rel"); continue }
        $a = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        $b = (Get-FileHash -LiteralPath $other -Algorithm SHA256).Hash
        if ($a -ne $b) { $bad.Add("differs: $($f.Name)\$rel") }
    }
    $extra = @(Get-ChildItem -LiteralPath $dst -Recurse -File).Count - $srcFiles.Count
    if ($extra -ne 0) { $bad.Add("$($f.Name): $extra more file(s) in the AddOns folder than in the source") }
}

if ($bad.Count -gt 0) {
    foreach ($line in $bad) { Write-Host $line }
    Write-Host "NOT INSTALLED CORRECTLY"
    exit 1
}
$toc = Get-Content -LiteralPath (Join-Path $repo "Nerdelandslaget_Riket\Nerdelandslaget_Riket.toc")
$version = ($toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', ''
Write-Host "ALL $count FILES MATCH: Riket $version installed in $AddOns"
exit 0
