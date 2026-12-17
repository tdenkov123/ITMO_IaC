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

## 

## 1. Создать SSH-ключ для нового стенда

```bash
mkdir -p .local
ssh-keygen -t ed25519 -N '' -f .local/id_ed25519
```

## 2. Настроить Terraform

```bash
cp -n terraform/terraform.tfvars.example terraform/terraform.tfvars
curl -4 https://api.ipify.org
nano terraform/terraform.tfvars


## 4. Создать инфру

```bash
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform init
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

## 3. Подключить Argo CD

```bash
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
```


```bash
export GITOPS_USERNAME=USER
read -rs GITOPS_TOKEN
export GITOPS_TOKEN
```

```bash
ansible-playbook -i .local/hosts.yml ansible/site.yml
```

Для нового кода в `app/` сначала добавь новый тег в `app_tags` в `ansible/group_vars/all.yml` и запусти `ansible-playbook -i .local/hosts.yml ansible/site.yml --tags images`. Затем укажи этот тег в `k8s/deployment.yaml` и отправь коммит. Argo CD образы не собирает.

## 4. Проверка GitOps


```bash
export IP_WORKER=$(terraform -chdir=terraform output -json machines | jq -r '.worker.public_ip')
export IP_CP=$(terraform -chdir=terraform output -json machines | jq -r '.cp.public_ip')

ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n argocd get applications.argoproj.io iac-web'
ssh -i .local/id_ed25519 developer@IP_WORKER 'docker ps && kubectl get nodes && kubectl -n itmo get deploy,svc,pods'
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```


```bash
ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n itmo scale deployment/iac-web --replicas=1 && kubectl -n itmo get deploy iac-web -w'
```


```bash
ssh -i .local/id_ed25519 admin@IP_CP 'kubectl -n argocd describe applications.argoproj.io iac-web'
```

## 5. Перейти на v2 без destroy

### 5.1. Увеличить worker и добавить tester

```bash
git tag v1.0.0
git push origin v1.0.0
echo v2 > VERSION
export YC_TOKEN="$(yc iam create-token)"
export TF_CLI_CONFIG_FILE="$PWD/terraform/yandex.tfrc"
terraform -chdir=terraform plan
```


```bash
terraform -chdir=terraform apply
terraform -chdir=terraform output -raw inventory > .local/hosts.yml
terraform -chdir=terraform output machines
ansible-playbook -i .local/hosts.yml ansible/site.yml --tags accounts
git add VERSION
git commit -m "Увеличить worker и добавить tester"
```

### 5.2. Обновить приложение через Git

```bash
sed -i 's|image: itmo-iac:v1$|image: itmo-iac:v2|' k8s/deployment.yaml
git add k8s/deployment.yaml
git commit -m "Обновить iac-web до v2"
git push origin master
```


```bash
ansible-playbook -i .local/hosts.yml ansible/verify.yml
curl -fsS "$(terraform -chdir=terraform output -raw app_url)/api"
```


```bash
git tag v2.0.0
git push origin v2.0.0
```

### 
## 6. Зачищаемсм

```bash
terraform -chdir=terraform destroy
unset YC_TOKEN
unset GITOPS_TOKEN GITOPS_USERNAME
```
