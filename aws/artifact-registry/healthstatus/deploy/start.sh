#!/bin/sh
set -e

cleanup() {
    code="${1:-1}"
    echo "Shutting down..."
    kill "$UVICORN_PID" "$NGINX_PID" 2>/dev/null || true
    exit "$code"
}

trap 'cleanup 0' TERM INT

echo "Starting FastAPI backend on port 8000..."
cd /app/backend
uvicorn app.main:app --host 127.0.0.1 --port 8000 &
UVICORN_PID=$!

echo "Waiting for backend..."
for i in $(seq 1 30); do
    if ! kill -0 "$UVICORN_PID" 2>/dev/null; then
        echo "ERROR: uvicorn exited prematurely"
        exit 1
    fi

    if wget -q -O /dev/null http://127.0.0.1:8000/api/health 2>/dev/null; then
        echo "Backend is ready."
        break
    fi

    if [ "$i" = "30" ]; then
        echo "ERROR: backend did not become ready in 30 seconds"
        cleanup
    fi

    sleep 1
done

echo "Starting nginx..."
nginx -g "daemon off;" &
NGINX_PID=$!

# Monitor both processes — if either exits, kill the other
while true; do
    if ! kill -0 "$UVICORN_PID" 2>/dev/null; then
        echo "ERROR: uvicorn exited unexpectedly"
        cleanup
    fi

    if ! kill -0 "$NGINX_PID" 2>/dev/null; then
        echo "ERROR: nginx exited unexpectedly"
        cleanup
    fi

    sleep 2
done
