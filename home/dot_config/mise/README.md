# `mise` global config

See [Global and system config](https://mise.jdx.dev/configuration.html#global-config).

## Notes

- Fast-moving best practices for `mise` + `uv` + Python. See [Python](https://mise.jdx.dev/lang/python.html)

> `uv` can still choose a Python it downloaded itself over the one mise installed. To make `uv sync` and `uv run` use mise's interpreter, set `UV_PYTHON` to its path:

```TOML
[tools]
python = "3.14"

[env]
UV_PYTHON = { value = "{{ tools.python.path }}", tools = true }
```

> `python.uv_venv_auto = true` warns since mise 2026.7.0 and is removed in 2027.7.0. Use `"source"` or `"create|source"`. Besides creating and activating the environment, `true` exports `UV_PYTHON` set to only the Python version number; use the `UV_PYTHON` recipe above to point uv at mise's interpreter.

See also [`uv` projects (`python.uv_venv_auto`)](https://mise.jdx.dev/lang/python.html#uv-projects).

- Stop reading version files for Python, because `uv` manages `.python-version`

```TOML
[settings]
idiomatic_version_file_enable_tools = ["python"]
```

See [Idiomatic version files](https://mise.jdx.dev/dev-tools/versions.html#idiomatic-version-files)

- For [`pypi` backend](https://mise.jdx.dev/dev-tools/backends/pypi.html#pypi-backend), recent `mise` uses `pypi` not `pipx` (though both resolve to the same tool). When backend alias is inconsistent across `mise` configs, `mise` will install two duplicate tools: `installs/pipx-*/` and `installs/pypi-*/`. Switching to one in all configs will remove one on next `mise prune`:

> The `pipx:` prefix still works, and existing configurations do not need to change. However, `pypi:black` and `pipx:black` are different tools to mise: switching the prefix installs a separate copy and adds a separate lockfile entry. mise keeps an explicit `pipx:` name in output and lockfiles.

See [Using pipx instead of uv](https://mise.jdx.dev/dev-tools/backends/pypi.html#using-pipx).

- Disabling OpenSpec telemetry prevents network requests and speeds up OpenSpec at the cost of "new version" update checks.

> The CLI stores your anonymous id and whether the first-run notice was shown. Set `telemetry.enabled` to `false` to disable telemetry. You can also opt out with `OPENSPEC_TELEMETRY=0` or `DO_NOT_TRACK=1` in your environment.

See [OpenSpec telemetry](https://openspec.dev/docs/configuration/config-json#telemetry).
