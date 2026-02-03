#!/bin/bash
# =============================================================================
# Keycloak Configuration Validation Script
# =============================================================================
# This script validates the Keycloak realm and client configuration.
# It performs automated tests for tasks T-04.16 through T-04.19:
#   - T-04.16: Test realm creation
#   - T-04.17: Verify temporal client is created correctly
#   - T-04.18: Verify client secret is stored in SSM
#   - T-04.19: Test idempotency
#
# Usage: ./validate-keycloak.sh [options]
#
# Required Environment Variables:
#   KEYCLOAK_URL       - Base URL of Keycloak (e.g., https://devops03.app-coe.com/keycloak)
#   KEYCLOAK_ADMIN     - Admin username
#   KEYCLOAK_PASSWORD  - Admin password
#   ENVIRONMENT_NAME   - Environment name (e.g., devops03)
#   AWS_REGION         - AWS region for SSM parameter validation
#
# Optional Environment Variables:
#   REALM_NAME         - Name of the realm to validate (default: riai-sec)
#   TEMPORAL_CLIENT_ID - Temporal client ID (default: temporal)
#   TEST_IDEMPOTENCY   - Set to "true" to run idempotency tests (default: false)
# =============================================================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Logging functions - output to stderr to avoid polluting function return values
log_info() { echo -e "${BLUE}[INFO]${NC} $1" >&2; }
log_success() { echo -e "${GREEN}[✓]${NC} $1" >&2; }
log_warning() { echo -e "${YELLOW}[!]${NC} $1" >&2; }
log_error() { echo -e "${RED}[✗]${NC} $1" >&2; }
log_test() { echo -e "${CYAN}[TEST]${NC} $1" >&2; }

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

# Record test result
pass_test() {
    ((TESTS_PASSED++))
    log_success "$1"
}

fail_test() {
    ((TESTS_FAILED++))
    log_error "$1"
}

skip_test() {
    ((TESTS_SKIPPED++))
    log_warning "$1 (SKIPPED)"
}

# =============================================================================
# Configuration
# =============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Required environment variables
: "${KEYCLOAK_URL:?ERROR: KEYCLOAK_URL is required}"
: "${KEYCLOAK_ADMIN:?ERROR: KEYCLOAK_ADMIN is required}"
: "${KEYCLOAK_PASSWORD:?ERROR: KEYCLOAK_PASSWORD is required}"
: "${ENVIRONMENT_NAME:?ERROR: ENVIRONMENT_NAME is required}"

# Optional with defaults
REALM_NAME="${REALM_NAME:-riai-sec}"
TEMPORAL_CLIENT_ID="${TEMPORAL_CLIENT_ID:-temporal}"
TEST_IDEMPOTENCY="${TEST_IDEMPOTENCY:-false}"
AWS_REGION="${AWS_REGION:-eu-west-1}"

# Derived values
KEYCLOAK_API="${KEYCLOAK_URL}/admin/realms"

# =============================================================================
# Helper Functions
# =============================================================================

