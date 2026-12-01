#!/bin/bash
set -e
echo "▶️ Проверка Feature Flag (X-Feature-Enabled: true)..."

SRC=$(kubectl get pods -l app=booking-service,version=v1 -o name | head -1)
[ -z "$SRC" ] && { echo "❌ Нет подов v1"; exit 1; }

echo
echo "Без заголовка (ожидаемо ~90% v1 / 10% v2):"
for i in 1 2 3 4 5; do
  kubectl exec "$SRC" -c booking-service -- curl -s http://booking-service/ping
  echo
done

echo
echo "С заголовком X-Feature-Enabled: true (ожидаемо всегда v2):"
for i in 1 2 3 4 5; do
  R=$(kubectl exec "$SRC" -c booking-service -- \
        curl -s -H "X-Feature-Enabled: true" http://booking-service/ping)
  echo "$R"
  case "$R" in
    *v2*) ;;
    *) echo "❌ Ожидался v2, получено: $R"; exit 1;;
  esac
done

echo "✅ Feature flag routes to v2"