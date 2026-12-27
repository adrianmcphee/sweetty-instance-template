variable "do_token" {
  description = "DigitalOcean API token. Pass via TF_VAR_do_token or a tfvars file, never commit it."
  type        = string
  sensitive   = true
}

variable "hostname" {
  description = "Droplet name."
  type        = string
  default     = "sweetty-sensor"
}

variable "region" {
  description = "DigitalOcean region slug."
  type        = string
  default     = "ams3"
}

variable "droplet_size" {
  description = "Droplet size slug. A honeypot is light; the smallest current size is plenty."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "ssh_key_fingerprints" {
  description = "Fingerprints of SSH keys already uploaded to DigitalOcean, for first-boot root access."
  type        = list(string)
  default     = []
}

variable "operator_cidr" {
  description = "The only source allowed to reach management (real SSH). An explicit IPv4 host or network in CIDR form."
  type        = string
  validation {
    condition     = can(cidrnetmask(var.operator_cidr)) && !can(regex("/0+$", var.operator_cidr)) && !startswith(var.operator_cidr, "203.0.113.10/")
    error_message = "Supply your operator IPv4 CIDR, never a wildcard or example address."
  }
}

variable "admin_ssh_port" {
  description = "Non-standard port the real sshd listens on (port 22 is the honeypot). Also injected into cloud-init."
  type        = string
  default     = "61022"
  validation {
    condition     = can(regex("^[1-9][0-9]{0,4}$", var.admin_ssh_port)) && try(tonumber(var.admin_ssh_port) <= 65535, false) && !contains(["8888", "19000"], var.admin_ssh_port)
    error_message = "Use one valid admin port outside the portal and stats ports."
  }
}

variable "log_port" {
  description = "Port of the off-host log collector, allowed outbound. Must match the port in LOG_ENDPOINT."
  type        = string
  default     = "6514"
}

variable "expose_decoys" {
  description = "Open only the selected profile after verifying the first boot and reboot."
  type        = bool
  default     = false
}
