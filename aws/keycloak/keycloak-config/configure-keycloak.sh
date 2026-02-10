#!/bin/bash
# =============================================================================
# Keycloak Realm and Client Configuration Script
# =============================================================================
# This script configures Keycloak realms and clients via the Admin REST API.
# It is designed to be idempotent - safe to run multiple times.
#
# Usage: ./configure-keycloak.sh [options]
#
# Required Environment Variables:
#   KEYCLOAK_URL       - Base URL of Keycloak (e.g., https://devops03.app-coe.com/keycloak)
#   KEYCLOAK_ADMIN     - Admin username
#   KEYCLOAK_PASSWORD  - Admin password
#   REALM_NAME         - Name of the realm to create (e.g., riai-sec)
#   ENVIRONMENT_NAME   - Environment name (e.g., devops03)
#   ENVIRONMENT_BASE_URL - Base URL for the environment
#
# Optional Environment Variables:
#   REALM_DISPLAY_NAME - Display name for the realm (defaults to REALM_NAME)
#   SMTP_HOST          - SMTP server host
#   SMTP_PORT          - SMTP server port (default: 587)
#   SMTP_FROM          - From email address
#   TEMPORAL_CLIENT_ID - Client ID for Temporal (default: temporal)
#   CLIENT_TEMPLATES   - Comma-separated list of client templates to process (e.g., "temporal-client,my-new-client")
#   DRY_RUN            - Set to "true" to only validate without making changes
# =============================================================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions - output to stderr to avoid polluting function return values
log_info() { echo -e "${BLUE}[INFO]${NC} $1" >&2; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1" >&2; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1" >&2; }
log_error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }

# =============================================================================
# Configuration
# =============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/realm-templates"
CLIENTS_DIR="${SCRIPT_DIR}/client-templates"

# Required environment variables
: "${KEYCLOAK_URL:?ERROR: KEYCLOAK_URL is required}"
: "${KEYCLOAK_ADMIN:?ERROR: KEYCLOAK_ADMIN is required}"
: "${KEYCLOAK_PASSWORD:?ERROR: KEYCLOAK_PASSWORD is required}"
: "${REALM_NAME:?ERROR: REALM_NAME is required}"
: "${ENVIRONMENT_NAME:?ERROR: ENVIRONMENT_NAME is required}"
: "${ENVIRONMENT_BASE_URL:?ERROR: ENVIRONMENT_BASE_URL is required}"

# Optional with defaults
REALM_DISPLAY_NAME="${REALM_DISPLAY_NAME:-${REALM_NAME}}"
SMTP_HOST="${SMTP_HOST:-smtp.example.com}"
SMTP_PORT="${SMTP_PORT:-587}"
SMTP_FROM="${SMTP_FROM:-noreply@example.com}"
TEMPORAL_CLIENT_ID="${TEMPORAL_CLIENT_ID:-temporal}"
CLIENT_TEMPLATES="${CLIENT_TEMPLATES:-temporal-client}"
DRY_RUN="${DRY_RUN:-false}"

# Derived values
KEYCLOAK_API="${KEYCLOAK_URL}/admin/realms"
TEMPORAL_BASE_URL="${ENVIRONMENT_BASE_URL}/temporal"

# =============================================================================
# Helper Functions
# =============================================================================