# Get admin access token
get_access_token() {
    local token_response
    local token
    
    token_response=$(curl -s -X POST "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "username=${KEYCLOAK_ADMIN}" \
        -d "password=${KEYCLOAK_PASSWORD}" \
        -d "grant_type=password" \
        -d "client_id=admin-cli" \
        --connect-timeout 30 \
        --max-time 60 2>/dev/null)
    
    token=$(echo "$token_response" | jq -r '.access_token // empty' 2>/dev/null)
    
    if [[ -z "$token" ]]; then
        echo ""
        return 1
    fi
    
    echo "$token"
}

# Make authenticated API call
api_call() {
    local method="$1"
    local endpoint="$2"
    local data="${3:-}"
    
    local curl_args=(-s -X "$method" "${endpoint}" \
        -H "Authorization: Bearer ${ACCESS_TOKEN}" \
        -H "Content-Type: application/json" \
        --connect-timeout 10 \
        --max-time 30)
    
    if [[ -n "$data" ]]; then
        curl_args+=(-d "$data")
    fi
    
    curl "${curl_args[@]}" 2>/dev/null
}

# Print test header
print_header() {
    echo "" >&2
    echo "=============================================================================" >&2
    echo "  $1" >&2
    echo "=============================================================================" >&2
    echo "" >&2
}

# Print summary
print_summary() {
    echo "" >&2
    echo "=============================================================================" >&2
    echo "  VALIDATION SUMMARY" >&2
    echo "=============================================================================" >&2
    echo "" >&2
    echo -e "  Tests Passed:  ${GREEN}${TESTS_PASSED}${NC}" >&2
    echo -e "  Tests Failed:  ${RED}${TESTS_FAILED}${NC}" >&2
    echo -e "  Tests Skipped: ${YELLOW}${TESTS_SKIPPED}${NC}" >&2
    echo "" >&2
    
    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo -e "  ${GREEN}✓ All tests passed!${NC}" >&2
        echo "" >&2
        return 0
    else
        echo -e "  ${RED}✗ Some tests failed. Please review the output above.${NC}" >&2
        echo "" >&2
        return 1
    fi
}

# =============================================================================
# T-04.16: Test Realm Creation
# =============================================================================
test_realm_creation() {
    print_header "T-04.16: Test Realm Creation"
    
    log_test "Checking if realm '${REALM_NAME}' exists..."
    
    local realm_response
    realm_response=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}")
    
    local realm_id
    realm_id=$(echo "$realm_response" | jq -r '.realm // empty' 2>/dev/null)
    
    if [[ "$realm_id" == "${REALM_NAME}" ]]; then
        pass_test "Realm '${REALM_NAME}' exists"
    else
        fail_test "Realm '${REALM_NAME}' does not exist"
        log_error "Response: $realm_response"
        return 1
    fi
    
    # Check realm settings
    log_test "Validating realm settings..."
    
    local enabled
    enabled=$(echo "$realm_response" | jq -r '.enabled // false' 2>/dev/null)
    if [[ "$enabled" == "true" ]]; then
        pass_test "Realm is enabled"
    else
        fail_test "Realm is not enabled"
    fi
    
    local login_with_email
    login_with_email=$(echo "$realm_response" | jq -r '.loginWithEmailAllowed // false' 2>/dev/null)
    if [[ "$login_with_email" == "true" ]]; then
        pass_test "Login with email is enabled"
    else
        log_warning "Login with email is not enabled (optional setting)"
    fi
    
    local registration_allowed
    registration_allowed=$(echo "$realm_response" | jq -r '.registrationAllowed // false' 2>/dev/null)
    if [[ "$registration_allowed" == "false" ]]; then
        pass_test "Self-registration is disabled (secure default)"
    else
        log_warning "Self-registration is enabled (review if intentional)"
    fi
    
    # Check realm is accessible via browser
    log_test "Checking realm public endpoint..."
    local realm_public_url="${KEYCLOAK_URL}/realms/${REALM_NAME}"
    local http_code
    http_code=$(curl -s -o /dev/null -w "%{http_code}" "${realm_public_url}" --connect-timeout 10)
    
    if [[ "$http_code" == "200" ]]; then
        pass_test "Realm public endpoint is accessible (HTTP ${http_code})"
    else
        fail_test "Realm public endpoint returned HTTP ${http_code}"
    fi
    
    # Check OpenID Configuration endpoint
    log_test "Checking OpenID Connect discovery endpoint..."
    local oidc_url="${KEYCLOAK_URL}/realms/${REALM_NAME}/.well-known/openid-configuration"
    local oidc_response
    oidc_response=$(curl -s "${oidc_url}" --connect-timeout 10)
    
    local issuer
    issuer=$(echo "$oidc_response" | jq -r '.issuer // empty' 2>/dev/null)
    
    if [[ -n "$issuer" && "$issuer" == *"${REALM_NAME}"* ]]; then
        pass_test "OpenID Connect discovery endpoint is valid"
    else
        fail_test "OpenID Connect discovery endpoint is invalid"
        log_error "Expected issuer to contain '${REALM_NAME}'"
    fi
}

