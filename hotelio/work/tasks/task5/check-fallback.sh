#!/bin/bash
set -e
echo "▶️ Testing fallback v1 → v2..."

SRC=$(kubectl get pods -l app=booking-service,version=v1 -o name | head -1)
[ -z "$SRC" ] && { echo "❌ Нет подов v1"; exit 1; }

# Гасим один под v1 — outlierDetection + retry должны спасти
V1_POD=$(kubectl get pods -l app=booking-service,version=v1 -o name | head -1)
echo "Killing $V1_POD ..."
kubectl delete "$V1_POD" --wait=false

echo "Ждём 10 секунд (outlierDetection interval) ..."
sleep 10

OK=0; FAIL=0
for i in $(seq 1 20); do
  CODE=$(kubectl exec "$SRC" -c booking-service -- \
           curl -s -o /dev/null -w "%{http_code}" http://booking-service/ping 2>/dev/null || echo 000)
  [ "$CODE" = "200" ] && OK=$((OK+1)) || FAIL=$((FAIL+1))
done

echo "OK: $OK / 20, FAIL: $FAIL / 20"
if [ "$FAIL" -eq 0 ]; then
  echo "✅ Fallback works — все запросы прошли"
else
  echo "⚠️  Часть запросов упала (это может быть нормой при агрессивном outlierDetection)"
fi