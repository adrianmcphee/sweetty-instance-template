#!/usr/bin/env bash
# Exercise a private copy with fake kernel output. The installed helper never
# accepts an environment override, paths, or arguments from the caller.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
sed -e "s|PATH=/usr/sbin:|PATH=${tmp}:/usr/sbin:|" \
	-e "s|/etc/sweetty/active-firewall|${tmp}/expected|" \
	provision/check-guards.sh >"${tmp}/check"
echo 'sample policy' >"${tmp}/expected"
cat >"${tmp}/nft" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "--numeric --stateless --terse list table inet sweetty" ]] || exit 1
if [[ "${FAULT:-}" == changed ]]; then echo "other policy"; else echo "sample policy"; fi
[[ "${FAULT:-}" != nft ]]
STUB
cat >"${tmp}/auditctl" <<'STUB'
#!/usr/bin/env bash
case "$1" in
-s) if [[ "${FAULT:-}" == unlocked ]]; then echo "enabled 1"; else echo "enabled 2"; fi ;;
-l) echo '-a always,exit -F key=sweetty_exec'
	echo '-a always,exit -k sweetty_connect'
	if [[ "${FAULT:-}" == missing ]]; then echo '-w config -k sweetty_tamper_fake'; else echo '-w config -k sweetty_tamper'; fi ;;
*) exit 1;;
esac
STUB
chmod +x "${tmp}"/{check,nft,auditctl}
"${tmp}/check"
for fault in changed nft unlocked missing; do
	if FAULT="${fault}" "${tmp}/check" >/dev/null 2>&1; then
		echo "unexpected verification success for ${fault}" >&2
		exit 1
	fi
done
if "${tmp}/check" unexpected >/dev/null 2>&1; then exit 1; fi
echo 'Live firewall, immutable audit policy and no-argument verification checks passed'
