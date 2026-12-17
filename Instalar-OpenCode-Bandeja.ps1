# Instalador portatil (creditos: Kronnos142101): aplica o patch "minimizar para a bandeja" no OpenCode Desktop,
# desativa atualizacoes automaticas e reativa as notificacoes do app no Windows.
[CmdletBinding()]
param(
    [string]$InstallDir,
    [switch]$SkipLaunch,
    [switch]$NoClose,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$log = Join-Path $here 'instalacao.log'

function Log([string]$m) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    Write-Host $line
    try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch {}
}

function Fail([string]$m) {
    Log "ERRO: $m"
    exit 1
}

function Resolve-OpenCodeDir {
    param([string]$Given)
    if ($Given) {
        if (-not (Test-Path -LiteralPath $Given)) { return $null }
        return (Resolve-Path -LiteralPath $Given).Path
    }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'),
        (Join-Path $env:LOCALAPPDATA 'Programs\OpenCode'),
        (Join-Path $env:ProgramFiles 'OpenCode'),
        (Join-Path $env:ProgramFiles 'ai.opencode.desktop')
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $c 'OpenCode.exe')) { return $c }
    }
    try {
        $sh = New-Object -ComObject WScript.Shell
        $roots = @(
            (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
            (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')
        )
        foreach ($r in $roots) {
            if (-not (Test-Path -LiteralPath $r)) { continue }
            foreach ($lnk in @(Get-ChildItem -LiteralPath $r -Recurse -Filter '*OpenCode*.lnk' -ErrorAction SilentlyContinue)) {
                try {
                    $t = $sh.CreateShortcut($lnk.FullName).TargetPath
                    if ($t -and (Test-Path -LiteralPath $t)) {
                        $dir = Split-Path -Parent $t
                        if (Test-Path -LiteralPath (Join-Path $dir 'resources\app.asar')) { return $dir }
                    }
                } catch {}
            }
        }
    } catch {}
    return $null
}

Log '=== Instalador OpenCode Bandeja ==='

$applyScript = Join-Path $here 'apply-tray-patch.ps1'
$patchFile = Join-Path $here 'tray-patch.js'
$backupDir = Join-Path $here 'backup'
if (-not (Test-Path -LiteralPath $applyScript)) { Fail "apply-tray-patch.ps1 nao encontrado em $here" }
if (-not (Test-Path -LiteralPath $patchFile)) { Fail "tray-patch.js nao encontrado em $here" }

$install = Resolve-OpenCodeDir -Given $InstallDir
if (-not $install) { Fail 'OpenCode Desktop nao encontrado. Instale o OpenCode ou passe -InstallDir "pasta do OpenCode".' }
$exe = Join-Path $install 'OpenCode.exe'
$res = Join-Path $install 'resources'
$asar = Join-Path $res 'app.asar'
if (-not (Test-Path -LiteralPath $asar)) { Fail "app.asar nao encontrado em $res" }
Log "Instalacao encontrada: $install"

function Get-AppProcs {
    @(Get-CimInstance Win32_Process -Filter "Name='OpenCode.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -and ($_.ExecutablePath -ieq $exe) })
}

$procs = Get-AppProcs
if ($procs.Count -gt 0) {
    if ($NoClose) { Fail 'O OpenCode esta aberto. Feche-o e rode de novo.' }
    Log 'OpenCode esta aberto; fechando para aplicar o patch...'
    try {
        if (-not ('OcCloseInstall' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OcCloseInstall {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
'@
        }
        $wins = @(Get-Process -Name OpenCode -ErrorAction SilentlyContinue | Where-Object {
            try { $_.Path -ieq $exe -and $_.MainWindowHandle -ne 0 } catch { $false }
        })
        foreach ($w in $wins) {
            [OcCloseInstall]::PostMessage($w.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
        }
    } catch {}
    $deadline = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $deadline -and (Get-AppProcs).Count -gt 0) { Start-Sleep -Milliseconds 400 }
    if ((Get-AppProcs).Count -gt 0) {
        Log 'OpenCode continuou aberto (provavelmente ja tinha patch/bandeja); encerrando os processos do app...'
        foreach ($p in (Get-AppProcs)) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        $deadline = (Get-Date).AddSeconds(10)
        while ((Get-Date) -lt $deadline -and (Get-AppProcs).Count -gt 0) {
            foreach ($p in (Get-AppProcs)) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Milliseconds 400
        }
    }
    if ((Get-AppProcs).Count -gt 0) { Fail 'Nao foi possivel fechar o OpenCode. Feche-o manualmente e rode de novo.' }
    Start-Sleep -Milliseconds 900
}

# 1) patch do app.asar
Log 'Aplicando patch da bandeja no app.asar (backup sera mantido na pasta backup)...'
$applyArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $applyScript, '-AsarPath', $asar, '-PatchFile', $patchFile, '-BackupDir', $backupDir, '-Force')
& powershell.exe @applyArgs
if ($LASTEXITCODE -ne 0) { Fail "Falha ao aplicar o patch no app.asar (codigo $LASTEXITCODE)." }

# 2) desativar atualizacoes automaticas
$yml = Join-Path $res 'app-update.yml'
$disabled = Join-Path $res 'app-update.yml.disabled'
$cacheName = '@opencodedesktop-updater'
if (Test-Path -LiteralPath $yml) {
    try {
        $ymlText = Get-Content -LiteralPath $yml -Raw -ErrorAction SilentlyContinue
        if ($ymlText -match 'updaterCacheDirName:\s*"?([^"\r\n]+)"?') { $cacheName = $Matches[1].Trim() }
    } catch {}
    try {
        if (Test-Path -LiteralPath $disabled) { Remove-Item -LiteralPath $yml -Force }
        else { Move-Item -LiteralPath $yml -Destination $disabled -Force }
        Log 'Atualizacoes automaticas desativadas (app-update.yml -> app-update.yml.disabled).'
    } catch {
        Log "AVISO: nao foi possivel renomear app-update.yml: $($_.Exception.Message)"
    }
} elseif (Test-Path -LiteralPath $disabled) {
    Log 'Atualizacoes automaticas ja estavam desativadas.'
} else {
    Log 'app-update.yml nao encontrado; o atualizador ja esta indisponivel.'
}
$cacheDir = Join-Path $env:LOCALAPPDATA $cacheName
if (Test-Path -LiteralPath $cacheDir) {
    try {
        Remove-Item -LiteralPath $cacheDir -Recurse -Force -ErrorAction SilentlyContinue
        Log "Cache do atualizador removido: $cacheDir"
    } catch {}
}

# 3) notificacoes do Windows para o OpenCode
try {
    $nkey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\ai.opencode.desktop'
    if (-not (Test-Path $nkey)) { New-Item -Path $nkey -Force | Out-Null }
    Set-ItemProperty -Path $nkey -Name 'Enabled' -Value 1 -Type DWord
    $baseKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
    if (-not (Test-Path $baseKey)) { New-Item -Path $baseKey -Force | Out-Null }
    Set-ItemProperty -Path $baseKey -Name 'NOC_GLOBAL_SETTING_TOASTS_ENABLED' -Value 1 -Type DWord
    Log 'Notificacoes do Windows para o OpenCode reativadas.'
} catch {
    Log "AVISO: nao foi possivel reativar notificacoes: $($_.Exception.Message)"
}

# 4) reabrir o app
if (-not $SkipLaunch) {
    Log 'Iniciando OpenCode...'
    try { Start-Process -FilePath $exe -WorkingDirectory $install } catch { Log "AVISO: falha ao iniciar o OpenCode: $($_.Exception.Message)" }
}

Log 'Concluido. Minimizar/fechar vai esconder para a bandeja (sem botao na barra de tarefas).'
exit 0