# =============================================================================
# T-04.17: Verify Temporal Client Creation
# =============================================================================
test_temporal_client() {
    print_header "T-04.17: Verify Temporal Client Creation"
    
    log_test "Checking if client '${TEMPORAL_CLIENT_ID}' exists in realm '${REALM_NAME}'..."
    
    # Get all clients in the realm
    local clients_response
    clients_response=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients?clientId=${TEMPORAL_CLIENT_ID}")
    
    local client_count
    client_count=$(echo "$clients_response" | jq 'length' 2>/dev/null)
    
    if [[ "$client_count" == "0" || -z "$client_count" ]]; then
        fail_test "Client '${TEMPORAL_CLIENT_ID}' does not exist"
        return 1
    fi
    
    pass_test "Client '${TEMPORAL_CLIENT_ID}' exists"
    
    local client_data
    client_data=$(echo "$clients_response" | jq '.[0]' 2>/dev/null)
    
    local client_id_internal
    client_id_internal=$(echo "$client_data" | jq -r '.id // empty' 2>/dev/null)
    
    # Check client settings
    log_test "Validating client settings..."
    
    # Check if client is enabled
    local client_enabled
    client_enabled=$(echo "$client_data" | jq -r '.enabled // false' 2>/dev/null)
    if [[ "$client_enabled" == "true" ]]; then
        pass_test "Client is enabled"
    else
        fail_test "Client is not enabled"
    fi
    
    # Check if client is confidential (has client secret)
    local public_client
    public_client=$(echo "$client_data" | jq -r '.publicClient // true' 2>/dev/null)
    if [[ "$public_client" == "false" ]]; then
        pass_test "Client is confidential (not public)"
    else
        fail_test "Client is public (should be confidential for Temporal)"
    fi
    
    # Check if service account is enabled
    local service_account_enabled
    service_account_enabled=$(echo "$client_data" | jq -r '.serviceAccountsEnabled // false' 2>/dev/null)
    if [[ "$service_account_enabled" == "true" ]]; then
        pass_test "Service account is enabled"
    else
        log_warning "Service account is not enabled (may be required for some Temporal integrations)"
    fi
    
    # Check protocol
    local protocol
    protocol=$(echo "$client_data" | jq -r '.protocol // empty' 2>/dev/null)
    if [[ "$protocol" == "openid-connect" ]]; then
        pass_test "Client uses OpenID Connect protocol"
    else
        fail_test "Client protocol is '${protocol}', expected 'openid-connect'"
    fi
    
    # Check redirect URIs
    log_test "Checking redirect URIs..."
    local redirect_uris
    redirect_uris=$(echo "$client_data" | jq -r '.redirectUris // []' 2>/dev/null)
    local redirect_count
    redirect_count=$(echo "$redirect_uris" | jq 'length' 2>/dev/null)
    
    if [[ "$redirect_count" -gt 0 ]]; then
        pass_test "Redirect URIs are configured (${redirect_count} URI(s))"
        log_info "Configured URIs:"
        echo "$redirect_uris" | jq -r '.[]' | while read -r uri; do
            log_info "  - $uri"
        done
    else
        log_warning "No redirect URIs configured"
    fi
    
    # Check if client secret exists
    log_test "Verifying client secret exists..."
    if [[ -n "$client_id_internal" ]]; then
        local secret_response
        secret_response=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients/${client_id_internal}/client-secret")
        
        local client_secret
        client_secret=$(echo "$secret_response" | jq -r '.value // empty' 2>/dev/null)
        
        if [[ -n "$client_secret" && "$client_secret" != "null" ]]; then
            pass_test "Client secret is configured"
            # Don't log the actual secret for security
        else
            fail_test "Client secret is not configured"
        fi
    else
        fail_test "Could not retrieve client internal ID"
    fi
}

