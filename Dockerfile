# Multi-stage Dockerfile for Emberwatch: Ashen Veil Dedicated Server (Godot 4.8 headless)

FROM debian:bookworm-slim AS builder

ARG GODOT_VERSION=4.8
ARG GODOT_TAG=4.8-stable

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    unzip \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /tmp/godot.zip \
      "https://github.com/godotengine/godot/releases/download/${GODOT_TAG}/Godot_v${GODOT_TAG}_linux.x86_64.zip" \
    && unzip -q /tmp/godot.zip -d /tmp \
    && mv "/tmp/Godot_v${GODOT_TAG}_linux.x86_64" /usr/local/bin/godot \
    && chmod +x /usr/local/bin/godot \
    && rm -f /tmp/godot.zip

WORKDIR /app
COPY . /app

# Pre-import project class cache cleanly into .godot/ so startup is immediate
RUN godot --headless --path /app --import --quit


FROM debian:bookworm-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    libfontconfig1 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -m -d /home/emberwatch -s /usr/sbin/nologin emberwatch \
    && mkdir -p /data/characters \
    && chown -R emberwatch:emberwatch /data

COPY --from=builder /usr/local/bin/godot /usr/local/bin/godot
COPY --from=builder --chown=emberwatch:emberwatch /app /app

WORKDIR /app
USER emberwatch

ENV PORT=7777 \
    MAX_CLIENTS=16 \
    TICK_RATE_HZ=20 \
    HEALTH_PORT=8080 \
    USE_WEBSOCKET=1 \
    CHAR_STORE_DIR=/data/characters

EXPOSE 7777/tcp 7777/udp 8080/tcp
VOLUME ["/data/characters"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${HEALTH_PORT}/healthz" || exit 1

ENTRYPOINT ["/bin/sh", "-c", "exec godot --headless --path /app -- --server --port=${PORT} --max-clients=${MAX_CLIENTS} --tick-rate=${TICK_RATE_HZ} --health-port=${HEALTH_PORT} --char-store=${CHAR_STORE_DIR}"]
