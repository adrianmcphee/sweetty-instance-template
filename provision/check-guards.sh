#!/bin/bash -p
# Root-owned, read-only verification. Never source a deploy-owned file here.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
cd /
[[ $# == 0 ]] || exit 2
/usr/local/sbin/sweetty-check-ssh
if ! nft --numeric --stateless --terse list table inet sweetty |
	cmp -s /etc/sweetty/active-firewall -; then
	echo "Live nftables policy differs from provisioning or cannot be read. Check the console." >&2
	exit 1
fi
# Check the running audit subsystem, including its immutable setting, even
# after a reboot. An active unit alone cannot prove its rules loaded.
auditctl -s | grep -Eq '^enabled[[:space:]]+2$' ||
	{ echo "Kernel audit policy is not locked" >&2; exit 1; }
rules="$(auditctl -l)"
for key in sweetty_exec sweetty_connect sweetty_tamper; do
	grep -Eq "(^|[[:space:]])(-k |(-F )?key=)${key}([[:space:]]|$)" <<<"${rules}" ||
		{ echo "Missing audit key ${key}" >&2; exit 1; }
done
