#Requires -Version 5.1
<#
.SYNOPSES
  Запускает SQL Server 2022 Express в Docker - точно как ждёт server/.env:
  localhost:1433, логин sa, смешанная аутентификация. Данные живут в volume.
.DESCRIPTION
  Самый чистый способ поднять БД без возни с реестром: sa включён из коробки,
  TCP 1433 проброшен сразу. Нужен установленный Docker Desktop.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\db-docker.ps1
.EXAMPLE
  ... -SaPassword 'MyP@ssw0rd!'
  ... -Stop
  ... -Remove
#>
[CmdletBinding()]
param(
  [string]$ContainerName = 'spo-sql',
  [string]$SaPassword    = 'YourStrongPassword123!',
  [string]$Image         = 'mcr.microsoft.com/mssql/server:2022-latest',
  [int]   $Port          = 1433,
  [string]$Volume        = 'spo-sql-data',
  [switch]$Stop,
  [switch]$Remove
)

if ($Stop)   { docker stop $ContainerName; Write-Host 'Остановлено.'; exit }
if ($Remove) { docker rm -f $ContainerName; Write-Host 'Контейнер удалён (данные в volume сохранены).'; exit }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  Write-Error 'Docker не найден. Установите Docker Desktop (install-db-stack.ps1 -InstallDocker) и перезагрузитесь.'
  exit 1
}

Write-Host "Качаю образ $Image (это может занять несколько минут) ..." -ForegroundColor Cyan
docker pull $Image

Write-Host "Запускаю контейнер '$ContainerName' на порту $Port ..." -ForegroundColor Cyan
docker run -d --name $ContainerName --restart unless-stopped `
  -e 'ACCEPT_EULA=Y' `
  -e 'MSSQL_PID=Express' `
  -e "SA_PASSWORD=$SaPassword" `
  -p "$Port`:1433" `
  -v "$Volume`:/var/opt/mssql" `
  $Image

Write-Host "`n############ ГОТОВО ############" -ForegroundColor Magenta
Write-Host "Подключение:  localhost,$Port   user=sa   password=$SaPassword" -ForegroundColor White
Write-Host "Логи контейнера:  docker logs -f $ContainerName" -ForegroundColor DarkGray
Write-Host "Стоп:            .\tools\db-docker.ps1 -Stop" -ForegroundColor DarkGray
Write-Host "`nДальше:  npm.cmd run migrate" -ForegroundColor Yellow
