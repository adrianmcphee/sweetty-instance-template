#!/usr/bin/env bash
# Check the release manifest, then the independent copy of the bundled pins.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Older releases accept the listener but substitute a generic web page.
# Refuse the combination before provisioning or swapping a healthy slot.
if [[ "$1" == --check-profile ]]; then
	if [[ "$2" == lab ]]; then
		[[ "$3" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
		IFS=. read -r major minor patch <<< "${3#v}"
		if ((10#$major == 0 && (10#$minor < 3 || (10#$minor == 3 && 10#$patch < 32)))); then
			echo "The lab profile needs SweeTTY v0.3.32 or newer." >&2
			exit 1
		fi
	fi
	exit 0
fi
# Require a unique local pin before bootstrap can change SSH or firewall
# settings. Repeat the check against the actual manifest before extraction.
pin_for() {
	awk -v f="$1" '$2 == f || $2 == "./" f {if (NF != 2) print "invalid"; else print $1}' "${dir}/pins.sha256"
}
if [[ "$1" == --check-pin ]]; then
	pin="$(pin_for "$2")"
	[[ "${pin}" =~ ^[0-9a-f]{64}$ ]] || { echo "Missing or ambiguous template pin for $2" >&2; exit 1; }
	exit 0
fi
asset="${1:?missing asset file}"
name="${asset##*/}"
manifest="${2:?missing release manifest}"
[[ -f "${asset}" && ! -L "${asset}" ]] || exit 1
want="$(awk -v f="${name}" '$2 == f || $2 == "./" f {if (NF != 2) print "invalid"; else print $1}' "${manifest}")"
[[ "${want}" =~ ^[0-9a-f]{64}$ ]] || { echo "Missing or ambiguous checksum for ${name}" >&2; exit 1; }
pin="$(pin_for "${name}")"
if [[ -z "${pin}" && "${3:-}" == --manual-upgrade ]]; then
	echo "No bundled pin for ${name}. Checking the explicit upgrade against the release manifest only." >&2
elif [[ "${want}" != "${pin}" ]]; then
	echo "Release manifest disagrees with the template pin for ${name}" >&2
	exit 1
fi
got="$(sha256sum "${asset}" | awk '{print $1}')"
[[ "${want}" == "${got}" ]] || { echo "Checksum mismatch for ${name}" >&2; exit 1; }
echo "Checksum verified for ${name}"
