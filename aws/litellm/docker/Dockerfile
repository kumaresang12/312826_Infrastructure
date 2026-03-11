# LiteLLM Enterprise Edition with embedded configuration
# Enterprise features: SSO, Audit Logs, JWT Auth, Advanced Analytics, Team Management
FROM ghcr.io/berriai/litellm:main-latest
 
# Install node and npm using Alpine package manager
RUN apk add --no-cache nodejs npm
 
# Install MCP tools globally
RUN npm install -g @pollinations/model-context-protocol \
&& npm install -g tavily-mcp
 
# Install python packages
RUN pip install mcp-server-fetch skillz
 
# Create skill directory
RUN mkdir -p /app/.skillz/creative-brief
 
# Copy skill definition
COPY SKILL.md /app/.skillz/creative-brief/SKILL.md
 
# Copy LiteLLM config
COPY config.yaml /app/config/config.yaml
 
# Expose port
EXPOSE 4000
 
# Default command
CMD ["--config", "/app/config/config.yaml", "--port", "4000", "--num_workers", "1"]