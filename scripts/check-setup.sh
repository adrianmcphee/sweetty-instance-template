#!/usr/bin/env bash
# Test the guided path in a clean copy. Never touch a local instance file.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}"/{cloud-init,scripts,provision}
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
grep -Fq 'make verify EXPECTED_TAG=' commands
grep -Fq 'JT Reveals' commands
grep -Fq '4/4 for your IP' commands
grep -Fq 'Request remote control' commands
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
if run >/dev/null 2>&1; then exit 1; fi
cmp "$out" before
mv "$out" fixed.yaml
printf '192.0.2.8\nkey.pub\n' | python3 scripts/setup.py > commands
grep -Eq 'ADMIN_SSH_PORT="[1-9][0-9]{3}"' "$out"
grep -Eq 'SWEETTY_PROFILE="(web|edge|infra|legacy|ftp)"' "$out"
profile="$(sed -n 's/^ *SWEETTY_PROFILE="\([a-z]*\)"$/\1/p' "$out")"
ports="$(SWEETTY_PROFILE="$profile" provision/render-surface.sh ports)"
grep -Fq "${ports// /, }" commands
echo "setup: guided and explicit input, permissions, rejection and overwrite checks passed"
