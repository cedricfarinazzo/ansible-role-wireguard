# Define supported distributions
SUPPORTED_DISTROS := debian13 ubuntu2404 ubuntu2604
DEFAULT_DISTRO := debian13
SCENARIOS := wg-quick peers hub-spoke options absent failure check

.PHONY: molecule-test molecule-test-all lint help check-prereqs test $(addprefix molecule-test-,$(SCENARIOS))

help:
	@echo "Available targets:"
	@echo "  molecule-test              - Run the default scenario on $(DEFAULT_DISTRO)"
	@echo "  test                       - Alias for molecule-test"
	@echo "  molecule-test-all          - Run the default scenario on every supported distribution, in parallel"
	@echo "  molecule-test-<distro>     - Run the default scenario on one distribution"
	@echo "  molecule-test-wg-quick     - The mesh on wg-quick, a peer change applied live"
	@echo "  molecule-test-peers        - Peers removed and added live, the other tunnels kept"
	@echo "  molecule-test-hub-spoke    - Spokes behind NAT dial a hub; allowed_ips enforced"
	@echo "  molecule-test-options      - MTU, keepalive, fwmark, preshared key, routes, two interfaces, key rotation"
	@echo "  molecule-test-absent       - Interfaces and files removed, the key on request"
	@echo "  molecule-test-failure      - Bad inputs refused, nothing written"
	@echo "  molecule-test-check        - Check mode on fresh hosts: nothing written"
	@echo "  lint                       - Run ansible-lint"
	@echo ""
	@echo "Supported distributions:"
	@for distro in $(SUPPORTED_DISTROS); do \
		echo "  - $$distro"; \
	done

molecule-test: check-prereqs
	./run-tests.sh $(DEFAULT_DISTRO)

test: molecule-test

molecule-test-all: check-prereqs
	./run-tests.sh $(SUPPORTED_DISTROS)

$(addprefix molecule-test-,$(SCENARIOS)): molecule-test-%: check-prereqs
	./run-tests.sh -s $* $(DEFAULT_DISTRO)

molecule-test-%: check-prereqs
	./run-tests.sh $*

lint:
	ansible-lint

check-prereqs:
	@command -v ansible >/dev/null 2>&1 || { echo "Ansible is not installed"; exit 1; }
	@command -v docker >/dev/null 2>&1 || { echo "Docker is not installed"; exit 1; }