# Get admin access token
get_access_token() {
    local token_response
    local token
    
    log_info "Obtaining admin access token..."
    
    token_response=$(curl -s -X POST "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "username=${KEYCLOAK_ADMIN}" \
        -d "password=${KEYCLOAK_PASSWORD}" \
        -d "grant_type=password" \
        -d "client_id=admin-cli" \
        --connect-timeout 30 \
        --max-time 60)
    
    token=$(echo "$token_response" | jq -r '.access_token // empty')
    
    if [[ -z "$token" ]]; then
        # Avoid logging the full raw response as it may contain sensitive information.
        # Extract a summarized error message from the response, if available.
        local error_message
        error_message=$(echo "$token_response" | jq -r '.error_description // .error // "Unknown error (no access_token in response)"')
        log_error "Failed to obtain access token. Reason: ${error_message}"
        exit 1
    fi
    
    echo "$token"
}

# Check if realm exists
realm_exists() {
    local realm_name="$1"
    local token="$2"
    local http_code
    
    http_code=$(curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${token}" \
        "${KEYCLOAK_API}/${realm_name}" \
        --connect-timeout 10)
    
    [[ "$http_code" == "200" ]]
}

# Check if client exists in realm
client_exists() {
    local realm_name="$1"
    local client_id="$2"
    local token="$3"
    local clients
    
    clients=$(curl -s -H "Authorization: Bearer ${token}" \
        "${KEYCLOAK_API}/${realm_name}/clients?clientId=${client_id}" \
        --connect-timeout 10)
    
    # Check if array is non-empty
    [[ $(echo "$clients" | jq 'length') -gt 0 ]]
}

# Get client UUID by clientId
get_client_uuid() {
    local realm_name="$1"
    local client_id="$2"
    local token="$3"
    
    curl -s -H "Authorization: Bearer ${token}" \
        "${KEYCLOAK_API}/${realm_name}/clients?clientId=${client_id}" \
        --connect-timeout 10 | jq -r '.[0].id // empty'
}

# Get client secret
get_client_secret() {
    local realm_name="$1"
    local client_uuid="$2"
    local token="$3"
    
    curl -s -H "Authorization: Bearer ${token}" \
        "${KEYCLOAK_API}/${realm_name}/clients/${client_uuid}/client-secret" \
        --connect-timeout 10 | jq -r '.value // empty'
}

# Generate new client secret
regenerate_client_secret() {
    local realm_name="$1"
    local client_uuid="$2"
    local token="$3"
    
    curl -s -X POST -H "Authorization: Bearer ${token}" \
        "${KEYCLOAK_API}/${realm_name}/clients/${client_uuid}/client-secret" \
        --connect-timeout 10 | jq -r '.value // empty'
}

# Process template file with environment variable substitution
process_template() {
    local template_file="$1"
    local output
    
    # Read template and substitute variables
    output=$(cat "$template_file")
    
    # Realm variables
    output="${output//\$\{REALM_NAME\}/${REALM_NAME}}"
    output="${output//\$\{REALM_DISPLAY_NAME\}/${REALM_DISPLAY_NAME}}"
    output="${output//\$\{ENVIRONMENT_NAME\}/${ENVIRONMENT_NAME}}"
    output="${output//\$\{ENVIRONMENT_BASE_URL\}/${ENVIRONMENT_BASE_URL}}"
    
    # SMTP variables
    output="${output//\$\{SMTP_HOST\}/${SMTP_HOST}}"
    output="${output//\$\{SMTP_PORT\}/${SMTP_PORT}}"
    output="${output//\$\{SMTP_FROM\}/${SMTP_FROM}}"
    
    # Temporal variables (keep existing)
    output="${output//\$\{TEMPORAL_BASE_URL\}/${TEMPORAL_BASE_URL}}"
    output="${output//\$\{TEMPORAL_REDIRECT_URI\}/${TEMPORAL_BASE_URL}/auth/sso/callback}"
    
    # Dynamic environment variable substitution
    # Replace any ${VARIABLE} where VARIABLE exists as environment variable
    while [[ "$output" =~ \$\{([A-Z_][A-Z0-9_]*)\} ]]; do
        var_name="${BASH_REMATCH[1]}"
        var_value="${!var_name:-}"
        
        # Only substitute if the variable exists and has a value
        if [[ -n "$var_value" ]]; then
            output="${output//\$\{${var_name}\}/${var_value}}"
        else
            # If variable doesn't exist, break to avoid infinite loop
            break
        fi
    done
    
    echo "$output"
}

# =============================================================================
# Realm Management
# =============================================================================

create_or_update_realm() {
    local token="$1"
    local realm_template="${TEMPLATES_DIR}/riai-sec-realm.json"
    local realm_json
    local http_code
    
    if [[ ! -f "$realm_template" ]]; then
        log_error "Realm template not found: $realm_template"
        exit 1
    fi
    
    log_info "Processing realm template..."
    realm_json=$(process_template "$realm_template")
    
    if realm_exists "$REALM_NAME" "$token"; then
        log_info "Realm '${REALM_NAME}' already exists, updating..."
        
        if [[ "$DRY_RUN" == "true" ]]; then
            log_warning "[DRY RUN] Would update realm '${REALM_NAME}'"
            return 0
        fi
        
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -X PUT \
            -H "Authorization: Bearer ${token}" \
            -H "Content-Type: application/json" \
            -d "$realm_json" \
            "${KEYCLOAK_API}/${REALM_NAME}" \
            --connect-timeout 30 \
            --max-time 60)
        
        if [[ "$http_code" == "204" ]]; then
            log_success "Realm '${REALM_NAME}' updated successfully"
        else
            log_error "Failed to update realm (HTTP ${http_code})"
            exit 1
        fi
    else
        log_info "Creating realm '${REALM_NAME}'..."
        
        if [[ "$DRY_RUN" == "true" ]]; then
            log_warning "[DRY RUN] Would create realm '${REALM_NAME}'"
            return 0
        fi
        
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -X POST \
            -H "Authorization: Bearer ${token}" \
            -H "Content-Type: application/json" \
            -d "$realm_json" \
            "${KEYCLOAK_API}" \
            --connect-timeout 30 \
            --max-time 60)
        
        if [[ "$http_code" == "201" ]]; then
            log_success "Realm '${REALM_NAME}' created successfully"
        else
            log_error "Failed to create realm (HTTP ${http_code})"
            exit 1
        fi
    fi
}

