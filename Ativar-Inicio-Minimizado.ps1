# (Opcional) Configura o OpenCode para iniciar minimizado na bandeja no logon do Windows.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$targetDir = Join-Path $env:LOCALAPPDATA 'OpenCode'
New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
$src = Join-Path $here 'start-minimized.ps1'
if (-not (Test-Path -LiteralPath $src)) { Write-Host "ERRO: start-minimized.ps1 nao encontrado em $here"; exit 1 }
Copy-Item -LiteralPath $src -Destination (Join-Path $targetDir 'start-minimized.ps1') -Force
$startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
New-Item -ItemType Directory -Path $startup -Force | Out-Null
$vbs = Join-Path $startup 'OpenCode-minimized.vbs'
$content = @'
' Inicia o OpenCode minimizado em segundo plano no logon do Windows.
' A janela do console fica oculta; quem minimiza a janela do app e o start-minimized.ps1.
Set sh = CreateObject("WScript.Shell")
ps1 = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\OpenCode\start-minimized.ps1"
sh.Run "powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & ps1 & """", 0, False
'@
Set-Content -LiteralPath $vbs -Value $content -Encoding ASCII
Write-Host 'Inicio minimizado ativado. No proximo logon o OpenCode abrira na bandeja.'
Write-Host "Atalho criado: $vbs"
exit 0
