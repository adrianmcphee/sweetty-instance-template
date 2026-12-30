#!/usr/bin/env bash
# Test the guided path in a clean copy. Never touch a local instance file.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}"/{cloud-init,scripts,provision,deploy}
# Manual provisioning and the wizard must install the same release.
for field in RELEASE_TAG SLOTDEPLOY_VERSION; do
    value="$(grep "^${field}=" sweetty.instance.env.example)"
    grep -Fxq "      ${value}" cloud-init/user-data.yaml
done
release="$(sed -n 's/^RELEASE_TAG="\(v[0-9.]*\)"$/\1/p' sweetty.instance.env.example)"
[[ -n "${release}" ]]
cp deploy/pins.sha256 deploy/verify-asset.sh "${tmp}/deploy/"
cp scripts/setup.py "${tmp}/scripts/"
cp cloud-init/user-data.yaml "${tmp}/cloud-init/"
cp provision/{preflight.sh,validate-network.py,render-surface.sh} "${tmp}/provision/"
cd "${tmp}"
out=cloud-init/user-data.local.yaml
ssh-keygen -q -t ed25519 -N '' -C omitted-comment -f key
run() { python3 scripts/setup.py --operator-ip 192.0.2.7 --key key.pub "$@"; }
reject() {
	if run "$@" >/dev/null 2>&1 || [[ -e "$out" ]]; then
		echo "unexpected setup result for $*" >&2
		exit 1
	fi
}
doctor() { python3 scripts/setup.py --doctor "$@"; }
reject_doctor() {
	if doctor "$@" > review 2>&1 || grep -Fq 'Local checks passed' review; then
		echo "unexpected local verification result" >&2
		exit 1
	fi
}
reject_doctor
access() { python3 scripts/setup.py --access "$@"; }
reject_access() {
	if access "$@" > recovery 2>&1 || grep -Fq 'deploy@HOST' recovery; then
		echo "unexpected recovery output" >&2
		exit 1
	fi
}
# Every setup path must agree with the actual listener list. In particular,
# the random choice must stay fixed when the operator comes back tomorrow.
check_saved_profile() {
	local profile="$1" address="$2" port="$3" ports
	ports="$(SWEETTY_PROFILE="$profile" TOPOLOGY=haproxy provision/render-surface.sh ports)"
	grep -Fxq "      SWEETTY_PROFILE=\"$profile\"" "$out"
	grep -Fxq "   ${ports// /, }" commands
	grep -Fq "Allow management TCP $port only from $address." commands
	cp "$out" snapshot
	doctor --key key.pub --operator-ip "$address" > review
	grep -Fxq "Local checks passed for ${release} · $profile" review
	grep -Fxq "Before boot allow management TCP $port only from $address." review
	grep -Fxq "After reboot verification open decoy TCP ${ports// /, }." review
	access > recovery
	grep -Fxq "Original release ${release} · $profile · management from $address" recovery
	grep -Fxq "ssh -p $port deploy@HOST" recovery
	cmp "$out" snapshot
}
reject_access
cp deploy/pins.sha256 pins
grep -v 'linux_arm64' pins > deploy/pins.sha256
reject
cat pins pins > deploy/pins.sha256
reject
cp pins deploy/pins.sha256
reject --operator-ip '192.0.2.7/0'
reject --operator-ip '203.0.113.10'
reject --operator-ip '192.0.2.7"'
reject --admin-port 22
reject --key key
cp key not-public.pub
reject --key not-public.pub
cat key.pub key.pub > two.pub
reject --key two.pub
run --profile full --admin-port 61022 > commands
grep -Fq 'ssh -i key -p 61022' commands
grep -Fq "make verify EXPECTED_TAG=${release}" commands
grep -Fq "RELEASE_TAG=\"${release}\"" "$out"
grep -Fq 'JT Reveals' commands
grep -Fq 'B-side' commands
grep -Fq 'Top 10' commands
grep -Fq 'make access' commands
grep -Fq '4/4 for your IP' commands
grep -Fq 'Request remote control' commands
grep -Fq 'http://HOST/.env then http://HOST/.env.bak' commands
grep -Fq '21 seconds' commands
grep -Fq 'Flip tape' commands
grep -Fq 'Check the roots > Load next pic > Retry' commands
grep -Fq 'at least 131 seconds' commands
grep -Fq '~* Linds *~ on the yellow note' commands
grep -Fq 'Wait 45 seconds, then click Front Desk' commands
grep -Fq 'u got mail!!' commands
grep -Fq 'Click Came back, then Replay' commands
grep -Fq 'Posted and Came back in Fan club' commands
grep -Fq 'Changed pace in Sources' commands
grep -Fq 'The Just-Inn' commands
grep -Fq 'A fresh browser gets a 404 at /forum/' commands
grep -Fq 'without adding any hits' commands
grep -Fq 'Allow TCP 80 from 192.0.2.7' commands
grep -Fq '21, 22, 23, 80, 443, 2323, 3306, 2375, 5555, 6379, 8080' commands
grep -Fq 'SWEETTY_PROFILE="full"' "$out"
grep -Fq 'OPERATOR_IP="192.0.2.7"' "$out"
grep -Eq 'PROVISION_SHA="[0-9a-f]{40}"' "$out"
grep -Fq "$(cut -d' ' -f1,2 key.pub)" "$out"
if grep -Eq 'omitted-comment|REPLACE_WITH_|PRIVATE KEY' "$out"; then exit 1; fi
python3 -c 'from pathlib import Path; import sys; assert Path(sys.argv[1]).stat().st_mode & 0o777 == 0o600' "$out"
cp "$out" before
check_saved_profile full 192.0.2.7 61022
grep -Fq "Local checks passed for ${release}" review
grep -Fq 'management TCP 61022 only from 192.0.2.7' review
grep -Fq 'decoy TCP 21, 22, 23, 80' review
if grep -Fq "$(cut -d' ' -f2 key.pub)" review; then exit 1; fi
ssh-keygen -q -t ed25519 -N '' -f another
reject_doctor --key another.pub
reject_doctor --operator-ip 192.0.2.8
reject_doctor --admin-port 61022
reject_doctor --access
cmp before "$out"
# Never evaluate a saved cloud-init file or pass unknown fields to preflight.
# shellcheck disable=SC2016
printf '%s\n' '      EXTRA="$(touch ran)"' >> "$out"
reject_doctor
[[ ! -e ran ]]
sed 's/ssh_pwauth: false/ssh_pwauth: true/' before > "$out"
reject_doctor
sed 's/RELEASE_TAG="[^"]*"/RELEASE_TAG="v0.0.0"/' before > "$out"
reject_doctor
access > recovery
grep -Fq 'Original release v0.0.0' recovery
cat before > "$out"
access > recovery
grep -Fq "Original release ${release}" recovery
grep -Fq 'ssh -p 61022 deploy@HOST' recovery
grep -Fq '127.0.0.1:8888:127.0.0.1:8888' recovery
grep -Fq "$(ssh-keygen -lf key.pub | awk '{print $2}')" recovery
if grep -Fq "$(cut -d' ' -f2 key.pub)" recovery; then exit 1; fi
cmp "$out" before
reject_access --admin-port 2222
chmod 0644 "$out"
reject_doctor
reject_access
chmod 0600 "$out"
sed 's/ADMIN_SSH_PORT="61022"/ADMIN_SSH_PORT="22"/' before > "$out"
reject_access
# A literal command substitution in a saved field must stay inert.
# shellcheck disable=SC2016
sed 's/ADMIN_SSH_PORT="61022"/ADMIN_SSH_PORT="$(touch ran)"/' before > "$out"
reject_access
[[ ! -e ran ]]
rm "$out"
ln -s ../before "$out"
reject_doctor
reject_access
rm "$out"
cp before "$out"
if run >/dev/null 2>&1; then exit 1; fi
cmp "$out" before
mv "$out" fixed.yaml
reject --profile lab --admin-port 9200
reject --profile lab --admin-port 21434
for profile in web edge infra legacy ftp lab; do
	run --profile "$profile" --admin-port 61022 > commands
	check_saved_profile "$profile" 192.0.2.7 61022
	if [[ "$profile" == lab ]]; then
		grep -Fxq '   22, 80, 9200, 11434' commands
	fi
	mv "$out" "$profile.yaml"
done
printf '192.0.2.8\nkey.pub\n' | python3 scripts/setup.py > commands
port="$(sed -n 's/^ *ADMIN_SSH_PORT="\([0-9]*\)"$/\1/p' "$out")"
profile="$(sed -n 's/^ *SWEETTY_PROFILE="\([a-z]*\)"$/\1/p' "$out")"
[[ "$port" =~ ^[1-9][0-9]{3}$ && "$profile" =~ ^(web|edge|infra|legacy|ftp)$ ]]
check_saved_profile "$profile" 192.0.2.8 "$port"
echo "setup: all profiles, guided input, recovery, permissions, rejection and overwrite checks passed"
