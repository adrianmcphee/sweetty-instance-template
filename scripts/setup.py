"""Generate private cloud-init input locally, without contacting the provider."""

import argparse
import ipaddress
import os
from pathlib import Path
import re
import secrets
import shlex
import stat
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "cloud-init/user-data.local.yaml"


def setting(text, name):
    found = re.findall(rf'^      {name}="([^"\n]*)"$', text, re.M)
    if len(found) != 1:
        sys.exit(f"Expected exactly one {name} in the cloud-init template.")
    return found[0]


def check_pins(text):
    pins = (ROOT / "deploy/pins.sha256").read_text().splitlines()
    for product, key, suffix in (("sweetty", "RELEASE_TAG", ".tar.gz"),
                                 ("slotdeploy", "SLOTDEPLOY_VERSION", "")):
        version = setting(text, key)
        if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", version):
            sys.exit(f"Invalid {key}. Use a pinned template release.")
        for arch in ("amd64", "arm64"):
            asset = f"{product}_{version[1:]}_linux_{arch}{suffix}"
            rows = [fields for fields in map(str.split, pins) if fields[1:2] == [asset]]
            if len(rows) != 1 or len(rows[0]) != 2 or not re.fullmatch("[0-9a-f]{64}", rows[0][0]):
                sys.exit(f"Missing, invalid or ambiguous checksum for {asset}. Check deploy/pins.sha256.")


