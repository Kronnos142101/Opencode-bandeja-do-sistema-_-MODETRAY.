# Aplica o patch "minimizar para a bandeja" no app.asar do OpenCode Desktop.
# - Mantem dataStart e os offsets de todos os outros arquivos (o novo index.js vai para o fim do asar).
# - Faz backup do asar original em .\backup\app.asar.<versao>.orig
# - Idempotente: se o patch ja estiver aplicado, nao faz nada.
[CmdletBinding()]
param(
    [string]$AsarPath,
    [string]$PatchFile,
    [string]$BackupDir,
    [switch]$NoSwap,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $AsarPath) { $AsarPath = Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop\resources\app.asar' }
if (-not $PatchFile) { $PatchFile = Join-Path $here 'tray-patch.js' }
if (-not $BackupDir) { $BackupDir = Join-Path $here 'backup' }
Add-Type -AssemblyName System.Web.Extensions
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Asar {
    param([Parameter(Mandatory)][string]$Path)
    $fs = [System.IO.File]::OpenRead($Path)
    $head = New-Object byte[] 16
    $fs.Read($head, 0, 16) | Out-Null
    $headerSize = [BitConverter]::ToUInt32($head, 4)
    $picklePayload = [BitConverter]::ToUInt32($head, 8)
    $jsonLen = [BitConverter]::ToUInt32($head, 12)
    $jsonBytes = New-Object byte[] $jsonLen
    $fs.Read($jsonBytes, 0, $jsonLen) | Out-Null
    $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $ser.MaxJsonLength = [int]::MaxValue
    $root = $ser.DeserializeObject($utf8.GetString($jsonBytes))
    [pscustomobject]@{
        Path = $Path; Stream = $fs; HeaderSize = $headerSize; PicklePayload = $picklePayload
        JsonLength = $jsonLen; PaddedLength = ($headerSize - 8); DataStart = ([int64]8 + $headerSize)
        Root = $root; FileLength = $fs.Length; Serializer = $ser
    }
}

function Get-AsarEntry {
    param($Asar, [Parameter(Mandatory)][string]$EntryPath)
    $segs = $EntryPath.Split('/')
    $node = $Asar.Root['files']
    for ($i = 0; $i -lt $segs.Length - 1; $i++) { $node = $node[$segs[$i]]['files'] }
    $node[$segs[$segs.Length - 1]]
}

function Read-AsarFile {
    param($Asar, [Parameter(Mandatory)][string]$EntryPath)
    $e = Get-AsarEntry $Asar $EntryPath
    if ($null -eq $e) { throw "entrada nao encontrada: $EntryPath" }
    $Asar.Stream.Seek($Asar.DataStart + [int64]$e['offset'], 'Begin') | Out-Null
    $bytes = New-Object byte[] ([int]$e['size'])
    if ([int]$e['size'] -gt 0) { $Asar.Stream.Read($bytes, 0, [int]$e['size']) | Out-Null }
    return $bytes
}

function Get-Sha256 {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($Bytes)) } finally { $sha.Dispose() }
}

if (-not (Test-Path -LiteralPath $AsarPath)) { throw "app.asar nao encontrado: $AsarPath" }
if (-not (Test-Path -LiteralPath $PatchFile)) { throw "patch nao encontrado: $PatchFile" }

$asar = Read-Asar $AsarPath
$entry = Get-AsarEntry $asar 'out/main/index.js'
if ($null -eq $entry -or -not $entry.ContainsKey('offset')) { $asar.Stream.Close(); throw 'estrutura inesperada: out/main/index.js nao encontrado no asar' }

$origBytes = Read-AsarFile $asar 'out/main/index.js'
$origText = $utf8.GetString($origBytes)
$marker = '// ===== OpenCode patch: minimizar para a bandeja (tray) ====='
if ($origText.Contains('__opencodeTrayPatch')) {
    if (-not $Force) {
        $asar.Stream.Close()
        Write-Host 'app.asar ja esta patchado (use -Force para atualizar o patch).'
        exit 0
    }
    $cut = $origText.IndexOf($marker)
    if ($cut -lt 0) { $cut = $origText.IndexOf('__opencodeTrayPatch') }
    if ($cut -lt 0) { $asar.Stream.Close(); throw 'nao foi possivel localizar o inicio do patch antigo' }
    $origText = $origText.Substring(0, $cut)
    Write-Host 'patch antigo removido; aplicando versao atual.'
}

$pkg = $asar.Serializer.DeserializeObject($utf8.GetString((Read-AsarFile $asar 'package.json')))
$version = [string]$pkg['version']
$origRoot = $asar.Serializer.DeserializeObject($asar.Serializer.Serialize($asar.Root))

$patchText = [System.IO.File]::ReadAllText($PatchFile)
$newText = $origText + "`n" + $patchText
$newBytes = $utf8.GetBytes($newText)

$oldDataLen = [int64]$asar.FileLength - [int64]$asar.DataStart
$entry['size'] = [int]$newBytes.Length
$entry['offset'] = [string]$oldDataLen
if ($entry.ContainsKey('integrity')) { $entry.Remove('integrity') }

