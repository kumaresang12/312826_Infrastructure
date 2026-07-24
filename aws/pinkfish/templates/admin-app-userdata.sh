#!/bin/bash
set -euo pipefail

# =============================================================================
# Pinkfish Admin App — EC2 bootstrap script
# Installs Node.js and prepares the environment. The admin-app zip is
# uploaded manually via SCP after instance creation.
# =============================================================================

exec > >(tee /var/log/admin-app-bootstrap.log) 2>&1
echo "=== Admin app bootstrap started at $(date -u) ==="

# --- System packages ---
dnf module enable nodejs:22 -y
dnf install -y nodejs npm unzip jq

# --- Create app directory ---
APP_DIR="/opt/pinkfish-admin-app"
mkdir -p "$APP_DIR"
chown ec2-user:ec2-user "$APP_DIR"

# --- Retrieve JWT keys from SSM (with retry) ---
mkdir -p "$APP_DIR/keys"

fetch_ssm() {
  local name="$1"
  local dest="$2"
  local attempts=0
  local max_attempts=12
  while [ $attempts -lt $max_attempts ]; do
    if aws ssm get-parameter \
      --name "$name" \
      --with-decryption \
      --query "Parameter.Value" \
      --output text \
      --region "${aws_region}" > "$dest" 2>/dev/null; then
      echo "Retrieved $name"
      return 0
    fi
    attempts=$((attempts + 1))
    echo "Waiting for $name (attempt $attempts/$max_attempts)..."
    sleep 30
  done
  echo "WARNING: Could not retrieve $name after $max_attempts attempts. Admin app will need manual key setup."
  return 1
}

fetch_ssm "${ssm_prefix}/runtime/jwt-private-key" "$APP_DIR/keys/private.pem" || true
fetch_ssm "${ssm_prefix}/runtime/jwt-public-key" "$APP_DIR/keys/public.pem" || true

if [ -s "$APP_DIR/keys/private.pem" ]; then
  chmod 600 "$APP_DIR/keys/private.pem" "$APP_DIR/keys/public.pem"
fi

# --- Write .env ---
cat > "$APP_DIR/.env" <<EOF
API_BASE_URL=${pinkconnect_url}
OAUTH_REDIRECT_URL=${pinkconnect_url}/oauth/done
PORT=3000
NODE_ENV=production
EOF

chown -R ec2-user:ec2-user "$APP_DIR"

# --- Create systemd service (starts after SCP + install) ---
cat > /etc/systemd/system/pinkfish-admin.service <<EOF
[Unit]
Description=Pinkfish Connections Admin App
After=network.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/opt/pinkfish-admin-app/pinkfish-connections-admin-app-main
ExecStart=/usr/bin/node server.js
Restart=always
RestartSec=5
Environment=NODE_ENV=production
EnvironmentFile=/opt/pinkfish-admin-app/.env

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable pinkfish-admin

echo "=== Admin app bootstrap completed at $(date -u) ==="
echo ""
echo ">>> Next steps (manual):"
echo ">>>   scp pinkfish-connections-admin-app-main.zip ec2-user@<this-ip>:/opt/pinkfish-admin-app/"
echo ">>>   ssh ec2-user@<this-ip>"
echo ">>>   cd /opt/pinkfish-admin-app && unzip pinkfish-connections-admin-app-main.zip"
echo ">>>   cd pinkfish-connections-admin-app-main && npm install"
echo ">>>   cp ../keys/* keys/ && cp ../.env ."
echo ">>>   sudo systemctl start pinkfish-admin"
