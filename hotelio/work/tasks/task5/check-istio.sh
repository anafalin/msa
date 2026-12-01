#!/bin/bash
set -e
echo "▶️ Проверка установки Istio..."
kubectl get pods -n istio-system
istioctl version 2>/dev/null || echo "(istioctl не в PATH)"

echo
echo "▶️ Проверка инъекции в default namespace..."
kubectl get namespace default -o jsonpath='{.metadata.labels.istio-injection}'
echo

echo
echo "▶️ Проверка sidecar'ов в подах booking-service..."
FAIL=0
for pod in $(kubectl get pods -l app=booking-service -o name); do
  READY_STR=$(kubectl get "$pod" -o jsonpath='{.status.containerStatuses[?(@.ready==true)].name}' 2>/dev/null)
  CONTAINERS=$(kubectl get "$pod" -o jsonpath='{.spec.containers[*].name}')
  HAS_PROXY=$(echo "$CONTAINERS" | grep -c "istio-proxy" || true)
  echo "$pod: containers=[$CONTAINERS]"
  if [ "$HAS_PROXY" -lt 1 ]; then
    echo "  ❌ нет istio-proxy"
    FAIL=1
  else
    echo "  ✅ istio-proxy present"
  fi
done
[ "$FAIL" -eq 0 ] && echo "✅ Sidecar'ы на месте" || echo "❌ Не все поды с sidecar'ом"