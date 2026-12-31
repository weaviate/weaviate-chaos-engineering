#!/bin/bash
# Prints the Docker repo to pull a Weaviate image tag from:
#
#   weaviate_repo.sh 1.41.0               prints semitechnologies/weaviate
#   weaviate_repo.sh 1.42.0-dev-61bce21   prints $WEAVIATE_REPO
#
# Releases are in semitechnologies/weaviate. Branch and PR images are in
# semitechnologies/weaviate-dev, or in the release repo if they are from before weaviate-dev
# existed, so the repo of the tag under test comes from WEAVIATE_REPO: CI sets it to the repo
# the tag was found in, and a local run of a branch image has to export it. A test that also
# starts older releases calls this for every version it starts.
set -euo pipefail

tag="${1:?usage: weaviate_repo.sh <image tag>}"
release_tag='^(latest|[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta|rc)\.?[0-9]+)?)$'

if [[ "$tag" =~ $release_tag ]]; then
  echo "semitechnologies/weaviate"
else
  echo "${WEAVIATE_REPO:-semitechnologies/weaviate}"
fi
