#!/usr/bin/env bash
# These helpers only transfer Docker images. The target installation creates
# its own data directories, database, and credentials.

offline_install_enabled() (
  if [[ -z "${LOOPFORGE_OFFLINE:-}" && -r .env ]]; then
    source .env
  fi
  [[ "${LOOPFORGE_OFFLINE:-}" == 1 ]]
)

offline_compose_images() {
  docker_access compose --profile platform config --images | sort -u
}

require_offline_images() {
  local images image
  images="$(offline_compose_images)" || return 1
  while IFS= read -r image; do
    [[ -n "$image" ]] || continue
    docker_access image inspect "$image" >/dev/null 2>&1 ||
      docker_access_fail "Offline image $image is missing. Load the matching release archive and try again."
  done <<< "$images"
}

export_offline_images() (
  local archive="$1" images image temporary
  [[ ! -e "$archive" && ! -L "$archive" ]] || docker_access_fail "Archive already exists: $archive"
  images="$(offline_compose_images)"
  local refs=()
  while IFS= read -r image; do
    [[ -n "$image" ]] || continue
    refs+=("$image")
  done <<< "$images"
  for image in "${refs[@]}"; do
    [[ "$image" != *@* ]] || docker_access_fail "Use a version tag for $image when exporting a portable image archive."
    docker_access image inspect "$image" >/dev/null 2>&1 || docker_access image pull "$image"
  done
  temporary="$(mktemp -- "${archive}.XXXXXX")"
  trap 'rm -f -- "$temporary"' EXIT
  docker_access image save "${refs[@]}" > "$temporary"
  ln -- "$temporary" "$archive"
  printf 'Saved images to %s.\n' "$archive"
)
