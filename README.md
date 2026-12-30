# sweetty-instance-template

Run [SweeTTY](https://github.com/adrianmcphee/sweetty) on a fresh isolated Ubuntu VM.
The honeypot runs as an unprivileged user behind HAProxy. A separate SSH key
opens the management tunnel to the private dashboard.

## Quick start

On your own computer, use Git, Make, Python 3, Bash and OpenSSH.

```sh
git clone https://github.com/adrianmcphee/sweetty-instance-template.git
cd sweetty-instance-template
make setup
```

1. Enter **the public IPv4 you connect from** and the path to one SSH **public**
   key such as `~/.ssh/id_ed25519.pub`. Check the printed fingerprint. Keep the
   matching private key on your computer. The wizard picks a profile once and prints its exact decoy ports and
   the separate management port before you create the VM.
2. Create a fresh isolated **Ubuntu 24.04 LTS** server with a provider console.
   Paste the entire generated `cloud-init/user-data.local.yaml` in the provider's
   user-data field. The file is private, ignored by Git and never overwritten.
   Set the provider firewall before boot. Allow only the printed management
   port from your IPv4. Keep every decoy port closed, including TCP 22, until
   you verify the reboot. Keep the dashboard private.
3. Wait for `bootstrap: complete` on the console. Check the SSH host key there,
   substitute the VM address for `HOST` in the printed commands, and run the
   verification command. Reboot once and repeat it. Start the printed tunnel and
   open [the dashboard](http://127.0.0.1:8888).

**First boot taking a while?** Ubuntu can spend several minutes downloading
updates or rebuilding the boot image. Leave the VM running and keep the
provider firewall closed to decoy traffic. Follow the provider console or
read `/var/log/cloud-init-output.log` from that console.

| Last message | What to expect |
| --- | --- |
| `bootstrap: preflight and provision` or `=== Packages ===` | Ubuntu updates, service setup and firewall configuration. Package output can pause during `update-initramfs`. |
| `bootstrap: deploy` | The deploy account verifies the pinned archive and starts the first slot. |
| `bootstrap: verify` | Wait for the listener, service and management checks to finish. |
| `bootstrap: complete` | Check the host key, verify over management SSH, reboot and verify again. |

If cloud-init finishes without `bootstrap: complete`, keep the decoys closed.
Check the first failed step in the log before continuing.

**Before uploading saved user-data**, run `make doctor` in the same checkout.
It compares the entire file with a fresh render, validates both architecture
pins and prints the provider ports in opening order. To check for a changed
management address or key, use
`python3 scripts/setup.py --doctor --operator-ip YOUR_IP --key ~/.ssh/id_ed25519.pub`.
This runs offline, never rewrites the file and cannot check your actual
network or cloud firewall. After a template change, keep the old checkout for
access recovery and use a fresh checkout for a new VM.

**Lost the terminal output?** Run `make access` in the same checkout. It
reads the private file and prints the original profile, version, management
address, deploy key fingerprint and SSH commands. Replace `HOST` and use the
matching identity. This runs offline. It cannot detect later host changes.
The wizard checks local amd64 and arm64 checksum pins for both SweeTTY and
slotdeploy before it writes a file.

**Justin’s TRL soundcheck.** Open **JT Reveals** inside the tunnel. Preview
the four fan club cards using the arrow keys or **Next**. Select **B-side**
to see the alternate editions, including the 56K download. Previews add no hits.

**Check in at The Just-Inn.** Choose **Fan club** and **Preview 1999 board**
to read Lindsey’s guestbook, browse the poster trades or try the J-14 game.
This private preview skips the wait and leaves the activity counters alone.

For a live test after reboot verification, allow only your own IP to reach
decoy TCP 80. The test creates real events. In a fresh browser session open
`http://HOST/.env`, then open the listed `http://HOST/.env.bak` in the same
tab. Keep cookies enabled and spend 21 seconds on each card before clicking.

| Tape | Follow these links in order |
| --- | --- |
| Side A | View highlights → Download uncompressed → Request remote control → Flip tape |
| Side B | Check the roots → Load next pic → Retry |

On the eighth card, click **~* Linds *~** on the yellow note above **Rewind**.
If you rushed the tape, use **Rewind** and take another lap. Sign the guestbook
with a made-up name and mention the last 10 mins of the tape. Wait 45 seconds,
then click **Front Desk**. Under **u got mail!!**, follow the link to read the
reply. Each link takes you to one unread answer. Keep personal details out of
the log.

In **Fan club**, compare web and terminal visits from the first two reveals
through invitations, first opens, first posts and returns to an answered
thread. Leaving a tab open or seeing a mail notice adds no return. Click
**Came back** for the latest visits to answered threads. Open a source or
replay a visit. Each stage counts once per private reader or backup shell.
The list keeps up to 48 entries per stage and route. Partial logs can omit
stages. In **Sources**, select
**Board activity** or **Changed pace** and open an address to compare visits.
Active time estimates gaps between actions. Activity, even a change in pace,
cannot identify who is typing.

In **JT Reveals**, choose **By source** and look for **4/4** for your IP.
This tracks the four backup steps
across both sides. Choose **Replay** on a hit to watch it or **Transcript**
to read the request. In **Live feed**, select **JT** and **Follow** on your row.

**Catch up the next morning.** Open **Justin’s Top 10** and select **Yesterday**
for the previous UTC day. Each IP gets one pick per chart. Choose **JT reveals**,
**Commands** or **Payloads** to rerank. **Play highlight** jumps to the action.
Choose **Next pick** to move on, or click an IP for its history.

When ready, open only the printed decoy ports to public traffic. Keep management
restricted to your IPv4. Terraform users can run the optional soundcheck
after the [second firewall apply](terraform/README.md#use) opens the decoys.

If verification fails, keep the console open and inspect
`/var/log/cloud-init-output.log` and `/root/sweetty-access.txt`. A login on port
22 after setup reaches the decoy. Use the printed management port. Do not
open it to the world to troubleshoot.

For repeatable inputs, use `python3 scripts/setup.py --help`. To manage a
second VM, move the first user-data file somewhere private or use a separate
checkout. To provision a host you already control, see [Path B](#path-b-over-ssh-for-a-host-you-already-have-root-on).
Use [the deploy guide](deploy/README.md) for subsequent updates and rollback.

## Architecture at a glance

The honeypot ports face the world behind an HAProxy edge; the management plane has
no public footprint. The operator reaches the console only by tunnelling the real
SSH (on a randomized, operator-only port), and nftables limits host egress to infrastructure,
release downloads and optional log shipping. [`ARCHITECTURE.md`](./ARCHITECTURE.md) breaks down each piece.

```mermaid
flowchart TB
    ATK([Scanners and attackers]) -->|honeypot ports| EDGE
    OP([Operator<br/>OPERATOR_IP only]) -->|SSH key| SSHD

    subgraph HOST["Hardened Ubuntu host (assume it will be lost)"]
        direction TB
        EDGE["HAProxy edge<br/>profile-selected public ports<br/>per-source flood limits + PROXY protocol"]
        SW["sweetty, blue/green slots<br/>unprivileged, loopback backends<br/>personas, VFS, brute-force, WordPress trap"]
        SSHD["Admin SSH<br/>randomized port, operator-only"]
        PORTAL["Management console<br/>127.0.0.1:8888"]
        FW{{"nftables: egress denied by default,<br/>admin SSH open only to OPERATOR_IP"}}
        LOG[("sweetty.log<br/>append-only")]

        EDGE -->|"send-proxy (real source IP)"| SW
        SW --> PORTAL
        SW --> LOG
        SSHD -.->|"ssh -L tunnel"| PORTAL
        PORTAL -->|stats console| EDGE
    end

    LOG -->|rsyslog over TLS| COLL[("Off-host collector")]
```

## Set up a box from scratch

Clone this repo and work from it directly. Your operator address, admin port, and
keys go in a gitignored `sweetty.instance.env` and are never committed, so a plain
clone is all you need; there is nothing box-specific to fork. Fork it only if you
plan to version-control your own changes to the provisioning itself (custom firewall
rules, extra personas, a different log collector). Automating this with an agent?
The exact, deterministic procedure is in [`AGENTS.md`](./AGENTS.md); the human
walkthrough is below.

### Before you start, you need three things

- A **fresh Ubuntu host** (24.04 or 26.04 LTS, **x86_64 or arm64**) on its own segment,
  that exists only to be attacked. Nothing real should live near it.
- The **public IP you connect from** (your laptop's egress address, e.g. what
  `curl ifconfig.me` shows). This becomes `OPERATOR_IP`, the only address allowed
  to reach management. It is the address you connect **from**, never the server's
  own IP. A wrong value locks you out and the box has to be rebuilt.
- A **deploy SSH key**. The simplest choice is your everyday key: install its
  public key as the deploy key and `ssh -p PORT deploy@HOST` then works with
  nothing extra. Whatever it is named (`id_ed25519.pub`, `id_rsa.pub`,
  `id_ecdsa.pub`, ...), `ls ~/.ssh/*.pub` shows your public keys; pick the one
  whose private key you actually use. If you use a separate, dedicated key instead,
  every login and tunnel command below needs
  `-i <that private key>` (or an ssh-config `IdentityFile`), because the box
  authorizes only the one public key you install and password auth is off, so your
  other keys are refused. You keep the private key; only the public key goes on the
  box, for the `deploy` user, the sole login provisioning creates.

Keep the provider console available until you have tested a second login.
Use only trusted instance files. Provisioning sources them as shell scripts
with root privileges. Leave `LOG_ENDPOINT` empty for local storage or configure
a real collector with authenticated TLS. Keep captures private and monitor disk
space. The recording limits do not rotate the append-only event log.

Then pick one path. Both use the same bootstrap script as the guided installer.

### Path A: cloud-init (hands-off, best for a brand-new VM)

The box provisions and deploys itself on first boot. You paste one file when you
create the VM and never SSH in to set it up.

1. Copy `sweetty.instance.env.example` to `sweetty.instance.env` and fill in
   `OPERATOR_IP` and `RELEASE_TAG` (a published
   [sweetty release](https://github.com/adrianmcphee/sweetty/releases), e.g.
   `v0.3.36`). Leave `SWEETTY_PROFILE="random"` for a per-instance service
   surface, leave `TOPOLOGY="haproxy"`, and leave `ADMIN_SSH_PORT` **empty** so
   real SSH lands on a per-instance random port (no fleet-wide tell). The chosen
   profile, chosen port, and exact login + tunnel commands are written back during
   provisioning.
2. Copy `cloud-init/user-data.yaml` to the ignored `cloud-init/user-data.local.yaml`.
   Put those settings in the copy, paste exactly one OpenSSH **public** key into
   `deploy.pub`, and keep the bundled `PROVISION_SHA`. If you maintain a fork,
   set it to the full 40-character commit of your reviewed, published
   provisioning code and update `PROVISION_REPO`. First boot checks the fetched commit before
   running bootstrap. Use the provider console to read `/root/sweetty-access.txt`.
3. Create the VM and paste that `user-data.local.yaml` into the provider's **Cloud-Init /
   User-Data** field. **That field is easy to leave blank, and if you do, nothing
   provisions**: the box comes up as plain Ubuntu. Wait ~3-5 minutes.
4. **Reboot and verify** (below).

### Path B: over SSH (for a host you already have root on)

One script over root SSH does everything. This is what `AGENTS.md` automates.

1. Fill `sweetty.instance.env` as in Path A step 1 (no `PROVISION_SHA` needed).
2. Copy the repo, your env, and your deploy **public** key onto the host:

   ```bash
   DEPLOY_PUBKEY="$PWD/deploy.pub" provision/preflight.sh
   ssh root@HOST 'mkdir -p -m 700 /root/sweetty-instance-template'
   rsync -a bootstrap.sh Makefile deploy provision scripts ids logging root@HOST:/root/sweetty-instance-template/
   scp sweetty.instance.env root@HOST:/root/sweetty-instance-template/
   scp deploy.pub          root@HOST:/root/deploy.pub
   ```

3. Confirm the printed fingerprint matches the key you will use. Run bootstrap
   as root from the operator network. It checks the current SSH source against
   the allowlist, installs the deploy key before SSH cutover, deploys the
   pinned release, and verifies the honeypot is actually serving before it returns:

   ```bash
   ssh root@HOST 'cd /root/sweetty-instance-template && \
     INSTANCE_ENV=$PWD/sweetty.instance.env DEPLOY_PUBKEY=/root/deploy.pub ./bootstrap.sh'
   ```

   Provisioning moves SSH off port 22 and disables root login partway through; your
   running root session survives. `bootstrap.sh` ends by printing the randomized
   admin port and the exact login + tunnel commands (also saved to
   `/root/sweetty-access.txt`); from now on you log in as `deploy` (below).
4. **Reboot and verify** (below).

### Reboot and verify (do this every time)

First confirm access as `deploy` on the port in the bootstrap output. Keep
the original session open until this works. Use the same check after reboot.

```bash
ssh -p ADMIN_SSH_PORT deploy@HOST 'cd sweetty-instance-template && make verify'
ssh -p ADMIN_SSH_PORT deploy@HOST 'sudo systemctl reboot'
# Wait for the host to come back, then reconnect.
ssh -p ADMIN_SSH_PORT deploy@HOST 'cd sweetty-instance-template && make verify'
```

Verification requires a persistent boot setting for the SSH service or its
socket and for the active sensor slot. Management and decoy ports must have
non-loopback listeners. The dashboard, HAProxy stats and proxied backends
must stay on loopback. A local check cannot confirm your provider firewall.
Verify a second management login from the operator network.

A root-owned helper compares the global settings from `sshd -T` with the
management policy saved at provisioning. This covers the allowed user,
key-only login, port and forwarding restrictions. The SSH tunnel permits
local TCP forwarding to the dashboard. Agent, X11 and Unix socket forwarding
are disabled. Verification also checks HTTP through the edge and, when
enabled, HAProxy, its stats and the flood watcher. Use `make verify EXPECTED_TAG=vX.Y.Z` to require a specific version.
The root-owned check compares the current SweeTTY firewall table with its
provisioned copy, ignoring counters and dynamic set members. It also checks
that kernel auditing is locked and all three SweeTTY audit keys are present.
Keep the provider firewall closed if any check fails. Investigate from the
console. A change to the nftables output format may also require review.

An older host needs its original verification scripts until re-provisioned.
The new check requires the installed helper, its sudoers rule and the saved
policy. Updating only the sensor does not install these files.

### Reach it afterward

- **Admin shell:** `ssh -p ADMIN_SSH_PORT deploy@HOST`, where `ADMIN_SSH_PORT` is
  the randomized port from `/root/sweetty-access.txt` (or the bootstrap output).
  Root login and password auth are off by design; the only door is the `deploy`
  user with your key, firewalled to `OPERATOR_IP`. Port 22 is the honeypot, not
  real SSH.
- **The management console** binds loopback `8888` and is never exposed. Forward it
  over the admin SSH, and use `-fN` so it is a tunnel, not a login shell:

  ```bash
  ssh -fN -L 8888:127.0.0.1:8888 deploy@HOST -p ADMIN_SSH_PORT
  # then open http://localhost:8888   (stop it later: pkill -f '8888:127.0.0.1:8888')
  ```

- **Update to a new release:** SSH to the box and run the deploy from the on-host
  copy of this repo. It pulls the tag, verifies its checksum, installs it into the
  inactive slot, health-checks it, and flips with a sub-second cutover:

  ```bash
  ssh -p ADMIN_SSH_PORT deploy@HOST
  cd sweetty-instance-template && make deploy TAG=vX.Y.Z
  ```

- **Roll back** to the previous slot (its binary is still on disk, so this is an
  instant switch, not a rebuild), and **check** which slot and release is live:

  ```bash
  cd sweetty-instance-template && make rollback
  cd sweetty-instance-template && make status
  ```

Running several honeypots? Keep one `sweetty.instance.env` per box (they are
gitignored, so they never collide) and deploy to each from the same clone. You need
a separate repo or branch only when a box also needs its own provisioning changes
tracked.

## What you get

- A fresh-host provisioning flow with cloud-init plus an idempotent `provision.sh`
  (and an optional Terraform example) that create the unprivileged `sweetty`
  user, lay out `/opt/sweetty`, install the systemd slot units, and harden the
  box.
- A profile-aware service surface renderer. One `SWEETTY_PROFILE` value drives
  SweeTTY listeners, HAProxy frontends/backends, nftables ports, and verification.
  Each rendered listener also records its public port, so the management console
  shows the real port an attacker reaches rather than the loopback backend behind
  the edge.
- An nftables firewall that opens the attack surface to the world, restricts
  management to one operator address, and denies the honeypot any egress.
- Intrusion-detection tripwires (auditd, optional osquery) tuned to alarm only on
  events the honeypot is contractually unable to produce.
- Optional off-host log shipping over TLS. The local log uses the append-only
  attribute where the filesystem supports it.
- A HAProxy edge (the default topology) for real-source-IP preservation and gentle flood limiting.
- A pinned, checksum-verified blue/green deploy built on
  [slotdeploy](https://github.com/adrianmcphee/slotdeploy).

## Threat model: assume-escape

The whole design follows from one premise. A honeypot is an attractant you
deliberately expose to attack, so plan for the worst case and make it boring.

SweeTTY itself never executes attacker input. Commands are emulated in-process,
downloads are theatre (the URL is logged, never fetched), and files an attacker
"creates" live in an in-memory overlay that evaporates on disconnect. That is the
product's safety boundary, and it is strong.

This repo does not rely on it. The host treats the `sweetty` user as **already
hostile**, and every control here is built for the world where the deception
boundary has somehow been crossed:

- The service runs as an unprivileged user with no shell, under systemd
  hardening that makes the filesystem read-only except its event log,
  persona state and recordings,
  hides the real `/proc`, strips capabilities to the single one it needs to bind
  low ports, and filters its system calls.
- The firewall blocks new outbound connections from `sweetty` and logs attempts.
  Only the HAProxy topology permits a new loopback connection to the read-only
  stats page at `127.0.0.1:19000`. Established replies remain available.
- The tripwires alarm on the three things the honeypot can never legitimately do:
  spawn a child, open an outbound connection, or write outside its log. There is
  no benign version of these events on this host, so the alarms are near
  zero false positive.
- The log is shipped off-host continuously and kept append-only on disk, so the
  intelligence survives even if the box does not.

In short: the product is trustworthy, and the host is built as though it is not.

## Layout

```
sweetty-instance-template/
├── sweetty.instance.env.example   Single source of truth for one host (copy, fill, gitignored)
├── Makefile                       Local gates plus provision/deploy/rollback/status wrappers
├── cloud-init/
│   └── user-data.yaml             First-boot provisioning
├── provision/
│   ├── provision.sh               Idempotent host bootstrap
│   ├── render-surface.sh          Renders profile-selected config and HAProxy
│   ├── render-nftables.sh         Renders the firewall from the instance env
│   ├── nftables/sweetty.nft.template
│   ├── systemd/                   sweetty-blue.service, sweetty-green.service
│   ├── sudoers/                   Narrow deploy-user grants
│   └── sysctl/                    Kernel and network hardening
├── ids/
│   ├── auditd/sweetty.rules       Primary kernel tripwires
│   ├── osquery/                   Optional pack and config
│   └── README.md                  Why these are zero-false-positive alarms
├── logging/
│   ├── rsyslog/60-sweetty.conf    Off-host shipping (optional)
│   ├── vector.toml                Off-host shipping (JSON-native alternative)
│   └── README.md                  Append-only rotation caveat
├── haproxy/
│   └── README.md                  PROXY protocol, gentle limits, the decision
├── deploy/
│   ├── deploy.sh                  Pinned, verified, blue/green deploy
│   ├── slotdeploy.yaml            slotdeploy commands runtime
│   └── README.md
└── terraform/                     Optional single-host example
```

## Provisioning flow

1. Create an isolated Ubuntu host, on its own segment, that exists only to be
   attacked. Nothing real should live near it.
2. Copy `sweetty.instance.env.example` to `sweetty.instance.env` and fill it in:
   the operator address, the admin SSH port, the release tag to run, the service
   profile, the DNS resolvers, and the log endpoint. This file is the single
   source of truth and is gitignored. Set `OPERATOR_IP` to the address you
   actually connect from:
   admin SSH is firewalled to it alone, so a wrong value locks you out and the box
   has to be rebuilt. The renderer refuses an all-internet wildcard, so you cannot
   accidentally open management to the world.
3. Follow Path A or B above. Both call `bootstrap.sh`. Its first step checks
   the release pins, public key, management settings and port collisions.
   Provisioning records the resolved profile and admin port and configures
   Ubuntu's active systemd resolver to use the firewall's DNS destinations.
4. Bootstrap installs the first verified release as the deploy user and checks
   the live surface. Complete the separate SSH and reboot checks above.

`SWEETTY_PROFILE` selects the public deception surface. `random` is recommended
for a fleet: provisioning resolves it once and appends the concrete profile to
the instance env, so one box stays stable while different boxes do not all look
the same. `infra` exposes MySQL, Docker, and Redis, `legacy` exposes ADB, and `full`
combines the classic services for a test or demo sensor.

Run `python3 scripts/setup.py --profile lab` for the opt-in archive. Use SweeTTY
`v0.3.32` or later for the lab services and `v0.3.35` or later for The Just-Inn visitor counts.
This profile exposes fake SSH on 22, WordPress on 80, a simulated Elasticsearch archive on 9200 and a
simulated Ollama endpoint on 11434. Neither API connects to a real service.
The other profiles leave those two ports closed. Verification reads the two
metadata responses and checks the private sockets. These reads appear in
Recon. They do not trigger JT reveals.

### The Just-Inn on the web and terminal

The web invitation belongs to one browser cookie, source IP and listener.
The first card starts the clock. Admission takes all eight editions, three
readings on changing steps spaced at least 20 seconds apart and a move to
step four at least 131 seconds after the first card. A reload cannot do it.
A fresh browser visiting `/forum/` gets the normal missing-page response.
The [soundcheck](#quick-start) walks through the tape.

An interactive SSH session on decoy port 22, or Telnet on a profile that
offers it, can earn a separate invitation. Use only throwaway credentials
for testing. In the simulated backup shell read two different original bait
images in separate commands at least 20 seconds apart. After 131 seconds
from login, check the next prompt for mail. Read `/var/mail/root` and use
the listed command inside that shell. It opens a simulated console locally.

Choose a message by number, **G** for the guestbook and **R** to reply.
After 45 seconds press **B** for the board. When **U got [M]ail!!** appears,
press **M** to jump to the unread reply.
Choose **A** to print Justin’s ASCII poster with your initial in the heart.
**K** opens the room key after one post and **P** reveals another portrait
after three. Redial in the same backup shell to keep the conversation.
Leaving that shell ends the visit.

The **Fan club** view shows invitations, first opens and visitor actions
with protocol labels, search and replay. These events measure engagement.
A script can earn a visit too. Other visitors cannot see a reader’s posts.
The dashboard, logs and recordings can contain visitor text. Keep them private.

### Profile compatibility

A profile only serves what the pinned `RELEASE_TAG` binary implements. mysql,
docker, redis, and adb landed after `v0.3.20`; pinning an older release with a
profile that names them (`infra`, `legacy`, `full`, or a `random` that resolves to
`infra`/`legacy`) stands those ports up behind the edge with a dead backend that
accepts connections, serves nothing, and logs nothing. Pin a release that
implements every service your profile lists. The reboot-verify probes the loopback
backends, so a mismatch surfaces as a `MISSING` backend instead of a silent
open port.

Changing the exposed surface after provisioning is deliberately not a
`make deploy` operation. `config.json` is rendered once, at provision time, and
owned by root; a deploy only swaps the binary and leaves the config untouched. To
change `SWEETTY_PROFILE` (or to pick up a service a newer `RELEASE_TAG` adds) on a
running box, remove `/opt/sweetty/config.json` and re-run provisioning as root
(provisioning will not overwrite a config that already exists). On a hardened box
root login is off, so in practice that means the provider serial console or a
rebuild. A consequence: a box provisioned before the config carried public ports
keeps showing the loopback backend ports in the console until it is re-provisioned;
a freshly provisioned box shows the real public ports.

Real SSH is on a randomized, http-like `ADMIN_SSH_PORT` (8088 and friends, picked
per instance so it blends in as a web service with no fixed admin-port tell) and
reachable only from the operator address. Port 22 is the honeypot. If you
provision over an existing port-22 session, reconnect on the admin port once
`provision.sh` restarts sshd.

The management portal is never exposed. It binds loopback, and you reach it by
forwarding the SSH port to it, so SSH key auth is the only front door and the
portal itself needs no login. You log in as the `deploy` user, the only account
with a shell and the only key provisioning installs (root login and password auth
are disabled), so hold its private key:

```
ssh -L 8888:127.0.0.1:8888 deploy@host -p <ADMIN_SSH_PORT>
# then open http://localhost:8888
```

## The HAProxy edge

The default topology (`TOPOLOGY="haproxy"`) puts a transparent HAProxy TCP edge in
front of the honeypot ports. `provision.sh` installs and starts it. It is
invisible to attackers (a plain TCP passthrough, no termination) and does three
jobs: preserves the real attacker source IP, sheds obvious connection floods, and
exposes its stats console inside the management console. Choose `TOPOLOGY="direct"`
to skip it and have sweetty bind the public ports itself.

Two rules are non-negotiable, and `haproxy/README.md` covers both in full:

- **PROXY protocol to the backend.** sweetty must keep logging the real attacker
  IP, so HAProxy sends the PROXY header and sweetty runs with PROXY-protocol
  parsing enabled. `provision/render-surface.sh` renders both sides from the same
  `SWEETTY_PROFILE`, so the two settings stay a matched pair.
- **Gentle rate limiting only.** The stick-table limits shed obvious floods and
  nothing more. Heavy upstream rate limiting is wrong for a honeypot: it throws
  away the very intelligence the honeypot exists to collect, because a scanner that
  gets throttled simply leaves. Volumetric protection belongs in nftables and the
  cloud firewall, at the network layer, not as application throttling.

When the edge sheds a flood, the `sweetty hapwatch` helper (a `sweetty-hapwatch`
systemd unit provisioning installs) reads HAProxy's stick-table over its local
admin socket and logs a `FLOOD_BLOCKED` event, so the rate-limiting shows up in
the same live feed as everything else. The HAProxy stats page is bound to loopback
and reverse-proxied by the portal at `/dashboard/console/haproxy/`, reached over
the same SSH tunnel with no second login.

## Deploy flow

Deploys are pinned and verified. There is no implicit `latest`, anywhere. Run them
on the host as the `deploy` user (it uses the narrow sudo grants provisioning set
up), or from CI holding the deploy key.

```bash
deploy/deploy.sh v0.3.36
```

This pulls `sweetty_<ver>_linux_<arch>.tar.gz` and `checksums.txt` from the
product repo's GitHub Releases for that exact tag, verifies the artifact with
`sha256sum` before installing anything, drops the binary into the inactive slot,
and hands off to slotdeploy to start the new slot, health-check it, stop the old
one, and flip the active marker. Roll back with
`slotdeploy rollback --config deploy/slotdeploy.yaml`; the previous binary is
still on disk, so it is a switch, not a rebuild.

Each deploy is a sub-second stop-start cutover: slotdeploy stops the active slot
and starts the new one, because the two slots share one set of backend ports and a
port can be held by only one process. That trade is deliberate for a honeypot: it
can miss a few connections during a planned deploy, but it must never run two
attack surfaces at once or expose a half-bound instance. This holds in both the
HAProxy (default) and direct topologies as shipped; the HAProxy edge preserves the
real source IP and sheds floods, it does not remove the cutover gap. Full detail in
`deploy/README.md`.

## Conventions

- **No AI attribution in commits.** No `Co-Authored-By`, no "Generated with",
  nothing. The commit-msg hook and CI enforce it.
- **No em dashes**, in any file or any commit message. The hook rejects them.
- **Atomic, semantic commits.** One logical change each.
- **Secrets and captured data never get committed.** Logs, keys, certs, real
  `*.env`, terraform state, and `*.tfvars` (except the examples) are gitignored.

Run `make check` before committing: it checks for em dashes, shellchecks the
scripts, and syntax-checks the firewall ruleset.

## A word of caution

A honeypot ends up on the radar of the people you are studying. Run it on a host
you are prepared to lose, isolated from anything real, with egress constrained,
and make sure you are authorised to operate it on the network where you deploy
it. Everything the attacker sees is fake; the box is still genuinely exposed.
