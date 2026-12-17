# Inicia o OpenCode Desktop e deixa a janela na bandeja (rodando em segundo plano).
# Chamado pelo OpenCode-minimized.vbs na pasta Startup do Windows.

$ErrorActionPreference = 'SilentlyContinue'

$log = Join-Path $PSScriptRoot 'start-minimized.log'
function Write-Log([string]$msg) {
    "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg | Add-Content -LiteralPath $log -Encoding UTF8
}

function Find-OpenCodeExe {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop\OpenCode.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\OpenCode\OpenCode.exe'),
        (Join-Path $env:ProgramFiles 'OpenCode\OpenCode.exe'),
        (Join-Path $env:ProgramFiles 'ai.opencode.desktop\OpenCode.exe')
    )
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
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
                    if ($t -and (Test-Path -LiteralPath $t) -and ($t -match 'OpenCode\.exe$')) { return $t }
                } catch {}
            }
        }
    } catch {}
    return $null
}

$exe = Find-OpenCodeExe
if (-not $exe) { Write-Log 'OpenCode.exe nao encontrado'; exit 1 }
$install = Split-Path -Parent $exe

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class NativeWindow
{
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);
}
'@

# Se o OpenCode ja esta aberto, apenas minimiza a janela existente.
if (Get-Process -Name 'OpenCode' -ErrorAction SilentlyContinue) {
    Write-Log 'OpenCode ja estava rodando; minimizando a janela existente'
} else {
    Start-Process -FilePath $exe -WorkingDirectory $install
    Write-Log 'OpenCode iniciado; aguardando janela principal'
}

# Espera a janela principal aparecer (ate 90s, logon pode ser lento).
$deadline = (Get-Date).AddSeconds(90)
$hwnd = [IntPtr]::Zero

while ((Get-Date) -lt $deadline) {
    $proc = Get-Process -Name 'OpenCode' -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne 0 -and [NativeWindow]::IsWindowVisible($_.MainWindowHandle) } |
        Select-Object -First 1
    if ($proc) {
        $hwnd = $proc.MainWindowHandle
        break
    }
    Start-Sleep -Milliseconds 400
}

if ($hwnd -eq [IntPtr]::Zero) { Write-Log 'janela principal nao apareceu em 90s'; exit 0 }

# Minimiza (SW_MINIMIZE = 6). Com o patch da bandeja, isso esconde a janela e remove o botao da barra de tarefas.
$until = (Get-Date).AddSeconds(8)
while ((Get-Date) -lt $until) {
    if ([NativeWindow]::IsWindowVisible($hwnd) -and -not [NativeWindow]::IsIconic($hwnd)) {
        [NativeWindow]::ShowWindow($hwnd, 6) | Out-Null
        Write-Log "janela minimizada (hwnd=$hwnd)"
    }
    Start-Sleep -Milliseconds 700
}

Write-Log 'concluido'
exit 0
