# Задание 5. Настройка управления трафиком с Istio

Полное руководство: от чистого Minikube до проверки canary, fallback и feature-flag.

## 1. Требования

- Docker
- Minikube (`minikube start --driver=docker`)
- Helm 3
- `kubectl`
- `istioctl` (ставится в разделе 4)
- Свободное место на диске: **минимум 4 GB** (Istio + sidecar'ы + образы)

Проверка:

```bash
docker --version
minikube version
helm version
kubectl version --client
df -h / 
```

## 2. Подготовка окружения

3.1. Скопировать task4 → task5

```bash
cd ~/Documents/delforce/yandex/msa/hotelio/work/tasks
cp -r task4 task5
cd task5
```

3.2. Освободить диск (важно!)

```bash
# посмотреть, что занимает место
docker system df
df -h /

# удалить неиспользуемые volumes (кроме minikube!)
docker volume ls
# удалить поимённо то, что не нужно, например:
# docker volume rm <name>

# почистить dangling-образы и кэш сборки
docker image prune -f
docker builder prune -f
```

⚠️ Не запускайте docker volume prune -f при остановленном minikube — он удалит volume minikube вместе с кластером.

3.3. Запустить minikube

```bash
minikube start --driver=docker --cpus=2 --memory=4096

# проверить
minikube status
kubectl config current-context    # должно быть minikube
```

2 CPU / 4 GB достаточно для Istio demo + 3 пода + sidecar'ы. Если диск позволяет — можно 4 CPU / 6 GB.

3.4. Включить автоинъекцию

```bash
kubectl label namespace default istio-injection=enabled --overwrite
kubectl get namespace default --show-labels
# istio-injection=enabled
```

Автоинъекция применяется только к новым подам. Если поды уже есть — kubectl rollout restart deployment -l
app=booking-service.

## 4. Установка Istio

4.1. Скачать istioctl

```bash
cd ~/Documents/delforce/yandex/msa/hotelio/work/tasks/task5
curl -L https://istio.io/downloadIstio | sh -

cd istio-*/
export PATH=$PWD/bin:$PATH
cd ..

# проверить
istioctl version
```
export PATH действует только в текущей сессии терминала. После перезапуска — повторить или добавить в ~/.bashrc:

```bash
echo 'export PATH="$PATH:'"$PWD"'/istio-1.32.0/bin"' >> ~/.bashrc
```

4.2. Установить Istio (demo-профиль)

```bash
istioctl install --set profile=demo -y
```

Ожидаемо:

```text
✔ Istio core installed
✔ Istiod installed
✔ Egress gateways installed
✔ Ingress gateways installed
✔ Installation complete
```

4.3. Проверить установку

```bash
# поды Istio
kubectl get pods -n istio-system
# istiod, istio-ingressgateway, istio-egressgateway — 1/1 Running

# CRD появились
kubectl get crd | grep istio.io
# destinationrules.networking.istio.io
# virtualservices.networking.istio.io
# envoyfilters.networking.istio.io
# gateways.networking.istio.io
# ...

# версия
istioctl version
# client version: 1.32.0
# control plane version: 1.32.0

# precheck
istioctl x precheck
# ✔ No issues found
```

⚠️ istioctl verify-install удалён в Istio 1.30+. Используйте istioctl version + istioctl x precheck + kubectl get pods
-n istio-system.

## 5. Сборка образа

Один образ, версия задаётся через env VERSION (v1/v2) в Helm-values.

```bash
docker build -t booking-service:latest ./booking-service
minikube image load booking-service:latest
minikube image ls | grep booking-service
# docker.io/library/booking-service:latest
```

Локальная проверка образа (опционально):

```bash
docker run --rm -p 8080:8080 -e VERSION=v1 booking-service:latest &
sleep 2
curl http://localhost:8080/ping       # pong from v1
kill %1
```

## 6. Установка двух версий через Helm

```bash
helm upgrade --install booking-service-v1 ./helm/booking-service \
-f ./helm/booking-service/values-v1.yaml --wait

helm upgrade --install booking-service-v2 ./helm/booking-service \
-f ./helm/booking-service/values-v2.yaml --wait
```

Проверка:

```bash
kubectl get pods -l app=booking-service --show-labels
```

Ожидаемо:

```text
NAME                                  READY   STATUS    LABELS
booking-service-v1-xxxxx-xxxxx        2/2     Running   app=booking-service,version=v1
booking-service-v1-xxxxx-yyyyy        2/2     Running   app=booking-service,version=v1
booking-service-v2-xxxxx-xxxxx        2/2     Running   app=booking-service,version=v2
```

Ключевое:

- READY 2/2 — sidecar istio-proxy инжектился;
- version=v1 — 2 пода, version=v2 — 1 под.

```bash
kubectl get svc booking-service
kubectl get endpoints booking-service
# в endpoints — 3 IP (2 пода v1 + 1 под v2)
```

Если поды 1/1 — sidecar не инжектился. Причина: namespace не помечен, или поды созданы до пометки. Фикс:

```bash
kubectl label namespace default istio-injection=enabled --overwrite
kubectl rollout restart deployment -l app=booking-service
```

### 7. Istio-маршрутизация

```bash
kubectl apply -f istio/destination-rule.yaml
kubectl apply -f istio/virtual-service.yaml
kubectl apply -f istio/envoy-filter.yaml
```

Проверка:

```bash
kubectl get destinationrule,virtualservice,envoyfilter
```

Ожидаемо:

```text
destinationrule.networking.istio.io/booking-service
virtualservice.networking.istio.io/booking-service
envoyfilter.networking.istio.io/booking-service-feature-flag
```

```bash
istioctl analyze
# No validation issues found
```

Что настроено:
Ресурс Что делает
DestinationRule subsets v1/v2, Circuit Breaker (outlierDetection), connectionPool
VirtualService правило feature-flag (заголовок → v2), правило canary (90/10), retries
EnvoyFilter фича-флаг на уровне Envoy (формальное требование задания)

## 8. Проверки

```bash
chmod +x check-*.sh
./check-istio.sh
./check-canary.sh
./check-fallback.sh
./check-feature-flag.sh
```

8.1. check-istio.sh — установка и инъекция

```bash
./check-istio.sh
```

Ожидаемо:

```
    в istio-system поды Running;

    istio-injection = enabled;

    каждый под booking-service — 2/2 ready;

    ✅ Sidecar'ы на месте.
```

8.2. check-canary.sh — 90/10

```bash

./check-canary.sh
```

Скрипт делает 100 запросов изнутри mesh'а (через kubectl exec в под v1) и считает распределение.

Ожидаемо:

```text

v1: 88 / 100
v2: 12 / 100
✅ Canary looks correct

Допуск ±10% (80–100 на v1, 0–20 на v2).
```

    Запросы снаружи (port-forward, curl с хоста) не тестируют маршрутизацию — там нет sidecar'а. Только kubectl exec в под с istio-proxy.

8.3. check-fallback.sh — fallback при падении v1

```bash

./check-fallback.sh
```

Скрипт гасит один под v1, ждёт 10 секунд (outlierDetection.interval) и делает 20 запросов.

Ожидаемо:

```text
OK: 20 / 20, FAIL: 0 / 20
✅ Fallback works — все запросы прошли
```

Работает за счёт outlierDetection (больной под выкидывается) + retries (повтор на здоровый под/версию).
8.4. check-feature-flag.sh — заголовок → v2

```bash
./check-feature-flag.sh
```

Ожидаемо:

```
    без заголовка — смесь v1/v2 (~90/10);

    с X-Feature-Enabled: true — всегда v2;

    ✅ Feature flag routes to v2.
```

### 9. Ручная проверка

9.1. Изнутри mesh'а (маршрутизация работает)

```bash
SRC=$(kubectl get pods -l app=booking-service,version=v1 -o name | head -1)
echo "SRC=$SRC"

# Без заголовка — 10 запросов, увидим смесь v1/v2
for i in $(seq 1 10); do
kubectl exec "$SRC" -c booking-service -- curl -s http://booking-service/ping; echo
done

# С заголовком — 5 запросов, все должны быть v2
for i in $(seq 1 5); do
kubectl exec "$SRC" -c booking-service -- \
curl -s -H "X-Feature-Enabled: true" http://booking-service/ping; echo
done
```

9.2. Через port-forward (только для проверки доступности)

```bash
kubectl port-forward svc/booking-service 8080:80
# в другом терминале:
curl http://localhost:8080/ping
curl -H "X-Feature-Enabled: true" http://localhost:8080/ping
```

Через port-forward маршрутизация может не примениться — запрос идёт напрямую в под, минуя sidecar. Для честной
проверки — kubectl exec (раздел 9.1).

### 10. Очистка

```bash
# Helm-релизы
helm uninstall booking-service-v1 booking-service-v2

# Istio-ресурсы
kubectl delete -f istio/ --ignore-not-found

# Снять автоинъекцию
kubectl label namespace default istio-injection-

# Удалить Istio
istioctl uninstall --purge -y
kubectl delete namespace istio-system --ignore-not-found

# Остановить minikube
minikube stop

# Полное удаление (опционально)
# minikube delete
```