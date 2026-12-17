# Инфраструктура как код — отчёт по проекту ИТМО

Репозиторий: https://github.com/tdenkov123/ITMO_IaC

В Yandex Cloud развёрнут кластер Kubernetes из двух ВМ. Узел `cp` управляет кластером, на `worker` работают две реплики приложения `iac-web`. Terraform описывает инфраструктуру, Ansible настраивает узлы, а Argo CD синхронизирует приложение с Git.

| Профиль | Control plane | Worker | Всего | Пользователи на обеих ВМ |
|---|---|---|---|---|
| [v1](versions/v1.json) | 2 vCPU, 4 ГиБ | 2 vCPU, 2 ГиБ | 4 vCPU, 6 ГиБ | `admin`, `developer` |
| [v2](versions/v2.json) | 2 vCPU, 4 ГиБ | 4 vCPU, 4 ГиБ | 6 vCPU, 8 ГиБ | `admin`, `developer`, `tester` |

| Узел | Зона доступности | Подсеть | Внутренний IP |
|---|---|---|---|
| cp | `ru-central1-a` | `192.168.77.0/24` | `192.168.77.10` |
| worker | `ru-central1-d` | `192.168.78.0/24` | `192.168.78.20` |

## 1. Создание SSH-ключа

Команды выполнялись из корня проекта. Публичный ключ использовался для подключения к обеим ВМ.

```bash
mkdir -p .local
ssh-keygen -t ed25519 -N '' -f .local/id_ed25519
```

## 2. Настройка Terraform

В `terraform.tfvars` задаются идентификаторы облака и каталога. Для `client_cidr` используется внешний IPv4 с маской `/32`.

```bash
cp -n terraform/terraform.tfvars.example terraform/terraform.tfvars
curl -4 https://api.ipify.org
nano terraform/terraform.tfvars
```

## 3. Создание инфраструктуры v1

[Конфигурация Terraform](terraform/main.tf) описывает обе ВМ. [Сетевые ресурсы](terraform/network.tf) объединяют их в одну сеть с отдельной подсетью в каждой зоне.

```bash
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform init
terraform -chdir=terraform plan
terraform -chdir=terraform apply
terraform -chdir=terraform output machines
```

![Параметры ВМ cp и worker из Terraform](screenshots/Screenshot%20From%202026-12-17%2014-39-37.png)

**Рисунок 1.** `terraform -chdir=terraform output machines` — в профиле v1 обе ВМ получили по 2 vCPU. У `cp` 4096 МиБ памяти, у `worker` 2048 МиБ.

## 4. Настройка Kubernetes и приложения через Ansible

[Плейбук Ansible](ansible/site.yml) использует адреса ВМ из Terraform. Для чтения закрытого репозитория Argo CD получает логин GitHub и токен с правом чтения содержимого репозитория.

```bash
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
export GITOPS_USERNAME=USER
read -rs GITOPS_TOKEN
export GITOPS_TOKEN
ansible-playbook -i .local/hosts.yml ansible/site.yml
```

При [подготовке узлов](ansible/tasks/prepare.yml) Ansible обновляет пакеты, устанавливает Docker и адаптер `cri-dockerd`, создаёт пользователей и настраивает доступ к Docker без `sudo`. Для доступа к Kubernetes каждый пользователь получает свой kubeconfig и [права по роли](ansible/templates/access.yml.j2).

[Приложение на Python](app/server.py) отдаёт [веб-страницу](app/index.html), а по пути `/api` возвращает версию, имя пода и узел. Ansible собирает на `worker` два образа из одного [Dockerfile](app/Dockerfile) с разными значениями `APP_VERSION`.

### 4.1. Проверка кластера от имени admin

```bash
export IP_WORKER=$(terraform -chdir=terraform output -json machines | jq -r '.worker.public_ip')
export IP_CP=$(terraform -chdir=terraform output -json machines | jq -r '.cp.public_ip')

ssh -i .local/id_ed25519 admin@"$IP_CP" 'kubectl get pods && kubectl get nodes && nproc'
```

![Вывод kubectl и nproc для admin на cp](screenshots/Screenshot%20From%202026-12-17%2014-40-57.png)

**Рисунок 2.** `kubectl get pods` и `kubectl get nodes` — пользователь `admin` на `cp` без `sudo` видит два пода `iac-web` в состоянии `Running` и оба узла Kubernetes v1.35.12 в состоянии `Ready`.

### 4.2. Проверка Docker от имени developer

```bash
ssh -i .local/id_ed25519 developer@"$IP_WORKER" 'docker ps'
```

![Работающие контейнеры на узле worker](screenshots/Screenshot%20From%202026-12-17%2014-41-41.png)

**Рисунок 3.** `docker ps` — пользователь `developer` на `worker` без `sudo` получил список контейнеров. Два контейнера приложения выполняют команду `python server.py`.

```bash
ssh -i .local/id_ed25519 developer@"$IP_WORKER" 'docker images'
```

