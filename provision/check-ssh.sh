#!/bin/bash -p
# Compare the global OpenSSH settings with the root-owned policy saved at
# provisioning. Match the entire set for each keyword, including extra ports
# or users from other drop-ins. Never evaluate the saved file as shell code.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
cd /
[[ $# == 0 ]] || exit 2
if ! sshd -T | awk '
	FILENAME == ARGV[1] {
		if (!NF || $1 ~ /^#/) next
		$1 = tolower($1)
		if ($1 in want) bad = 1
		want[$1] = $0
		next
	}
	$1 in want {
		if (++seen[$1] != 1 || $0 != want[$1]) bad = 1
	}
	END {
		if (!("port" in want) || !("allowusers" in want) || !("permitopen" in want)) bad = 1
		for (key in want) if (!seen[key]) bad = 1
		exit bad
	}
' /etc/sweetty/management-ssh -; then
	echo "Effective management SSH settings differ from provisioning or cannot be read. Check the console." >&2
	exit 1
fi