# =============================================================================
# T-04.18: Verify Client Secret in SSM
# =============================================================================
test_ssm_secret() {
    print_header "T-04.18: Verify Client Secret in SSM Parameter Store"
    
    # Check if AWS CLI is available
    if ! command -v aws &> /dev/null; then
        skip_test "AWS CLI not available"
        return 0
    fi
    
    # Check if we have AWS credentials
    if ! aws sts get-caller-identity &>/dev/null; then
        skip_test "No valid AWS credentials configured"
        return 0
    fi
    
    local ssm_path="/${ENVIRONMENT_NAME}/riai/keycloak/temporal/client_secret"
    
    log_test "Checking SSM parameter: ${ssm_path}..."
    
    local ssm_value
    ssm_value=$(aws ssm get-parameter \
        --name "${ssm_path}" \
        --with-decryption \
        --region "${AWS_REGION}" \
        --query "Parameter.Value" \
        --output text 2>/dev/null || echo "")
    
    if [[ -z "$ssm_value" ]]; then
        fail_test "SSM parameter ${ssm_path} does not exist"
        return 1
    fi
    
    pass_test "SSM parameter exists"
    
    # Check if it's still a placeholder
    if [[ "$ssm_value" == *"PLACEHOLDER"* ]]; then
        fail_test "SSM parameter contains placeholder value - not yet configured by automation"
        return 1
    fi
    
    pass_test "SSM parameter contains a real value (not a placeholder)"
    
    # Verify the secret matches what's in Keycloak
    log_test "Verifying SSM value matches Keycloak client secret..."
    
    # Get client ID from Keycloak
    local clients_response
    clients_response=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients?clientId=${TEMPORAL_CLIENT_ID}")
    
    local client_id_internal
    client_id_internal=$(echo "$clients_response" | jq -r '.[0].id // empty' 2>/dev/null)
    
    if [[ -n "$client_id_internal" ]]; then
        local secret_response
        secret_response=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients/${client_id_internal}/client-secret")
        
        local keycloak_secret
        keycloak_secret=$(echo "$secret_response" | jq -r '.value // empty' 2>/dev/null)
        
        if [[ "$ssm_value" == "$keycloak_secret" ]]; then
            pass_test "SSM value matches Keycloak client secret"
        else
            fail_test "SSM value does NOT match Keycloak client secret"
            log_error "The secrets are out of sync. Please run the configuration script again."
        fi
    else
        skip_test "Could not retrieve Keycloak client to compare secrets"
    fi
    
    # Check SSM parameter metadata
    log_test "Checking SSM parameter metadata..."
    local param_info
    param_info=$(aws ssm get-parameter \
        --name "${ssm_path}" \
        --region "${AWS_REGION}" \
        --query "Parameter" \
        --output json 2>/dev/null || echo "{}")
    
    local param_type
    param_type=$(echo "$param_info" | jq -r '.Type // empty' 2>/dev/null)
    
    if [[ "$param_type" == "SecureString" ]]; then
        pass_test "SSM parameter is encrypted (SecureString)"
    else
        fail_test "SSM parameter should be SecureString, got '${param_type}'"
    fi
}

