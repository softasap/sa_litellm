# softasap.sa_litellm

[LiteLLM](https://docs.litellm.ai/) proxy gateway - an OpenAI-compatible
gateway in front of your LLM providers (OpenRouter, OpenAI, Anthropic, ...).
Installs in one of two modes:

- **docker** (default): runs the pinned `ghcr.io/berriai/litellm` image with
  the config mounted read-only. Bring your own docker engine via
  [softasap.sa_docker](https://galaxy.ansible.com/softasap/sa-docker) - this
  role has no dependency on it (the source mode needs no docker).
- **source**: a python venv (`litellm[proxy]`) behind a systemd unit.

## Requirements

- ansible >= 2.18, Debian/Ubuntu target (Ubuntu jammy/noble, Debian bookworm/trixie).
- docker mode: a docker engine (e.g. `softasap.sa_docker`).
- source mode: `python3` + `python3-venv`.

## Role defaults

```yaml
litellm_install_mode: docker              # docker | source
litellm_config_dir: /etc/litellm
litellm_config_file: /etc/litellm/config.yaml
litellm_master_key: ""                    # empty = generate once + store in master_key file
litellm_master_key_file: /etc/litellm/master_key
litellm_port: 4000
litellm_bind_address: 0.0.0.0
litellm_container_name: litellm
litellm_docker_image: ghcr.io/berriai/litellm
litellm_docker_tag: v1.108.35             # pinned release
litellm_env: {}                           # env passthrough for BOTH modes, e.g. OPENROUTER_API_KEY
litellm_model_list:                       # openrouter example, shipped as the default
  - model_name: openrouter-test
    litellm_params:
      model: openrouter/meta-llama/llama-3.1-8b-instruct
      api_key: os.environ/OPENROUTER_API_KEY
litellm_general_settings: {master_key: os.environ/LITELLM_MASTER_KEY}
litellm_litellm_settings: {drop_params: true}
litellm_source_venv: /opt/litellm/venv    # source mode only
```

## Example playbook

```yaml
- hosts: llm_gateway
  roles:
    - role: softasap.sa_litellm
      vars:
        litellm_env:
          OPENROUTER_API_KEY: "{{ lookup('env', 'OPENROUTER_API_KEY') }}"
        litellm_model_list:
          - model_name: openrouter-test
            litellm_params:
              model: openrouter/meta-llama/llama-3.1-8b-instruct
              api_key: os.environ/OPENROUTER_API_KEY
```

The gateway then answers the OpenAI API shape:

```shell
curl http://$HOST:4000/v1/chat/completions \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model": "openrouter-test", "messages": [{"role": "user", "content": "hi"}]}'
```

## Master key retrieval

If you leave `litellm_master_key` empty, the role generates a key once
(`sk-` + 48 hex chars) and stores it root-only at
`/etc/litellm/master_key` - the retrieval point for remote clients:

```shell
ssh gateway 'sudo cat /etc/litellm/master_key'
```

If you supply a value, the role uses it verbatim and mirrors it to the same
file. Either way it is injected as `LITELLM_MASTER_KEY` (docker env or
systemd `EnvironmentFile`) and referenced in the config via
`os.environ/LITELLM_MASTER_KEY` - the config file itself holds no secret.

## NO-DB limits (current default deployment)

The role runs LiteLLM **without a database** (master-key auth only). Known
limits of the no-DB mode:

- **No virtual keys** - `/key/generate` needs a database; all clients share
  the master key.
- **Budgets unenforced** - spend/budget tracking needs the DB; configure
  spending limits at your provider instead.
- `/health/readiness` reports `db: "Not connected"` - that is the expected
  no-DB body, not an error.

Postgres wiring (`litellm_database_url`) is a planned future variable.

## Optional database (virtual keys, teams, budgets)

Set `litellm_database_enabled: true` to give LiteLLM a postgres backing
store. Everything stays OFF (and byte-identical to the plain deployment)
until you do. The postgres provisioner follows the install mode:

- **docker mode** (default): the role also runs a `postgres:17-alpine`
  sidecar container (`litellm-postgres`, named volume
  `litellm-postgres-data`, healthcheck-waited) on a dedicated docker
  network `litellm-db`, and wires `DATABASE_URL` into the proxy container
  env. Postgres is reachable only on that network — it is not published
  to the host.
- **source mode**: the role applies [softasap.sa_postgres](https://galaxy.ansible.com/softasap/sa-postgres)
  on the host (conditional runtime include — not a meta dependency, since
  role dependencies cannot be `when`-guarded) with
  `option_create_app_user: true`, creating the database and user below,
  plus password auth on localhost. Install the role from galaxy alongside
  this one (`ansible-galaxy install softasap.sa-postgres`); point at your
  own database instead by overriding the URL.
- **python caveat (source mode + DB)**: prisma-client-py is archived
  (0.15.0 final) and its generated client cannot import on python 3.14+
  (the annotation evaluation of the generated types module never
  terminates). On hosts whose default `python3` is 3.14 (Ubuntu 26.04),
  build the venv with an older interpreter — install `python3.13`
  (deadsnakes PPA) and set `litellm_source_python_bin: python3.13`.
  The docker mode ships its own pre-generated client and is unaffected.

Interface:

```yaml
litellm_database_enabled: true
litellm_database_name: litellm
litellm_database_user: litellm
litellm_database_password: ""            # empty = generate once + store
                                         # in /etc/litellm/database_password (0600)
# composed into litellm_database_url when left at its default:
litellm_database_host: litellm-postgres  # docker mode; source mode: localhost
litellm_database_port: 5432
# litellm_database_url: postgresql://user:pass@host:5432/litellm  # full override
```

The URL lands in the proxy env (docker) or the 0600 systemd
`EnvironmentFile` (source). The config file gets
`general_settings.database_url: os.environ/DATABASE_URL` when enabled —
like the master key, the config file itself holds no secret. A
role-generated `DATABASE_URL` wins over a `litellm_env` passthrough of
the same variable.

Virtual keys once the DB is connected:

```shell
# create a key (admin = master key)
VK=$(curl -s http://$HOST:4000/key/generate \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d '{"key_alias": "ci"}' | jq -r .key)

# use it exactly like the master key
curl http://$HOST:4000/v1/chat/completions \
  -H "Authorization: Bearer $VK" \
  -d '{"model": "openrouter-test", "messages": [{"role": "user", "content": "hi"}]}'
```

Keys persist in postgres (`LiteLLM_VerificationModel`) and keep working
across proxy restarts; `/health/readiness` reports the DB as connected.
Keys created before the database was enabled: none exist (no-DB mode has
no keys), so enabling the DB never invalidates an existing client.

The dedicated acceptance scenarios: `molecule/db` (Ubuntu 26.04, docker
driver, dockerized postgres sidecar — the primary GOLD: creates a virtual
key, asserts its row in postgres via SQL, calls a completion with it,
restarts the proxy and calls again, checks a garbage key is rejected with
401) and `molecule/db-native` (Ubuntu 26.04, source install + host-local
postgres via softasap.sa_postgres, same proof shape against the native
postgres).

## Development and testing

```shell
make init                                  # poetry install
make molecule-libvirt                      # full test, VM scenarios (default)
make molecule-libvirt-converge             # converge-only iteration gate
make molecule-source-libvirt               # source-mode scenario
make molecule-source-libvirt-converge
make molecule-docker                       # nested-docker CI scenario
make molecule-docker-db                    # DB scenario (postgres sidecar + virtual keys)
make molecule-docker-db-native             # DB scenario, native path (sa_postgres)
```

The scenario matrix covers the four deployment shapes, all on Ubuntu
26.04: `docker` (dockerized litellm, no DB), `db` (dockerized litellm +
dockerized postgres), `source` (native litellm under systemd, no DB) and
`db-native` (native litellm under systemd + native postgres via
softasap.sa_postgres). The `default` scenario additionally exercises the
docker install mode on the broader VM matrix (ubuntu2404, debian13).

The VM scenarios (default, source) run on vagrant/libvirt; the docker
scenario is the GitHub CI suite (no KVM on runners). Supply a real
`OPENROUTER_API_KEY` in the environment before running molecule to unlock
the real end-to-end completion check; without it, verification skips that
step and falls back to the `sk-or-dummy` placeholder.

## Usage in molecule scenarios of dependent roles

See `molecule/` for the three scenarios; converge plays pass
`role_under_test` via `${MOLECULE_TEST_ROLE:-role_under_test}` so the role
name is never hardcoded.

## Copyright and license

Copyright 2026 [softasap](http://www.voronenko.info/), MIT license (see LICENSE).
