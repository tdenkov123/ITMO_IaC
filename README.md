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

## 2. SSH

```bash
mkdir -p .local
ssh-keygen -t ed25519 -N '' -f .local/id_ed25519
```

## 3. Настройка Terraform

```bash
cp -n terraform/terraform.tfvars.example terraform/terraform.tfvars
nano terraform/terraform.tfvars
```

client_cidr: ```curl -4 https://api.ipify.org```

По умолчанию `zone` для cp — `ru-central1-a`, а `worker_zone` для worker — `ru-central1-d`. Если в `terraform.tfvars` указана только `zone = "ru-central1-a"`, менять файл не требуется.

## 4. Создание инфраструктуры

```bash
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"

terraform -chdir=terraform init
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

## 5. Установка Kubernetes и приложения

```bash
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
ansible-playbook -i .local/hosts.yml ansible/site.yml
```

## 6. Проверка

```bash
terraform -chdir=terraform output machines
terraform -chdir=terraform output app_url
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```

Заменить `IP_WORKER` на `public_ip` узла `worker` из вывода первой команды.

```bash
ssh -i .local/id_ed25519 developer@IP_WORKER
```

На worker выполнить без sudo

```bash
docker ps
kubectl get nodes
kubectl get pods -n itmo
kubectl get deployment -n itmo
kubectl get svc -n itmo
exit
```

Ожидаются два узла в состоянии `Ready` и Deployment с готовностью `2/2`. Для просмотра Pod во всех пространствах имён использовать учётную запись admin с рабочего компьютера.

```bash
ssh -i .local/id_ed25519 admin@IP_WORKER kubectl get pods -A
```

## 7. Переход на v2

Сохранить скриншоты и первую версию в Git с тегом `v1.0.0`. **Следующая команда удалит обе ВМ и их диски.** После успешного удаления она переключит проект на v2.

```bash
terraform -chdir=terraform destroy && echo v2 > VERSION
```

Повтори шаги 4–6 с новым IP worker. Проверь, что у worker теперь 4 vCPU и 4 ГиБ памяти, на обеих ВМ появился `tester`, а приложение возвращает `v2`. Сохрани версию в Git с тегом `v2.0.0`.

## 8. Удаление ресурсов после защиты

Если открыл новый терминал или токен истёк, перед удалением повтори команды `export` из шага 4.

```bash
terraform -chdir=terraform destroy
unset YC_TOKEN
```

Сохрани `.local/` и `terraform/terraform.tfstate` до удаления стенда. Не добавляй их в Git.
