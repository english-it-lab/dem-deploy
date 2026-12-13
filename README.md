# dem-deploy

GitOps-репозиторий Digital Event Manager. Здесь описано, какие версии сервисов составляют продукт и куда они выкатываются. Код сервисов живет в [dem-backend](https://github.com/english-it-lab/dem-backend) и [dem-frontend](https://github.com/english-it-lab/dem-frontend), сюда попадают только номера их релизов.

Главный файл `compose.yaml`: теги образов `dem-backend` и `dem-frontend` в нем и есть развернутые версии. Меняются они только через pull request, поэтому каждая выкатка и каждый откат это проверенный коммит с понятной историей.

## Как версия доходит до продакшена

```mermaid
flowchart LR
  subgraph svc["dem-backend / dem-frontend"]
    PR[PR: проверки, сборка образа, Trivy] --> M[merge в main: образ sha-коммит в GHCR]
    M --> RP[release-please PR]
    RP --> R[релиз vX.Y.Z: образ X.Y.Z без пересборки]
  end
  R -- repository_dispatch --> B[bump.yml: PR с новой версией]
  subgraph dep["dem-deploy"]
    B --> E[e2e на PR]
    E --> MM[merge в main]
    MM --> PV[релиз продукта vYYYY.MM.DD.N]
    PV --> ST[staging]
    ST --> AP{одобрение}
    AP --> PROD[production]
  end
```

1. В сервисе merge PR в `main` публикует образ `ghcr.io/english-it-lab/dem-<service>:sha-<коммит>`. release-please ведет PR со следующей версией и CHANGELOG.
2. Merge release-PR создает релиз `vX.Y.Z`, ставит на уже проверенный образ тег `X.Y.Z` и отправляет сюда событие `service-released`.
3. `bump.yml` меняет тег в `compose.yaml` и открывает PR `chore(release): pin <service> X.Y.Z`. Если PR этого сервиса уже открыт, он обновляется.
4. На PR запускается `e2e.yml`: весь стек поднимается из `compose.yaml` с настоящим PostgreSQL и миграциями, Playwright прогоняет smoke-тесты.
5. Merge PR запускает `release.yml`. Он проверяет, что все сервисы закреплены на версиях `X.Y.Z`, повторяет e2e, создает релиз продукта `vYYYY.MM.DD.N` с таблицей версий и выкатывает его на staging, а после одобрения на production.

## Структура

| Путь | Назначение |
| --- | --- |
| `compose.yaml` | желаемое состояние стека: PostgreSQL, backend, frontend и закрепленные версии |
| `.env.example` | настройки и секреты стека; в CI используется как есть |
| `scripts/versions.sh` | печатает закрепленные версии, с `--strict` требует формат `X.Y.Z` |
| `scripts/bump-version.sh` | закрепляет сервис на версии: `bash scripts/bump-version.sh backend 0.2.0` |
| `e2e/` | smoke-тесты Playwright |
| `.github/workflows/bump.yml` | PR с новой версией по событию из сервиса или вручную |
| `.github/workflows/e2e.yml` | стек целиком и smoke-тесты |
| `.github/workflows/release.yml` | релиз продукта и выкатка staging → production |
| `.github/workflows/deploy.yml` | выкатка релиза на одно окружение по SSH; вручную для redeploy и отката |

## Первоначальная настройка

### 1. Токен для связи репозиториев

`GITHUB_TOKEN` не может писать в чужой репозиторий, а PR, открытые им, не запускают проверки. Поэтому нужен отдельный токен. Лучше всего GitHub App организации; для учебного проекта хватит fine-grained personal access token с доступом только к `english-it-lab/dem-deploy` и правами **Contents: Read and write**, **Pull requests: Read and write**.

Сохраните его как секрет `DEPLOY_BOT_TOKEN` во всех трех репозиториях. Без него пайплайн не ломается: сервисы выводят предупреждение, а версию можно закрепить вручную через **Actions → Bump service version → Run workflow**.

### 2. Доступ к образам

Образы публикуются в GHCR от имени организации. Если пакеты `dem-backend` и `dem-frontend` приватные, откройте каждый пакет (**Organization → Packages → пакет → Package settings → Manage Actions access**) и выдайте `dem-deploy` роль **Read**. Иначе e2e не сможет скачать образы. Если пакеты публичные, ничего делать не нужно.

### 3. Окружения

В **Settings → Environments** создайте `staging` и `production`. Для `production` включите **Required reviewers** и ограничьте **Deployment branches and tags** веткой `main` и тегами `v*`.

| Имя | Тип | Обязательно | Значение |
| --- | --- | --- | --- |
| `DEPLOY_HOST` | variable | да | адрес сервера; без него выкатка на окружение пропускается с уведомлением |
| `DEPLOY_KNOWN_HOSTS` | variable | да | вывод `ssh-keyscan -t ed25519 <host>`, проверенный вручную |
| `DEPLOY_USER` | variable | нет | пользователь SSH, по умолчанию `deploy` |
| `DEPLOY_PORT` | variable | нет | порт SSH, по умолчанию `22` |
| `DEPLOY_PATH` | variable | нет | каталог стека на сервере, по умолчанию `/opt/dem` |
| `PUBLIC_URL` | variable | нет | адрес стенда, например `https://dem.example.org`; включает smoke-проверку после выкатки |
| `DEPLOY_SSH_KEY` | secret | да | приватный ключ, публичная часть лежит в `~deploy/.ssh/authorized_keys` |
| `ENV_FILE` | secret | да | полное содержимое `.env` для окружения по образцу `.env.example` с настоящими паролями |

Пока серверов нет, переменные можно не заводить: релиз продукта создается, а выкатка пропускается.

### 4. Сервер

На сервере нужны Docker Engine с плагином compose и пользователь `deploy` в группе `docker`. Для Ubuntu это делает `scripts/server-bootstrap.sh`: скопируйте его на сервер вместе с публичной частью ключа для GitHub Actions и выполните под root `bash server-bootstrap.sh dem_deploy.pub`. Скрипт ставит Docker из официального репозитория, ограничивает размер логов контейнеров, создает пользователя `deploy` и каталог `/opt/dem`, включает ufw для портов 22, 80 и 443. Для приватных пакетов один раз выполните `docker login ghcr.io` под этим пользователем с токеном, у которого есть право `read:packages`. HTTPS снаружи обеспечивает обратный прокси (Caddy, nginx, Traefik) перед портом `FRONTEND_PORT`.

### 5. Защита веток

Во всех трех репозиториях включите для `main` ruleset: изменения только через PR, обязательные проверки (в сервисах job'ы `CI/CD`, здесь `E2E / Stack smoke tests` и `PR title`), разрешен только squash merge. Заголовок PR становится сообщением коммита, а по нему release-please вычисляет версию.

## Повседневные операции

**Выпустить новую версию сервиса.** Влейте release-PR в репозитории сервиса, затем влейте здесь появившийся PR `chore(release): pin ...`.

**Откатиться.** Сделайте revert последнего PR с версией и влейте его: пайплайн выпустит новую версию продукта со старыми образами. Для срочного случая есть **Actions → Deploy → Run workflow**, где указывается окружение и тег предыдущего релиза продукта.

**Закрепить версию вручную.**

```bash
bash scripts/bump-version.sh frontend 0.3.1
git switch -c bump/frontend && git commit -am "chore(release): pin frontend 0.3.1"
```

**Поднять стек локально.**

```bash
cp .env.example .env
docker compose up --detach --wait   # http://localhost:8080
cd e2e && npm ci && npx playwright install chromium && npx playwright test
docker compose down --volumes
```

## Первый запуск

Сейчас в `compose.yaml` стоят теги `main`, то есть последние сборки из веток `main` сервисов. На них можно гонять e2e, но `release.yml` откажется выпускать продукт, пока оба сервиса не закреплены на релизных версиях. Первые релизы сервисов появятся, когда в их `main` попадет коммит `feat:` или `fix:` и будет влит release-PR. Тогда `bump.yml` сам заменит `main` на номера версий.
