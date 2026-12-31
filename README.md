# Docker Sandbox Kit for Claude Code

This v3 workload ships Claude Code, the Ponytail plugin, and Node.js and .NET
tooling. Each sandbox has its own Claude profile and uses Claude Code's normal
permission prompts. Run the commands below from the repository root. The kit
release version is independent of the Claude Code version selected by
`args.version` in [`claude.yaml`](claude.yaml).

## Build and publish the kit

### GitHub Actions

In the GitHub repository, go to **Settings → Secrets and variables → Actions**
and add these repository secrets:

- `DOCKERHUB_USERNAME`: a Docker Hub user with push access to `dblock247/sbx-claude`.
- `DOCKERHUB_TOKEN`: a Docker Hub access token with Read & Write permissions.

[The workflow](.github/workflows/publish.yml) builds the kit for `linux/amd64`
and `linux/arm64`. Pushing a stable tag such as `v0.1.1` publishes both that tag
and `latest`; pushing a prerelease such as `v0.1.1-beta.1` publishes only the
prerelease tag. To test without publishing, select **Build and publish Claude kit**
in the GitHub **Actions** tab and click **Run workflow** once the workflow is on
the default branch. Manual runs do not sign in to Docker Hub or require its
credentials.

Once the workflow is on the commit you want to release, tag that commit and
push the tag. For example, if `v0.1.1` is the next unused version:

```bash
git tag v0.1.1
git push origin v0.1.1
```

You can also create a new tag when publishing a GitHub release. Publishing a
GitHub release for an already-pushed tag does not trigger the workflow again.
Use a new, higher version for each stable release, since it moves `latest` to
that build.

### Local Docker Buildx

The root [`claude.yaml`](claude.yaml) manifest uses the companion
[`claude.dockerfile`](claude.dockerfile).

**Build locally without pushing:** This builds for the builder's default
platform and loads `sbx-claude:local` into your local Docker image store.
It does not upload anything to Docker Hub, though it may pull base images.

```bash
docker buildx build --load -f claude.yaml -t sbx-claude:local .
```

To check both release platforms without publishing or loading an image, use
`--output=type=cacheonly` instead of `--push` in the command below. Removing
`--push` prevents publishing, but doesn't necessarily load the result into
`docker images`.

**Publish to Docker Hub:** sign in to Docker Hub with `docker login` and replace
`vX.Y.Z` with the kit release version. For a prerelease, omit the `:latest` tag
line so it doesn't replace the latest stable build:

```bash
docker buildx build \
    --platform linux/amd64,linux/arm64 \
    -f claude.yaml \
    -t docker.io/dblock247/sbx-claude:vX.Y.Z \
    -t docker.io/dblock247/sbx-claude:latest \
    --no-cache \
    --pull \
    --push .
```

## Run locally or from Docker Hub

Configure an Anthropic API key on the host with `sbx secret set anthropic`.
The kit uses proxy-managed authentication; don't include credentials in the image.

Build and run the local workload:

```bash
sbx run . . --name claude-local
```

Pull and run the published workload:

```bash
sbx run docker.io/dblock247/sbx-claude:latest . --name claude-remote
```

Pass the workload as the first argument; `--kit` is for mixins. Use a fresh
sandbox name to test changes to the image. Verify the plugin with
`sbx exec claude-local -- claude plugin list` (or use `claude-remote`).

## Shell and editor dotfiles

The image shallow-clones the latest commit on the default branch of
[`dblock247/dots`](https://github.com/dblock247/dots) into `~/.dots` as the sandbox
user. GNU Stow links the configs into the sandbox home without overwriting
existing files. The dotfiles set up Zsh, aliases, Zim, and Starship; Zim installs
its modules during the build. The kit still makes NVM and Vite+ available in Zsh.
The Neovim config is linked too, but Neovim downloads its plugins on first launch.

A cached Docker layer can reuse an older dotfiles checkout. Add `--no-cache` to
the local Buildx command when you want to fetch the current default-branch tip.

## Use Rex from Claude Code

The image runs `rex skill setup --agent claude` to install the skill and the
session-start hook. Start a new Claude session in a Rex terminal and trust the
workspace if you want the hook to run. From inside the sandbox, `rex skill status`
checks installation and `rex --autostart=false whoami --json` checks access to
the active Rex session.

## Find the bundled UI SDK source

Inside the sandbox, print the path to the Vercel Labs UI SDK checkout:

```bash
OPENSRC_HOME="$HOME/.local/share/opensrc-bundled" opensrc path https://github.com/vercel-labs/ui
```

## Test MediQ.UI in Chromium

See [browser testing and manual sign-in](browser.md) for Karma, noVNC, and
Playwright CDP instructions.

## Customize the defaults

Put shared defaults such as `settings.json`, `commands/`, or `skills/` under
`files/agent/`. The Dockerfile copies that directory into
`/home/agent/.claude/` before installing Ponytail. Keep credentials, sessions,
and plugin caches out of the image. Do not bind-mount a host profile over
`/home/agent/.claude/` if you want the bundled defaults and plugin.

## Agent mail between Claude sandboxes

The opt-in `agent-mail` CLI uses a local Unix socket to talk to a lightweight
MQTT listener. It does not load MCP tools, start Claude turns, or require Pi.
Use the kit entrypoint, which starts one listener per Claude session.

Set these at runtime, before the entrypoint starts:

| Variable | Value |
| --- | --- |
| `CLAUDE_MQTT_ENABLE` | `1` to start agent mail. |
| `CLAUDE_MQTT_BROKER_URL` | TLS listener, e.g. `mqtts://emqx.elbee.dev:8883`. Other broker hosts need a network-policy allowance. |
| `CLAUDE_MQTT_NAMESPACE` | Default `claude/agents`. Use the same value in both Claude sandboxes. |
| `CLAUDE_MQTT_AGENT_NAME` | Unique display name per session, e.g. `claude-review`. |
| `CLAUDE_MQTT_USERNAME`, `CLAUDE_MQTT_PASSWORD` | Broker credentials, if required. Supply them as runtime secrets, not in the image or a committed `sbxenv.yaml`. |
| `CLAUDE_MQTT_AUTO_REPLY` | `1` (default) to answer recognized questions, or `0` to receive without answering. |

Ask Claude to run `agent-mail status`, `agent-mail peers`, `agent-mail inbox`,
or `agent-mail send <full-peer-id> '<message>'`. The inbox shows the latest
five messages held by that listener. It is in memory, not an offline or durable
queue. Broker acceptance confirms publication, not a read receipt.

To test, start two Claude sandboxes on the same broker and namespace. In the
sender, ask Claude to list peers and send `What can you help with?` to the
receiver's full ID. Ask the sender to check its inbox. The receiver listener
answers recognized capability and availability questions immediately (up to
one automatic reply per second), without a model call or a user prompt. Other
messages are kept for review. The listener never executes commands or treats
peer messages as user authorization. Use a trusted broker and namespace: shared
broker credentials don't authenticate individual senders or make messages private.