$json = $asar.Serializer.Serialize($asar.Root)
$jsonBytes = $utf8.GetBytes($json)
$paddedLen = [int]$asar.PaddedLength
if ($jsonBytes.Length -gt $paddedLen) {
    $asar.Stream.Close()
    throw "header JSON cresceu ($($jsonBytes.Length) > $paddedLen); layout nao suportado por este script"
}
$header = New-Object byte[] $paddedLen
for ($i = 0; $i -lt $paddedLen; $i++) { $header[$i] = 0x20 }
[System.Array]::Copy($jsonBytes, 0, $header, 0, $jsonBytes.Length)

$newPath = "$AsarPath.new"
if (Test-Path -LiteralPath $newPath) { Remove-Item -LiteralPath $newPath -Force }

$out = [System.IO.File]::Create($newPath)
try {
    $bw = New-Object System.IO.BinaryWriter($out)
    $bw.Write([uint32]4)
    $bw.Write([uint32]$asar.HeaderSize)
    $bw.Write([uint32]$asar.PicklePayload)
    $bw.Write([uint32]$paddedLen)
    $bw.Write($header)
    $bw.Flush()
    $asar.Stream.Seek($asar.DataStart, 'Begin') | Out-Null
    $asar.Stream.CopyTo($out, 1048576)
    $out.Write($newBytes, 0, $newBytes.Length)
    $out.Flush($true)
} finally {
    $out.Close()
}

function Get-AsarEntryMap {
    param($RootNode)
    $map = @{}
    $stack = New-Object System.Collections.Stack
    $stack.Push(@{ node = $RootNode['files']; prefix = '' })
    while ($stack.Count -gt 0) {
        $item = $stack.Pop()
        foreach ($key in $item.node.Keys) {
            $e = $item.node[$key]
            $p = if ($item.prefix) { "$($item.prefix)/$key" } else { $key }
            if ($e.ContainsKey('files')) {
                $stack.Push(@{ node = $e['files']; prefix = $p })
            } else {
                $map[$p] = $e
            }
        }
    }
    return $map
}

# ---- verificacao do novo asar ----
$verify = Read-Asar $newPath
try {
    if ($verify.DataStart -ne $asar.DataStart) { throw 'dataStart mudou' }
    $check = Read-AsarFile $verify 'out/main/index.js'
    if ((Get-Sha256 $check) -ne (Get-Sha256 $newBytes)) { throw 'index.js extraido difere do esperado' }
    $checkText = $utf8.GetString($check)
    if (-not $checkText.Contains('__opencodeTrayPatch')) { throw 'marcador do patch ausente' }
    $oldMap = Get-AsarEntryMap $origRoot
    $newMap = Get-AsarEntryMap $verify.Root
    if ($oldMap.Count -ne $newMap.Count) { throw 'quantidade de arquivos mudou no asar' }
    foreach ($k in $oldMap.Keys) {
        if (-not $newMap.ContainsKey($k)) { throw "entrada removida do asar: $k" }
        $a = $oldMap[$k]; $b = $newMap[$k]
        if ($k -eq 'out/main/index.js') {
            if ([int64]$b['offset'] -ne $oldDataLen) { throw 'offset de index.js inesperado' }
            if ([int64]$b['size'] -ne [int64]$newBytes.Length) { throw 'tamanho de index.js inesperado' }
            continue
        }
        $ao = if ($a.ContainsKey('offset')) { [string]$a['offset'] } else { '' }
        $bo = if ($b.ContainsKey('offset')) { [string]$b['offset'] } else { '' }
        if ($ao -ne $bo) { throw "offset mudou para $k" }
        if ([int64]$a['size'] -ne [int64]$b['size']) { throw "tamanho mudou para $k" }
        $au = if ($a.ContainsKey('unpacked')) { [bool]$a['unpacked'] } else { $false }
        $bu = if ($b.ContainsKey('unpacked')) { [bool]$b['unpacked'] } else { $false }
        if ($au -ne $bu) { throw "flag unpacked mudou para $k" }
    }
} finally {
    $verify.Stream.Close()
}

if ($NoSwap) {
    $asar.Stream.Close()
    Write-Host "OK: novo asar gerado e validado em $newPath (sem substituir o original)."
    exit 0
}

New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
$bak = Join-Path $BackupDir ("app.asar.{0}.orig" -f $version)
if (-not (Test-Path -LiteralPath $bak)) {
    Copy-Item -LiteralPath $AsarPath -Destination $bak -Force
    Write-Host "Backup criado: $bak"
}

$asar.Stream.Close()

$applied = $false
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    try {
        $old = "$AsarPath.old"
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
        [System.IO.File]::Move($AsarPath, $old)
        try {
            [System.IO.File]::Move($newPath, $AsarPath)
        } catch {
            if (-not (Test-Path -LiteralPath $AsarPath) -and (Test-Path -LiteralPath $old)) {
                [System.IO.File]::Move($old, $AsarPath)
            }
            throw
        }
        Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
        $applied = $true
        break
    } catch {
        Start-Sleep -Milliseconds 500
    }
}
if (-not $applied) {
    if (-not (Test-Path -LiteralPath $AsarPath) -and (Test-Path -LiteralPath $bak)) {
        Copy-Item -LiteralPath $bak -Destination $AsarPath -Force
    }
    throw "Nao foi possivel substituir o app.asar (feche o OpenCode Desktop e rode o script de novo)."
}

Write-Host "Patch aplicado em $AsarPath (versao $version). Reinicie o OpenCode para ativar."
