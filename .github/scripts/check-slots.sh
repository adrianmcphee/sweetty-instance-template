#!/usr/bin/env bash
# Exercise the published binary inside each real systemd sandbox. This test
# creates a service account and runtime units on a disposable hosted VM only.
set -euo pipefail
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && ! -e /opt/sweetty ]] || exit 1
tag="$(sed -n 's/^ *RELEASE_TAG="\(v[0-9.]*\)"$/\1/p' cloud-init/user-data.yaml)"
[[ "${tag}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
asset="sweetty_${tag#v}_linux_amd64.tar.gz"
base="https://github.com/adrianmcphee/sweetty/releases/download/${tag}"
work="$(mktemp -d)"
# The VM runs the pinned checkout, which may have a different manifest
# from this working tree. Verify both architectures before testing a slot.
pin="$(sed -n 's/^ *PROVISION_SHA="\([a-f0-9]*\)"$/\1/p' cloud-init/user-data.yaml)"
repo="$(sed -n 's/^ *PROVISION_REPO="\([^"]*\)"$/\1/p' cloud-init/user-data.yaml)"
runtime="$(sed -n 's/^ *SLOTDEPLOY_VERSION="\(v[0-9.]*\)"$/\1/p' cloud-init/user-data.yaml)"
[[ "$pin" =~ ^[a-f0-9]{40}$ && "$runtime" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$repo" =~ ^https://github\.com/[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+\.git$ ]]
git init --quiet --bare "$work/provision"
git -C "$work/provision" fetch --quiet --depth 1 "$repo" "$pin"
git -C "$work/provision" show "$pin:deploy/pins.sha256" > "$work/boot.sha256"
digest() {
	awk -v name="$1" '$2 == name || $2 == "./" name { if (NF != 2 || ++n != 1) exit 1; print $1 }
		END { if (n != 1) exit 1 }' "$2"
}
for cpu in amd64 arm64; do
	for file in "sweetty_${tag#v}_linux_${cpu}.tar.gz" "slotdeploy_${runtime#v}_linux_${cpu}"; do
		deploy/verify-asset.sh --check-pin "$file"
		expected="$(digest "$file" deploy/pins.sha256)"
		if ! actual="$(digest "$file" "$work/boot.sha256")" || [[ "$actual" != "$expected" ]]; then
			echo "Missing or inconsistent checksum at $pin for $file" >&2
			exit 1
		fi
	done
done
for file in "${asset}" checksums.txt; do
	curl -fsSL --retry 3 "${base}/${file}" -o "${work}/${file}"
done
awk -v name="${asset}" '$2 == name {found=1} END {exit !found}' deploy/pins.sha256
deploy/verify-asset.sh "${work}/${asset}" "${work}/checksums.txt"
tar -xzf "${work}/${asset}" -C "${work}" --no-same-owner --no-same-permissions ./sweetty
SWEETTY_PROFILE=full TOPOLOGY=haproxy provision/render-surface.sh config > "${work}/config.json"
sudo useradd --system --user-group --shell /usr/sbin/nologin sweetty
sudo install -d -m 0751 -g sweetty /opt/sweetty
sudo install -m 0640 -g sweetty "${work}/config.json" /opt/sweetty/config.json
sudo install -m 0640 -o sweetty -g sweetty /dev/null /opt/sweetty/sweetty.log
sudo install -d -m 0700 -o sweetty -g sweetty /opt/sweetty/{state,recordings}

for slot in blue green; do
	unit="sweetty-${slot}.service"
	sudo install -m 0750 -g sweetty "${work}/sweetty" "/opt/sweetty/sweetty-${slot}"
	# Replace host networking and its dependencies with an isolated loopback.
	# Wait for exec before entering the namespace and fail on the first crash.
	sed -e '/^After=/d; /^Wants=/d; /^Requires=/d; s/^Type=simple$/Type=exec/' \
		-e 's/^Restart=on-failure$/Restart=no\nPrivateNetwork=yes/' \
		"provision/systemd/${unit}" > "${work}/${unit}"
	grep -qxF 'PrivateNetwork=yes' "${work}/${unit}"
	sudo install -m 0644 "${work}/${unit}" "/run/systemd/system/${unit}"
	sudo systemctl daemon-reload
	trap 'sudo journalctl -u "${unit}" --no-pager; sudo systemctl stop "${unit}"' EXIT
	sudo systemctl start "${unit}"
	pid="$(systemctl show -p MainPID --value "${unit}")"
	[[ "${pid}" -gt 1 ]]
	sudo nsenter --target "${pid}" --net curl --noproxy '*' -fsS --retry 12 \
		--retry-connrefused --retry-delay 1 --max-time 5 http://127.0.0.1:8888/dashboard/overview |
		jq -e --arg tag "${tag}" --slurpfile config "${work}/config.json" '
			.version == $tag and (.surface | length) == ($config[0].listeners | length)
			and all(.surface[]; .listening == true)'
	preview="$(sudo nsenter --target "${pid}" --net curl --noproxy '*' -fsS --max-time 5 \
		http://127.0.0.1:8888/dashboard/fanclub/preview)"
	grep -Fq 'The Just-Inn' <<< "$preview"
	grep -Fq 'data:image/jpeg;base64,' <<< "$preview"
	if grep -Fq '?photo=' <<< "$preview"; then
		echo 'Unexpected separate board photo request' >&2
		exit 1
	fi
	sudo nsenter --target "${pid}" --net curl --noproxy '*' -fsS --max-time 5 \
		'http://127.0.0.1:8888/dashboard/fanclub?route=console&stage=returned' |
		jq -e '.console.returned == 0 and (.recent | length) == 0'
	sudo nsenter --target "${pid}" --net curl --noproxy '*' -fsS --max-time 5 \
		http://127.0.0.1:8888/dashboard/fanclub |
		jq -e '[.web, .console] | all(.[]; [.first, .next, .invited, .opened, .posted, .returned] | all(.[]; . == 0))'
	systemctl is-active --quiet "${unit}"
	sudo systemctl stop "${unit}"
	trap - EXIT
done
