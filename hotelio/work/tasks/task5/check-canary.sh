#!/bin/bash
set -e
echo "▶️ Checking canary release (90% v1, 10% v2)..."

# Запросы изнутри mesh'а — через под v1 (у него есть istio-proxy)
SRC=$(kubectl get pods -l app=booking-service,version=v1 -o name | head -1)
if [ -z "$SRC" ]; then
  echo "❌ Нет подов v1"; exit 1
fi
echo "Source pod: $SRC"

V1=0; V2=0; N=100
for i in $(seq 1 $N); do
  R=$(kubectl exec "$SRC" -c booking-service -- \
        curl -s http://booking-service/ping 2>/dev/null || true)
  case "$R" in
    *v1*) V1=$((V1+1));;
    *v2*) V2=$((V2+1));;
  esac
done

echo "v1: $V1 / $N"
echo "v2: $V2 / $N"

# Допускаем ±10% от ожидаемых 90/10
if [ "$V1" -ge 80 ] && [ "$V1" -le 100 ] && [ "$V2" -ge 0 ] && [ "$V2" -le 20 ]; then
  echo "✅ Canary looks correct"
else
  echo "❌ Canary distribution off"
  exit 1
fi