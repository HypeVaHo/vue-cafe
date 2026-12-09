# Установка SQL Server, SSMS и Docker — для vue-cafe (СтудFood)

> Проект подключачется к **SQL Server** на `localhost:1433`, логин **`sa`**, пароль **`YourStrongPassword123!`**, база **`spo_bakery`** (см. `server/.env`).
> `npm run migrate` создаёт базу и таблицы сам — ему нужен лишь **живой SQL Server с включённой SQL-аутентификацией**.

---

## Вариант A. Всё одной командой (рекомендуется)

Скрипт `tools\install-db-stack.ps1` сам: запросит **права администратора**, поставит через `winget` **SQL Server 2022 Express** (+ SSMS, опционально Docker), затем включит **TCP/IP + порт 1433**, **смешанную аутентификацию**, **включит логин `sa`** и задаст пароль.

```powershell
cd c:\Users\HypeVaHo\Documents\SPO\vue-cafe

# Базовая установка: SQL Express + SSMS (Docker не ставим)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\install-db-stack.ps1

# Сразу ещё и Docker Desktop (тяжелее, нужна перезагрузка):
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\install-db-stack.ps1 -InstallDocker

# Со своим паролем sa (тогда СНАЧАЛА поправьте server/.env - MSSQL_PASSWORD):
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\install-db-stack.ps1 -SaPassword 'HypeVaHo'
```

> 💡 PowerShell здесь запущен с политикой `Restricted`, поэтому вызываем `powershell ... -ExecutionPolicy Bypass -File ...`.
> Если откроется окно UAC — нажмите «Да».

**ID пакетов (проверены в актуальном источнике winget):**

| Компонент | winget ID | Версия |
|---|---|---|
| SQL Server 2022 Express | `Microsoft.SQLServer.2022.Express` | 16.0.1000.6 |
| SSMS (GUI для БД) | `Microsoft.SQLServerManagementStudio` | 20.2.1 |
| Docker Desktop | `Docker.DockerDesktop` | 4.95.0 |

После установки **перезагрузите ПК** (особенно если ставили Docker), затем:

```powershell
npm.cmd run migrate      # создаст spo_bakery + таблицы + демо-данные
.\start-backend.bat      # backend + туннель + авто-пуш в GitHub Pages
```

---

## Вариант B. SQL Server в Docker (чисто, без реестра)

Если не хотите возиться со службой/реестром Windows — поднимите SQL Server контейнером. `sa` включён из коробки, порт `1433` проброшен сразу.

```powershell
# (нужен установленный Docker Desktop: install-db-stack.ps1 -InstallDocker)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\db-docker.ps1

# затем
npm.cmd run migrate
```

Управление контейнером:
```powershell
.\tools\db-docker.ps1 -Stop      # остановить
.\tools\db-docker.ps1 -Remove    # удалить (данные в volume сохр.)
docker logs -f spo-sql          # смотреть логи
```

---

## Вариант C. Вручную (если скрипт не подошёл)

1. Установить Express: `winget install --id Microsoft.SQLServer.2022.Express -e`
2. Включить смешанную аутентификацию и `sa`:
   - Открыть **SSMS** → подключиться к `.\SQLEXPRESS` (Windows-аутентификация).
   - **Security → Logins → sa** → Properties → задать пароль `YourStrongPassword123!`, вкладка **Status → Enabled**.
   - ПКМ по серверу → Properties → **Security → SQL Server and Windows Authentication mode** → OK → **перезапустить службу** `MSSQL$SQLEXPRESS`.
3. Включить TCP/IP + порт 1433:
   - «SQL Server 2022 Network Configuration» → Protocols for SQLEXPRESS → **TCP/IP → Enable**.
   - Properties → IP Addresses → прокрутить вниз до **IPAll** → **TCP Port = 1433**, очистить **TCP Dynamic Ports** → перезапустить службу.

---

## Как подключиться к БД и управлять ею

**SSMS (графика):**
- Server name: `.\SQLEXPRESS` (или `localhost`), Authentication: **SQL Server Authentication**, Login `sa`, Password `YourStrongPassword123!`.

**Из PowerShell / консоли (sqlcmd):**
```powershell
sqlcmd -S localhost -U sa -P 'YourStrongPassword123!' -d spo_bakery -Q "SELECT name FROM sys.tables;"
```

**Полезные команды:**
```powershell
# статус службы
Get-Service MSSQL`$SQLEXPRESS

# проверить, что порт 1433 слушается
Test-NetConnection localhost -Port 1433

# открыть БД по умолчанию migrate создаст эти таблицы:
# users, categories, products, orders, order_items, settings
```

---

## Если что-то не работает

| Симптом | Причина / решение |
|---|---|
| `Test-NetConnection :1433` = False | TCP/IP не включён или порт занят. См. Вариант C п.3, перезапустите службу. |
| `Login failed for user 'sa'` | Не включён `sa` или смешанная auth. См. Вариант C п.2. |
| `npm run migrate` → connect ECONNREFUSED 127.0.0.1:1433 | SQL Server не запущен. `Start-Service MSSQL$SQLEXPRESS`. |
| winget ругается на источник | Убедитесь, что winget обновлён (`winget --version`), повторите с `--accept-source-agreements`. |
| Меняли пароль sa | Обязательно синхронно поправьте `MSSQL_PASSWORD` в `server/.env`. |

> 🔐 `server/.env` в `.gitignore` — пароль и `JWT_SECRET` в git не попадают.
