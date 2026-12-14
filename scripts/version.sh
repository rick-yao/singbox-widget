#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XCCONFIG="${ROOT_DIR}/Config/Version.xcconfig"

usage() {
  cat <<'EOF'
Usage:
  ./scripts/version.sh show
  ./scripts/version.sh set <version> [build]
  ./scripts/version.sh bump <major|minor|patch|build>
  ./scripts/version.sh tag [--force]

Examples:
  ./scripts/version.sh show
  ./scripts/version.sh set 1.0 1
  ./scripts/version.sh bump patch        # 1.0 -> 1.0.1 (build +1)
  ./scripts/version.sh bump minor        # 1.0 -> 1.1   (build +1)
  ./scripts/version.sh bump major        # 1.0 -> 2.0   (build +1)
  ./scripts/version.sh bump build        # keep version, build +1
  ./scripts/version.sh tag               # create annotated git tag v<version>
EOF
}

if [[ ! -f "$XCCONFIG" ]]; then
  echo "error: missing ${XCCONFIG}" >&2
  exit 1
fi

read_field() {
  local key="$1"
  awk -F'=' -v k="$key" '
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      val = $2
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      print val
      exit
    }
  ' "$XCCONFIG"
}

write_xcconfig() {
  local version="$1"
  local build="$2"
  cat > "$XCCONFIG" <<EOF
// Single source of truth for SingBox Widget versioning.
// Manage with: ./scripts/version.sh show | set | bump | tag

MARKETING_VERSION = ${version}
CURRENT_PROJECT_VERSION = ${build}
EOF
}

validate_version() {
  local v="$1"
  if [[ ! "$v" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$ ]]; then
    echo "error: invalid version '${v}' (expected e.g. 1.0, 1.0.1, 1.1-beta.1)" >&2
    exit 1
  fi
}

validate_build() {
  local b="$1"
  if [[ ! "$b" =~ ^[1-9][0-9]*$ ]]; then
    echo "error: invalid build number '${b}' (expected positive integer)" >&2
    exit 1
  fi
}

cmd="${1:-show}"
current_version="$(read_field MARKETING_VERSION)"
current_build="$(read_field CURRENT_PROJECT_VERSION)"

case "$cmd" in
  show)
    latest_tag="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || echo "none")"
    echo "Version:    ${current_version}"
    echo "Build:      ${current_build}"
    echo "Display:    v${current_version} (${current_build})"
    echo "Latest Tag: ${latest_tag}"
    ;;

  set)
    if [[ $# -lt 2 || $# -gt 3 ]]; then
      usage >&2
      exit 1
    fi
    new_version="${2#v}"
    validate_version "$new_version"
    if [[ $# -eq 3 ]]; then
      new_build="$3"
    else
      new_build="$((current_build + 1))"
    fi
    validate_build "$new_build"
    write_xcconfig "$new_version" "$new_build"
    echo "Updated ${XCCONFIG}: v${current_version} (${current_build}) -> v${new_version} (${new_build})"
    ;;

  bump)
    if [[ $# -ne 2 ]]; then
      usage >&2
      exit 1
    fi
    part="$2"
    core="${current_version%%-*}"
    IFS='.' read -r major minor patch <<< "$core"
    major="${major:-0}"
    minor="${minor:-0}"
    patch="${patch:-0}"
    new_build="$((current_build + 1))"

    case "$part" in
      major)
        new_version="$((major + 1)).0"
        ;;
      minor)
        new_version="${major}.$((minor + 1))"
        ;;
      patch)
        new_version="${major}.${minor}.$((patch + 1))"
        ;;
      build)
        new_version="${current_version}"
        ;;
      *)
        echo "error: unknown bump target '${part}' (expected major|minor|patch|build)" >&2
        exit 1
        ;;
    esac

    write_xcconfig "$new_version" "$new_build"
    echo "Bumped ${part}: v${current_version} (${current_build}) -> v${new_version} (${new_build})"
    ;;

  tag)
    force=0
    if [[ "${2:-}" == "--force" ]]; then
      force=1
    elif [[ $# -gt 1 ]]; then
      usage >&2
      exit 1
    fi

    tag_name="v${current_version}"
    if [[ "$force" -eq 0 ]]; then
      if [[ -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
        echo "error: working tree has uncommitted changes; commit first or pass --force" >&2
        exit 1
      fi
    fi

    if git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/${tag_name}" >/dev/null; then
      echo "error: git tag '${tag_name}' already exists" >&2
      exit 1
    fi

    git -C "$ROOT_DIR" tag -a "$tag_name" -m "Release ${tag_name} (build ${current_build})"
    echo "Created annotated tag ${tag_name} (build ${current_build})"
    ;;

  -h|--help|help)
    usage
    ;;

  *)
    echo "error: unknown command '${cmd}'" >&2
    usage >&2
    exit 1
    ;;
esac
