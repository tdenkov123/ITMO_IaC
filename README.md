# IaC prac

| Версия | Control plane | Worker | Всего |
|---|---|---|---|
| v1 | 2 vCPU, 4 ГиБ | 2 vCPU, 2 ГиБ | 4 vCPU, 6 ГиБ |
| v2 | 2 vCPU, 4 ГиБ | 4 vCPU, 4 ГиБ | 6 vCPU, 8 ГиБ |

У каждой ВМ доля vCPU составляет 50%, загрузочный HDD — 20 ГиБ. Одна сеть VPC объединяет две подсети.

| Узел | Зона по умолчанию | Подсеть | Внутренний IP |
|---|---|---|---|
| cp | `ru-central1-a` | `192.168.77.0/24` | `192.168.77.10` |
| worker | `ru-central1-d` | `192.168.78.0/24` | `192.168.78.20` |

Проверить [квоты Compute Cloud](https://yandex.cloud/ru/docs/compute/concepts/limits) в обеих зонах. Для v1 в каждой нужно по 20 ГиБ свободного HDD и 2 vCPU. Для v2 в зоне worker нужны 4 vCPU.

**GitOps для приложения.** Argo CD Core на `cp` следит за `k8s/` в ветке `master`. После `git push` он сам обновляет Deployment и Service в `itmo` и исправляет ручные изменения. Веб-интерфейс не нужен. Terraform управляет ВМ, Ansible настраивает Kubernetes, пользователей, образы и сам Argo CD. Эти две команды запускаем вручную.

Все команды выполняй из `~/ITMO/IaC/Project`. **Если кластер уже поднят и проверка упала на `crictl`, выполни шаг 1, затем сразу шаг 5 для существующего кластера.** Сохрани текущие ключи, `terraform.tfvars` и `terraform.tfstate`.

## 1. Подключить Git

Создай пустой приватный репозиторий без README. Подставь свой HTTPS-адрес. Команду `git remote add` выполни один раз. Перед отправкой проверь файлы и историю Git, в том числе PDF задания.

```bash
git remote add origin https://github.com/USER/REPO.git
git add .gitignore README.md VERSION ansible app k8s versions terraform/*.tf terraform/*.tftest.hcl
git diff --cached --stat
git commit -m "Управление приложением через Argo CD"
git push -u origin master
```

Для отправки коммитов используй свой обычный Git-доступ. Для чтения закрытого репозитория из Argo CD создай отдельный токен только на чтение кода этого репозитория. Сохраняй его вне Git.

## 2. Создать SSH-ключ для нового стенда

```bash
mkdir -p .local
ssh-keygen -t ed25519 -N '' -f .local/id_ed25519
```

## 3. Настроить Terraform

```bash
cp -n terraform/terraform.tfvars.example terraform/terraform.tfvars
curl -4 https://api.ipify.org
nano terraform/terraform.tfvars
```

Укажи `cloud_id`, `folder_id` и полученный IPv4 с маской `/32` в `client_cidr`. По умолчанию `zone` для cp — `ru-central1-a`, `worker_zone` — `ru-central1-d`.

## 4. Создать инфраструктуру

```bash
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform init
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

## 5. Подключить Argo CD

Получи адреса из Terraform. Ansible берёт адрес репозитория из `origin`. Если используешь Git по SSH, задай HTTPS-адрес отдельно через `export GITOPS_REPO=https://github.com/USER/REPO.git`.

```bash
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
```

Для приватного репозитория введи логин и токен в том же терминале. Ввод токена скрыт. Ansible передаст их в Kubernetes Secret `argocd/itmo-repo`. Для публичного репозитория пропусти этот блок.

```bash
export GITOPS_USERNAME=USER
read -rs GITOPS_TOKEN
export GITOPS_TOKEN
```

Выбери **одну** команду.

**Существующий кластер после ошибки `crictl: not found`**

```bash
ansible-playbook -i .local/hosts.yml ansible/site.yml --tags cri_tools,images,gitops,verify
```

**Новый стенд**

```bash
ansible-playbook -i .local/hosts.yml ansible/site.yml
```

После установки очисти переменные в терминале.

```bash
unset GITOPS_TOKEN GITOPS_USERNAME
```

Ansible заранее собирает на единственном worker образы `itmo-iac:v1` и `itmo-iac:v2` с разными `APP_VERSION`. Готовые теги остаются без изменений. Для нового кода в `app/` сначала добавь новый тег в `app_tags` в `ansible/group_vars/all.yml` и запусти `ansible-playbook -i .local/hosts.yml ansible/site.yml --tags images`. Затем укажи этот тег в `k8s/deployment.yaml` и отправь коммит. Argo CD образы не собирает.

## 6. Проверить и показать GitOps

Подставь `public_ip` узлов вместо `IP_CP` и `IP_WORKER`.

```bash
terraform -chdir=terraform output machines
ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n argocd get applications.argoproj.io iac-web'
ssh -i .local/id_ed25519 developer@IP_WORKER 'docker ps && kubectl get nodes && kubectl -n itmo get deploy,svc,pods'
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```

Ожидаются `Synced`, `Healthy`, два узла `Ready`, две реплики `2/2` и ответ `v1`. Для демонстрации `selfHeal` вручную уменьши число реплик. Argo CD вернёт две реплики по манифесту в Git. Останови наблюдение через Ctrl+C.

```bash
ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n itmo scale deployment/iac-web --replicas=1 && kubectl -n itmo get deploy iac-web -w'
```

При ошибке синхронизации проверь доступ к репозиторию, ветку и события.

```bash
ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n argocd describe applications.argoproj.io iac-web'
```

## 7. Перейти на v2 без destroy

Сохрани скриншоты v1. Профиль ВМ и список пользователей задаёт `VERSION` через `versions/v2.json`. Тег приложения задаёт `k8s/deployment.yaml`. Их можно менять отдельно.

### 7.1. Увеличить worker и добавить tester

```bash
git tag v1.0.0
git push origin v1.0.0
echo v2 > VERSION
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform plan
```

Проверь, что worker обновляется на месте (`~`), `0 to destroy` и нет замен `-/+`. Если план предлагает удаление или замену, остановись. Суффикс `-v1` в именах сохранён для совместимости. При изменении CPU и памяти worker может перезапуститься и сменить внешний IP. В этот момент обе реплики могут быть недоступны.

```bash
terraform -chdir=terraform apply
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
terraform -chdir=terraform output machines
ansible-playbook -i .local/hosts.yml ansible/site.yml --tags accounts
git add VERSION
git commit -m "Увеличить worker и добавить tester"
```

### 7.2. Обновить приложение через Git

```bash
sed -i 's|image: itmo-iac:v1$|image: itmo-iac:v2|' k8s/deployment.yaml
git add k8s/deployment.yaml
git commit -m "Обновить iac-web до v2"
git push origin master
```

Argo CD сам выполнит обновление. Проверка ждёт `Synced` и `Healthy` для текущего `git rev-parse HEAD`, проверяет права пользователей и ответ приложения. Синхронизация может занять несколько минут.

```bash
ansible-playbook -i .local/hosts.yml ansible/verify.yml
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```

Проверь 4 vCPU и 4 ГиБ на worker, пользователя `tester` на обеих ВМ и ответ `v2`. Сохрани скриншоты и тег.

```bash
git tag v2.0.0
git push origin v2.0.0
```

### 7.3. По желанию показать откат приложения

По шагам выше тег `v2.0.0` указывает на коммит только с изменением образа. Следующие команды вернут приложение на v1, сохранив ресурсы и пользователей v2.

```bash
git revert --no-edit v2.0.0
git push origin master
ansible-playbook -i .local/hosts.yml ansible/verify.yml
```

## 8. Удалить ресурсы после защиты

Если открыл новый терминал или токен истёк, повтори команды `export` из шага 4. Удаление уничтожит обе ВМ и их диски.

```bash
terraform -chdir=terraform destroy
unset YC_TOKEN
```

Сохрани `.local/` и `terraform/terraform.tfstate` до удаления стенда. Не добавляй их в Git. После защиты отзови токен чтения репозитория.
