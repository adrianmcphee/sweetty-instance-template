#!/usr/bin/env bash
# Read a trusted instance env. Do not edit the host or the env during checks.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTANCE_ENV="${INSTANCE_ENV:-${dir}/../sweetty.instance.env}"
[[ -f "${INSTANCE_ENV}" ]] || { echo "missing instance env" >&2; exit 1; }
# shellcheck disable=SC1090
source "${INSTANCE_ENV}"

[[ "${RELEASE_TAG:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "pin RELEASE_TAG to vX.Y.Z" >&2; exit 1; }
[[ "${SLOTDEPLOY_VERSION:-v0.1.0}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "pin SLOTDEPLOY_VERSION to vX.Y.Z" >&2; exit 1; }
"${dir}/../deploy/verify-asset.sh" --check-profile "${SWEETTY_PROFILE:-random}" "${RELEASE_TAG}"
sd_tag="${SLOTDEPLOY_VERSION:-v0.1.0}"
for cpu in amd64 arm64; do
	"${dir}/../deploy/verify-asset.sh" --check-pin "sweetty_${RELEASE_TAG#v}_linux_${cpu}.tar.gz"
	"${dir}/../deploy/verify-asset.sh" --check-pin "slotdeploy_${sd_tag#v}_linux_${cpu}"
done
[[ "${SWEETTY_USER:-sweetty}" == sweetty && "${INSTALL_DIR:-/opt/sweetty}" == /opt/sweetty ]] ||
	{ echo "slot units require sweetty and /opt/sweetty" >&2; exit 1; }
[[ "${DEPLOY_USER:-deploy}" =~ ^[a-z_][a-z0-9_-]*$ && "${DEPLOY_USER:-deploy}" != root && "${DEPLOY_USER:-deploy}" != sweetty ]] ||
	{ echo "invalid DEPLOY_USER" >&2; exit 1; }

DEPLOY_PUBKEY="${DEPLOY_PUBKEY:-/root/deploy.pub}"
# ssh-keygen alone also accepts a private key or a file with extra lines.
if [[ ! -f "${DEPLOY_PUBKEY}" ]] ||
	! awk 'NR!=1 || $1 !~ /^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com)$/ {exit 1}' "${DEPLOY_PUBKEY}" ||
	! ssh-keygen -lf "${DEPLOY_PUBKEY}" >/dev/null 2>&1; then
	echo "DEPLOY_PUBKEY must contain one valid OpenSSH public key" >&2
	exit 1
fi

export OPERATOR_IP OPERATOR_IP6 ADMIN_SSH_PORT PORTAL_PORT DNS_RESOLVERS LOG_ENDPOINT LOG_TRANSPORT
export SWEETTY_PROFILE TOPOLOGY
python3 "${dir}/validate-network.py"
echo "Preflight passed for ${RELEASE_TAG}. Confirm the deploy key fingerprint:"
ssh-keygen -lf "${DEPLOY_PUBKEY}"
