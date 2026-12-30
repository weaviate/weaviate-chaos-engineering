#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/docker_retry.sh"

# telemetry: local sink from v1.36, off below that (apps/telemetry-sink)
eval "$("$(dirname "${BASH_SOURCE[0]}")/apps/telemetry-sink/telemetry-config.sh" "${WEAVIATE_VERSION:-}")"


function wait_weaviate() {
  echo "Wait for Weaviate to be ready on $1"
  for _ in {1..120}; do
    if curl -sf -o /dev/null localhost:$1/v1/.well-known/ready; then
      echo "Weaviate is ready"
      return 0
    fi

    echo "Weaviate is not ready on $1, trying again in 1s"
    sleep 1
  done
  echo "ERROR: Weaviate is not ready in port ${1} after 120s"
  exit 1
}

function shutdown() {
  echo "Cleaning up resources..."
  popd || true
  docker compose -f apps/debug-reindexing-endpoint/docker-compose.yml down --remove-orphans
  sudo rm -rf apps/weaviate/data* || true
}
trap 'shutdown; exit 1' SIGINT ERR

echo "Starting Weaviate..."
docker compose -f apps/debug-reindexing-endpoint/docker-compose.yml up -d \
  weaviate-node-1 \
  weaviate-node-2 \
  weaviate-node-3

wait_weaviate 8080
wait_weaviate 8081
wait_weaviate 8082

pushd ./apps/debug-reindexing-endpoint
go test -timeout 3600s -v  # 1 hour timeout

echo "Passed!"
shutdown
