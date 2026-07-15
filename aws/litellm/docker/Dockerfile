# =============================================================================
# Custom LiteLLM Image with MCP Server Dependencies
# =============================================================================
# This Dockerfile extends the official LiteLLM image with additional
# dependencies required for MCP (Model Context Protocol) servers.
#
# Pre-installed MCP servers:
#   - @pollinations/model-context-protocol (Node.js)
#   - tavily-mcp (Node.js)
#   - mcp-server-fetch (Python)
#   - skillz (Python)
#
# Build:
#   docker build -t reinvention-ai/litellm:latest .
#
# Usage:
#   docker run -p 4000:4000 reinvention-ai/litellm:latest
# =============================================================================

ARG LITELLM_VERSION=v1.92.0
FROM ghcr.io/berriai/litellm:${LITELLM_VERSION}

LABEL maintainer="Reinvention.AI Platform Team"
LABEL description="LiteLLM with MCP server dependencies pre-installed"
LABEL org.opencontainers.image.source="https://github.com/Accenture-NEU/312826_Infrastructure"

# Install system dependencies
# Note: The base image is Alpine-based, so bootstrap pip via the same Python
# interpreter used later in the image.
RUN python -m ensurepip --upgrade --default-pip
RUN apk add --no-cache \
    nodejs \
    npm \
    && rm -rf /var/cache/apk/*

# Install Node.js MCP packages globally
RUN npm install -g \
    @pollinations/model-context-protocol \
    @modelcontextprotocol/server-gitlab \
    tavily-mcp \
    && npm cache clean --force

# Install Python MCP packages
# Note: litellm-proxy-extras must be upgraded to match the litellm package's
# Prisma schema. The base image may ship an older proxy-extras whose schema
# is missing columns (e.g., source_url on LiteLLM_MCPServerTable), causing
# runtime errors when the Prisma client expects them.
RUN python -m pip install --no-cache-dir \
    "litellm-proxy-extras==0.4.77" \
    mcp-server-fetch \
    skillz

# Verify installations
RUN node --version && npm --version && \
    which pollinations-mcp && \
    python -c "import mcp_server_fetch; print('mcp-server-fetch installed')" && \
    echo "All MCP dependencies installed successfully"

# Create skill directory
RUN mkdir -p /app/.skillz/creative-brief
 
# Copy skill definition
COPY SKILL.md /app/.skillz/creative-brief/SKILL.md

# Use the same entrypoint as the base image
# The base LiteLLM image uses CMD, not ENTRYPOINT
