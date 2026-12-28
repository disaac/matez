#!/usr/bin/env bash
#
# Build a release tarball and SHA256SUMS.txt compatible with mise's github
# backend (`github:disaac/matez`).
#
# Usage:
#   scripts/package-release.sh <tag> [output_dir] [display_version]
#
# Examples:
#   scripts/package-release.sh v0.1.0 dist 0.1.0
#   scripts/package-release.sh nightly dist nightly+abcdef1

if [ -z "${BASH_VERSION:-}" ]; then
  printf 'ERROR: package-release.sh requires Bash 5.0 or newer (not running under Bash)\n' >&2
  exit 1
fi
case "${BASH_VERSION%%.*}" in
  '' | *[!0-9]*)
    printf 'ERROR: package-release.sh requires Bash 5.0 or newer (unrecognized Bash version: %s)\n' \
      "${BASH_VERSION}" >&2
    exit 1
    ;;
esac
if [ "${BASH_VERSION%%.*}" -lt 5 ]; then
  printf 'ERROR: package-release.sh requires Bash 5.0 or newer (found %s)\n' \
    "${BASH_VERSION}" >&2
  exit 1
fi

set -o errexit
set -o nounset
set -o pipefail

usage() {
  cat <<'EOF'
Usage: package-release.sh <tag> [output_dir] [display_version]

Creates:
  <output_dir>/matez-<tag>.tar.gz
  <output_dir>/SHA256SUMS.txt
EOF
}

write_sha256sums() {
  local out_dir="$1" archive_name="$2"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd -- "${out_dir}" && sha256sum "${archive_name}" >SHA256SUMS.txt)
  elif command -v shasum >/dev/null 2>&1; then
    (cd -- "${out_dir}" && shasum -a 256 "${archive_name}" >SHA256SUMS.txt)
  else
    printf 'ERROR: neither sha256sum nor shasum found\n' >&2
    exit 1
  fi
}

stamp_version() {
  local script_file="$1" display_version="$2"
  local line replaced=false tmp_file
  tmp_file="$(mktemp)"
  while IFS= read -r line; do
    if [[ "${replaced}" == false && "${line}" =~ ^readonly\ VERSION=\"[^\"]*\"$ ]]; then
      printf 'readonly VERSION="%s"\n' "${display_version}" >>"${tmp_file}"
      replaced=true
    else
      printf '%s\n' "${line}" >>"${tmp_file}"
    fi
  done <"${script_file}"
  if [[ "${replaced}" != true ]]; then
    rm -f -- "${tmp_file}"
    printf 'ERROR: failed to stamp VERSION in %s\n' "${script_file}" >&2
    exit 1
  fi
  mv -- "${tmp_file}" "${script_file}"
  chmod 755 "${script_file}"
}

main() {
  if (($# < 1 || $# > 3)); then
    usage >&2
    exit 2
  fi
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
  esac

  local tag="$1"
  local out_dir="${2:-dist}"
  local display_version="${3:-${tag#v}}"

  if [[ ! "${tag}" =~ ^[A-Za-z0-9._+-]+$ ]]; then
    printf 'ERROR: invalid release tag: %s\n' "${tag}" >&2
    exit 2
  fi
  if [[ ! "${display_version}" =~ ^[A-Za-z0-9._+-]+$ ]]; then
    printf 'ERROR: invalid display version: %s\n' "${display_version}" >&2
    exit 2
  fi

  local script_dir repo_root stage_root package_dir archive_name archive_path
  script_dir="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  repo_root="$(cd -P -- "${script_dir}/.." && pwd)"

  mkdir -p -- "${out_dir}"
  out_dir="$(cd -P -- "${out_dir}" && pwd)"

  stage_root="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf -- '${stage_root}'" EXIT

  package_dir="${stage_root}/matez-${tag}"
  mkdir -p -- "${package_dir}/bin"

  install -m 755 "${repo_root}/bin/matez" "${package_dir}/bin/matez"
  stamp_version "${package_dir}/bin/matez" "${display_version}"
  install -m 644 "${repo_root}/README.md" "${package_dir}/README.md"
  install -m 644 "${repo_root}/bpkg.json" "${package_dir}/bpkg.json"
  install -m 644 "${repo_root}/package.sh" "${package_dir}/package.sh"

  archive_name="matez-${tag}.tar.gz"
  archive_path="${out_dir}/${archive_name}"
  tar -czf "${archive_path}" -C "${stage_root}" "matez-${tag}"
  write_sha256sums "${out_dir}" "${archive_name}"

  printf '%s\n' "${archive_path}"
}

main "$@"
