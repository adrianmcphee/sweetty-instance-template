"""Validate the management boundary before provisioning or rendering nftables."""

from ipaddress import ip_address, ip_interface
import os
from pathlib import Path
import re
import subprocess
import sys


def fail(reason):
    sys.exit("network preflight: " + reason)


def operator(name, family):
    value = os.getenv(name, "")
    if not re.fullmatch(r"[a-fA-F0-9:.]+(/[0-9]+)?", value):
        fail(f"{name} must be a single address or CIDR")
    try:
        addr = ip_interface(value)
    except ValueError:
        fail(f"invalid {name}")
    if addr.version != family or not addr.network.prefixlen or addr.ip.is_unspecified:
        fail(f"invalid or wildcard {name}")
    if addr.ip.is_loopback or addr.ip.is_multicast:
        fail(f"{name} must be a remote unicast address")
    if addr.ip == ip_address("203.0.113.10") and not example:
        fail("replace the OPERATOR_IP example")
    return addr.network


def port(value):
    if not re.fullmatch(r"[1-9][0-9]{0,4}", value) or int(value) > 65535:
        fail("expected a single port from 1 to 65535")
    return int(value)


example = sys.argv[1:] == ["--example"]
allowed = [operator("OPERATOR_IP", 4)]
if os.getenv("OPERATOR_IP6"):
    allowed.append(operator("OPERATOR_IP6", 6))
if os.getenv("SSH_CONNECTION") and not example:
    peer = ip_address(os.environ["SSH_CONNECTION"].split()[0])
    if not any(peer in net for net in allowed):
        fail("current SSH source is outside the operator allowlist")

for value in os.getenv("DNS_RESOLVERS", "1.1.1.1").replace(",", " ").split() or [""]:
    try:
        if ip_address(value).version != 4:
            fail("DNS_RESOLVERS requires IPv4")
    except ValueError:
        fail("invalid DNS_RESOLVERS")
if os.getenv("LOG_TRANSPORT", "tls") not in ("tls", "tcp"):
    fail("LOG_TRANSPORT must be tls or tcp")
endpoint = os.getenv("LOG_ENDPOINT")
if endpoint:
    host, _, value = endpoint.rpartition(":")
    port(value)
    if host.startswith("[") and host.endswith("]"):
        if ip_address(host[1:-1]).version != 6:
            fail("invalid IPv6 LOG_ENDPOINT")
    elif not re.fullmatch(r"[a-zA-Z0-9.-]+", host) or host == "logs.example.com":
        fail("set LOG_ENDPOINT to your collector or leave it empty")

surface = Path(__file__).with_name("render-surface.sh")
env = dict(os.environ)
if env.get("SWEETTY_PROFILE", "random") in ("", "random"):
    env["SWEETTY_PROFILE"] = "full"
reserved = set()
if env.get("TOPOLOGY", "haproxy") == "haproxy":
    reserved.add(19000)
for group in ("ports", "backend-ports"):
    ports = subprocess.check_output([surface, group], env=env, text=True)
    reserved.update(map(int, ports.split()))
portal = port(os.getenv("PORTAL_PORT", "8888"))
if portal in reserved:
    fail("PORTAL_PORT collides with a service")
if os.getenv("ADMIN_SSH_PORT") and port(os.environ["ADMIN_SSH_PORT"]) in reserved | {portal}:
    fail("ADMIN_SSH_PORT collides with a service or the portal")