![Локальные Docker-образы приложения v1 и v2](screenshots/Screenshot%20From%202026-12-17%2014-47-19.png)

**Рисунок 4.** `docker images` — на `worker` есть образы `itmo-iac:v1` и `itmo-iac:v2`. Идентификатор образа v2 `d4f4cbde4297` совпадает с идентификатором в обеих строках приложения на рисунке 3.

## 5. Проверка GitOps

[Argo CD](ansible/templates/gitops.yml.j2) отслеживает каталог [k8s/](k8s/) в ветке `master`. [Deployment](k8s/deployment.yaml) задаёт две реплики на `worker`, а [Service](k8s/service.yaml) открывает приложение на порту `30080`.

```bash
ssh -i .local/id_ed25519 admin@"$IP_CP" 'kubectl -n argocd get applications.argoproj.io iac-web'
ssh -i .local/id_ed25519 admin@"$IP_CP" 'kubectl -n argocd describe applications.argoproj.io iac-web'
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```

Для проверки автоматического восстановления (`selfHeal`) число реплик вручную уменьшается до одной. Argo CD должен вернуть две реплики согласно манифесту в Git. Наблюдение завершается по Ctrl+C.

```bash
ssh -i .local/id_ed25519 admin@"$IP_CP" 'kubectl -n itmo scale deployment/iac-web --replicas=1 && kubectl -n itmo get deploy iac-web -w'
```

## 6. Переход на v2 без пересоздания кластера

Версия приложения задаётся тегом образа в Deployment, профиль виртуальных машин — файлом [VERSION](VERSION). В Git эти изменения сохранены отдельными коммитами.

### 6.1. Сохранение v1 и обновление приложения через Git

```bash
git tag v1.0.0
git push origin v1.0.0

sed -i 's|image: itmo-iac:v1$|image: itmo-iac:v2|' k8s/deployment.yaml
git add k8s/deployment.yaml
git commit -m "Обновить iac-web до v2"
git push origin master
```

После обновления проверены образ Deployment, размещение подов и порт Service.

```bash
ssh -i .local/id_ed25519 developer@"$IP_WORKER" 'kubectl -n itmo get deployments -o wide && kubectl -n itmo get pods -o wide && kubectl -n itmo get services'
```

![Deployment iac-web с образом v2, два пода и Service NodePort](screenshots/Screenshot%20From%202026-12-17%2014-47-45.png)

**Рисунок 5.** `kubectl -n itmo get deployments -o wide`, `get pods -o wide` и `get services` — у Deployment `iac-web` готовы обе реплики (`2/2`) с образом `itmo-iac:v2`. Оба пода работают на `worker`. Service публикует порт `80` через NodePort `30080`.

### 6.2. Изменение ресурсов worker и состава пользователей

В [профиле v2](versions/v2.json) для `worker` указаны 4 vCPU и 4 ГиБ памяти. К пользователям обеих машин добавлен `tester` с ролью `view` в пространстве имён `itmo`. Параметры `cp` сохранены.

```bash
echo v2 > VERSION
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform plan
```

Перед применением плана нужно убедиться, что Terraform обновляет `worker` на месте. После перезапуска внешний IP может измениться, поэтому список узлов для Ansible формируется заново.

```bash
terraform -chdir=terraform apply
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
terraform -chdir=terraform output machines
ansible-playbook -i .local/hosts.yml ansible/site.yml --tags accounts
git add VERSION
git commit -m "Увеличить worker и добавить tester"
git push origin master
```

### 6.3. Проверка приложения и сохранение v2

[Плейбук проверки](ansible/verify.yml) сверяет состояние Argo CD с коммитом Git, проверяет ресурсы и доступ пользователей на обеих ВМ по текущему inventory, затем обращается к приложению через NodePort.

```bash
ansible-playbook -i .local/hosts.yml ansible/verify.yml
```

![Ответ API приложения v2 и итог проверки Ansible на обеих машинах](screenshots/Screenshot%20From%202026-12-17%2014-50-40.png)

**Рисунок 6.** `ansible-playbook -i .local/hosts.yml ansible/verify.yml` — запрос с `cp` через NodePort вернул версию `v2` и узел `worker`. Для обеих машин в `PLAY RECAP` указано `failed=0` и `unreachable=0`.

```bash
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
git tag v2.0.0
git push origin v2.0.0
git diff v1.0.0 v2.0.0 -- VERSION k8s/deployment.yaml
```

[Сравнение версий в Git](https://github.com/tdenkov123/ITMO_IaC/compare/v1.0.0...v2.0.0) показывает смену профиля в `VERSION` и тега образа в Deployment.

## 7. Удаление стенда после проверки

Команда `destroy` удаляет обе ВМ, их загрузочные диски и сетевые ресурсы проекта.

```bash
terraform -chdir=terraform destroy
unset YC_TOKEN
unset GITOPS_TOKEN GITOPS_USERNAME
```
