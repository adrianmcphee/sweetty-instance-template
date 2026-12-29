#!/usr/bin/env bash
# Exercise the read-only post-boot checks against synthetic system state.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
export INSTANCE_ENV="${tmp}/test.env" EXPECTED_TAG=v1.2.3
printf 'INSTALL_DIR="%s"\nADMIN_SSH_PORT=61022\nSWEETTY_PROFILE=web\nPORTAL_PORT=8888\nTOPOLOGY=haproxy\n' "${tmp}" >"${INSTANCE_ENV}"
echo green > "${tmp}/.active-slot"
SWEETTY_PROFILE=web TOPOLOGY=haproxy provision/render-surface.sh config |
	jq '{surface:[.listeners[] + {listening:true}], version:"v1.2.3"}' >"${tmp}/overview"
cat >"${tmp}/systemctl" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == is-enabled && "$2" != --quiet ]]; then
	case "$2" in
	sweetty-hapwatch.service) [[ "${FAULT:-}" != watcher ]] || exit 1 ;;
	ssh.service) [[ "${FAULT:-}" == service-only ]] || exit 1 ;;
	ssh.socket)
		[[ "${FAULT:-}" != no-ssh-boot && "${FAULT:-}" != service-only ]] || exit 1
		if [[ "${FAULT:-}" == runtime ]]; then echo enabled-runtime; exit 0; fi ;;
	esac
	echo enabled
	exit 0
fi
case "$3" in
sweetty-blue.service) [[ "${FAULT:-}" == standby && "$1" == is-enabled ]];;
auditd) [[ "${FAULT:-}" != audit ]];;
*) exit 0;;
esac
STUB
cat >"${tmp}/sudo" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "-n /usr/local/sbin/sweetty-check-guards" && "${FAULT:-}" != guards ]]
STUB
chmod +x "${tmp}/sudo"
cat >"${tmp}/ss" <<'STUB'
#!/usr/bin/env bash
port="${3##*:}"
case "$port" in
61022|22|80|443|8080|9200|11434)
	addr="0.0.0.0"
	if [[ "${FAULT:-}" == wildcard ]]; then addr="*"; fi
	if [[ "${FAULT:-}" == "local-$port" ]]; then addr="127.0.0.1"; fi
	if [[ "${FAULT:-}" == "v6-local-$port" ]]; then addr="[::1]"; fi
	;;
*) addr="127.0.0.1" ;;
esac
echo "LISTEN 0 128 $addr:$port 0.0.0.0:*"
if [[ "${FAULT:-}" == "$port" ]]; then echo "LISTEN 0 128 [::]:$port [::]:*"; fi
STUB
cat >"${tmp}/curl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
*/dashboard/overview*) cat "${INSTANCE_ENV%/*}/overview";;
*console/haproxy*) exit 0;;
*:9200/_cluster/health*) [[ "${FAULT:-}" != index ]] && echo '{"cluster_name":"archive","status":"green"}';;
*:11434/api/tags*) [[ "${FAULT:-}" != model ]] && echo '{"models":[{"name":"archive:1999"}]}';;
*) echo 200;;
esac
STUB
chmod +x "${tmp}/systemctl" "${tmp}/ss" "${tmp}/curl"
export PATH="${tmp}:${PATH}"
scripts/verify-instance.sh >/dev/null
FAULT=service-only scripts/verify-instance.sh >/dev/null
FAULT=wildcard scripts/verify-instance.sh >/dev/null
for fault in standby watcher audit guards 8888 19000 10022 10080 local-61022 local-22 v6-local-80 no-ssh-boot runtime; do
	if FAULT="${fault}" scripts/verify-instance.sh >/dev/null 2>&1; then
		echo "unexpected success with fault ${fault}" >&2
		exit 1
	fi
done
if EXPECTED_TAG=v0.0.0 scripts/verify-instance.sh >/dev/null 2>&1; then
	echo "unexpected success with wrong version" >&2
	exit 1
fi
echo 'SWEETTY_PROFILE=lab' >> "${INSTANCE_ENV}"
SWEETTY_PROFILE=lab TOPOLOGY=haproxy provision/render-surface.sh config |
	jq '{surface:[.listeners[] + {listening:true}], version:"v1.2.3"}' >"${tmp}/overview"
scripts/verify-instance.sh >/dev/null
for fault in index model 19200 21434; do
	if FAULT="${fault}" scripts/verify-instance.sh >/dev/null 2>&1; then
		echo "unexpected lab success with fault ${fault}" >&2
		exit 1
	fi
done
echo "verification: checked public and private sockets, SSH boot paths, unit persistence and release"
