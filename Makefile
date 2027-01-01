init:
	poetry install

# Default libvirt-backed test (KVM/QEMU) — docker install mode inside VMs.
# Requires vagrant + vagrant-libvirt.
molecule-libvirt:
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule test -s default

molecule-libvirt-converge:
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule converge -s default

# Source-install scenario (venv + systemd unit), libvirt-backed.
molecule-source-libvirt:
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule test -s source

molecule-source-libvirt-converge:
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule converge -s source

# CI scenario (nested docker) — GH runners have no KVM.
molecule-docker:
	ansible-galaxy collection install community.docker
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule test -s docker

# DB scenario (nested docker + postgres sidecar, Ubuntu 26.04): proves
# virtual-key creation + usage with the database enabled. Real upstream
# call only when OPENROUTER_API_KEY is in the runner env. Sequence docker
# scenarios — never run molecule docker runs in parallel on this host.
molecule-docker-db:
	ansible-galaxy collection install community.docker
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule test -s db

# DB scenario for the NATIVE install path (source-mode litellm under
# systemd + host-local postgres via the softasap.sa_postgres role, pinned
# to the local sibling through the scenario roles symlink). Ubuntu 26.04
# docker-driver instance (real systemd via the safe cgroup recipe); no
# nested docker involved. Community.postgresql collection comes from
# molecule/requirements.yml (galaxy dependency step).
molecule-docker-db-native:
	MOLECULE_TEST_ROLE=$(notdir $(CURDIR)) poetry run molecule test -s db-native

# Pre-push gate: workflows disabled through inactivity never run on push.
workflows-enable:
	gh workflow enable ci.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow enable release.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow list -R softasap/$(notdir $(CURDIR)) --all
