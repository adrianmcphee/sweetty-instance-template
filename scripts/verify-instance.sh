#!/usr/bin/env bash
# Read-only verification for bootstrap, subsequent deploys and reboot checks.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTANCE_ENV="${INSTANCE_ENV:-${root}/sweetty.instance.env}"
# shellcheck disable=SC1090
source "${INSTANCE_ENV}"
: "${ADMIN_SSH_PORT:?provision must resolve the admin port first}"
: "${SWEETTY_PROFILE:?provision must resolve the profile first}"
[[ "${SWEETTY_PROFILE}" != random ]] || { echo "unresolved profile" >&2; exit 1; }
export SWEETTY_PROFILE TOPOLOGY PORTAL_PORT
active="$(cat "${INSTALL_DIR:-/opt/sweetty}/.active-slot")"
[[ "${active}" == blue || "${active}" == green ]] || { echo "invalid active slot" >&2; exit 1; }
slot="sweetty-${active}.service"
standby=sweetty-blue.service
if [[ "${active}" == blue ]]; then standby=sweetty-green.service; fi
if systemctl is-active --quiet "${standby}" || systemctl is-enabled --quiet "${standby}"; then
	echo "standby must be stopped and disabled at boot: ${standby}" >&2
	exit 1
fi
units=(nftables auditd ssh "${slot}")
boot=(nftables auditd "${slot}")
if [[ "${TOPOLOGY:-haproxy}" == haproxy ]]; then
	units+=(haproxy sweetty-hapwatch.service)
	boot+=(haproxy sweetty-hapwatch.service)
fi
for unit in "${units[@]}"; do
	systemctl is-active --quiet "${unit}" || { echo "inactive: ${unit}" >&2; exit 1; }
done
for unit in "${boot[@]}"; do
	systemctl is-enabled --quiet "${unit}" || { echo "disabled at boot: ${unit}" >&2; exit 1; }
done
sudo -n /usr/local/sbin/sweetty-check-guards ||
	{ echo "Active firewall and audit verification failed" >&2; exit 1; }
bound() {
	ss -H -ltn "sport = :$1" | grep -q . || { echo "missing listener on $1" >&2; exit 1; }
}
private_listener() {
	# Check every matching socket. A successful local request cannot prove
	# that a second socket is not also bound to a public interface.
	ss -H -ltn "sport = :$1" | awk -v expected="127.0.0.1:$1" '
		$4 != expected { bad=1 }
		END { exit (NR == 0 || bad) }
	' || { echo "expected loopback-only listener on $1" >&2; exit 1; }
}
bound "${ADMIN_SSH_PORT}"
private_listener "${PORTAL_PORT:-8888}"
if [[ "${TOPOLOGY:-haproxy}" == haproxy ]]; then
	private_listener 19000
	backends="$("${root}/provision/render-surface.sh" backend-ports)"
	for p in ${backends}; do private_listener "${p}"; done
fi
expected="$("${root}/provision/render-surface.sh" config)"
ports="$("${root}/provision/render-surface.sh" ports)"
for p in ${ports}; do bound "${p}"; done
# HAProxy alone can bind a public port. Check each backend via the process's
# own bind results, matching the expected port, protocol and public mapping.
portal="http://127.0.0.1:${PORTAL_PORT:-8888}/dashboard"
overview="$(curl --noproxy '*' -fsS -m 30 "${portal}/overview")"
jq -e --argjson cfg "${expected}" --arg tag "${EXPECTED_TAG:-}" '
	def ports: map([.port,.public_port,.protocol]) | sort;
	(.surface | ports) == ($cfg.listeners | ports) and
	all(.surface[]; .listening == true) and ($tag == "" or .version == $tag)
' <<<"${overview}" >/dev/null || { echo "unexpected version or listener surface" >&2; exit 1; }
if [[ "${TOPOLOGY:-haproxy}" == haproxy ]]; then
	curl --noproxy '*' -fsS -m 5 "${portal}/console/haproxy/" -o /dev/null
fi
code="$(curl --noproxy '*' -sS -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:80/)"
[[ "${code}" == 200 ]] || { echo "HTTP edge returned ${code}" >&2; exit 1; }
if [[ "${SWEETTY_PROFILE}" == lab ]]; then
	# A generic HTTP listener can pass a bind check. Require the two decoy
	# identities without generating a chat, a search or a JT reveal.
	curl --noproxy '*' -fsS -m 5 http://127.0.0.1:9200/_cluster/health |
		jq -e '.cluster_name == "archive" and .status == "green"' >/dev/null
	curl --noproxy '*' -fsS -m 5 http://127.0.0.1:11434/api/tags |
		jq -e 'any(.models[]; .name == "archive:1999")' >/dev/null
fi
echo "Verified ${slot}, firewall, auditd, SSH, HTTP edge and private listeners"
jq '{version, versions, listeners: [.surface[] | {public_port,protocol,listening}]}' <<<"${overview}"
