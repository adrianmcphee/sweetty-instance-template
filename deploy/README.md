# Deploy

Deploys are pinned, verified, and blue/green. A deploy never tracks `latest`; it
installs one explicit release tag, checks it against the published checksums
before touching the running service, and swaps it into the inactive slot with
[slotdeploy](https://github.com/adrianmcphee/slotdeploy).

## The flow

```
deploy/deploy.sh v0.3.0
```

1. **Pin.** The tag is required. `latest` is rejected outright.
2. **Pull.** `sweetty_<ver>_linux_<arch>.tar.gz` and `checksums.txt` are fetched
   from the product repo's GitHub Releases for that tag (via `gh` when present,
   so private repos and auth just work, otherwise via `curl`).
3. **Verify.** The archive must match exactly one entry in `checksums.txt`. For the
   bundled sensor and slotdeploy versions, the checksum must also match the
   reviewed copy in `deploy/pins.sha256`. Add both Linux architectures to this
   file before changing the first-boot version. Bootstrap rejects a missing,
   malformed or duplicate pin before modifying the host. A later manual upgrade
   to an explicit tag without a bundled pin prints a warning and checks the
   release manifest alone. An existing pin must always match.
4. **Stage and install.** The verified binary is installed into the inactive
   slot (`/opt/sweetty/sweetty-blue` or `-green`) and the low-port capability is
   re-granted.
5. **Swap.** slotdeploy starts the new slot, health-checks it on the HTTP
   honeypot port that every `SWEETTY_PROFILE` includes, stops the old slot, and
   flips `/opt/sweetty/.active-slot`.

## Why slotdeploy, and the cutover trade

slotdeploy gives a small, auditable blue/green model: two named slots, an active
marker, a health gate, and a rollback that does not rebuild anything. We use its
`commands` runtime against the two systemd slot units.

The two slots share one set of backend ports, and a port can be held by only one
process, so they cannot run simultaneously. The deploy stops the old slot and
starts the new one, a sub-second gap. For a honeypot that is the right trade:
missing a handful of connections during a deploy is fine; running two attack
surfaces at once, or exposing a half-bound instance, is not. This holds in both the
HAProxy (default) and direct topologies as shipped. True zero-downtime would
require giving each slot its own backend ports and an edge that switches between
them, which is not currently set up.

## Rollback

```
slotdeploy rollback --config deploy/slotdeploy.yaml
```

The previous slot's binary is still on disk, so rollback just starts it,
health-checks it, stops the failed slot, and writes the marker back. No fetch, no
rebuild.

## Status

```
slotdeploy status --config deploy/slotdeploy.yaml
```

Prints the active slot and the release recorded for it.

## CI

An instance repository can run `.github/workflows/deploy.yml` manually with an
explicit `vX.Y.Z` release. It uses the host's installed slotdeploy and the deploy
user's `sweetty-instance-template` directory. It checks the running version and
listener status after cutover. The template repository skips the deploy job.

Set `DEPLOY_USER`, `DEPLOY_HOST` and `ADMIN_SSH_PORT` as production environment
variables. Set `INSTANCE_DIR` only if the checkout location differs. Store the
private key in `SSH_KEY` and the verified OpenSSH known_hosts entry for
`[host]:port` in `SSH_KNOWN_HOSTS` as production environment secrets. Confirm
the management key fingerprint through the provider console. Use this workflow
only from a runner already inside the operator allowlist. For a public hosted
runner outside that network, use the on-host deploy command instead. Keep the
SSH allowlist intact.
