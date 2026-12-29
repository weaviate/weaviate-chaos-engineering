#!/bin/bash
# Checks that check-telemetry-config.sh reports a file that starts Weaviate and never mentions
# telemetry, also when that file calls pull_image.sh or gets the image name from a Go helper.

set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/repo/apps/telemetry-sink"
check="$tmp/repo/apps/telemetry-sink/check-telemetry-config.sh"
cp "$(dirname "${BASH_SOURCE[0]}")/check-telemetry-config.sh" "$check"

# This git names the files below as tracked.
printf '#!/bin/bash\nls *.sh *.go\n' > "$tmp/bin/git"
chmod +x "$tmp/bin/git"

image="semitechnologies/weaviate"
echo "./pull_image.sh $image:1.2.3 && docker run $image:1.2.3" > "$tmp/repo/same_line.sh"
printf '%s\n' "# downloaded by pull_image.sh" "image=$image:1.2.3" "docker run \$image" > "$tmp/repo/next_line.sh"
echo "testcontainers.GenericContainer(ctx, request(weaviateImage(version)))" > "$tmp/repo/image_from_helper.go"

got_exit=0
got=$(env -u GITHUB_ACTIONS -u GITHUB_STEP_SUMMARY PATH="$tmp/bin:$PATH" "$check" 2>&1) || got_exit=$?
for file in same_line.sh next_line.sh image_from_helper.go; do
  if [[ $got_exit != 1 || $got != *"$file: may start weaviate but never mentions telemetry"* ]]; then
    echo "FAILED: $file starts Weaviate and was not reported, exit code $got_exit"
    echo "$got"
    exit 1
  fi
done
echo "ok"