# =============================================================================
# Client Management
# =============================================================================

create_or_update_client() {
    local client_id="$1"
    local template_file="$2"
    local token="$3"
    local client_json
    local http_code
    local client_uuid
    local client_secret
    
    if [[ ! -f "$template_file" ]]; then
        log_error "Client template not found: $template_file"
        exit 1
    fi
    
    log_info "Processing client template for '${client_id}'..."
    client_json=$(process_template "$template_file")
    
    if client_exists "$REALM_NAME" "$client_id" "$token"; then
        log_info "Client '${client_id}' already exists, updating..."
        
        client_uuid=$(get_client_uuid "$REALM_NAME" "$client_id" "$token")
        
        if [[ "$DRY_RUN" == "true" ]]; then
            log_warning "[DRY RUN] Would update client '${client_id}'"
            return 0
        fi
        
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -X PUT \
            -H "Authorization: Bearer ${token}" \
            -H "Content-Type: application/json" \
            -d "$client_json" \
            "${KEYCLOAK_API}/${REALM_NAME}/clients/${client_uuid}" \
            --connect-timeout 30 \
            --max-time 60)
        
        if [[ "$http_code" == "204" ]]; then
            log_success "Client '${client_id}' updated successfully"
        else
            log_error "Failed to update client (HTTP ${http_code})"
            exit 1
        fi
        
        # Get existing secret
        client_secret=$(get_client_secret "$REALM_NAME" "$client_uuid" "$token")
    else
        log_info "Creating client '${client_id}'..."
        
        if [[ "$DRY_RUN" == "true" ]]; then
            log_warning "[DRY RUN] Would create client '${client_id}'"
            echo "GENERATED_SECRET_PLACEHOLDER"
            return 0
        fi
        
        http_code=$(curl -s -o /dev/null -w "%{http_code}" \
            -X POST \
            -H "Authorization: Bearer ${token}" \
            -H "Content-Type: application/json" \
            -d "$client_json" \
            "${KEYCLOAK_API}/${REALM_NAME}/clients" \
            --connect-timeout 30 \
            --max-time 60)
        
        if [[ "$http_code" == "201" ]]; then
            log_success "Client '${client_id}' created successfully"
        else
            log_error "Failed to create client (HTTP ${http_code})"
            exit 1
        fi
        
        # Get UUID and generate secret for new client
        client_uuid=$(get_client_uuid "$REALM_NAME" "$client_id" "$token")
        client_secret=$(regenerate_client_secret "$REALM_NAME" "$client_uuid" "$token")
    fi
    
    echo "$client_secret"
}

