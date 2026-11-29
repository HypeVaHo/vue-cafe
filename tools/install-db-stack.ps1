#Requires -Version 5.1
<#
.SYNOPSES
  Устанавливает и настраивает локальную БД для vue-cafe (СтудFood).
.DESCRIPTION
  1) winget: SQL Server 2022 Express
  2) winget: SSMS (GUI для управления БД)         [опционально]
  3) winget: Docker Desktop                        [опционально]
  4) Настройка SQL Server Express:
       - включить TCP/IP + статический порт 1433
       - включить смешанную аутентификацию (SQL + Windows)
       - включить логин sa и задать ему пароль
  Требует прав администратора (скрипт сам перезапустится с повышением).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\install-db-stack.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\install-db-stack.ps1 -InstallDocker -SaPassword 'MyP@ssw0rd!'
#>
[CmdletBinding()]
param(
  [string]$SaPassword     = 'YourStrongPassword123!',
  [bool]  $InstallSsms    = $true,
  [bool]  $InstallDocker  = $false,
  [bool]  $ConfigureSql   = $true,
  [string]$InstanceName   = 'SQLEXPRESS'
)

$ErrorActionPreference = 'Stop'

# ---------- 0. Повышение прав до администратора ----------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  Write-Host 'Нужны права администратора - перезапускаю скрипт с повышением...' -ForegroundColor Yellow
  $relaunch = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
  if ($PSBoundParameters.ContainsKey('SaPassword'))    { $relaunch += '-SaPassword',    "`"$SaPassword`"" }
  if ($InstallSsms)                                    { $relaunch += '-InstallSsms' }
  if ($InstallDocker)                                  { $relaunch += '-InstallDocker' }
  if ($ConfigureSql)                                   { $relaunch += '-ConfigureSql' }
  $relaunch += '-InstanceName', "`"$InstanceName`""
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $relaunch -Wait
  Write-Host 'Возвыщённый процесс завершён. Готово.' -ForegroundColor Green
  exit
}

function Install-WingetPackage {
  param([string]$Id, [string]$Name)
  Write-Host "`n==> Устанавливаю $Name ($Id) ..." -ForegroundColor Cyan
  winget install --id $Id -e --accept-source-agreements --accept-package-agreements --disable-interactivity
  $code = $LASTEXITCODE
  if ($code -eq 0) { Write-Host "OK: $Name" -ForegroundColor Green }
  else { Write-Warning "$Name - winget вернул код $code (0/уже установлено тоже норм)." }
}

# ---------- 1..3. Установка пакетов ----------
Write-Host "`n############ УСТАНОВКА ПАКЕТОВ ############" -ForegroundColor Magenta
Install-WingetPackage -Id 'Microsoft.SQLServer.2022.Express'      -Name 'SQL Server 2022 Express'
if ($InstallSsms)   { Install-WingetPackage -Id 'Microsoft.SQLServerManagementStudio' -Name 'SSMS' }
if ($InstallDocker) { Install-WingetPackage -Id 'Docker.DockerDesktop'               -Name 'Docker Desktop' }

if (-not $ConfigureSql) {
  Write-Host "`nУстановка завершена (настройка SQL пропущена: -ConfigureSql `$false)." -ForegroundColor Green
  exit 0
}

# ---------- 4. Настройка SQL Server Express ----------
Write-Host "`n############ НАСТРОЙКА SQL SERVER EXPRESS ############" -ForegroundColor Magenta
$serviceName = "MSSQL`$$InstanceName"

# Ждём появления службы (установка может ещё финализироваться)
$svc = $null
for ($i = 0; $i -lt 30; $i++) {
  $svc = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
  if ($svc) { break }
  Start-Sleep -Seconds 10
}
if (-not $svc) {
  Write-Warning "Служба $serviceName не найдена. Убедитесь, что SQL Server Express установился корректно."
  exit 1
}
Write-Host "Служба найдена: $serviceName (статус $($svc.Status))" -ForegroundColor Green

