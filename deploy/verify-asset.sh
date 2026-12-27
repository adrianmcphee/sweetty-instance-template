#!/usr/bin/env bash
# Check the release manifest, then the independent copy of the bundled pins.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
asset="${1:?missing asset file}"
name="${asset##*/}"
manifest="${2:?missing release manifest}"
[[ -f "${asset}" && ! -L "${asset}" ]] || exit 1
want="$(awk -v f="${name}" '$2 == f || $2 == "./" f {print $1}' "${manifest}")"
[[ "${want}" =~ ^[0-9a-f]{64}$ ]] || { echo "Missing or ambiguous checksum for ${name}" >&2; exit 1; }
pin="$(awk -v f="${name}" '$2 == f {print $1}' "${dir}/pins.sha256")"
if [[ -n "${pin}" && "${want}" != "${pin}" ]]; then
	echo "Release manifest disagrees with the template pin for ${name}" >&2
	exit 1
fi
got="$(sha256sum "${asset}" | awk '{print $1}')"
[[ "${want}" == "${got}" ]] || { echo "Checksum mismatch for ${name}" >&2; exit 1; }
echo "Checksum verified for ${name}"
