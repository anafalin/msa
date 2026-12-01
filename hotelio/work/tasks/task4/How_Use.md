# Подготовка окружения

**Требуемое ПО:**

- Docker
- Minikube (`minikube start --driver=docker`)
- Helm 3
- Node.js + npm (для `gitlab-ci-local`)
- gitlab-ci-local: `npm install -g gitlab-ci-local`
- git (для стадии `tag`)

### Установка nvm

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc
nvm install --lts
```

### Установка gitlab-ci-local

```bash
npm install -g gitlab-ci-local
```

**Проверка:**

```bash
docker --version && minikube version && helm version && gitlab-ci-local --version
```

## Команды установки (Ubuntu/WSL)

1. Запуск Minikube

```bash
minikube start --driver=docker
minikube status
```

Если нужно больше ресурсов (например, для prod с 3 репликами):

```bash
minikube stop
minikube start --driver=docker --cpus=4 --memory=4096
```

2. Сборка Docker-образа

```bash
docker build -t booking-service:latest ./booking-service
docker images | grep booking-service   # проверить, что образ есть
```

Локальная проверка образа (без Kubernetes):

```bash
docker run --rm -p 8080:8080 booking-service:latest
# в другом терминале:
curl http://localhost:8080/ping      # pong

docker run --rm -p 8080:8080 -e ENABLE_FEATURE_X=true booking-service:latest
curl http://localhost:8080/feature   # Feature X is enabled!
```

3. Загрузка образа в Minikube

**Критично**: в values-staging.yaml / values-prod.yaml стоит imagePullPolicy: Never. Это значит, что kubelet не тянет
образ из
реестра, а ищет его локально внутри minikube. Без этого шага под навсегда застрянет в ErrImageNeverPull.

```bash 
minikube image load booking-service:latest
minikube image ls | grep booking-service   # проверить, что образ виден
```

Альтернатива — собрать образ прямо внутри minikube:

```bash
eval $(minikube docker-env)
docker build -t booking-service:latest ./booking-service
eval $(minikube docker-env -u)
```

4. Установка Helm-чарта

Staging (1 реплика, фича включена):

```bash
helm upgrade --install booking-service ./helm/booking-service \
  -f ./helm/booking-service/values-staging.yaml \
  --wait --timeout 180s
```

Prod (3 реплики, фича выключена):

```bash
helm upgrade --install booking-service ./helm/booking-service \
  -f ./helm/booking-service/values-prod.yaml \
  --wait --timeout 180s
```

Проверить релиз:

```bash
helm list
helm status booking-service
kubectl get pods -l app=booking-service
kubectl get svc booking-service
```

5. Проверки

5.1. Статус деплоя и локальный curl

```bash
./check-status.sh
```

Ожидаемый вывод:

```
▶️ Checking booking-service deployment...
NAME                               READY   STATUS    RESTARTS   AGE
booking-service-698c758589-5fn87   1/1     Running   0          2m

▶️ Checking service...
NAME              TYPE        CLUSTER-IP      PORT(S)   AGE
booking-service   ClusterIP   10.109.228.142  80/TCP    2m

▶️ Helm release:
booking-service  default  3  ...  deployed  booking-service-0.1.0  1.0

▶️ Port-forward to test service locally:
  kubectl port-forward svc/booking-service 8080:80
...
```

5.2. Port-forward и curl снаружи

```bash
# терминал 1 — держим port-forward
kubectl port-forward svc/booking-service 8080:80

# терминал 2 — проверяем
curl http://localhost:8080/ping       # pong
curl http://localhost:8080/feature    # Feature X is enabled! (только staging)
```

Если порт 8080 занят:

```
sudo ss -ltnp | grep 8080             # кто держит
pkill -f "kubectl port-forward"       # освободить
# или использовать другой порт:
kubectl port-forward svc/booking-service 18080:80
curl http://localhost:18080/ping
```

5.3. DNS внутри кластера (Service Discovery)

```bash
./check-dns.sh
```

Ожидаемый вывод:

```
▶️ Running in-cluster DNS test...
response: pong
✅ Success
```

Скрипт запускает под curlimages/curl и обращается к
http://booking-service/ping — проверяет, что DNS-имя сервиса
резолвится и трафик доходит до подов.

6. CI/CD через gitlab-ci-local
   Пайплайн (.gitlab-ci.yml) содержит стадии:

- **build** - `docker build -t booking-service:latest ./booking-service`
- **test**    - `docker run + проверка /ping → pong`
- **deploy** - `minikube image load + helm upgrade --install (staging)`
- **tag** - `создаёт git-тег с timestamp`

Запуск:

```bash
# если репозитория ещё нет — инициализировать (нужно для стадии tag)
git init && git add . && git commit -m "init"

# запуск всех стадий
gitlab-ci-local build test deploy tag

