IMAGE ?= booking-service:latest
CHART ?= ./helm/booking-service

build:
    docker build -t $(IMAGE) ./booking-service
load:
    minikube image load $(IMAGE)
deploy-staging:
    helm upgrade --install booking-service $(CHART) -f $(CHART)/values-staging.yaml --wait
deploy-prod:
    helm upgrade --install booking-service $(CHART) -f $(CHART)/values-prod.yaml --wait
check:
    ./check-status.sh && ./check-dns.sh
ci:
    gitlab-ci-local build test deploy tag
clean:
    helm uninstall booking-service || true