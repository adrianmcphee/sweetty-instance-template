"""Generate private cloud-init input locally, without contacting the provider."""

import argparse
import ipaddress
import os
from pathlib import Path
import re
import secrets
import shlex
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


def generate():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--operator-ip", help="IPv4 address you connect from")
    parser.add_argument("--key", help="path to one OpenSSH public key (.pub)")
    parser.add_argument("--admin-port", type=int, help="override the randomized real SSH port")
    parser.add_argument("--profile", default="random",
                        choices="random web edge infra legacy ftp full".split())
    args = parser.parse_args()
    if OUT.exists() or OUT.is_symlink():
        sys.exit(f"Keeping the existing {OUT.name}. Move it somewhere private before running setup again.")

    text = (ROOT / "cloud-init/user-data.yaml").read_text()
    if not re.fullmatch("[0-9a-f]{40}", setting(text, "PROVISION_SHA")):
        sys.exit("Use a template release with a reviewed provisioning SHA.")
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
    if key.suffix != ".pub" or not key.is_file() or key.stat().st_size > 16384:
        sys.exit("Choose a single OpenSSH .pub file. Keep the private key on this machine.")
    lines = key.read_bytes().splitlines()
    if len(lines) != 1 or len(lines[0].split()) < 2:
        sys.exit("Expected one public key.")
    # Omit comments, which can include a personal address or extra YAML.
    pub = b" ".join(lines[0].split()[:2]).decode("ascii")
    if not re.fullmatch(r"[a-zA-Z0-9@._+-]+ [a-zA-Z0-9+/=]+", pub):
        sys.exit("Invalid OpenSSH public key.")
    port = args.admin_port
    if port is None:
        port = secrets.choice([8001, 8008, 8081, 8083, 8091, 8181, 8200, 8443, 8800, 9080, 9443])
    # Resolve once so the operator knows the exact provider rules before boot.
    surface = str(ROOT / "provision/render-surface.sh")
    clean = dict(PATH=os.environ["PATH"], TOPOLOGY="haproxy")
    profile = subprocess.check_output([surface, "profile"], text=True,
                                      env=dict(clean, SWEETTY_PROFILE=args.profile)).strip()
    ports = subprocess.check_output([surface, "ports"], text=True,
                                    env=dict(clean, SWEETTY_PROFILE=profile)).split()
    for name, value in (("OPERATOR_IP", address), ("ADMIN_SSH_PORT", port), ("SWEETTY_PROFILE", profile)):
        text = text.replace(f'      {name}="{setting(text, name)}"', f'      {name}="{value}"')
    marker = "      ssh-ed25519 AAAA_REPLACE_WITH_YOUR_DEPLOY_PUBLIC_KEY deploy@ci"
    if text.count(marker) != 1:
        sys.exit("Expected a single public key placeholder.")
    text = text.replace(marker, "      " + pub)
    # Check the same env and key that bootstrap will see. Only the server
    # running bootstrap knows the actual incoming SSH peer.
    with tempfile.TemporaryDirectory() as d:
        cfg, public = Path(d) / "instance.env", Path(d) / "deploy.pub"
        cfg.write_text("\n".join(re.findall(r"^      ([A-Z][A-Z_0-9]*=.*)$", text, re.M)) + "\n")
        public.write_text(pub + "\n")
        env = dict(PATH=os.environ["PATH"], INSTANCE_ENV=str(cfg), DEPLOY_PUBKEY=str(public))
        subprocess.run([str(ROOT / "provision/preflight.sh")], env=env, check=True)

    # A second setup must never replace a different sensor's configuration.
    fd = os.open(OUT, os.O_CREAT | os.O_WRONLY | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as out:
        out.write(text)
    private = key.with_suffix("")
    identity = f"-i {shlex.quote(str(private))} " if private.is_file() else ""
    client = f"ssh {identity}-p {port}"
    tag = setting(text, "RELEASE_TAG")
    print(f"""
1. Check the key fingerprint above. Paste {OUT.relative_to(ROOT)} into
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
   without adding any hits. Use the arrow keys or Next.
5. Optional TRL soundcheck after reboot verification. Allow TCP 80 from {address}.
   Open http://HOST/.env.bak in another tab. Click View highlights, Download
   uncompressed, then Request remote control. Each page counts as one reveal.
   In JT Reveals, select By source. Justin’s backups should read 4/4 for your IP.
   Select Latest and replay the final hit to see who is pulling the strings.
6. When ready, open only these {profile} decoy TCP ports to public traffic:
   {", ".join(ports)}
   Check that TCP 22 now reaches the decoy. Keep TCP {port} restricted to {address}.""")
    if not identity:
        print("If the matching key is outside your SSH agent, add -i <private-key> to each SSH command.")


if __name__ == "__main__":
    try:
        generate()
    except (OSError, EOFError, UnicodeError) as error:
        sys.exit(f"Setup stopped: {error}")
    except subprocess.CalledProcessError:
        sys.exit("Preflight failed. No user-data was written.")
