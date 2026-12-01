#!/bin/bash
set -e
echo "▶️ Running in-cluster DNS test..."

POD="dns-test-$RANDOM"

# Запускаем под и ждём его завершения
kubectl run "$POD" \
  --image=curlimages/curl:8.5.0 \
  --restart=Never \
  --command -- curl -s http://booking-service/ping >/dev/null 2>&1 || true

# Ждём завершения (до 30 сек)
kubectl wait --for=condition=Ready "pod/$POD" --timeout=10s >/dev/null 2>&1 || true

# Забираем логи (там будет pong)
OUT=$(kubectl logs "$POD" 2>/dev/null || true)
echo "response: $OUT"

# Чистим
kubectl delete pod "$POD" --ignore-not-found >/dev/null 2>&1

if [ "$OUT" = "pong" ]; then
  echo "✅ Success"
else
  echo "❌ Failed"
  exit 1
fi