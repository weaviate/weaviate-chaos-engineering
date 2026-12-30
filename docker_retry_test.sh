#!/bin/bash
# Checks that docker_retry.sh repeats downloads and builds, and never a command that starts a test.

set -eu

cd "$(dirname "${BASH_SOURCE[0]}")"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export CALLS="$tmp/calls"
export PATH="$tmp:$PATH"

# This docker logs its arguments. It exits 7 the first $FAILURES times they contain $FAILING.
# `image inspect` finds no image the first $MISSING times.
cat > "$tmp/docker" <<'FAKE'
#!/bin/bash
echo "$*" >> "$CALLS"
[[ "$*" != "image inspect"* || $(grep -c "^image inspect" "$CALLS") -gt ${MISSING:-0} ]] || exit 1
[[ "$*" != *" config a" ]] || echo "    image: img"
[[ "$*" != *"config --images"* ]] || printf 'img\nbuilt\n'
[[ "$*" != *"$FAILING"* || $(grep -cF -- "$FAILING" "$CALLS") -gt $FAILURES ]] || exit 7
FAKE
chmod +x "$tmp/docker"

function sleep() { :; }
export -f sleep

failed=0

# check <name> <failing command> <failures> <wanted exit code> <wanted docker calls> <script>
function check() {
  local name="$1" want_exit="$4" want_calls="$5" script="$6" got_exit=0 got_calls
  : > "$CALLS"
  FAILING="$2" FAILURES="$3" bash -c "$script" &> "$tmp/output" || got_exit=$?
  got_calls=$(paste -sd ';' "$CALLS")
  if [[ $got_exit == "$want_exit" && $got_calls == "$want_calls" ]]; then
    echo "ok: $name"
    return
  fi
  failed=1
  echo "FAILED: $name"
  echo "  exit code: want $want_exit, got $got_exit"
  echo "  calls:     want $want_calls"
  echo "             got  $got_calls"
  cat "$tmp/output"
}

# A failure has to reach the ERR trap of the calling script, which exits 3 here.
retry="set -e; trap 'exit 3' ERR; source docker_retry.sh;"
up_a="$retry docker compose -f f.yml up -d a"
config_a="compose -f f.yml config a;image inspect img"
list_a="compose -f f.yml config --images a;image inspect img built"
pull_a="pull --quiet img"
build_a="compose -f f.yml build --with-dependencies a"

check "a pull is repeated, after a wait, until the last attempt works" \
  "pull" 3 0 "pull x;sleep 10;pull x;sleep 30;pull x;sleep 60;pull x" \
  "$retry function sleep() { echo \"sleep \$1\" >> \"\$CALLS\"; }; docker pull x"
check "a pull that keeps failing fails the script" \
  "pull" 99 3 "pull x;pull x;pull x;pull x" "$retry docker pull x; docker run x"
check "a build is repeated" \
  "build" 1 0 "build -t x .;build -t x ." "$retry ( docker build -t x . )"
check "up downloads nothing when its images are there" \
  "none" 0 0 "$config_a;$list_a;compose -f f.yml up -d a" "$up_a"
check "up starts once, after its images are downloaded" \
  "pull" 1 0 "$config_a;$pull_a;$pull_a;$list_a;compose -f f.yml up -d a" "export MISSING=1; $up_a"
check "up starts once, after its images are built" \
  " build " 1 0 "$config_a;$pull_a;$list_a;$build_a;$build_a;compose -f f.yml up -d a" "export MISSING=2; $up_a"
check "up never starts without its images" \
  "pull" 99 3 "$config_a;$pull_a;$pull_a;$pull_a;$pull_a" "export MISSING=1; $up_a"
check "a failing up is not repeated" \
  "up" 1 3 "$config_a;$list_a;compose -f f.yml up -d a" "$up_a"
check "a failing run is not repeated" \
  "run" 1 3 "run x" "$retry docker run x"
check "another compose command pulls nothing" \
  "logs" 1 3 "compose -f f.yml logs a" "$retry docker compose -f f.yml logs a"
check "pull_image.sh keeps a local image" \
  "none" 0 0 "image inspect x" "./pull_image.sh x"
check "pull_image.sh downloads a missing image" \
  "pull" 1 0 "image inspect x;pull --quiet x;pull --quiet x" "export MISSING=1; ./pull_image.sh x"

exit $failed