# Полный ID инстанса из реестра, напр. MSSQL16.SQLEXPRESS
$instId = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL' -ErrorAction SilentlyContinue).$InstanceName
if (-not $instId) {
  Write-Warning "Не удалось определить ID инстанса '$InstanceName' в реестре. Настройка прервана."
  exit 1
}
$reg = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$instId\MSSQLServer"
Write-Host "Ключ реестра инстанса: $reg" -ForegroundColor DarkGray

try {
  Write-Host ' - Включаю TCP/IP + статический порт 1433 ...'
  New-Item -Path "$reg\SuperSocketNetLib\Tcp" -Force | Out-Null
  Set-ItemProperty -Path "$reg\SuperSocketNetLib\Tcp" -Name 'Enabled' -Value 1 -Type DWord
  New-Item -Path "$reg\SuperSocketNetLib\Tcp\IPAll" -Force | Out-Null
  Set-ItemProperty -Path "$reg\SuperSocketNetLib\Tcp\IPAll" -Name 'TcpPort' -Value '1433'
  Remove-ItemProperty -Path "$reg\SuperSocketNetLib\Tcp\IPAll" -Name 'TcpDynamicPorts' -ErrorAction SilentlyContinue

  Write-Host ' - Включаю смешанную аутентификацию (LoginMode=2) ...'
  Set-ItemProperty -Path $reg -Name 'LoginMode' -Value 2 -Type DWord

  Write-Host ' - Перезапускаю службу SQL ...'
  Restart-Service -Name $serviceName -Force
  Start-Sleep -Seconds 5

  Write-Host ' - Включаю логин sa и задаю пароль ...'
  $sqlcmd = (Get-Command sqlcmd -ErrorAction SilentlyContinue).Source
  if (-not $sqlcmd) {
    $cand = Get-ChildItem 'C:\Program Files\Microsoft SQL Server' -Recurse -Filter 'sqlcmd.exe' -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | Select-Object -First 1
    $sqlcmd = $cand.FullName
  }
  if ($sqlcmd) {
    $sql = "ALTER LOGIN sa ENABLE; ALTER LOGIN sa WITH PASSWORD = N'$SaPassword';"
    & $sqlcmd -S ".\$InstanceName" -E -Q $sql
    if ($LASTEXITCODE -eq 0) { Write-Host 'OK: sa включён и пароль задан.' -ForegroundColor Green }
    else { Write-Warning 'sqlcmd вернул ошибку - включите sa вручную (см. SETUP-DATABASE.md).' }
  } else {
    Write-Warning 'sqlcmd не найден. Включите sa и задайте пароль вручную в SSMS (см. SETUP-DATABASE.md).'
  }
} catch {
  Write-Warning ("Ошибка настройки реестра/SQL: " + $_.Exception.Message)
}

# ---------- Проверка и финальные шаги ----------
Write-Host "`n==> Проверка порта localhost:1433 ..." -ForegroundColor Cyan
$open = Test-NetConnection -ComputerName 'localhost' -Port 1433 -InformationLevel Quiet -WarningAction SilentlyContinue
if ($open) { Write-Host 'Порт 1433 ОТКРЫТ - БД доступна.' -ForegroundColor Green }
else      { Write-Warning 'Порт 1433 не отвечает. Проверьте брандмауэр и статус службы.' }

Write-Host "`n############ ГОТОВО ############" -ForegroundColor Magenta
Write-Host "Дальше выполните (из папки проекта):" -ForegroundColor White
Write-Host "  1)  npm.cmd run migrate        # создаст БД spo_bakery + таблицы + демо-данные" -ForegroundColor Yellow
Write-Host "  2)  .\start-backend.bat        # backend + туннель + авто-пуш в GitHub Pages" -ForegroundColor Yellow
Write-Host "Управление БД: откройте SSMS и подключитесь к серверу  .\$InstanceName  (или  localhost )" -ForegroundColor White

