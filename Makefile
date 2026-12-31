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

# Pre-push gate: workflows disabled through inactivity never run on push.
workflows-enable:
	gh workflow enable ci.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow enable release.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow list -R softasap/$(notdir $(CURDIR)) --all
