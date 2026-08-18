FROM node:20-slim

RUN apt-get update && apt-get install -y --no-install-recommends git curl \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

    RUN npm install -g @anthropic-ai/claude-code

# Create a directory for the volume, initialize the file there, and symlink it
RUN mkdir -p /root/claude-state && \
    echo '{}' > /root/claude-state/.claude.json && \
    ln -s /root/claude-state/.claude.json /root/.claude.json

WORKDIR /workspace
CMD ["bash"]