# =============================================================================
# T-04.19: Test Idempotency
# =============================================================================
test_idempotency() {
    print_header "T-04.19: Test Idempotency"
    
    if [[ "$TEST_IDEMPOTENCY" != "true" ]]; then
        log_info "Idempotency test is disabled. Set TEST_IDEMPOTENCY=true to enable."
        skip_test "Idempotency test skipped (set TEST_IDEMPOTENCY=true to enable)"
        return 0
    fi
    
    log_warning "Running idempotency test - this will execute the configuration script twice"
    log_info "This may take a few minutes..."
    
    # Check if configure script exists
    local config_script="${SCRIPT_DIR}/configure-keycloak.sh"
    if [[ ! -f "$config_script" ]]; then
        fail_test "Configuration script not found: ${config_script}"
        return 1
    fi
    
    # Get initial state
    log_test "Capturing initial realm state..."
    local initial_realm
    initial_realm=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}" | jq -S '.')
    
    local initial_client
    initial_client=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients?clientId=${TEMPORAL_CLIENT_ID}" | jq -S '.[0] // {}')
    
    # Run configuration script first time
    log_test "Running configuration script (execution 1)..."
    local run1_result
    if KEYCLOAK_URL="$KEYCLOAK_URL" \
       KEYCLOAK_ADMIN="$KEYCLOAK_ADMIN" \
       KEYCLOAK_PASSWORD="$KEYCLOAK_PASSWORD" \
       REALM_NAME="$REALM_NAME" \
       ENVIRONMENT_NAME="$ENVIRONMENT_NAME" \
       ENVIRONMENT_BASE_URL="${KEYCLOAK_URL%/keycloak}" \
       bash "$config_script" >/dev/null 2>&1; then
        pass_test "First configuration run completed successfully"
        run1_result="success"
    else
        fail_test "First configuration run failed"
        run1_result="failed"
    fi
    
    # Wait a moment for changes to propagate
    sleep 2
    
    # Capture state after first run
    local post_run1_realm
    post_run1_realm=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}" | jq -S '.')
    
    # Run configuration script second time
    log_test "Running configuration script (execution 2)..."
    local run2_result
    if KEYCLOAK_URL="$KEYCLOAK_URL" \
       KEYCLOAK_ADMIN="$KEYCLOAK_ADMIN" \
       KEYCLOAK_PASSWORD="$KEYCLOAK_PASSWORD" \
       REALM_NAME="$REALM_NAME" \
       ENVIRONMENT_NAME="$ENVIRONMENT_NAME" \
       ENVIRONMENT_BASE_URL="${KEYCLOAK_URL%/keycloak}" \
       bash "$config_script" >/dev/null 2>&1; then
        pass_test "Second configuration run completed successfully"
        run2_result="success"
    else
        fail_test "Second configuration run failed"
        run2_result="failed"
    fi
    
    # Wait a moment for changes to propagate
    sleep 2
    
    # Capture state after second run
    local post_run2_realm
    post_run2_realm=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}" | jq -S '.')
    
    local post_run2_client
    post_run2_client=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients?clientId=${TEMPORAL_CLIENT_ID}" | jq -S '.[0] // {}')
    
    # Compare states (excluding volatile fields like lastModified)
    log_test "Comparing realm state after consecutive runs..."
    
    # Remove volatile fields for comparison
    local realm1_stable realm2_stable
    realm1_stable=$(echo "$post_run1_realm" | jq 'del(.notBefore) | del(.eventsExpiration)')
    realm2_stable=$(echo "$post_run2_realm" | jq 'del(.notBefore) | del(.eventsExpiration)')
    
    if [[ "$realm1_stable" == "$realm2_stable" ]]; then
        pass_test "Realm state is stable after consecutive runs"
    else
        log_warning "Realm state changed between runs (may be acceptable for some fields)"
    fi
    
    # Check that both runs succeeded
    if [[ "$run1_result" == "success" && "$run2_result" == "success" ]]; then
        pass_test "Configuration script is idempotent (both runs succeeded)"
    else
        fail_test "Configuration script is not idempotent"
    fi
    
    # Verify client wasn't duplicated
    log_test "Verifying client was not duplicated..."
    local client_count
    client_count=$(api_call GET "${KEYCLOAK_API}/${REALM_NAME}/clients?clientId=${TEMPORAL_CLIENT_ID}" | jq 'length')
    
    if [[ "$client_count" == "1" ]]; then
        pass_test "No duplicate clients created (count: ${client_count})"
    else
        fail_test "Multiple clients with same ID exist (count: ${client_count})"
    fi
}

# =============================================================================
# Main Execution
# =============================================================================
main() {
    echo ""
    echo "============================================================================="
    echo "  KEYCLOAK CONFIGURATION VALIDATION"
    echo "============================================================================="
    echo ""
    echo "  Environment:        ${ENVIRONMENT_NAME}"
    echo "  Keycloak URL:       ${KEYCLOAK_URL}"
    echo "  Realm:              ${REALM_NAME}"
    echo "  Temporal Client:    ${TEMPORAL_CLIENT_ID}"
    echo "  Test Idempotency:   ${TEST_IDEMPOTENCY}"
    echo ""
    
    # Get access token
    log_info "Authenticating with Keycloak..."
    ACCESS_TOKEN=$(get_access_token)
    
    if [[ -z "$ACCESS_TOKEN" ]]; then
        log_error "Failed to authenticate with Keycloak"
        log_error "Please check KEYCLOAK_URL, KEYCLOAK_ADMIN, and KEYCLOAK_PASSWORD"
        exit 1
    fi
    
    log_success "Authentication successful"
    export ACCESS_TOKEN
    
    # Run tests
    test_realm_creation
    test_temporal_client
    test_ssm_secret
    test_idempotency
    
    # Print summary
    print_summary
    exit_code=$?
    
    exit $exit_code
}

# Run main
main "$@"