# или по одной
gitlab-ci-local build
gitlab-ci-local test
gitlab-ci-local deploy
gitlab-ci-local tag
```

Если gitlab-ci-local не видит docker/minikube — запускайте его с пробросом сокета и kube-конфига:

```bash
gitlab-ci-local --volume /var/run/docker.sock:/var/run/docker.sock \
  --volume $HOME/.minikube:$HOME/.minikube \
  --volume $HOME/.kube:$HOME/.kube \
  build test deploy tag
```

Либо удалите tags: [local] из .gitlab-ci.yml и запускайте с
--ignore-tags.

7. Feature-flag ENABLE_FEATURE_X
   Поведение сервиса:

| ENABLE_FEATURE_X | /ping | /feature              |
|------------------|-------|-----------------------|
| false (default)  | pong  | 404                   |
| true             | pong  | Feature X is enabled! |

Где задаётся:

- helm/booking-service/values-staging.yaml → enableFeatureX: true
- helm/booking-service/values-prod.yaml → enableFeatureX: false
- В шаблоне deployment.yaml превращается в env ENABLE_FEATURE_X

Проверка после деплоя staging:

```bash
kubectl port-forward svc/booking-service 18080:80 &
curl http://localhost:18080/feature    # Feature X is enabled!
kill %1
```

8. Проверка всего

### Kubernetes: поды, сервис, деплой

```bash
kubectl get pods -l app=booking-service
# NAME                               READY   STATUS    RESTARTS   AGE
# booking-service-xxxxxxxxx-xxxxx    1/1     Running   0          2m

kubectl get svc booking-service
# NAME              TYPE        CLUSTER-IP      PORT(S)   AGE
# booking-service   ClusterIP   10.109.x.x      80/TCP    2m

kubectl get deploy booking-service
# NAME              READY   UP-TO-DATE   AVAILABLE   AGE
# booking-service   1/1     1            1           2m
```

### Helm-релиз

```bash
helm list
# NAME            NAMESPACE  REVISION  STATUS    CHART
# booking-service default    4         deployed  booking-service-0.1.0

helm status booking-service
```

#### Скрипты проверки из проекта

```bash

./check-status.sh
# pod Running, svc ClusterIP, helm deployed

./check-dns.sh
# ▶️ Running in-cluster DNS test...
# response: pong
# ✅ Success
```

#### Локальный доступ через port-forward

```bash

# терминал 1
kubectl port-forward svc/booking-service 18080:80

# терминал 2
curl http://localhost:18080/ping       # pong
curl http://localhost:18080/feature    # Feature X is enabled!  (staging)
```

`/feature` доступен только в staging, потому что в values-staging.yaml стоит enableFeatureX: true. В prod — 404.

#### Проверка feature-flag: переключение staging ↔ prod

```bash
# Переключиться на prod (3 реплики, фича выключена)
helm upgrade --install booking-service ./helm/booking-service \
-f ./helm/booking-service/values-prod.yaml --wait

kubectl get pods -l app=booking-service   # должно быть 3 пода Running

kubectl port-forward svc/booking-service 18080:80 &
curl http://localhost:18080/ping          # pong
curl http://localhost:18080/feature       # 404 (фича выключена)
kill %1

# Вернуться на staging
helm upgrade --install booking-service ./helm/booking-service \
-f ./helm/booking-service/values-staging.yaml --wait
```

#### Git-тег, созданный стадией tag

```bash
git tag -l
# build-20261201-123138
git show build-20261201-123138 --stat
```
____

## Типичные проблемы и решения

| Симптом                                | Причина                                                                                                                                                         | Решение                                                                            |
|----------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------|
| `ErrImageNeverPull`                    | Образ не загружен в minikube при `pullPolicy: Never`. Kubelet не тянет образ из реестра, а обязан найти его локально — не нашёл.                                | `minikube image load booking-service:latest`                                       |
| `helm ... context deadline exceeded`   | `--wait` не дождался Ready за таймаут. Обычно из-за `ErrImageNeverPull` или непроходящей пробы.                                                                 | Устранить причину (см. строку выше), повторить `helm upgrade --install ... --wait` |
| `check-dns.sh` → `pong`, но `❌ Failed` | `kubectl run -i` печатает служебные строки в stdout, из-за чего сравнение `OUT = "pong"` не проходит. Плюс `--rm` возвращает ненулевой код после удаления пода. | Брать вывод через `kubectl logs`, без `-i`/`-t`/`--rm`                             |
| `port 8080: address already in use`    | Висит старый `port-forward` или docker-контейнер, занимающий порт.                                                                                              | `pkill -f "kubectl port-forward"` / `docker rm -f <id>`                            |
| `docker build ... DeadlineExceeded`    | Нет доступа к Docker Hub или исчерпан лимит анонимных pull'ов.                                                                                                  | `docker login`, `docker pull` заранее, `docker context use default`                |
| `helm upgrade requires 2 arguments`    | `\` внутри YAML-элемента списка остаётся литеральным символом и попадает в аргументы Helm.                                                                      | Использовать `\|`-блок (literal scalar) или писать команду одной строкой           |