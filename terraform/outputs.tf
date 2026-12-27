output "sweetty_ipv4" {
  description = "Public IPv4 of the honeypot host."
  value       = digitalocean_droplet.sweetty.ipv4_address
}

output "admin_ssh" {
  description = "How to reach real SSH (allowed only from operator_cidr)."
  value       = "ssh -p ${var.admin_ssh_port} deploy@${digitalocean_droplet.sweetty.ipv4_address}"
}

output "portal_tunnel" {
  description = "Forward the loopback dashboard over management SSH."
  value       = "ssh -p ${var.admin_ssh_port} -N -L 8888:127.0.0.1:${local.portal_port} deploy@${digitalocean_droplet.sweetty.ipv4_address}"
}

output "portal_url" {
  description = "Open after starting the tunnel."
  value       = "http://localhost:8888"
}

output "public_decoy_ports" {
  description = "Public TCP ports allowed by the provider firewall."
  value       = local.public_ports
}
