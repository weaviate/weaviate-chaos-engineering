#!/bin/bash
# Source this file to retry the docker commands that only download or build images.
# They run no test code, so a retry cannot hide a flaky test. Any other docker
# command, including the `up` and `run` that start a test, runs exactly once.

function retry_docker() {
  local delay
  for delay in 10 30 60; do
    command docker "$@" && return
    echo "'docker $*' failed, trying again in ${delay}s" >&2
    sleep "$delay"
  done
  command docker "$@" && return
  echo "::error::Not a test failure, an image could not be downloaded or built: docker $*" >&2
  return 1
}

# `|| return` hands a failure to the calling script, whose ERR trap does not see
# a command that fails inside a function.
function docker() {
  case "$1" in
    build | pull)
      retry_docker "$@" || return
      ;;
    compose)
      get_images_for_up "$@" || return
      command docker "$@" || return
      ;;
    *)
      command docker "$@" || return
      ;;
  esac
}

# get_images_for_up downloads and builds the missing images of a `docker compose
# ... up`, which would otherwise do so itself, without a retry. It never runs
# `compose pull`, which downloads an untagged image again even when it is local.
function get_images_for_up() {
  local arg image images up_seen="" config=() list=() build=()
  for arg in "$@"; do
    if [[ $arg == up ]]; then
      up_seen=1
      config+=(config)
      list+=(config --images)
      build+=(build --with-dependencies)
    elif [[ -z $up_seen || $arg != -* ]]; then # after `up`, keep only the service names
      config+=("$arg")
      list+=("$arg")
      build+=("$arg")
    fi
  done
  [[ -n $up_seen ]] || return 0

  # Only a service with an `image:` is downloaded, the others are built.
  images=$(command docker "${config[@]}" | sed -n 's/^    image: //p') || return
  for image in $images; do
    command docker image inspect "$image" &>/dev/null || retry_docker pull --quiet "$image" || return
  done

  images=$(command docker "${list[@]}") || return
  command docker image inspect $images &>/dev/null || retry_docker "${build[@]}"
}
