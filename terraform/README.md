# Terraform (optional)

A minimal, single-file example that stands up one honeypot host. It is optional:
if you create hosts another way, ignore this directory and feed
`cloud-init/user-data.yaml` to your provider directly.

It provisions one DigitalOcean droplet plus a cloud firewall, hands the droplet
the cloud-init file, and lets first-boot provisioning do the rest. Swapping in
another provider is a small edit (the droplet and firewall resources); the
cloud-init contract is provider-independent.

## Use

```sh
cd terraform
cp terraform.tfvars.example terraform.tfvars   # edit it (gitignored)
export TF_VAR_do_token="dop_v1_..."            # keep the token out of files
(cd .. && make setup)  # skip if you already generated user-data
terraform init
terraform apply
```

Terraform takes `operator_cidr` and `admin_ssh_port` from the variables and
uses them for both cloud-init and the cloud firewall. These two settings
override the wizard. Use a unique hostname for each sensor so the perimeter
tag belongs to that instance. Terraform creates the tag and firewall before
the droplet. Only the operator can reach SSH during setup.

1. Leave `expose_decoys = false` for the first apply. Use the SSH port and
   tunnel from Terraform outputs. Check the first boot and reboot as in the
   main README.
2. Set `expose_decoys = true` in your private variables file. Confirm the
   plan adds only the TCP ports printed by the wizard, then apply again.
   Check `public_decoy_ports` against those ports. Port 22 belongs to the decoy.
3. For an existing installation, review the plan before applying. The default
   closes public decoys. Changing droplet user-data can cause replacement.
   An older user-data file with `random` needs a concrete profile.

## Two firewalls, on purpose

The cloud firewall here and the on-host nftables ruleset are both present by
design, and they do different jobs:

- The **cloud firewall** is the volumetric front line: it absorbs floods at the
  provider edge, which is where that belongs, and never throttles application
  traffic.
- The **on-host nftables ruleset** is the authority on policy: it denies the
  honeypot user all egress, logs surprise outbound attempts, and is what you can
  reason about precisely.

Keep both. The cloud firewall is coarse and the host ruleset is exact; together
they are belt and braces.

## Keep state out of git

`.gitignore` already excludes `*.tfstate*`, `.terraform/`, and `*.tfvars` (except
the example). Terraform state can contain sensitive values; do not commit it.
Use a remote backend for anything beyond a throwaway.
