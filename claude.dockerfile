ARG NODE_VERSION=26.7.0
ARG CLAUDE_VERSION=2.1.332

# Run the plugin installer on the builder's architecture, not under QEMU.
FROM --platform=$BUILDPLATFORM node:${NODE_VERSION}-bookworm-slim AS claude-plugins
ARG CLAUDE_VERSION
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/* \
    && npm install -g --allow-scripts=@anthropic-ai/claude-code \
        "@anthropic-ai/claude-code@${CLAUDE_VERSION}" \
    && install -d -o node -g node /home/agent /home/agent/.claude

ENV HOME=/home/agent DISABLE_TELEMETRY=1
USER node
WORKDIR /home/agent
COPY --chown=node:node files/agent/settings.json /home/agent/.claude/settings.json
RUN claude plugin marketplace add DietrichGebert/ponytail \
    && claude plugin install ponytail@ponytail --scope user

FROM docker/sandbox-templates:shell-docker

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG NODE_VERSION
ARG NVM_VERSION=v0.40.7
ARG DOTNET_CHANNEL=11.0
ARG PLAYWRIGHT_VERSION=1.66.0

ENV NVM_DIR=/home/agent/.nvm
ENV DOTNET_ROOT=/home/agent/.dotnet
ENV NPM_CONFIG_PREFIX=""
ENV HOME=/home/agent
ENV PATH="${HOME}/.local/bin:${NVM_DIR}/versions/node/v${NODE_VERSION}/bin:${DOTNET_ROOT}:${PATH}"
ENV SHELL=/usr/bin/zsh

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        fd-find \
        jq \
        libatomic1 \
        libnss3-tools \
        ripgrep \
        vim \
        zsh \
        iputils-ping \
        fonts-liberation \
        fonts-noto-core \
        fonts-noto-color-emoji \
        novnc \
        socat \
        websockify \
        x11vnc \
        xauth \
        xvfb \
    && curl -sS https://starship.rs/install.sh | sh -s -- --yes \
    && curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh -s -- --tarball \
    && rex version \
    && usermod --shell /usr/bin/zsh agent \
    && install -d -o agent -g agent /home/agent/workspace /home/agent/.claude \
        /home/agent/.local /home/agent/.local/bin /home/agent/.local/share \
        /home/agent/.local/state /home/agent/.docker /home/agent/.docker/sandbox \
        /home/agent/.docker/sandbox/locks \
    && install -d -m 0700 -o agent -g agent /home/agent/.chrome-profile

ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright \
    CHROME_BIN=/usr/local/bin/chromium
ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
    CURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt \
    REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt \
    NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt

USER agent
ENV IS_SANDBOX=1 \
    OPENSRC_HOME=/home/agent/.opensrc \
    DOTNET_ENVIRONMENT=Development \
    ASPNETCORE_ENVIRONMENT=Development
ARG CLAUDE_VERSION

RUN unset NPM_CONFIG_PREFIX npm_config_prefix \
    && mkdir -p "$NVM_DIR" \
    && curl -fsSL https://vite.plus | bash \
    && curl -fsSL \
        "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" \
        | PROFILE=/dev/null NODE_VERSION= bash \
    && source "$NVM_DIR/nvm.sh" \
    && nvm install "$NODE_VERSION" \
    && nvm alias default "$NODE_VERSION" \
    && nvm cache clear \
    && npm install -g --allow-scripts=@anthropic-ai/claude-code,esbuild,opensrc \
        typescript "@anthropic-ai/claude-code@${CLAUDE_VERSION}" opensrc \
        "playwright@${PLAYWRIGHT_VERSION}" \
    && git config --global user.name "Londre Blocker" \
    && git config --global user.email "londre.blocker@gmail.com" \
    && git config --global core.editor "vim" \
    && curl -fsSL https://dot.net/v1/dotnet-install.sh \
        -o /tmp/dotnet-install.sh \
    && bash /tmp/dotnet-install.sh \
        --channel "$DOTNET_CHANNEL" \
        --install-dir "$DOTNET_ROOT" \
    && rm /tmp/dotnet-install.sh \
    && sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended \
    && printf '\n[ -s "$NVM_DIR/nvm.sh" ] && source "$NVM_DIR/nvm.sh"\n' >> ~/.zshrc \
    && printf '\neval "$(starship init zsh)"\n' >> ~/.zshrc

USER root
RUN HOME=/root npx --yes "playwright@${PLAYWRIGHT_VERSION}" install --with-deps chromium \
    && browser=$(node -p "require('$(npm root -g)/playwright').chromium.executablePath()") \
    && test -x "$browser" \
    && ln -s "$browser" "$PLAYWRIGHT_BROWSERS_PATH/chromium-bin" \
    && chmod -R a+rX "$PLAYWRIGHT_BROWSERS_PATH" \
    && rm -rf /var/lib/apt/lists/*
COPY --chmod=0755 files/chromium files/sandbox-browser /usr/local/bin/
USER agent
RUN "$CHROME_BIN" --version

# Keep bundled sources visible when ~/.opensrc is bind-mounted.
RUN OPENSRC_HOME="$HOME/.local/share/opensrc-bundled" opensrc fetch https://github.com/vercel-labs/ui

# Install a reference copy; mounted projects manage their own dependencies.
RUN npm install --prefix "$HOME/.local/share/ui-sdk" --ignore-scripts \
        @ui-sdk/core @ui-sdk/react @ui-sdk/angular @ui-sdk/vue @ui-sdk/svelte @ui-sdk/solid @ui-sdk/web \
        'react@^19' 'react-dom@^19' '@angular/core@^21' \
    && npx --yes skills@latest add vercel-labs/ui --skill ui-sdk --global --agent claude-code --yes --copy --no-telemetry \
    && test -s "$HOME/.claude/skills/ui-sdk/SKILL.md"

COPY --chown=agent:agent files/agent/ /home/agent/.claude/
# The plugin registry records absolute paths; keep the same home in both stages.
# Copy only the shared settings and plugin data, not the native Claude binary.
COPY --from=claude-plugins --chown=agent:agent /home/agent/.claude/settings.json /home/agent/.claude/settings.json
COPY --from=claude-plugins --chown=agent:agent /home/agent/.claude/plugins/ /home/agent/.claude/plugins/

# Install the Rex hook after copying the final Claude settings.
RUN rex skill setup --agent claude \
    && test -s "$HOME/.claude/skills/rex/SKILL.md"

# Standalone MQTT listener and CLI; no MCP or Claude plugin dependency.
COPY --chown=agent:agent files/agent-mail/package.json files/agent-mail/package-lock.json /usr/local/share/claude-agent-mail/
RUN npm ci --prefix /usr/local/share/claude-agent-mail --omit=dev --ignore-scripts
COPY files/agent-mail/agents.ts files/agent-mail/settings.ts files/agent-mail/listener.ts /usr/local/share/claude-agent-mail/
COPY --chmod=0755 files/agent-mail/start-claude files/agent-mail/agent-mail /usr/local/share/claude-agent-mail/
RUN ln -s /usr/local/share/claude-agent-mail/agent-mail "$HOME/.local/bin/agent-mail"

WORKDIR /home/agent/workspace
ENTRYPOINT ["/usr/local/share/claude-agent-mail/start-claude"]
CMD []
