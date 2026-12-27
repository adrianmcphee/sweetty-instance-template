# OPTIONAL minimal Terraform for standing up one SweeTTY host.
#
# This is an example, not a requirement. If you already create hosts another way
# (console, Ansible, another IaC tool), skip this directory and paste
# cloud-init/user-data.yaml into your provider's user-data field instead.
#
# It provisions a single DigitalOcean droplet and hands it the cloud-init file,
# which creates the users, lays out /opt/sweetty, loads the firewall, and so on.
# Fill in cloud-init/user-data.local.yaml before applying.
#
# A cloud firewall is attached as the volumetric front line (the honeypot ports
# open to the world, management restricted to the operator), which is where
# edge DDoS protection belongs rather than in any application-level rate limit.

terraform {
  required_version = ">= 1.5"
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.0"
    }
  }
}

provider "digitalocean" {
  token = var.do_token
}

locals {
  # Cloud-init and the provider firewall share the same management values.
  config_file = "${path.module}/../cloud-init/user-data.local.yaml"
  user_data = replace(replace(
    file(fileexists(local.config_file) ? local.config_file : "${path.module}/../cloud-init/user-data.yaml"),
    "/(?m)^      OPERATOR_IP=.*$/", "      OPERATOR_IP=\"${var.operator_cidr}\""),
    "/(?m)^      ADMIN_SSH_PORT=.*$/", "      ADMIN_SSH_PORT=\"${var.admin_ssh_port}\""
  )
  portal_port   = regex("(?m)^      PORTAL_PORT=\"([0-9]+)\"$", local.user_data)[0]
  profile       = regex("(?m)^      SWEETTY_PROFILE=\"([a-z]+)\"$", local.user_data)[0]
  profiles      = jsondecode(file("${path.module}/ports.json"))
  service_ports = try(tolist(local.profiles[local.profile]), tolist([]))
  backend_ports = [for port in local.service_ports : tostring(tonumber(port) + 10000)]
  public_ports  = var.expose_decoys ? toset(local.service_ports) : toset([])
}

resource "digitalocean_tag" "perimeter" {
  name = "${var.hostname}-perimeter"
}

resource "digitalocean_droplet" "sweetty" {
  name      = var.hostname
  region    = var.region
  size      = var.droplet_size
  image     = "ubuntu-24-04-x64"
  ssh_keys  = var.ssh_key_fingerprints
  user_data = local.user_data

  lifecycle {
    precondition {
      condition     = length(local.service_ports) > 0 && !contains(concat(local.service_ports, local.backend_ports, [local.portal_port, "19000"]), var.admin_ssh_port) && !strcontains(local.user_data, "REPLACE_WITH_")
      error_message = "Use make setup to choose a concrete profile and public key. Reserve separate management, dashboard and service ports."
    }
  }

  # A honeypot is a box you are prepared to lose. Keep it isolated and tagged so
  # it never gets mistaken for something that serves real traffic.
  tags       = ["sweetty", "honeypot", "isolated", digitalocean_tag.perimeter.name]
  depends_on = [digitalocean_firewall.sweetty]
}

resource "digitalocean_firewall" "sweetty" {
  name = "${var.hostname}-fw"
  tags = [digitalocean_tag.perimeter.name]

  # Keep the decoys private until the operator verifies the first reboot.
  dynamic "inbound_rule" {
    for_each = local.public_ports
    content {
      protocol         = "tcp"
      port_range       = inbound_rule.value
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }

  # Management: real SSH, reachable only from the operator.
  inbound_rule {
    protocol         = "tcp"
    port_range       = var.admin_ssh_port
    source_addresses = [var.operator_cidr]
  }
  # First boot needs package mirrors. The host rules deny cleartext
  # egress after provisioning.
  outbound_rule {
    protocol              = "tcp"
    port_range            = "80"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  # Egress is intentionally narrow. The host needs DNS, the release pull (443),
  # and the log endpoint; the honeypot user itself gets nothing (nftables denies
  # it on the host). Cloud firewalls are coarse, so the on-host nftables ruleset
  # remains the authority; this is defence in depth.
  outbound_rule {
    protocol              = "udp"
    port_range            = "53"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "tcp"
    port_range            = "53"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "tcp"
    port_range            = "443"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "tcp"
    port_range            = var.log_port
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}
