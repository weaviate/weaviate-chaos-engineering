#!/bin/bash
# Downloads an image unless it exists locally, as one built with `make weaviate-image` does.

set -e

source "$(dirname "${BASH_SOURCE[0]}")/docker_retry.sh"

docker image inspect "$1" &>/dev/null || docker pull --quiet "$1"
