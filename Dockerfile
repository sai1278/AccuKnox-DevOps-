# Lightweight Debian base image matching documented apt package dependencies
FROM debian:bookworm-slim

# Metadata labels following OCI image conventions
LABEL org.opencontainers.image.title="wisecow" \
      org.opencontainers.image.description="Wisecow ASCII cow wisdom HTTP server" \
      org.opencontainers.image.source="https://github.com/nyrahul/wisecow"

# Avoid interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Include /usr/games so fortune and cowsay are resolvable via PATH
ENV PATH="/usr/games:${PATH}"

# Install runtime dependencies:
# - bash: script interpreter
# - fortune-mod + fortunes-min: generates random quotes (fortunes-min provides quote databases)
# - cowsay: renders ASCII cow around quotes
# - netcat-openbsd: provides nc with -lN support required by wisecow.sh
# - tini: lightweight init process for clean PID 1 signal handling and zombie reaping
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      bash \
      fortune-mod \
      fortunes-min \
      cowsay \
      netcat-openbsd \
      tini && \
    rm -rf /var/lib/apt/lists/*

# Create a dedicated non-root user and group (fixed UID/GID for Kubernetes securityContext)
RUN groupadd --gid 10001 wisecow && \
    useradd --uid 10001 --gid 10001 --shell /usr/sbin/nologin --no-create-home wisecow

# Install application script outside the writable runtime directory so Kubernetes
# can mount an emptyDir over WORKDIR without hiding wisecow.sh
COPY wisecow.sh /usr/local/bin/wisecow.sh

# Normalize CRLF -> LF defensively (for Windows build contexts) and ensure executable bit
RUN sed -i 's/\r$//' /usr/local/bin/wisecow.sh && \
    chmod 0755 /usr/local/bin/wisecow.sh

# Create a dedicated writable directory for the "response" named pipe (FIFO)
RUN mkdir -p /var/run/wisecow && \
    chown -R 10001:10001 /var/run/wisecow

WORKDIR /var/run/wisecow

# Run container as non-root user
USER 10001:10001

# Document the listening TCP port defined in wisecow.sh
EXPOSE 4499

# Use tini as PID 1 and execute the original Wisecow startup script
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/wisecow.sh"]
