init:
	poetry install

# Shell into the molecule instance for SCENARIO (ssh on vagrant scenarios,
# docker exec on docker ones). Usage: make vagrant-login [SCENARIO=source]
SCENARIO ?= default
vagrant-login:
	poetry run molecule login -s $(SCENARIO)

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

# Galaxy release automation. API key lives in the pass backend and is synced
# to the GitHub repo secret GALAXY_API_KEY (used by .github/workflows/release.yml).
galaxy-secret:
	pass show psst/softasap/ansible/galaxy_api_key | gh secret set GALAXY_API_KEY -R softasap/$(notdir $(CURDIR))

galaxy-secret-check:
	gh secret list -R softasap/$(notdir $(CURDIR)) | grep -q GALAXY_API_KEY && echo "GALAXY_API_KEY present" || (echo "GALAXY_API_KEY missing — run: make galaxy-secret"; exit 1)

# Pre-push gate: workflows disabled through inactivity never run on push.
workflows-enable:
	gh workflow enable ci.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow enable release.yml -R softasap/$(notdir $(CURDIR)) || true
	gh workflow list -R softasap/$(notdir $(CURDIR)) --all

# Push-triggered workflows don't fire on enable alone — empty commit does.
ci-trigger:
	git commit --allow-empty -m "chore: trigger CI" && git push origin HEAD
