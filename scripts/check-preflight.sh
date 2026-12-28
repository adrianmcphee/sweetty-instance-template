#!/usr/bin/env bash
# Exercise real key parsing and the same checks bootstrap runs without touching a host.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
ssh-keygen -q -t ed25519 -N '' -f "${tmp}/test"
export INSTANCE_ENV="${tmp}/test.env" DEPLOY_PUBKEY="${tmp}/test.pub"
export SSH_CONNECTION="192.0.2.7 49210 198.51.100.8 22"
sed 's/203.0.113.10/192.0.2.7/g' sweetty.instance.env.example > "${tmp}/valid"

reject() {
	cp "${tmp}/valid" "${INSTANCE_ENV}"
	printf '\n%s\n' "$1" >> "${INSTANCE_ENV}"
	if provision/preflight.sh >/dev/null 2>&1; then
		echo "unexpected preflight pass: $1" >&2
		exit 1
	fi
}
cp "${tmp}/valid" "${INSTANCE_ENV}"
provision/preflight.sh >/dev/null
for envfile in "${tmp}/missing" "${INSTANCE_ENV}"; do
	if OUTPUT="${tmp}/rules" INSTANCE_ENV="${envfile}" provision/render-nftables.sh >/dev/null 2>&1; then
		echo "unexpected firewall render with missing env or unresolved profile" >&2
		exit 1
	fi
done
for bad in 'OPERATOR_IP=""' 'OPERATOR_IP="203.0.113.10"' 'OPERATOR_IP="192.0.2.8"' \
	'OPERATOR_IP="0.0.0.0/0"' 'OPERATOR_IP="192.0.2.7/00"' 'OPERATOR_IP6="::/0"' \
	'OPERATOR_IP="192.0.2.7,192.0.2.8"' 'ADMIN_SSH_PORT="22"' 'ADMIN_SSH_PORT="10022"' \
	'ADMIN_SSH_PORT="8888"' 'ADMIN_SSH_PORT="19000"' 'ADMIN_SSH_PORT="1-65535"' \
	'PORTAL_PORT="80"' 'RELEASE_TAG="main"' 'SLOTDEPLOY_VERSION="latest"' \
	'LOG_TRANSPORT="tlss"' 'LOG_ENDPOINT="logs.example.com:6514"' 'DNS_RESOLVERS="::1"'; do
	reject "${bad}"
done
reject $'SWEETTY_PROFILE="lab"\nRELEASE_TAG="v0.3.31"'
for version in v0.3.32 v0.3.100 v0.4.0 v1.0.0; do
	deploy/verify-asset.sh --check-profile lab "$version"
done
reject 'RELEASE_TAG="v99.99.99"'
reject 'SLOTDEPLOY_VERSION="v99.99.99"'
DEPLOY_PUBKEY="${tmp}/missing" reject ""
DEPLOY_PUBKEY="${tmp}/test" reject ""
cat "${tmp}/test.pub" "${tmp}/test.pub" > "${tmp}/two"
DEPLOY_PUBKEY="${tmp}/two" reject ""
printf 'ssh-ed25519 INVALID\n' > "${tmp}/bad"
DEPLOY_PUBKEY="${tmp}/bad" reject ""
cp "${tmp}/valid" "${INSTANCE_ENV}"
printf '\nOPERATOR_IP="192.0.2.0/24"\nADMIN_SSH_PORT="61022"\n' >> "${INSTANCE_ENV}"
provision/preflight.sh >/dev/null
echo "preflight: valid settings accepted, invalid keys, pins, addresses and port collisions refused"

# Reject tampering even if both the download and its adjacent manifest change.
if command -v sha256sum >/dev/null; then
	mkdir "${tmp}/deploy"
	cp deploy/verify-asset.sh "${tmp}/deploy/"
	printf good > "${tmp}/asset"
	(cd "${tmp}" && sha256sum asset > manifest && cp manifest deploy/pins.sha256)
	verify=("${tmp}/deploy/verify-asset.sh" "${tmp}/asset" "${tmp}/manifest")
	"${verify[@]}"
	: > "${tmp}/deploy/pins.sha256"
	if "${verify[@]}" 2>/dev/null; then exit 1; fi
	"${verify[@]}" --manual-upgrade 2>/dev/null
	cat "${tmp}/manifest" "${tmp}/manifest" > "${tmp}/deploy/pins.sha256"
	if "${verify[@]}" --manual-upgrade 2>/dev/null; then exit 1; fi
	sed 's/$/ extra/' "${tmp}/manifest" > "${tmp}/deploy/pins.sha256"
	if "${verify[@]}" 2>/dev/null; then exit 1; fi
	cp "${tmp}/manifest" "${tmp}/deploy/pins.sha256"
	printf bad > "${tmp}/asset"
	if "${verify[@]}" 2>/dev/null; then exit 1; fi
	(cd "${tmp}" && sha256sum asset > manifest)
	if "${verify[@]}" 2>/dev/null; then exit 1; fi
	echo "archive and release pin checks passed"
fi