# =============================================================================
# Main Execution
# =============================================================================

main() {
    log_info "============================================="
    log_info "Keycloak Configuration Script"
    log_info "============================================="
    log_info "Keycloak URL: ${KEYCLOAK_URL}"
    log_info "Realm: ${REALM_NAME}"
    log_info "Environment: ${ENVIRONMENT_NAME}"
    log_info "Base URL: ${ENVIRONMENT_BASE_URL}"
    log_info "Client Templates: ${CLIENT_TEMPLATES}"
    if [[ "$DRY_RUN" == "true" ]]; then
        log_warning "DRY RUN MODE - No changes will be made"
    fi
    log_info "============================================="
    
    # Wait for Keycloak to be ready
    log_info "Checking Keycloak availability..."
    local retries=10
    local wait_time=10
    
    for ((i=1; i<=retries; i++)); do
        if curl -s -o /dev/null -w "%{http_code}" "${KEYCLOAK_URL}/realms/master" | grep -q "200"; then
            log_success "Keycloak is ready"
            break
        fi
        
        if [[ $i -eq $retries ]]; then
            log_error "Keycloak not available after ${retries} attempts"
            exit 1
        fi
        
        log_warning "Keycloak not ready, waiting ${wait_time}s... (attempt ${i}/${retries})"
        sleep "$wait_time"
    done
    
    # Get access token
    local token
    token=$(get_access_token)
    log_success "Access token obtained"
    
    # Create or update realm
    create_or_update_realm "$token"
    
    # Process client templates from CLIENT_TEMPLATES variable
    IFS=',' read -ra TEMPLATES <<< "$CLIENT_TEMPLATES"
    declare -A client_secrets
    
    for template_name in "${TEMPLATES[@]}"; do
        template_name=$(echo "$template_name" | xargs)  # trim whitespace
        template_file="${CLIENTS_DIR}/${template_name}.json"
        
        if [[ ! -f "$template_file" ]]; then
            log_warning "Template file not found: $template_file, skipping..."
            continue
        fi
        
        # Extract client ID from template file
        client_id=$(./jq -r '.clientId // empty' "$template_file" 2>/dev/null || echo "")
        
        if [[ -z "$client_id" ]]; then
            log_warning "Could not extract clientId from $template_file, skipping..."
            continue
        fi
        
        log_info "Configuring client: $client_id (template: $template_name)"
        client_secret=$(create_or_update_client "$client_id" "$template_file" "$token")
        
        # Store secret for output
        if [[ -n "$client_secret" && "$client_secret" != "GENERATED_SECRET_PLACEHOLDER" ]]; then
            client_secrets["$client_id"]="$client_secret"
            log_success "Client '$client_id' secret obtained"
            
            # Mask in GitHub Actions
            if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
                echo "::add-mask::${client_secret}"
            fi
            
            # Output to GitHub Actions
            if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
                echo "${client_id}-secret=${client_secret}" >> "$GITHUB_OUTPUT"
            fi
        fi
    done
    
    log_info "============================================="
    log_success "Keycloak configuration completed successfully"
    log_info "============================================="
    log_info "Realm URL: ${KEYCLOAK_URL}/realms/${REALM_NAME}"
    log_info "Configured clients: ${!client_secrets[*]}"
    log_info "============================================="
}

# Run main function
main "$@"
