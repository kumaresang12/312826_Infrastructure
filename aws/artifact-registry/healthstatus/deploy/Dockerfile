# Build context: healthstatus/ root (run: docker build -f deploy/Dockerfile .)
# Stage 1: Build the React frontend
FROM node:20-alpine AS frontend-build

WORKDIR /build

COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci

COPY frontend/ .

# Build with base path and API URL pointing to same origin
ENV VITE_BASE_PATH=/healthstatus/
ENV VITE_API_BASE_URL=/healthstatus
RUN npm run build

# Stage 2: Production image with nginx + Python backend
FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    APP_ENV=production \
    LOG_LEVEL=INFO \
    API_ROOT_PATH=""

# Install nginx and wget (for health check in start script)
RUN apt-get update && \
    apt-get install -y --no-install-recommends nginx wget && \
    rm -rf /var/lib/apt/lists/*

# Install Python dependencies
WORKDIR /app/backend
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy backend application code
COPY backend/app/ ./app/

# Copy frontend build output
COPY --from=frontend-build /build/dist /usr/share/nginx/html

# Copy nginx config and startup script
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
RUN rm -f /etc/nginx/sites-enabled/default
COPY deploy/start.sh /start.sh
RUN chmod +x /start.sh

# Create non-root user for the backend process
RUN useradd --create-home --uid 10001 appuser

# Data directory with seed data (can be overridden by volume mount in ECS)
COPY deploy/seed-data/ /app/backend/data/
RUN chown -R appuser:appuser /app/backend/data

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=25s --retries=3 \
    CMD wget -q --spider http://127.0.0.1:8080/healthstatus/health || exit 1

CMD ["/start.sh"]
