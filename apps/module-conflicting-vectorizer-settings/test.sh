#!/bin/bash

set -eou pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../../docker_retry.sh"

function echo_green() {
  green='\033[0;32m'
  nc='\033[0m'
  echo -e "${green}${*}${nc}"
}

function echo_yellow() {
  yellow='\033[0;33m'
  nc='\033[0m'
  echo -e "${yellow}${*}${nc}"
}

function echo_red() {
  red='\033[0;31m'
  nc='\033[0m'
  echo -e "${red}${*}${nc}"
}

function wait_weaviate() {
  local port="${1:-8080}" # Set default port to 8080 if $1 is not provided
  local timeout="${2:-120}" # Set default timeout to 120 seconds if $2 is not provided
  echo "Wait for Weaviate to be ready"
  for ((i=1; i<=timeout; i++)); do
    if curl -sf -o /dev/null localhost:$port/v1/.well-known/ready; then
      echo "Weaviate is ready"
      return 0
    fi

    echo "Weaviate is not ready on $port, trying again in 1s"
    sleep 1
  done
  echo "ERROR: Weaviate is not ready in port ${port} after ${timeout}s"
  exit 1
}

# cluster_is_stable succeeds when all nodes agree on a single RAFT leader and
# every node sees all 3 nodes as HEALTHY. Pre-RAFT versions (no statistics
# endpoint) are only checked with /ready.
function cluster_is_stable() {
  local resp code
  resp=$(curl -s -w '\n%{http_code}' localhost:8080/v1/cluster/statistics) || return 1
  code=${resp##*$'\n'}
  if [[ "$code" == "404" ]]; then
    return 0
  fi
  [[ "$code" == "200" ]] || return 1
  jq -e '.synchronized == true
    and (.statistics | length) == 3
    and all(.statistics[]; .ready == true)
    and ([.statistics[].leaderId] | unique | length) == 1
    and (.statistics[0].leaderId // "") != ""' <<< "${resp%$'\n'*}" >/dev/null || return 1

  local port healthy
  for port in 8080 8081 8082; do
    healthy=$(curl -sf "localhost:$port/v1/nodes" | jq '[.nodes[] | select(.status == "HEALTHY")] | length' 2>/dev/null) || return 1
    [[ "$healthy" == "3" ]] || return 1
  done
}

# wait_cluster_stable waits until cluster_is_stable holds for several checks in
# a row, so tests don't hit the cluster while a RAFT leader is being elected.
function wait_cluster_stable() {
  local timeout=120 required=5 stable=0
  echo "Wait for Weaviate cluster to be stable"
  for ((i=1; i<=timeout; i++)); do
    if cluster_is_stable; then
      stable=$((stable+1))
      if (( stable >= required )); then
        echo "Weaviate cluster is stable"
        return 0
      fi
    else
      stable=0
    fi
    sleep 1
  done
  echo_red "ERROR: Weaviate cluster is not stable after ${timeout}s"
  curl -s localhost:8080/v1/cluster/statistics | jq . || true
  exit 1
}

function wait_weaviate_cluster() {
  wait_weaviate 8080
  wait_weaviate 8081
  wait_weaviate 8082
  wait_cluster_stable
}

function collect_logs() {
  local exit_code=$?
  if [[ $exit_code -ne 0 ]]; then
    mkdir -p logs
    docker compose logs --no-color --timestamps > logs/docker-compose.log 2>&1 || true
    echo_red "Test failed, container logs saved to logs/docker-compose.log"
  fi
}

function verify_weaviate_version() {
  local port="${1:-8080}" # Set default port to 8080 if $1 is not provided
  local is_version="${2}"
  version=$(curl localhost:$port/v1/meta | jq -r ".version")
  if [[ $version == $is_version ]]; then
    echo_green "Weaviate is running version: $version"
    return 0
  fi
  echo_red "Weaviate is running version: $version but should: $is_version"
  exit 1
}

function prepare() {
  go mod vendor
  # start from an empty cluster, data from a previous run breaks older versions
  docker compose down --remove-orphans >/dev/null 2>&1 || true
  rm -rf data logs
}

function run_tests() {
  local weaviate_version="${1}"
  local test_name="${2}"
  local verify_version="${3:-true}"
  export WEAVIATE_TEST_VERSION=$weaviate_version
  export WEAVIATE_TEST_REPO=$("$(dirname "${BASH_SOURCE[0]}")/../weaviate/weaviate_repo.sh" "$weaviate_version")
  echo_yellow "Create collections on Weaviate v$weaviate_version"

  # each step pins its own version, so this is decided per step
  eval "$("$(dirname "${BASH_SOURCE[0]}")/../telemetry-sink/telemetry-config.sh" "$weaviate_version")"

  echo_yellow "Starting v$weaviate_version docker compose"
  docker compose up -d

  wait_weaviate_cluster

  if [[ "$verify_version" == "true" ]]; then
    verify_weaviate_version 8080 $weaviate_version
  fi

  echo_yellow "Run $test_name test"

  go test -v -count 1 -run $test_name .

  docker compose stop
  echo_yellow "Stopped v$weaviate_version docker compose"
}

if [[ "$WEAVIATE_VERSION" == "" ]]; then
  echo_red "Please specify Weaviate version to test by setting WEAVIATE_VERSION env variable"
  exit 1
fi

echo_green "Start Weaviate conflicting vectorizer settings tests"

trap collect_logs EXIT

prepare

run_tests 1.20.0 TestModuleSettings_v1_20
run_tests 1.24.0 TestModuleNamedVectorsSettings_v1_24
run_tests 1.27.0 TestModuleNamedVectorsSettings_v1_27
run_tests 1.32.6 TestModuleNamedVectorsSettings_v1_32
run_tests $WEAVIATE_VERSION TestUpdateCollection false

echo_green "Success"