def saved_setup():
    # The generated file is data. Never source it or run a command from it.
    if not OUT.exists():
        sys.exit("No local setup found. Run make setup first.")
    with os.fdopen(os.open(OUT, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as src:
        info = os.fstat(src.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > 65536 or info.st_mode & 0o077:
            sys.exit("Expected a private regular file from make setup with mode 0600.")
        raw = src.read(65537)
        if len(raw) > 65536:
            sys.exit("Local user-data exceeds the size limit.")
    text = raw.decode("utf-8")
    address, port = setting(text, "OPERATOR_IP"), setting(text, "ADMIN_SSH_PORT")
    profile, tag = setting(text, "SWEETTY_PROFILE"), setting(text, "RELEASE_TAG")
    if (not re.fullmatch(r"[0-9.]+", address) or not re.fullmatch("[0-9]{1,5}", port)
            or profile not in ("web", "edge", "infra", "legacy", "ftp", "lab", "full")
            or not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag)
            or setting(text, "PORTAL_PORT") != "8888" or setting(text, "DEPLOY_USER") != "deploy"
            or setting(text, "TOPOLOGY") != "haproxy"):
        sys.exit("Expected the management settings produced by make setup.")
    env = dict(PATH=os.environ["PATH"], OPERATOR_IP=address, ADMIN_SSH_PORT=port,
               SWEETTY_PROFILE=profile, TOPOLOGY="haproxy")
    subprocess.run([sys.executable, str(ROOT / "provision/validate-network.py")], env=env, check=True)
    keys = re.findall(r"^      ((?:ssh-|ecdsa-|sk-)[A-Za-z0-9@._+-]+ [A-Za-z0-9+/=]+)$", text, re.M)
    if len(keys) != 1:
        sys.exit("Expected one deploy public key from make setup.")
    return text, address, port, profile, tag, keys[0]


def access():
    _, address, port, profile, tag, pub = saved_setup()
    fingerprint = subprocess.check_output(["ssh-keygen", "-lf", "-"], text=True, input=pub+"\n")
    print(f"""Local setup only. Check the current host and release before connecting.
Original release {tag} · {profile} · management from {address}
Deploy key: {fingerprint.strip()}
Replace HOST with your VM address. Verify its host key against the provider console.
Use the matching SSH agent key or add -i <private-key> to ssh.
ssh -p {port} deploy@HOST
ssh -p {port} deploy@HOST 'cd sweetty-instance-template && make verify'
ssh -p {port} -N -o ExitOnForwardFailure=yes -L 127.0.0.1:8888:127.0.0.1:8888 deploy@HOST
Open http://127.0.0.1:8888 inside the tunnel.""")


def template():
    text = (ROOT / "cloud-init/user-data.yaml").read_text()
    if not re.fullmatch("[0-9a-f]{40}", setting(text, "PROVISION_SHA")):
        sys.exit("Use a template release with a reviewed provisioning SHA.")
    check_pins(text)
    return text


def public_key(key):
    if key.suffix != ".pub" or not key.is_file() or key.stat().st_size > 16384:
        sys.exit("Choose a single OpenSSH .pub file. Keep the private key on this machine.")
    lines = key.read_bytes().splitlines()
    if len(lines) != 1 or len(lines[0].split()) < 2:
        sys.exit("Expected one public key.")
    # Omit comments, which can include a personal address or extra YAML.
    pub = b" ".join(lines[0].split()[:2]).decode("ascii")
    if not re.fullmatch(r"[a-zA-Z0-9@._+-]+ [a-zA-Z0-9+/=]+", pub):
        sys.exit("Invalid OpenSSH public key.")
    return pub


def render(text, address, port, profile, pub):
    for name, value in (("OPERATOR_IP", address), ("ADMIN_SSH_PORT", port), ("SWEETTY_PROFILE", profile)):
        text = text.replace(f'      {name}="{setting(text, name)}"', f'      {name}="{value}"')
    marker = "      ssh-ed25519 AAAA_REPLACE_WITH_YOUR_DEPLOY_PUBLIC_KEY deploy@ci"
    if text.count(marker) != 1:
        sys.exit("Expected a single public key placeholder.")
    text = text.replace(marker, "      " + pub)
    return text


def preflight(text, pub):
    # Check the same env and key that bootstrap will see. Only the server
    # running bootstrap knows the actual incoming SSH peer.
    with tempfile.TemporaryDirectory() as d:
        cfg, public = Path(d) / "instance.env", Path(d) / "deploy.pub"
        cfg.write_text("\n".join(re.findall(r"^      ([A-Z][A-Z_0-9]*=.*)$", text, re.M)) + "\n")
        public.write_text(pub + "\n")
        env = dict(PATH=os.environ["PATH"], INSTANCE_ENV=str(cfg), DEPLOY_PUBKEY=str(public))
        subprocess.run([str(ROOT / "provision/preflight.sh")], env=env, check=True)



def doctor(args):
    # Compare data as text. Never send a saved file to a shell, even on failure.
    saved, address, port, profile, tag, pub = saved_setup()
    if args.operator_ip is not None and args.operator_ip != address:
        sys.exit("Operator IPv4 differs from the saved setup. Confirm your management network before boot.")
    if args.key is not None and public_key(Path(args.key).expanduser()) != pub:
        sys.exit("Public key differs from the saved setup. Confirm your login key before boot.")
    expected = render(template(), address, port, profile, pub)
    if saved != expected:
        sys.exit("Local user-data differs from this template. Keep the original for make access. "
                 "Use a fresh checkout and make setup for a new VM.")
    preflight(expected, pub)
    ports = subprocess.check_output([str(ROOT / "provision/render-surface.sh"), "ports"],
                                    text=True, env=dict(PATH=os.environ["PATH"],
                                    SWEETTY_PROFILE=profile, TOPOLOGY="haproxy")).split()
    print(f"""Local checks passed for {tag} · {profile}
Before boot allow management TCP {port} only from {address}.
After reboot verification open decoy TCP {", ".join(ports)}.
Keep TCP 8888 private. Run make access for the original login and tunnel.
Offline only. Confirm the operator IPv4, matching private key and provider firewall yourself.""")


def generate():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--operator-ip", help="IPv4 address you connect from")
    parser.add_argument("--key", help="path to one OpenSSH public key (.pub)")
    parser.add_argument("--admin-port", type=int, help="override the randomized real SSH port")
    parser.add_argument("--profile",
                        choices="random web edge infra legacy ftp lab full".split())
    parser.add_argument("--access", action="store_true", help="show saved management settings without creating a VM or file")
    parser.add_argument("--doctor", action="store_true", help="check the saved setup offline, optionally comparing --operator-ip and --key")
    args = parser.parse_args()
    if args.doctor:
        if args.access or args.admin_port is not None or args.profile is not None:
            parser.error("--doctor accepts only --operator-ip and --key for comparison")
        return doctor(args)
    if args.access:
        if len(sys.argv) != 2:
            parser.error("--access reads the existing setup and accepts no overrides")
        return access()
    if OUT.exists() or OUT.is_symlink():
        sys.exit(f"Keeping the existing {OUT.name}. Use make access for login instructions. Move it somewhere private before running setup again.")

    text = template()
    print("SweeTTY  /  new Ubuntu sensor", flush=True)
    print("This creates one private file. No VM is created or changed.", flush=True)
    address = args.operator_ip or input("Your management network's public IPv4 (the IP you connect FROM): ").strip()
    try:
        addr = ipaddress.IPv4Address(address)
    except ValueError:
        sys.exit("Enter one IPv4 address. Do not enter the server address or a subnet.")
    if str(addr) != address:
        sys.exit("Use standard dotted IPv4 notation.")
    key = Path(args.key or input("Path to your SSH public key (e.g. ~/.ssh/id_ed25519.pub): ").strip()).expanduser()
    pub = public_key(key)
    port = args.admin_port
    if port is None:
        port = secrets.choice([8001, 8008, 8081, 8083, 8091, 8181, 8200, 8443, 8800, 9080, 9443])
    # Resolve once so the operator knows the exact provider rules before boot.
    surface = str(ROOT / "provision/render-surface.sh")
    clean = dict(PATH=os.environ["PATH"], TOPOLOGY="haproxy")
    profile = subprocess.check_output([surface, "profile"], text=True,
                                      env=dict(clean, SWEETTY_PROFILE=args.profile or "random")).strip()
    ports = subprocess.check_output([surface, "ports"], text=True,
                                    env=dict(clean, SWEETTY_PROFILE=profile)).split()
    text = render(text, address, port, profile, pub)
    preflight(text, pub)

    # A second setup must never replace a different sensor's configuration.
    # Publish only a complete file. A simultaneous setup cannot replace the winner.
    with tempfile.NamedTemporaryFile(dir=OUT.parent, prefix=".user-data.", mode="w", encoding="utf-8") as out:
        out.write(text)
        out.flush()
        os.fsync(out.fileno())
        os.link(out.name, OUT)
    private = key.with_suffix("")
    identity = f"-i {shlex.quote(str(private))} " if private.is_file() else ""
    client = f"ssh {identity}-p {port}"
    tag = setting(text, "RELEASE_TAG")
    print(f"""
1. Check the fingerprint above. Run make doctor to recheck the saved file.
   Paste {OUT.relative_to(ROOT)} into
   the user-data field of a fresh isolated Ubuntu 24.04 VM. Keep its console open.
   Allow management TCP {port} only from {address}. Keep public ports closed
   during setup, including TCP 22. Leave TCP 8888 private at all times.
2. Wait for bootstrap to complete. Replace HOST with the VM address and verify
   the SSH host key against the provider console before accepting it.
   {client} deploy@HOST 'cd sweetty-instance-template && make verify EXPECTED_TAG={tag}'
3. Reboot once and repeat step 2 after the VM comes back.
   {client} deploy@HOST 'sudo systemctl reboot'
4. Keep this tunnel open while using the dashboard.
   {client} -N -o ExitOnForwardFailure=yes -L 127.0.0.1:8888:127.0.0.1:8888 deploy@HOST
   Open http://127.0.0.1:8888 and select JT Reveals. Preview the four cards
   without adding any hits. Use the arrow keys or Next. Flip each to its B-side.
   Choose Fan club > Preview 1999 board to visit The Just-Inn. Try Room 131.
   Run make access here to recover your SSH and tunnel commands later.
5. Optional TRL soundcheck after reboot verification. Allow TCP 80 from {address}.
   In a fresh browser session, open http://HOST/.env then http://HOST/.env.bak
   in the same tab. Stay on each card for 21 seconds before clicking its link.
   Side A: View highlights > Download uncompressed > Request remote control > Flip tape
   Side B: Check the roots > Load next pic > Retry
   After all eight cards and at least 131 seconds, look above Rewind.
   Click ~* Linds *~ on the yellow note. Use a made-up guestbook name.
   Mention the last 10 mins of the tape. Wait 45 seconds, then click Front Desk.
   Find "u got mail!!" and follow the link to read the reply.
   Look for Posted and Came back in Fan club. Click Came back, then Replay.
   Try Changed pace in Sources.
   Check Fan club for an invitation and first open. A fresh browser gets a 404 at /forum/.
   In JT Reveals, select By source and look for 4/4 for your IP. Try Play highlight
   in Justin’s Top 10. The live test adds real events to this sensor.
6. When ready, open only these {profile} decoy TCP ports to public traffic:
   {", ".join(ports)}
   Check that TCP 22 now reaches the decoy. Keep TCP {port} restricted to {address}.
   For the SSH or Telnet edition of The Just-Inn, see "The Just-Inn on the web
   and terminal" in README.md. Only use throwaway credentials on decoy ports.""")
    if not identity:
        print("If the matching key is outside your SSH agent, add -i <private-key> to each SSH command.")


if __name__ == "__main__":
    try:
        generate()
    except (OSError, EOFError, UnicodeError) as error:
        sys.exit(f"Setup stopped: {error}")
    except subprocess.CalledProcessError:
        sys.exit("Validation failed. No user-data was written.")
