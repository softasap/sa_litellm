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

## Development and testing

```shell
make init                                  # poetry install
make molecule-libvirt                      # full test, VM scenarios (default)
make molecule-libvirt-converge             # converge-only iteration gate
make molecule-source-libvirt               # source-mode scenario
make molecule-source-libvirt-converge
make molecule-docker                       # nested-docker CI scenario
```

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
