# SweeTTY instance-template helpers.
#
# Most real work happens on the honeypot host (provision.sh, deploy.sh). These
# targets are thin convenience wrappers plus the local checks that gate a
# commit. Pass TAG=vX.Y.Z to deploy.

SHELL := /bin/bash
ENV_FILE ?= sweetty.instance.env
SLOTDEPLOY_CONFIG ?= deploy/slotdeploy.yaml

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}'

.PHONY: setup
setup: ## Generate private cloud-init user-data for a new Ubuntu VM
	@python3 scripts/setup.py

.PHONY: doctor
doctor: ## Check saved user-data and deployment pins offline before first boot
	@python3 scripts/setup.py --doctor

.PHONY: access
access: ## Recover the SSH and dashboard commands from your local setup
	@python3 scripts/setup.py --access

.PHONY: check
check: check-emdash lint preflight-check hardening-check egress-check surface-check firewall-check haproxy-check ## Run every local gate (CI runs this)

.PHONY: check-emdash
check-emdash: ## Fail if an em dash appears in any tracked file
	@if git grep -nIF "$$(printf '\342\200\224')" -- .; then \
		echo "em dash found in a tracked file; remove it"; exit 1; \
	else \
		echo "no em dash in tracked files"; \
	fi

.PHONY: lint
lint: ## Shellcheck the scripts when shellcheck is installed
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck bootstrap.sh provision/check-guards.sh provision/check-ssh.sh scripts/check-guards-test.sh scripts/check-verification.sh scripts/check-setup.sh scripts/check-preflight.sh scripts/verify-instance.sh provision/preflight.sh provision/provision.sh provision/render-nftables.sh provision/render-surface.sh deploy/deploy.sh deploy/verify-asset.sh scripts/check-hardening.sh scripts/check-egress.sh scripts/check-surface.sh; \
	else \
		echo "shellcheck not installed; skipping (CI runs it)"; \
	fi

.PHONY: preflight-check
preflight-check: ## Check key, pin, operator and port validation
	@scripts/check-preflight.sh
	@scripts/check-setup.sh
	@scripts/check-verification.sh
	@scripts/check-guards-test.sh

.PHONY: hardening-check
hardening-check: ## Assert the systemd units keep their hardening directives
	@scripts/check-hardening.sh

.PHONY: egress-check
egress-check: ## Assert the rendered firewall denies the sweetty user's egress
	@scripts/check-egress.sh

.PHONY: surface-check
surface-check: ## Assert every service profile renders coherently
	@scripts/check-surface.sh

.PHONY: firewall-check
firewall-check: ## Render and syntax-check the nftables ruleset (needs nft)
	@if command -v nft >/dev/null 2>&1; then \
		tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		for profile in web edge infra legacy ftp lab full; do \
			INSTANCE_ENV=sweetty.instance.env.example OUTPUT="$$tmp" SWEETTY_PROFILE=$$profile provision/render-nftables.sh && nft -c -f "$$tmp" || exit 1; \
		done; \
		echo "nftables rulesets are valid"; \
	else \
		echo "nft not installed; skipping (run on the host or in CI)"; \
	fi

.PHONY: haproxy-check
haproxy-check: ## Syntax-check the optional HAProxy config (needs haproxy)
	@if command -v haproxy >/dev/null 2>&1; then \
		tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		for profile in web edge infra legacy ftp lab full; do \
			SWEETTY_PROFILE=$$profile TOPOLOGY=haproxy provision/render-surface.sh haproxy > "$$tmp"; \
			haproxy -c -f "$$tmp" || exit 1; \
		done; \
		echo "haproxy configs are valid"; \
	else \
		echo "haproxy not installed; skipping (run on the host or in CI)"; \
	fi

.PHONY: provision
provision: ## Provision the host (run ON the host, as root)
	sudo INSTANCE_ENV=$(ENV_FILE) provision/provision.sh

.PHONY: deploy
deploy: ## Deploy a pinned release: make deploy TAG=v0.3.0
	@test -n "$(TAG)" || { echo "set TAG=vX.Y.Z (never 'latest')"; exit 1; }
	deploy/deploy.sh $(TAG)
	@INSTANCE_ENV="$(ENV_FILE)" EXPECTED_TAG="$(TAG)" scripts/verify-instance.sh

.PHONY: verify
verify: ## Verify the active slot and the public and backend service layout
	@INSTANCE_ENV="$(ENV_FILE)" scripts/verify-instance.sh

.PHONY: rollback
rollback: ## Roll back to the previously active slot
	slotdeploy rollback --config $(SLOTDEPLOY_CONFIG)
	@INSTANCE_ENV="$(ENV_FILE)" scripts/verify-instance.sh

.PHONY: status
status: ## Show the active slot and deployed release
	slotdeploy status --config $(SLOTDEPLOY_CONFIG)
