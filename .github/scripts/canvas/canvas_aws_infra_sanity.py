"""Canvas Agent Creation — AWS Infrastructure Sanity Script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and valid AWS credentials.

   Validates that all AWS resources required by the Canvas backend are present and
   correctly configured for the target environment:

     TC-CANVAS-AWS-001  AWS caller identity (STS)
     TC-CANVAS-AWS-002  S3 artifacts bucket — exists
     TC-CANVAS-AWS-003  S3 artifacts bucket — encryption enabled
     TC-CANVAS-AWS-004  IAM role — exists
     TC-CANVAS-AWS-005  IAM role — IRSA trust policy (OIDC federated principal)
     TC-CANVAS-AWS-006  IAM policy — canvas-agent-access exists
     TC-CANVAS-AWS-007  IAM policy — canvas-agent-creation exists
     TC-CANVAS-AWS-008  IAM policy — canvas-agent-deployment exists
     TC-CANVAS-AWS-009  IAM policies — all three attached to the role
     TC-CANVAS-AWS-010  SSM parameter — irsa/role_arn (exists and matches role ARN)
     TC-CANVAS-AWS-011  SSM parameter — builder_agent_artifacts_bucket (exists and matches bucket name)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                          # noqa: E402  # pylint: disable=wrong-import-position
import time                                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                           # noqa: E402  # pylint: disable=wrong-import-position

# Third-party imports
import boto3                                       # noqa: E402  # pylint: disable=wrong-import-position
import botocore.exceptions                         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase       # noqa: E402  # pylint: disable=wrong-import-position,import-error

# ---------------------------------------------------------------------------
# Configuration — read from environment variables
# ---------------------------------------------------------------------------
# AWS_REGION / REGION_NAME are read by SanityBase; boto3 also honours AWS_DEFAULT_REGION.
AWS_REGION: Final[str] = os.getenv("REGION_NAME", os.getenv("AWS_REGION", "us-east-1"))

COMPONENT_NAME: Final[str] = "canvas-aws-infra"

_base: SanityBase = SanityBase(COMPONENT_NAME, "AWS infrastructure")
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

# The environment name drives all resource name patterns (e.g. "adobe").
ENVIRONMENT_NAME: Final[str] = _base.ENVIRONMENT_NAME

# Derived resource names — mirroring validate-canvas-infra.ps1
S3_BUCKET_NAME: Final[str] = os.getenv(
    "CANVAS_ARTIFACTS_BUCKET", f"riai-{ENVIRONMENT_NAME}-builder-agent-artifacts"
)
IAM_ROLE_NAME: Final[str] = os.getenv(
    "CANVAS_IRSA_ROLE_NAME", f"{ENVIRONMENT_NAME}-canvas-backend-irsa"
)
IAM_POLICY_NAMES: Final[list[str]] = [
    f"{ENVIRONMENT_NAME}-canvas-agent-access",
    f"{ENVIRONMENT_NAME}-canvas-agent-creation",
    f"{ENVIRONMENT_NAME}-canvas-agent-deployment",
]
SSM_PARAM_ROLE_ARN: Final[str] = os.getenv(
    "CANVAS_SSM_ROLE_ARN_PARAM", f"/{ENVIRONMENT_NAME}/riai/canvas/irsa/role_arn"
)
SSM_PARAM_BUCKET: Final[str] = os.getenv(
    "CANVAS_SSM_BUCKET_PARAM", f"/{ENVIRONMENT_NAME}/riai/canvas/builder_agent_artifacts_bucket"
)

# ---------------------------------------------------------------------------
# Boto3 clients (lazy, module-level singletons)
# ---------------------------------------------------------------------------
def _sts() -> "boto3.client":
    return boto3.client("sts", region_name=AWS_REGION)

def _s3() -> "boto3.client":
    return boto3.client("s3", region_name=AWS_REGION)

def _iam() -> "boto3.client":
    return boto3.client("iam", region_name=AWS_REGION)

def _ssm() -> "boto3.client":
    return boto3.client("ssm", region_name=AWS_REGION)


# ---------------------------------------------------------------------------
# TC-CANVAS-AWS-001 — AWS caller identity
# ---------------------------------------------------------------------------
def check_aws_caller_identity(test_case: str = "TC-CANVAS-AWS-001") -> None:
    """Verify that valid AWS credentials are available and log the caller context."""
    FUNCTION_NAME: Final[str] = "AWS Caller Identity"
    started = time.perf_counter()
    logger.info("===> Checking AWS caller identity <===")

    try:
        identity = _sts().get_caller_identity()
        account = identity["Account"]
        arn = identity["Arn"]
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.debug("Account=%s | ARN=%s", account, arn)
        results.add_passed(FUNCTION_NAME, f"account={account}; arn={arn}", elapsed, test_case=test_case)

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.error("--> AWS credential check failed: %s", exc)
        results.add_failed(FUNCTION_NAME, str(exc), elapsed, test_case=test_case)

    except botocore.exceptions.NoCredentialsError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.error("--> No AWS credentials found: %s", exc)
        results.add_failed(FUNCTION_NAME, "No AWS credentials configured", elapsed, test_case=test_case)


# ---------------------------------------------------------------------------
# TC-CANVAS-AWS-002 — S3 bucket exists
# TC-CANVAS-AWS-003 — S3 bucket encryption enabled
# ---------------------------------------------------------------------------
def check_s3_bucket(test_case_exists: str = "TC-CANVAS-AWS-002",
                    test_case_config: str = "TC-CANVAS-AWS-003") -> None:
    """Check that the artifacts S3 bucket exists and has server-side encryption enabled."""
    FUNCTION_NAME_EXISTS: Final[str] = "S3 Bucket (exists)"
    FUNCTION_NAME_CONFIG: Final[str] = "S3 Bucket (encryption)"
    logger.info("===> Checking S3 bucket: %s <===", S3_BUCKET_NAME)
    started = time.perf_counter()

    # --- existence ---
    try:
        _s3().head_bucket(Bucket=S3_BUCKET_NAME)
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.debug("S3 bucket '%s' exists.", S3_BUCKET_NAME)
        results.add_passed(FUNCTION_NAME_EXISTS, f"bucket={S3_BUCKET_NAME}", elapsed, test_case=test_case_exists)

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        code = exc.response["Error"]["Code"]
        if code in ("404", "NoSuchBucket"):
            logger.error("--> S3 bucket '%s' does not exist.", S3_BUCKET_NAME)
            results.add_failed(FUNCTION_NAME_EXISTS, f"bucket={S3_BUCKET_NAME}; not found", elapsed, test_case=test_case_exists)
        else:
            logger.error("--> S3 bucket check failed: %s", exc)
            results.add_failed(FUNCTION_NAME_EXISTS, f"bucket={S3_BUCKET_NAME}; {exc}", elapsed, test_case=test_case_exists)
        # Skip encryption check — bucket not confirmed to exist
        results.add_skipped(FUNCTION_NAME_CONFIG, f"bucket={S3_BUCKET_NAME}; skipped (bucket not found)", test_case=test_case_config)
        return

    # --- encryption ---
    started_config = time.perf_counter()
    try:
        enc = _s3().get_bucket_encryption(Bucket=S3_BUCKET_NAME)
        rules = enc.get("ServerSideEncryptionConfiguration", {}).get("Rules", [])
        if rules:
            algo = rules[0].get("ApplyServerSideEncryptionByDefault", {}).get("SSEAlgorithm", "unknown")
            elapsed = int((time.perf_counter() - started_config) * 1000)
            logger.debug("S3 bucket '%s' encryption: %s", S3_BUCKET_NAME, algo)
            results.add_passed(FUNCTION_NAME_CONFIG, f"bucket={S3_BUCKET_NAME}; algorithm={algo}", elapsed, test_case=test_case_config)
        else:
            elapsed = int((time.perf_counter() - started_config) * 1000)
            logger.warning("--> S3 bucket '%s' has no encryption rules.", S3_BUCKET_NAME)
            results.add_warned(FUNCTION_NAME_CONFIG, f"bucket={S3_BUCKET_NAME}; no encryption rules found", elapsed, test_case=test_case_config)

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started_config) * 1000)
        code = exc.response["Error"]["Code"]
        if code == "ServerSideEncryptionConfigurationNotFoundError":
            logger.warning("--> S3 bucket '%s' has no server-side encryption configured.", S3_BUCKET_NAME)
            results.add_warned(FUNCTION_NAME_CONFIG, f"bucket={S3_BUCKET_NAME}; encryption not configured", elapsed, test_case=test_case_config)
        else:
            logger.error("--> S3 encryption check failed: %s", exc)
            results.add_failed(FUNCTION_NAME_CONFIG, f"bucket={S3_BUCKET_NAME}; {exc}", elapsed, test_case=test_case_config)


# ---------------------------------------------------------------------------
# TC-CANVAS-AWS-004 — IAM role exists
# TC-CANVAS-AWS-005 — IAM role trust policy (IRSA / OIDC federated principal)
# ---------------------------------------------------------------------------
def check_iam_role(test_case_exists: str = "TC-CANVAS-AWS-004",
                   test_case_trust: str = "TC-CANVAS-AWS-005") -> str | None:
    """Check that the IRSA IAM role exists and has an OIDC federated trust policy.

    Returns:
        The role ARN if found, else None.
    """
    FUNCTION_NAME_EXISTS: Final[str] = "IAM Role (exists)"
    FUNCTION_NAME_TRUST: Final[str] = "IAM Role (IRSA trust policy)"
    logger.info("===> Checking IAM role: %s <===", IAM_ROLE_NAME)
    started = time.perf_counter()
    role_arn: str | None = None

    # --- existence ---
    try:
        resp = _iam().get_role(RoleName=IAM_ROLE_NAME)
        role = resp["Role"]
        role_arn = role["Arn"]
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.debug("IAM role '%s' found: %s", IAM_ROLE_NAME, role_arn)
        results.add_passed(FUNCTION_NAME_EXISTS, f"role={IAM_ROLE_NAME}; arn={role_arn}", elapsed, test_case=test_case_exists)

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        code = exc.response["Error"]["Code"]
        if code == "NoSuchEntity":
            logger.error("--> IAM role '%s' does not exist.", IAM_ROLE_NAME)
            results.add_failed(FUNCTION_NAME_EXISTS, f"role={IAM_ROLE_NAME}; not found", elapsed, test_case=test_case_exists)
        else:
            logger.error("--> IAM role check failed: %s", exc)
            results.add_failed(FUNCTION_NAME_EXISTS, f"role={IAM_ROLE_NAME}; {exc}", elapsed, test_case=test_case_exists)
        results.add_skipped(FUNCTION_NAME_TRUST, f"role={IAM_ROLE_NAME}; skipped (role not found)", test_case=test_case_trust)
        return None

    # --- IRSA trust policy: look for a Federated principal containing "oidc" ---
    started_trust = time.perf_counter()
    try:
        import urllib.parse
        trust_doc = role.get("AssumeRolePolicyDocument", {})
        statements = trust_doc.get("Statement", [])
        oidc_principal: str | None = None
        for stmt in statements:
            principal = stmt.get("Principal", {})
            federated = principal.get("Federated", "")
            if isinstance(federated, str) and "oidc" in federated.lower():
                oidc_principal = federated
                break
            if isinstance(federated, list):
                for f in federated:
                    if "oidc" in f.lower():
                        oidc_principal = f
                        break

        elapsed = int((time.perf_counter() - started_trust) * 1000)
        if oidc_principal:
            logger.debug("IAM role '%s' OIDC principal: %s", IAM_ROLE_NAME, oidc_principal)
            results.add_passed(FUNCTION_NAME_TRUST, f"role={IAM_ROLE_NAME}; oidc_principal={oidc_principal}", elapsed, test_case=test_case_trust)
        else:
            logger.warning("--> IAM role '%s' has no OIDC federated principal in trust policy.", IAM_ROLE_NAME)
            results.add_warned(FUNCTION_NAME_TRUST, f"role={IAM_ROLE_NAME}; no OIDC federated principal found in trust policy", elapsed, test_case=test_case_trust)

    except Exception as exc:  # pylint: disable=broad-except
        elapsed = int((time.perf_counter() - started_trust) * 1000)
        logger.error("--> IAM role trust policy check failed: %s", exc)
        results.add_failed(FUNCTION_NAME_TRUST, f"role={IAM_ROLE_NAME}; {exc}", elapsed, test_case=test_case_trust)

    return role_arn


# ---------------------------------------------------------------------------
# TC-CANVAS-AWS-006/007/008 — IAM policies exist
# TC-CANVAS-AWS-009     — IAM policies attached to role
# ---------------------------------------------------------------------------
def check_iam_policies(role_arn: str | None,
                       test_cases_exist: tuple[str, str, str] = ("TC-CANVAS-AWS-006", "TC-CANVAS-AWS-007", "TC-CANVAS-AWS-008"),
                       test_case_attached: str = "TC-CANVAS-AWS-009") -> None:
    """Check that all three Canvas IAM policies exist and are attached to the IRSA role."""
    logger.info("===> Checking IAM policies (count=%d) <===", len(IAM_POLICY_NAMES))

    found_arns: dict[str, str] = {}  # policy_name -> policy_arn

    for policy_name, test_case in zip(IAM_POLICY_NAMES, test_cases_exist):
        FUNCTION_NAME: str = f"IAM Policy ({policy_name})"
        started = time.perf_counter()
        try:
            # list-policies with a name filter (no direct get-by-name in IAM)
            paginator = _iam().get_paginator("list_policies")
            policy_arn: str | None = None
            for page in paginator.paginate(Scope="Local"):
                for policy in page["Policies"]:
                    if policy["PolicyName"] == policy_name:
                        policy_arn = policy["Arn"]
                        break
                if policy_arn:
                    break

            elapsed = int((time.perf_counter() - started) * 1000)
            if policy_arn:
                logger.debug("IAM policy '%s' found: %s", policy_name, policy_arn)
                results.add_passed(FUNCTION_NAME, f"policy={policy_name}; arn={policy_arn}", elapsed, test_case=test_case)
                found_arns[policy_name] = policy_arn
            else:
                logger.error("--> IAM policy '%s' NOT found.", policy_name)
                results.add_failed(FUNCTION_NAME, f"policy={policy_name}; not found", elapsed, test_case=test_case)

        except botocore.exceptions.ClientError as exc:
            elapsed = int((time.perf_counter() - started) * 1000)
            logger.error("--> IAM policy check failed for '%s': %s", policy_name, exc)
            results.add_failed(FUNCTION_NAME, f"policy={policy_name}; {exc}", elapsed, test_case=test_case)

    # --- attached to role ---
    FUNCTION_NAME_ATTACHED: Final[str] = "IAM Policies (attached to role)"
    started = time.perf_counter()

    if role_arn is None:
        results.add_skipped(FUNCTION_NAME_ATTACHED, f"role={IAM_ROLE_NAME}; skipped (role not found)", test_case=test_case_attached)
        return

    try:
        paginator = _iam().get_paginator("list_attached_role_policies")
        attached_arns: set[str] = set()
        for page in paginator.paginate(RoleName=IAM_ROLE_NAME):
            for p in page["AttachedPolicies"]:
                attached_arns.add(p["PolicyArn"])

        expected_arns = set(found_arns.values())
        missing = expected_arns - attached_arns
        elapsed = int((time.perf_counter() - started) * 1000)

        if not missing:
            logger.debug("All %d policies are attached to role '%s'.", len(expected_arns), IAM_ROLE_NAME)
            results.add_passed(
                FUNCTION_NAME_ATTACHED,
                f"role={IAM_ROLE_NAME}; attached={len(expected_arns)}/{len(IAM_POLICY_NAMES)}",
                elapsed,
                test_case=test_case_attached,
            )
        else:
            missing_names = [n for n, a in found_arns.items() if a in missing]
            logger.error("--> Policies not attached to role '%s': %s", IAM_ROLE_NAME, missing_names)
            results.add_failed(
                FUNCTION_NAME_ATTACHED,
                f"role={IAM_ROLE_NAME}; not attached: {missing_names}",
                elapsed,
                test_case=test_case_attached,
            )

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        logger.error("--> Attached-policies check failed: %s", exc)
        results.add_failed(FUNCTION_NAME_ATTACHED, f"role={IAM_ROLE_NAME}; {exc}", elapsed, test_case=test_case_attached)


# ---------------------------------------------------------------------------
# TC-CANVAS-AWS-010 — SSM parameter: irsa/role_arn
# TC-CANVAS-AWS-011 — SSM parameter: builder_agent_artifacts_bucket
# ---------------------------------------------------------------------------
def check_ssm_parameters(role_arn: str | None,
                          test_case_role: str = "TC-CANVAS-AWS-010",
                          test_case_bucket: str = "TC-CANVAS-AWS-011") -> None:
    """Check that both SSM parameters exist and their values match the actual resources."""
    logger.info("===> Checking SSM parameters <===")

    # --- irsa/role_arn ---
    _check_ssm_param(
        param_name=SSM_PARAM_ROLE_ARN,
        function_name="SSM Parameter (irsa/role_arn)",
        expected_value=role_arn,
        test_case=test_case_role,
    )

    # --- builder_agent_artifacts_bucket ---
    _check_ssm_param(
        param_name=SSM_PARAM_BUCKET,
        function_name="SSM Parameter (builder_agent_artifacts_bucket)",
        expected_value=S3_BUCKET_NAME,
        test_case=test_case_bucket,
    )


def _check_ssm_param(param_name: str, function_name: str, expected_value: str | None, test_case: str) -> None:
    """Fetch an SSM parameter, verify it exists, and optionally validate its value.

    Args:
        param_name: Full SSM parameter path.
        function_name: Label for the result entry.
        expected_value: When not None, the retrieved value must match exactly.
        test_case: Test case identifier for the result record.
    """
    started = time.perf_counter()
    try:
        resp = _ssm().get_parameter(Name=param_name, WithDecryption=True)
        value = resp["Parameter"]["Value"]
        elapsed = int((time.perf_counter() - started) * 1000)

        if expected_value is not None and value != expected_value:
            logger.warning(
                "--> SSM '%s' value mismatch: expected '%s', got '%s'",
                param_name, expected_value, value,
            )
            results.add_warned(
                function_name,
                f"param={param_name}; value_mismatch: expected='{expected_value}' actual='{value}'",
                elapsed,
                test_case=test_case,
            )
        else:
            logger.debug("SSM '%s' = '%s'", param_name, value)
            results.add_passed(function_name, f"param={param_name}; value={value}", elapsed, test_case=test_case)

    except botocore.exceptions.ClientError as exc:
        elapsed = int((time.perf_counter() - started) * 1000)
        code = exc.response["Error"]["Code"]
        if code == "ParameterNotFound":
            logger.error("--> SSM parameter '%s' does not exist.", param_name)
            results.add_failed(function_name, f"param={param_name}; not found", elapsed, test_case=test_case)
        else:
            logger.error("--> SSM parameter check failed for '%s': %s", param_name, exc)
            results.add_failed(function_name, f"param={param_name}; {exc}", elapsed, test_case=test_case)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def canvas_aws_infra_sanity_main() -> None:
    """Run all Canvas AWS infrastructure validation checks in sequence."""
    _base.context_info()

    check_aws_caller_identity()

    check_s3_bucket()

    role_arn = check_iam_role()

    check_iam_policies(role_arn=role_arn)

    check_ssm_parameters(role_arn=role_arn)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(canvas_aws_infra_sanity_main))
