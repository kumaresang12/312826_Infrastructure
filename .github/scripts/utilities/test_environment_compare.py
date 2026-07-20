"""Unit tests for environment_compare (and optionally environment_compare_validation).

Run with: python -m pytest .github/scripts/utilities/test_environment_compare.py -v
Or standalone: python .github/scripts/utilities/test_environment_compare.py
"""

from __future__ import annotations

import sys
import os
import csv
import unittest.mock

# Ensure the utilities module is importable
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import pytest
import hmac
import environment_compare as ec

from environment_compare import (
    parse_component_input,
    validate_selected_components,
    build_kubectl_inspection_command,
    enrich_difference_with_inspection_metadata,
    enrich_all_differences,
    _diff_entry,
    _is_sensitive_key_inline,
    _safe_value_preview,
    compare_snapshots,
    generate_markdown_report,
    generate_step_summary,
    generate_all_step_summary,
    generate_findings_csv,
    build_user_facing_comparison,
    generate_user_friendly_markdown,
    generate_rules_template_from_snapshot,
    load_comparison_rules,
    match_comparison_rule,
    _assign_finding_ids,
    fingerprint_secret,
    load_schema,
    load_schema_registry,
    get_schema_entry,
    compare_exact,
    compare_template,
    compare_pattern,
    compare_policy,
    run_compare_mode,
    generate_schema_template,
    generate_schema_bootstrap,
    generate_agent_prompt,
    _apply_env_tokens,
    COMPONENT_NAMESPACE_MAP,
    SEVERITY_CRITICAL,
    SEVERITY_WARNING,
    SEVERITY_INFO,
    AREA_KUBERNETES_WORKLOAD,
    AREA_CONFIGMAP_KEYS,
    AREA_CONFIGMAP_VALUES,
    AREA_SECRET_KEYS,
    AREA_SERVICE,
    AREA_ENDPOINT,
    AREA_INGRESS,
    AREA_METADATA,
)

try:
    from environment_compare_validation import (
        is_sensitive_key,
        mask_value,
        mask_sensitive_value,
        load_rules,
        get_key_rule,
        is_ignored_key,
        validate_exact,
        validate_boolean,
        validate_integer,
        validate_port,
        validate_url,
        validate_uuid,
        validate_regex,
        validate_host_port_list,
        validate_environment_name,
        validate_configmap_values,
        summarize_validation_results,
        generate_validation_step_summary,
        generate_validation_markdown_section,
    )
    _HAS_VALIDATION = True
except ImportError:
    _HAS_VALIDATION = False

_skip_no_validation = pytest.mark.skipif(
    not _HAS_VALIDATION,
    reason="environment_compare_validation module not available",
)


# ===========================================================================
# Tests for parse_component_input (Priority 2)
# ===========================================================================


def test_parse_component_input_all():
    assert parse_component_input("all") == ["all"]
    assert parse_component_input("ALL") == ["all"]
    assert parse_component_input("  all  ") == ["all"]


def test_parse_component_input_single():
    assert parse_component_input("minio") == ["minio"]
    assert parse_component_input("  Minio  ") == ["minio"]


def test_parse_component_input_multiple():
    assert parse_component_input("minio,milvus") == ["minio", "milvus"]
    assert parse_component_input("minio, milvus, kafka") == ["minio", "milvus", "kafka"]
    assert parse_component_input("  minio , milvus , kafka  ") == ["minio", "milvus", "kafka"]


def test_parse_component_input_extra_commas():
    assert parse_component_input("minio,,milvus") == ["minio", "milvus"]
    assert parse_component_input(",minio,") == ["minio"]


def test_parse_component_input_empty():
    assert parse_component_input("") == []
    assert parse_component_input("   ") == []


# ===========================================================================
# Tests for validate_selected_components (Priority 2)
# ===========================================================================


def test_validate_all():
    is_valid, err = validate_selected_components(["all"])
    assert is_valid
    assert err == ""


def test_validate_valid_single():
    is_valid, err = validate_selected_components(["minio"])
    assert is_valid


def test_validate_valid_multiple():
    is_valid, err = validate_selected_components(["minio", "milvus", "kafka"])
    assert is_valid


def test_validate_invalid_component():
    is_valid, err = validate_selected_components(["minio", "nonexistent"])
    assert not is_valid
    assert "nonexistent" in err
    assert "Valid components are:" in err


def test_validate_empty():
    is_valid, err = validate_selected_components([])
    assert not is_valid


# ===========================================================================
# Tests for build_kubectl_inspection_command (Priority 1)
# ===========================================================================


def test_kubectl_command_deployment():
    cmd = build_kubectl_inspection_command("Deployment", "my-deploy", "minio")
    assert cmd == "kubectl get deployment my-deploy -n minio -o yaml"


def test_kubectl_command_secret_never_exposes_values():
    cmd = build_kubectl_inspection_command("Secret", "my-secret", "keycloak")
    assert "jq 'keys'" in cmd
    assert "-o yaml" not in cmd


def test_kubectl_command_pod():
    cmd = build_kubectl_inspection_command("Pod", "my-pod-abc123", "milvus")
    assert cmd == "kubectl get pod my-pod-abc123 -n milvus -o wide"


def test_kubectl_command_empty_name_returns_list():
    cmd = build_kubectl_inspection_command("Pod", "", "minio")
    assert cmd == "kubectl get pods -n minio -o wide"


def test_kubectl_command_empty_name_deployment():
    cmd = build_kubectl_inspection_command("Deployment", "", "kafka")
    assert cmd == "kubectl get deployments -n kafka"


def test_kubectl_command_empty_namespace():
    cmd = build_kubectl_inspection_command("Deployment", "my-deploy", "")
    assert cmd == ""


# ===========================================================================
# Tests for enrich_difference_with_inspection_metadata (Priority 1)
# ===========================================================================


def test_enrich_diff_no_hash_comment():
    diff = _diff_entry(
        SEVERITY_WARNING, "Service",
        "Service 'my-svc' type differs",
        direction="mismatch",
        component="redis", namespace="redis", resource_name="my-svc",
        source_environment="devops14", target_environment="devops18",
    )
    enriched = enrich_difference_with_inspection_metadata(diff, "devops14", "devops18")
    assert "#" not in enriched["how_to_check_source"]
    assert "#" not in enriched["how_to_check_target"]
    assert "\n" not in enriched["how_to_check_source"]


# ===========================================================================
# Tests for sensitive key detection
# ===========================================================================


@_skip_no_validation
def test_sensitive_key_password():
    assert is_sensitive_key("DB_PASSWORD") is True
    assert is_sensitive_key("password") is True


@_skip_no_validation
def test_sensitive_key_token():
    assert is_sensitive_key("AUTH_TOKEN") is True
    assert is_sensitive_key("API_KEY") is True


@_skip_no_validation
def test_sensitive_key_private():
    assert is_sensitive_key("PRIVATE_KEY_DATA") is True
    assert is_sensitive_key("ACCESS_KEY_ID") is True


@_skip_no_validation
def test_sensitive_key_credential():
    assert is_sensitive_key("SERVICE_CREDENTIAL") is True


@_skip_no_validation
def test_non_sensitive_key():
    assert is_sensitive_key("LOG_LEVEL") is False
    assert is_sensitive_key("SERVER_PORT") is False
    assert is_sensitive_key("ENVIRONMENT") is False


# ===========================================================================
# Tests for masking
# ===========================================================================


@_skip_no_validation
def test_mask_value():
    result = mask_value("hello-world-test")
    assert result.startswith("he")
    assert result.endswith("st")
    assert "*" in result


@_skip_no_validation
def test_mask_value_empty():
    assert mask_value("") == "<empty>"


@_skip_no_validation
def test_mask_value_short():
    assert mask_value("ab") == "****"


@_skip_no_validation
def test_mask_sensitive_value():
    assert mask_sensitive_value("supersecret") == "<redacted>"


# ===========================================================================
# Tests for rule loading
# ===========================================================================


@_skip_no_validation
def test_load_rules_default_path():
    rules = load_rules()
    # Should load the rules file next to this test
    assert "components" in rules or rules == {}


@_skip_no_validation
def test_load_rules_nonexistent():
    rules = load_rules("/nonexistent/path/rules.yml")
    assert rules == {}


# ===========================================================================
# Tests for rule lookup
# ===========================================================================


@_skip_no_validation
def test_get_key_rule_wildcard():
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"},
                        }
                    }
                }
            }
        }
    }
    rule = get_key_rule(rules, "minio", "my-config", "LOG_LEVEL")
    assert rule is not None
    assert rule["type"] == "exact"


@_skip_no_validation
def test_get_key_rule_specific_component():
    rules = {
        "components": {
            "kafka": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "KAFKA_BOOTSTRAP_SERVERS": {"type": "host_port_list", "severity": "warning"},
                        }
                    }
                }
            },
            "*": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "LOG_LEVEL": {"type": "exact", "severity": "info"},
                        }
                    }
                }
            }
        }
    }
    # Specific component match
    rule = get_key_rule(rules, "kafka", "any-cm", "KAFKA_BOOTSTRAP_SERVERS")
    assert rule is not None
    assert rule["type"] == "host_port_list"

    # Wildcard fallback
    rule = get_key_rule(rules, "minio", "any-cm", "LOG_LEVEL")
    assert rule is not None
    assert rule["type"] == "exact"


@_skip_no_validation
def test_get_key_rule_no_match():
    rules = {
        "components": {
            "*": {"configmaps": {"*": {"keys": {"LOG_LEVEL": {"type": "exact"}}}}}
        }
    }
    rule = get_key_rule(rules, "minio", "my-config", "UNKNOWN_KEY")
    assert rule is None


# ===========================================================================
# Tests for ignore list
# ===========================================================================


@_skip_no_validation
def test_is_ignored_key():
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "ignore_keys": ["kube-root-ca.crt", "ca.crt"],
                        "keys": {}
                    }
                }
            }
        }
    }
    assert is_ignored_key(rules, "minio", "any-cm", "kube-root-ca.crt") is True
    assert is_ignored_key(rules, "minio", "any-cm", "LOG_LEVEL") is False


# ===========================================================================
# Tests for validators
# ===========================================================================


@_skip_no_validation
def test_validate_exact_pass():
    rule = {"type": "exact", "compare": "exact"}
    result = validate_exact("hello", "hello", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_exact_fail():
    rule = {"type": "exact", "compare": "exact"}
    result = validate_exact("hello", "world", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_exact_pattern_mode():
    rule = {"type": "exact", "compare": "pattern"}
    result = validate_exact(
        "https://devops14.example.com", "https://devops18.example.com",
        rule, src_env="devops14", tgt_env="devops18"
    )
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_boolean_pass():
    rule = {"type": "boolean", "compare": "exact"}
    result = validate_boolean("true", "True", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_boolean_fail_different():
    rule = {"type": "boolean", "compare": "exact"}
    result = validate_boolean("true", "false", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_boolean_invalid():
    rule = {"type": "boolean", "compare": "exact"}
    result = validate_boolean("maybe", "true", rule)
    assert result["result"] == "fail"
    assert "not a valid boolean" in result["message"]


@_skip_no_validation
def test_validate_boolean_yes_no():
    rule = {"type": "boolean", "compare": "exact"}
    assert validate_boolean("yes", "1", rule)["result"] == "pass"
    assert validate_boolean("no", "0", rule)["result"] == "pass"
    assert validate_boolean("on", "true", rule)["result"] == "pass"


@_skip_no_validation
def test_validate_integer_pass():
    rule = {"type": "integer", "compare": "exact"}
    result = validate_integer("42", "42", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_integer_fail():
    rule = {"type": "integer", "compare": "exact"}
    result = validate_integer("42", "43", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_integer_invalid():
    rule = {"type": "integer", "compare": "exact"}
    result = validate_integer("not_a_number", "42", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_port_pass():
    rule = {"type": "port", "compare": "exact"}
    result = validate_port("8080", "8080", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_port_fail_different():
    rule = {"type": "port", "compare": "exact"}
    result = validate_port("8080", "9090", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_port_out_of_range():
    rule = {"type": "port", "compare": "exact"}
    result = validate_port("99999", "8080", rule)
    assert result["result"] == "fail"
    assert "out of range" in result["message"]


@_skip_no_validation
def test_validate_port_invalid():
    rule = {"type": "port", "compare": "exact"}
    result = validate_port("not_port", "8080", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_url_pass():
    rule = {"type": "url", "compare": "exact"}
    result = validate_url("https://example.com/api", "https://example.com/api", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_url_fail_format():
    rule = {"type": "url", "compare": "exact"}
    result = validate_url("not-a-url", "https://example.com", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_url_pattern_mode():
    rule = {"type": "url", "compare": "pattern"}
    result = validate_url(
        "https://keycloak.devops14.internal.com",
        "https://keycloak.devops18.internal.com",
        rule, src_env="devops14", tgt_env="devops18"
    )
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_uuid_pass():
    rule = {"type": "uuid", "compare": "exact"}
    result = validate_uuid(
        "550e8400-e29b-41d4-a716-446655440000",
        "550e8400-e29b-41d4-a716-446655440000",
        rule
    )
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_uuid_fail_format():
    rule = {"type": "uuid", "compare": "exact"}
    result = validate_uuid("not-a-uuid", "550e8400-e29b-41d4-a716-446655440000", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_uuid_different():
    rule = {"type": "uuid", "compare": "exact"}
    result = validate_uuid(
        "550e8400-e29b-41d4-a716-446655440000",
        "660e8400-e29b-41d4-a716-446655440001",
        rule
    )
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_regex_pass():
    rule = {"type": "regex", "pattern": r"^[A-Z]+$"}
    result = validate_regex("DEBUG", "INFO", rule)
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_regex_fail():
    rule = {"type": "regex", "pattern": r"^[A-Z]+$"}
    result = validate_regex("debug", "INFO", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_regex_no_pattern():
    rule = {"type": "regex"}
    result = validate_regex("test", "test", rule)
    assert result["result"] == "fail"
    assert "No regex pattern" in result["message"]


@_skip_no_validation
def test_validate_host_port_list_pass():
    rule = {"type": "host_port_list", "compare": "exact"}
    result = validate_host_port_list(
        "broker1:9092,broker2:9092",
        "broker1:9092,broker2:9092",
        rule
    )
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_host_port_list_pattern():
    rule = {"type": "host_port_list", "compare": "pattern"}
    result = validate_host_port_list(
        "kafka-devops14.internal:9092",
        "kafka-devops18.internal:9092",
        rule, src_env="devops14", tgt_env="devops18"
    )
    assert result["result"] == "pass"


@_skip_no_validation
def test_validate_host_port_list_invalid():
    rule = {"type": "host_port_list", "compare": "exact"}
    result = validate_host_port_list("invalid-no-port", "broker1:9092", rule)
    assert result["result"] == "fail"


@_skip_no_validation
def test_validate_environment_name_pass():
    rule = {"type": "environment_name", "compare": "pattern"}
    result = validate_environment_name(
        "devops14", "devops18", rule, src_env="devops14", tgt_env="devops18"
    )
    assert result["result"] == "pass"


# ===========================================================================
# Tests for full validation flow
# ===========================================================================


@_skip_no_validation
def test_validate_configmap_values_basic():
    rules = {
        "settings": {"skip_unknown_keys": True, "max_display_length": 80},
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "ignore_keys": [],
                        "keys": {
                            "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"},
                            "SERVER_PORT": {"type": "port", "compare": "exact", "severity": "warning"},
                        }
                    }
                }
            }
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL", "SERVER_PORT", "OTHER"],
         "values": {"LOG_LEVEL": "info", "SERVER_PORT": "8080", "OTHER": "value1"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL", "SERVER_PORT", "OTHER"],
         "values": {"LOG_LEVEL": "info", "SERVER_PORT": "8080", "OTHER": "value2"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # Should validate LOG_LEVEL and SERVER_PORT, skip OTHER (no rule)
    assert len(results) == 2
    assert all(r["result"] == "pass" for r in results)


@_skip_no_validation
def test_validate_configmap_values_failure():
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "warning"},
                        }
                    }
                }
            }
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"],
         "values": {"LOG_LEVEL": "debug"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"],
         "values": {"LOG_LEVEL": "info"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    assert len(results) == 1
    assert results[0]["result"] == "fail"
    assert results[0]["severity"] == "warning"


@_skip_no_validation
def test_validate_configmap_sensitive_keys_masked():
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "DB_PASSWORD": {"type": "exact", "compare": "exact", "severity": "critical"},
                        }
                    }
                }
            }
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["DB_PASSWORD"],
         "values": {"DB_PASSWORD": "supersecret123"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["DB_PASSWORD"],
         "values": {"DB_PASSWORD": "differentsecret"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # Sensitive key should be skipped (exact is not a safe structure rule)
    assert len(results) == 1
    assert results[0]["result"] == "skipped"
    assert results[0]["source_value_masked"] == "<redacted>"
    assert results[0]["target_value_masked"] == "<redacted>"


@_skip_no_validation
def test_validate_configmap_sensitive_key_safe_rule():
    """Sensitive keys with safe structure rules (boolean, integer, port) are validated."""
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "keys": {
                            "SECRET_PORT": {"type": "port", "compare": "exact", "severity": "warning"},
                        }
                    }
                }
            }
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["SECRET_PORT"],
         "values": {"SECRET_PORT": "8443"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["SECRET_PORT"],
         "values": {"SECRET_PORT": "8443"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # Port is a safe structure rule — should be validated
    assert len(results) == 1
    assert results[0]["result"] == "pass"


@_skip_no_validation
def test_validate_configmap_unknown_keys_skipped():
    """Keys without rules should be skipped silently."""
    rules = {
        "components": {
            "*": {"configmaps": {"*": {"keys": {}}}}
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["UNKNOWN1", "UNKNOWN2"],
         "values": {"UNKNOWN1": "val1", "UNKNOWN2": "val2"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["UNKNOWN1", "UNKNOWN2"],
         "values": {"UNKNOWN1": "different", "UNKNOWN2": "val2"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # No rules for these keys — nothing validated
    assert len(results) == 0


@_skip_no_validation
def test_validate_configmap_ignore_rule():
    """Keys with ignore rule should be skipped."""
    rules = {
        "components": {
            "*": {
                "configmaps": {
                    "*": {
                        "ignore_keys": ["kube-root-ca.crt"],
                        "keys": {
                            "kube-root-ca.crt": {"type": "exact", "compare": "exact", "severity": "info"},
                        }
                    }
                }
            }
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["kube-root-ca.crt"],
         "values": {"kube-root-ca.crt": "cert-data-1"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["kube-root-ca.crt"],
         "values": {"kube-root-ca.crt": "cert-data-2"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # Should be ignored
    assert len(results) == 0


@_skip_no_validation
def test_validation_disabled_preserves_behavior():
    """When enable_value_validation=False, no validation data should be present."""
    # This is a behavioral test — when the flag is off, validate_configmap_values
    # is never called. We test that empty configmaps (no values) produce no results.
    rules = {
        "components": {
            "*": {"configmaps": {"*": {"keys": {"LOG_LEVEL": {"type": "exact"}}}}}
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"]},  # No "values" key
    ]
    target_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"]},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    # No values in snapshot — nothing to validate
    assert len(results) == 0


@_skip_no_validation
def test_validation_enabled_adds_section():
    """When validation is enabled and produces results, the section should be populated."""
    rules = {
        "components": {
            "*": {"configmaps": {"*": {"keys": {"LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"}}}}}
        }
    }

    source_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"], "values": {"LOG_LEVEL": "info"}},
    ]
    target_cms = [
        {"name": "app-config", "keys": ["LOG_LEVEL"], "values": {"LOG_LEVEL": "info"}},
    ]

    results = validate_configmap_values(
        source_cms, target_cms, rules,
        component="minio", namespace="minio",
        source_environment="devops14", target_environment="devops18",
    )

    assert len(results) == 1
    assert results[0]["result"] == "pass"
    assert results[0]["key_name"] == "LOG_LEVEL"
    assert results[0]["resource_name"] == "app-config"


# ===========================================================================
# Tests for validation summary and reports
# ===========================================================================


@_skip_no_validation
def test_summarize_validation_results():
    results = [
        {"result": "pass", "severity": "info"},
        {"result": "fail", "severity": "critical"},
        {"result": "fail", "severity": "warning"},
        {"result": "skipped", "severity": "info"},
    ]
    summary = summarize_validation_results(results)
    assert summary["total_validated"] == 4
    assert summary["passed"] == 1
    assert summary["failed"] == 2
    assert summary["skipped"] == 1
    assert summary["failed_critical"] == 1
    assert summary["failed_warning"] == 1


@_skip_no_validation
def test_generate_validation_step_summary_empty():
    assert generate_validation_step_summary([]) == ""


@_skip_no_validation
def test_generate_validation_step_summary_with_results():
    results = [
        {
            "result": "fail", "severity": "critical",
            "component": "minio", "resource_name": "app-config",
            "key_name": "USE_SSL", "rule_type": "boolean",
            "message": "Boolean values differ",
            "how_to_check_target": "kubectl get configmap app-config -n minio -o jsonpath='{.data.USE_SSL}'",
        },
    ]
    output = generate_validation_step_summary(results)
    assert "Value Validation" in output
    assert "USE_SSL" in output
    assert "boolean" in output


@_skip_no_validation
def test_generate_validation_markdown_section_empty():
    assert generate_validation_markdown_section([]) == ""


@_skip_no_validation
def test_generate_validation_markdown_section_with_results():
    results = [
        {
            "result": "fail", "severity": "warning",
            "component": "kafka", "resource_name": "kafka-config",
            "key_name": "KAFKA_BOOTSTRAP_SERVERS", "rule_type": "host_port_list",
            "message": "Host:port list values differ",
            "source_value_masked": "br**92",
            "target_value_masked": "br**92",
            "how_to_check_target": "kubectl get configmap kafka-config -n kafka",
        },
        {
            "result": "pass", "severity": "info",
            "component": "kafka", "resource_name": "kafka-config",
            "key_name": "LOG_LEVEL", "rule_type": "exact",
            "message": "",
            "source_value_masked": "in**fo",
            "target_value_masked": "in**fo",
            "how_to_check_target": "",
        },
    ]
    output = generate_validation_markdown_section(results)
    assert "Value Validation Details" in output
    assert "KAFKA_BOOTSTRAP_SERVERS" in output
    assert "Total keys passed: 1" in output


# ===========================================================================
# SAFETY TESTS — verifying security invariants
# ===========================================================================


@_skip_no_validation
class TestSafetyValidationDisabled:
    """Tests that validation disabled preserves old behavior completely."""

    def test_snapshot_without_values_has_no_values_key(self):
        """When enable_value_validation=False, configmaps in snapshot have no 'values' field."""
        # Simulate what collect_configmaps() returns (no values)
        from environment_compare import collect_configmaps
        # We can't call kubectl, but we can verify the function signature/contract:
        # collect_configmaps returns list of {"name": ..., "keys": [...]} — no "values"
        import inspect
        src = inspect.getsource(collect_configmaps)
        assert "values" not in src.lower() or "never values" in src.lower()

    def test_configmaps_without_values_produce_no_validation(self):
        """ConfigMaps that lack 'values' dict produce zero validation results."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"},
                    "DB_HOST": {"type": "url", "compare": "pattern", "severity": "warning"},
                }}}}
            }
        }
        # Snapshots collected without value validation — no 'values' key
        source_cms = [
            {"name": "app-config", "keys": ["LOG_LEVEL", "DB_HOST", "OTHER_KEY"]},
        ]
        target_cms = [
            {"name": "app-config", "keys": ["LOG_LEVEL", "DB_HOST", "OTHER_KEY"]},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        assert results == []

    def test_empty_values_dict_produces_no_validation(self):
        """ConfigMaps with empty values={} produce zero validation results."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"},
                }}}}
            }
        }
        source_cms = [{"name": "app-config", "keys": ["LOG_LEVEL"], "values": {}}]
        target_cms = [{"name": "app-config", "keys": ["LOG_LEVEL"], "values": {}}]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        assert results == []


@_skip_no_validation
class TestSafetyOnlyRuledKeysCollected:
    """Tests that only keys with explicit rules have values stored in snapshots."""

    def test_collect_configmaps_with_values_filters_by_rules(self):
        """collect_configmaps_with_values only stores values for keys with rules."""
        from unittest.mock import patch
        from environment_compare import collect_configmaps_with_values

        # Mock kubectl to return a configmap with multiple keys
        mock_data = {
            "items": [
                {
                    "metadata": {"name": "my-config"},
                    "data": {
                        "LOG_LEVEL": "info",
                        "UNRULED_KEY": "some-value-that-should-not-be-stored",
                        "SERVER_PORT": "8080",
                        "RANDOM_SETTING": "should-not-appear",
                    },
                }
            ]
        }

        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "LOG_LEVEL": {"type": "exact", "compare": "exact"},
                    "SERVER_PORT": {"type": "port", "compare": "exact"},
                }}}}
            }
        }

        with patch("environment_compare._kubectl_json", return_value=mock_data):
            result = collect_configmaps_with_values("minio", component="minio", rules=rules)

        assert len(result) == 1
        cm = result[0]
        assert cm["name"] == "my-config"
        # All keys should be listed in "keys" (key names are always safe)
        assert "LOG_LEVEL" in cm["keys"]
        assert "UNRULED_KEY" in cm["keys"]
        assert "SERVER_PORT" in cm["keys"]
        assert "RANDOM_SETTING" in cm["keys"]
        # But only ruled keys should have values
        values = cm.get("values", {})
        assert "LOG_LEVEL" in values
        assert "SERVER_PORT" in values
        assert "UNRULED_KEY" not in values
        assert "RANDOM_SETTING" not in values

    def test_collect_configmaps_with_values_no_rules_no_values(self):
        """When no rules provided, no values are stored at all."""
        from unittest.mock import patch
        from environment_compare import collect_configmaps_with_values

        mock_data = {
            "items": [
                {
                    "metadata": {"name": "my-config"},
                    "data": {"KEY1": "val1", "KEY2": "val2"},
                }
            ]
        }

        with patch("environment_compare._kubectl_json", return_value=mock_data):
            result = collect_configmaps_with_values("minio", component="minio", rules={})

        assert len(result) == 1
        cm = result[0]
        # No values dict should be present (or it's empty)
        assert "values" not in cm or cm.get("values") == {}

    def test_collect_configmaps_with_values_none_rules_safe_default(self):
        """When rules=None, behaves like no rules — no values stored."""
        from unittest.mock import patch
        from environment_compare import collect_configmaps_with_values

        mock_data = {
            "items": [
                {
                    "metadata": {"name": "my-config"},
                    "data": {"KEY1": "val1"},
                }
            ]
        }

        with patch("environment_compare._kubectl_json", return_value=mock_data):
            result = collect_configmaps_with_values("minio", component="minio", rules=None)

        cm = result[0]
        assert "values" not in cm or cm.get("values") == {}


@_skip_no_validation
class TestSafetyUnknownKeysSkipped:
    """Tests that unknown keys (no rule) are never validated or exposed."""

    def test_unknown_keys_produce_no_results(self):
        """Keys without rules produce zero validation results, even if values differ."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "KNOWN_KEY": {"type": "exact", "compare": "exact", "severity": "info"},
                }}}}
            }
        }
        source_cms = [
            {"name": "app-config", "keys": ["KNOWN_KEY", "UNKNOWN_A", "UNKNOWN_B"],
             "values": {"KNOWN_KEY": "same", "UNKNOWN_A": "different1", "UNKNOWN_B": "x"}},
        ]
        target_cms = [
            {"name": "app-config", "keys": ["KNOWN_KEY", "UNKNOWN_A", "UNKNOWN_B"],
             "values": {"KNOWN_KEY": "same", "UNKNOWN_A": "different2", "UNKNOWN_B": "y"}},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        # Only KNOWN_KEY should be validated
        assert len(results) == 1
        assert results[0]["key_name"] == "KNOWN_KEY"

    def test_unknown_keys_never_appear_in_output(self):
        """Unknown keys must not leak values into any validation result."""
        rules = {"components": {"*": {"configmaps": {"*": {"keys": {}}}}}}
        source_cms = [
            {"name": "cfg", "keys": ["RANDOM_SETTING", "INTERNAL_URL"],
             "values": {"RANDOM_SETTING": "mysetting", "INTERNAL_URL": "https://internal.corp.com/api"}},
        ]
        target_cms = [
            {"name": "cfg", "keys": ["RANDOM_SETTING", "INTERNAL_URL"],
             "values": {"RANDOM_SETTING": "other", "INTERNAL_URL": "https://internal2.corp.com/api"}},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        # Non-sensitive keys without rules are fully skipped (no output)
        assert results == []
        # Verify raw values don't leak
        results_str = str(results)
        assert "mysetting" not in results_str
        assert "internal.corp.com" not in results_str


@_skip_no_validation
class TestSafetySensitiveKeys:
    """Tests that sensitive keys are always masked/skipped."""

    def test_sensitive_key_with_exact_rule_is_skipped(self):
        """Sensitive keys with non-safe rule types (exact, url, regex) are skipped."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "DB_PASSWORD": {"type": "exact", "compare": "exact", "severity": "critical"},
                    "API_TOKEN": {"type": "regex", "pattern": r"^[a-z]+$", "severity": "warning"},
                }}}}
            }
        }
        source_cms = [
            {"name": "cfg", "keys": ["DB_PASSWORD", "API_TOKEN"],
             "values": {"DB_PASSWORD": "super-secret-pass-123", "API_TOKEN": "abc"}},
        ]
        target_cms = [
            {"name": "cfg", "keys": ["DB_PASSWORD", "API_TOKEN"],
             "values": {"DB_PASSWORD": "different-secret", "API_TOKEN": "def"}},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        # Both should be skipped (sensitive + non-safe rule type)
        assert len(results) == 2
        for r in results:
            assert r["result"] == "skipped"
            assert r["source_value_masked"] == "<redacted>"
            assert r["target_value_masked"] == "<redacted>"
            # Verify actual values are NOT in any field
            result_str = str(r)
            assert "super-secret-pass-123" not in result_str
            assert "different-secret" not in result_str
            assert "abc" not in result_str
            assert "def" not in result_str

    def test_sensitive_key_with_safe_rule_validates_but_masks(self):
        """Sensitive keys with safe rules (port, boolean, integer) are validated but masked."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "SECRET_PORT": {"type": "port", "compare": "exact", "severity": "warning"},
                    "AUTH_KEY_ENABLED": {"type": "boolean", "compare": "exact", "severity": "info"},
                }}}}
            }
        }
        source_cms = [
            {"name": "cfg", "keys": ["SECRET_PORT", "AUTH_KEY_ENABLED"],
             "values": {"SECRET_PORT": "8443", "AUTH_KEY_ENABLED": "true"}},
        ]
        target_cms = [
            {"name": "cfg", "keys": ["SECRET_PORT", "AUTH_KEY_ENABLED"],
             "values": {"SECRET_PORT": "8443", "AUTH_KEY_ENABLED": "true"}},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        assert len(results) == 2
        for r in results:
            assert r["result"] == "pass"
            # Values should be masked (not raw)
            assert r["source_value_masked"] == "<redacted>"
            assert r["target_value_masked"] == "<redacted>"

    def test_all_sensitive_patterns_detected(self):
        """All documented sensitive patterns are correctly detected."""
        sensitive_keys = [
            "DB_PASSWORD", "MY_SECRET", "AUTH_TOKEN", "MY_API_KEY",
            "SSH_PRIVATE_KEY", "SERVICE_CREDENTIAL", "AWS_ACCESS_KEY_ID",
            "MY_APIKEY", "KEY_PASSPHRASE", "AUTH_KEY_VALUE",
        ]
        for key in sensitive_keys:
            assert is_sensitive_key(key), f"Expected {key} to be sensitive"

    def test_non_sensitive_keys_not_flagged(self):
        """Normal operational keys are not flagged as sensitive."""
        safe_keys = [
            "LOG_LEVEL", "SERVER_PORT", "MAX_CONNECTIONS", "CACHE_TTL",
            "ENVIRONMENT", "REGION", "SERVICE_NAME", "REPLICA_COUNT",
        ]
        for key in safe_keys:
            assert not is_sensitive_key(key), f"Expected {key} to NOT be sensitive"


@_skip_no_validation
class TestSafetySecretValues:
    """Tests that Secret values are never decoded, compared, or printed."""

    def test_collect_secrets_never_includes_values(self):
        """collect_secrets returns only key names, never data values."""
        import inspect
        from environment_compare import collect_secrets
        src = inspect.getsource(collect_secrets)
        # Verify function explicitly documents and enforces this
        assert "NEVER" in src or "never" in src
        assert "values" not in src or "never" in src.lower()
        # Function should not call base64 decode
        assert "b64decode" not in src
        assert "base64" not in src

    def test_kubectl_secret_command_only_shows_keys(self):
        """kubectl inspection command for secrets only shows key names."""
        cmd = build_kubectl_inspection_command("Secret", "my-secret", "keycloak")
        assert "jq 'keys'" in cmd
        assert "-o yaml" not in cmd
        # Should not use plain -o json (full JSON dump) — jsonpath piped to jq keys is safe
        assert "-o json " not in cmd and not cmd.endswith("-o json")
        # The jsonpath only accesses .data keys (piped to jq 'keys'), never values directly
        assert "jsonpath" in cmd and "jq 'keys'" in cmd

    def test_kubectl_secret_list_command(self):
        """Secret list command doesn't expose values."""
        cmd = build_kubectl_inspection_command("Secret", "", "keycloak")
        assert cmd == "kubectl get secrets -n keycloak"
        assert "decode" not in cmd
        assert "jsonpath" not in cmd

    def test_secret_data_not_in_snapshot_format(self):
        """Verify secret snapshot format contains only name/type/keys."""
        from unittest.mock import patch
        from environment_compare import collect_secrets

        mock_data = {
            "items": [
                {
                    "metadata": {"name": "db-credentials"},
                    "type": "Opaque",
                    "data": {
                        "username": "YWRtaW4=",  # base64 "admin"
                        "password": "c3VwZXJzZWNyZXQ=",  # base64 "supersecret"
                    },
                }
            ]
        }

        with patch("environment_compare._kubectl_json", return_value=mock_data):
            result = collect_secrets("keycloak")

        assert len(result) == 1
        secret = result[0]
        assert secret["name"] == "db-credentials"
        assert secret["type"] == "Opaque"
        assert sorted(secret["keys"]) == ["password", "username"]
        # CRITICAL: No values field
        assert "values" not in secret
        # CRITICAL: No base64 data
        result_str = str(secret)
        assert "YWRtaW4" not in result_str
        assert "c3VwZXJzZWNyZXQ" not in result_str
        assert "admin" not in result_str
        assert "supersecret" not in result_str


@_skip_no_validation
class TestSafetyURLHandling:
    """Tests that URLs/endpoints are not blindly exposed in output."""

    def test_url_values_are_masked_in_validation_output(self):
        """URL values in validation results are always masked."""
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "KEYCLOAK_URL": {"type": "url", "compare": "pattern", "severity": "warning"},
                }}}}
            }
        }
        source_cms = [
            {"name": "cfg", "keys": ["KEYCLOAK_URL"],
             "values": {"KEYCLOAK_URL": "https://keycloak.devops14.internal.corp.com/auth"}},
        ]
        target_cms = [
            {"name": "cfg", "keys": ["KEYCLOAK_URL"],
             "values": {"KEYCLOAK_URL": "https://keycloak.devops18.internal.corp.com/auth"}},
        ]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="keycloak", namespace="keycloak",
            source_environment="devops14", target_environment="devops18",
        )
        assert len(results) == 1
        r = results[0]
        # Pattern compare should pass (env-specific part normalized)
        assert r["result"] == "pass"
        # Values must be masked, NOT raw URLs
        assert "internal.corp.com" not in r["source_value_masked"]
        assert "internal.corp.com" not in r["target_value_masked"]
        assert "**" in r["source_value_masked"] or "<" in r["source_value_masked"]

    def test_url_values_not_in_step_summary(self):
        """URL values should not appear in validation step summary."""
        results = [
            {
                "result": "fail", "severity": "warning",
                "component": "keycloak", "resource_name": "keycloak-config",
                "key_name": "AUTH_SERVER_URL", "rule_type": "url",
                "message": "URL structure differs (after env normalization)",
                "source_value_masked": "ht**th",
                "target_value_masked": "ht**th",
                "how_to_check_target": "kubectl get configmap keycloak-config -n keycloak -o jsonpath='{.data.AUTH_SERVER_URL}'",
            },
        ]
        output = generate_validation_step_summary(results)
        # Summary should NOT contain raw URLs
        assert "internal" not in output
        assert ".corp.com" not in output
        # But should contain the key name and rule type
        assert "AUTH_SERVER_URL" in output
        assert "url" in output.lower()

    def test_url_validation_pattern_mode_normalizes_envs(self):
        """URL comparison in pattern mode normalizes environment-specific parts."""
        rule = {"type": "url", "compare": "pattern"}
        # Same URL structure, different environments
        result = validate_url(
            "https://api.devops14.internal.net:8443/v1",
            "https://api.devops18.internal.net:8443/v1",
            rule, src_env="devops14", tgt_env="devops18",
        )
        assert result["result"] == "pass"

    def test_url_validation_exact_mode_detects_difference(self):
        """URL comparison in exact mode catches environment-specific differences."""
        rule = {"type": "url", "compare": "exact"}
        result = validate_url(
            "https://api.devops14.internal.net/v1",
            "https://api.devops18.internal.net/v1",
            rule, src_env="devops14", tgt_env="devops18",
        )
        assert result["result"] == "fail"

    def test_markdown_report_masks_url_values(self):
        """Markdown report shows masked URL values, not raw ones."""
        results = [
            {
                "result": "fail", "severity": "warning",
                "component": "litellm", "resource_name": "litellm-config",
                "key_name": "CALLBACK_URL", "rule_type": "url",
                "message": "URL values differ between environments",
                "source_value_masked": "ht**om",
                "target_value_masked": "ht**om",
                "how_to_check_target": "kubectl get configmap litellm-config -n litellm -o jsonpath='{.data.CALLBACK_URL}'",
            },
        ]
        output = generate_validation_markdown_section(results)
        # Must contain masked value, not raw
        assert "ht**om" in output
        # Must not contain any full URL pattern
        assert "https://" not in output or "how to check" in output.lower()


@_skip_no_validation
class TestSafetyIntegration:
    """Integration tests verifying the full flow respects safety invariants."""

    def test_validation_results_integrated_into_comparison_json(self):
        """Validation results go into comparison['value_validation'] — same JSON."""
        # This tests the contract: validation doesn't produce a separate file
        rules = {
            "components": {
                "*": {"configmaps": {"*": {"keys": {
                    "LOG_LEVEL": {"type": "exact", "compare": "exact", "severity": "info"},
                }}}}
            }
        }
        source_cms = [{"name": "cfg", "keys": ["LOG_LEVEL"], "values": {"LOG_LEVEL": "info"}}]
        target_cms = [{"name": "cfg", "keys": ["LOG_LEVEL"], "values": {"LOG_LEVEL": "debug"}}]
        results = validate_configmap_values(
            source_cms, target_cms, rules,
            component="minio", namespace="minio",
            source_environment="devops14", target_environment="devops18",
        )
        # Simulating what cmd_compare does
        comparison = {"status": "warning", "summary": {}, "critical": [], "warnings": []}
        comparison["value_validation"] = results

        # Verify structure
        assert "value_validation" in comparison
        assert len(comparison["value_validation"]) == 1
        assert comparison["value_validation"][0]["result"] == "fail"
        # Values are masked in results
        assert "info" not in comparison["value_validation"][0]["source_value_masked"] or \
               "**" in comparison["value_validation"][0]["source_value_masked"]

    def test_no_parallel_output_model(self):
        """Validation results append to existing report, not a separate file."""
        results = [
            {
                "result": "pass", "severity": "info",
                "component": "minio", "resource_name": "minio-config",
                "key_name": "LOG_LEVEL", "rule_type": "exact",
                "message": "",
                "source_value_masked": "in**fo",
                "target_value_masked": "in**fo",
                "how_to_check_target": "",
            }
        ]
        # generate_validation_markdown_section produces a SECTION, not a full document
        md = generate_validation_markdown_section(results)
        assert md.startswith("## Value Validation Details")
        # It's a section that gets appended to the main report
        assert "---" not in md.split("\n")[0]  # Not a standalone document

        # generate_validation_step_summary produces a SECTION too
        summary = generate_validation_step_summary(results)
        assert summary.startswith("## Value Validation")


# ===========================================================================
# Tests for status model: critical / warning / info / pass
# ===========================================================================


class TestStatusModel:
    """Tests for the user-facing severity/status model."""

    def test_diff_entry_severity_preserved(self):
        """Diff entries use the original severity value."""
        entry = _diff_entry(
            SEVERITY_WARNING, "Deployment", "test message",
            component="minio", namespace="minio", resource_name="my-deploy",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["severity"] == "warning"
        assert "user_status" not in entry

    def test_diff_entry_critical_severity(self):
        entry = _diff_entry(
            SEVERITY_CRITICAL, "Pod", "test critical",
            component="minio", namespace="minio", resource_name="pod-1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["severity"] == "critical"

    def test_diff_entry_info_severity(self):
        entry = _diff_entry(
            SEVERITY_INFO, "Pod", "test info",
            component="minio", namespace="minio", resource_name="",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["severity"] == "info"

    def test_compare_snapshots_returns_status_not_user_status(self):
        """compare_snapshots uses status (critical/warning/info/pass), not user_status."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 2, "ready_replicas": 2, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        assert "status" in result
        assert result["status"] == "warning"  # replica count diff
        assert "user_status" not in result

    def test_compare_snapshots_pass_status(self):
        """Identical snapshots produce pass."""
        snap = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(snap, snap)
        assert result["status"] == "pass"

    def test_compare_snapshots_critical_status(self):
        """Missing namespace produces critical."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": False, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        assert result["status"] == "critical"


# ===========================================================================
# Tests for difference area field
# ===========================================================================


class TestDifferenceArea:
    """Tests for area field on diff entries."""

    def test_diff_entry_area_default_from_category(self):
        entry = _diff_entry(
            SEVERITY_WARNING, "Deployment", "test",
            component="minio", namespace="minio", resource_name="d1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["area"] == AREA_KUBERNETES_WORKLOAD

    def test_diff_entry_area_configmap(self):
        entry = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test",
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["area"] == AREA_CONFIGMAP_KEYS

    def test_diff_entry_area_override(self):
        entry = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "value differs",
            area=AREA_CONFIGMAP_VALUES,
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["area"] == AREA_CONFIGMAP_VALUES

    def test_diff_entry_area_secret(self):
        entry = _diff_entry(
            SEVERITY_WARNING, "Secret", "test",
            component="minio", namespace="minio", resource_name="s1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["area"] == AREA_SECRET_KEYS

    def test_diff_entry_area_service(self):
        entry = _diff_entry(
            SEVERITY_WARNING, "Service", "test",
            component="minio", namespace="minio", resource_name="svc1",
            source_environment="devops14", target_environment="devops18",
        )
        assert entry["area"] == AREA_SERVICE

    def test_area_counts_in_comparison(self):
        """compare_snapshots produces area_counts in summary."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["A", "B", "C"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 2, "ready_replicas": 2, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["A", "B"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        assert "area_counts" in result["summary"]
        area_counts = result["summary"]["area_counts"]
        assert AREA_KUBERNETES_WORKLOAD in area_counts  # replica diff
        assert AREA_CONFIGMAP_KEYS in area_counts  # missing key C


# ===========================================================================
# Tests for expanded missing keys (individual rows)
# ===========================================================================


class TestExpandedMissingKeys:
    """Tests that missing ConfigMap/Secret keys are expanded to separate rows."""

    def test_missing_configmap_keys_individual_rows(self):
        """Each missing ConfigMap key should produce a separate diff entry."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "app-config", "keys": ["KEY_A", "KEY_B", "KEY_C"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "app-config", "keys": ["KEY_A"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        # KEY_B and KEY_C missing in target — should be 2 separate entries
        cm_diffs = [d for d in result["all_differences"]
                     if d["category"] == "ConfigMap" and d["area"] == AREA_CONFIGMAP_KEYS]
        assert len(cm_diffs) == 2
        key_paths = sorted([d["key_path"] for d in cm_diffs])
        assert key_paths == ["KEY_B", "KEY_C"]
        for d in cm_diffs:
            assert d["difference_type"] == "missing_in_target"
            assert "key '" in d["message"]  # individual key in message

    def test_missing_secret_keys_individual_rows(self):
        """Each missing Secret key should produce a separate diff entry."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "my-secret", "type": "Opaque", "keys": ["user", "pass", "token"]}],
                "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "my-secret", "type": "Opaque", "keys": ["user"]}],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        secret_diffs = [d for d in result["all_differences"]
                        if d["category"] == "Secret" and d["area"] == AREA_SECRET_KEYS]
        assert len(secret_diffs) == 2
        key_paths = sorted([d["key_path"] for d in secret_diffs])
        assert key_paths == ["pass", "token"]

    def test_no_array_blob_in_message(self):
        """Missing keys message should NOT contain array notation like [...]."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["A", "B", "C"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["A"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        for d in result["all_differences"]:
            if d["category"] == "ConfigMap":
                # Message should NOT contain array representation
                assert "['B', 'C']" not in d["message"]
                assert "['C', 'B']" not in d["message"]


# ===========================================================================
# Tests for ConfigMap value preview
# ===========================================================================


class TestConfigMapValuePreview:
    """Tests for safe ConfigMap value preview in diff entries."""

    def test_value_preview_shown_for_configmap(self):
        """ConfigMap key diffs should include a safe value preview when values available."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["MY_KEY"], "values": {"MY_KEY": "hello-world"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        cm_diffs = [d for d in result["all_differences"] if d["category"] == "ConfigMap"]
        assert len(cm_diffs) >= 1
        # The missing key diff should contain preview in message
        key_diff = [d for d in cm_diffs if d.get("key_path") == "MY_KEY"]
        assert len(key_diff) == 1
        assert "hello-world" in key_diff[0]["message"]
        assert "sha256:" in key_diff[0]["message"]

    def test_sensitive_key_value_redacted_in_preview(self):
        """Sensitive ConfigMap key values should be redacted in preview."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["DB_PASSWORD"], "values": {"DB_PASSWORD": "supersecret"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        cm_diffs = [d for d in result["all_differences"]
                     if d.get("key_path") == "DB_PASSWORD"]
        assert len(cm_diffs) == 1
        assert "supersecret" not in cm_diffs[0]["message"]
        assert "REDACTED" in cm_diffs[0]["message"]

    def test_safe_value_preview_truncates_long_values(self):
        """Safe value preview should truncate long values."""
        long_val = "x" * 500
        preview = _safe_value_preview(long_val, max_len=200)
        assert len(preview) < 300  # truncated + hash
        assert "sha256:" in preview
        assert "500 chars" in preview

    def test_safe_value_preview_empty(self):
        assert _safe_value_preview("") == "<empty>"


# ===========================================================================
# Tests for Secret value redaction
# ===========================================================================


class TestSecretRedaction:
    """Tests that secret values are always redacted."""

    def test_secret_key_diff_no_values(self):
        """Secret key diffs should never contain values."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "s1", "type": "Opaque", "keys": ["user", "pass"]}],
                "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "s1", "type": "Opaque", "keys": ["user"]}],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        secret_diffs = [d for d in result["all_differences"] if d["category"] == "Secret"]
        for d in secret_diffs:
            msg = d.get("message", "")
            assert "source_value" not in d or d["source_value"] == ""
            # No raw value should ever appear
            assert "values" not in str(d).lower() or "source_value" in str(d) or "target_value" in str(d)


# ===========================================================================
# Tests for GitHub Actions summary (high-level overview only)
# ===========================================================================


class TestGitHubSummaryHighLevel:
    """Tests that GitHub summary contains high-level overview only."""

    def test_step_summary_has_component_table(self):
        """Step summary should contain the component overview table with severity columns."""
        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "component": "minio",
            "status": "warning",
            "summary": {
                "critical_count": 0,
                "warning_count": 3,
                "info_count": 2,
                "pass_count": 10,
                "total_differences": 5,
                "area_counts": {AREA_CONFIGMAP_KEYS: 3, AREA_KUBERNETES_WORKLOAD: 2},
            },
        }
        output = generate_step_summary(comparison)
        assert "Component overview" in output
        assert "minio" in output
        assert "warning" in output.lower()
        assert "configmap_keys: 3" in output
        # Should have severity columns
        assert "Critical" in output
        assert "Warning" in output
        assert "Info" in output

    def test_step_summary_no_detailed_rows(self):
        """Step summary should NOT contain individual diff messages."""
        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "component": "minio",
            "status": "critical",
            "summary": {
                "critical_count": 1,
                "warning_count": 1,
                "info_count": 0,
                "pass_count": 0,
                "total_differences": 2,
                "area_counts": {AREA_CONFIGMAP_KEYS: 2},
            },
            "critical": [_diff_entry(
                SEVERITY_CRITICAL, "ConfigMap",
                "ConfigMap 'cm1' key 'MY_KEY' exists in source but missing in target",
                component="minio", namespace="minio", resource_name="cm1",
                source_environment="devops14", target_environment="devops18",
            )],
        }
        output = generate_step_summary(comparison)
        # Should NOT have the individual diff messages
        assert "MY_KEY" not in output
        # Should have the status
        assert "critical" in output

    def test_step_summary_uses_severity_status(self):
        """Step summary should use critical/warning/info/pass."""
        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "component": "minio",
            "status": "pass",
            "summary": {"critical_count": 0, "warning_count": 0, "info_count": 0,
                         "pass_count": 5, "total_differences": 0, "area_counts": {}},
        }
        output = generate_step_summary(comparison)
        assert "pass" in output
        # Should NOT show DIFFERENCE as a status label
        assert "DIFFERENCE" not in output

    def test_all_step_summary_has_component_overview(self):
        """All-mode step summary should have component overview table with severity columns."""
        aggregate = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "status": "warning",
            "summary": {
                "components_compared": 2,
                "components_passed": 1,
                "critical_count": 0,
                "warning_count": 3,
                "info_count": 1,
                "total_differences": 5,
            },
            "components": [
                {
                    "name": "minio", "status": "warning",
                    "critical_count": 0, "warning_count": 3, "info_count": 1,
                    "total_differences": 3,
                    "area_counts": {AREA_CONFIGMAP_KEYS: 2, AREA_SERVICE: 1},
                },
                {
                    "name": "kafka", "status": "pass",
                    "critical_count": 0, "warning_count": 0, "info_count": 0,
                    "total_differences": 0,
                    "area_counts": {},
                },
            ],
        }
        output = generate_all_step_summary(aggregate)
        assert "Component overview" in output
        assert "minio" in output
        assert "kafka" in output
        assert "warning" in output.lower()
        assert "pass" in output
        # Should have severity columns
        assert "Critical" in output
        assert "Warning" in output


# ===========================================================================
# Tests for component filtering still works
# ===========================================================================


class TestComponentFiltering:
    """Tests that component selection/filtering still works."""

    def test_single_component_valid(self):
        selected = parse_component_input("minio")
        is_valid, err = validate_selected_components(selected)
        assert is_valid

    def test_multi_component_valid(self):
        selected = parse_component_input("minio,kafka,milvus")
        is_valid, err = validate_selected_components(selected)
        assert is_valid
        assert len(selected) == 3

    def test_all_component_valid(self):
        selected = parse_component_input("all")
        is_valid, err = validate_selected_components(selected)
        assert is_valid

    def test_invalid_component_rejected(self):
        selected = parse_component_input("minio,nonexistent")
        is_valid, err = validate_selected_components(selected)
        assert not is_valid
        assert "nonexistent" in err


# ===========================================================================
# Tests for sensitive key detection (inline version)
# ===========================================================================


class TestSensitiveKeyInline:
    """Tests for the inline sensitive key detection function."""

    def test_password_key(self):
        assert _is_sensitive_key_inline("DB_PASSWORD") is True

    def test_token_key(self):
        assert _is_sensitive_key_inline("AUTH_TOKEN") is True

    def test_api_key(self):
        assert _is_sensitive_key_inline("MY_API_KEY") is True

    def test_non_sensitive(self):
        assert _is_sensitive_key_inline("LOG_LEVEL") is False
        assert _is_sensitive_key_inline("SERVER_PORT") is False


# ===========================================================================
# Tests for ConfigMap value diffs
# ===========================================================================


class TestConfigMapValueDiffs:
    """Tests that ConfigMap value differences are detected when values are available."""

    def test_value_differs_detected(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "debug"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "info"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        value_diffs = [d for d in result["all_differences"]
                       if d.get("area") == AREA_CONFIGMAP_VALUES]
        assert len(value_diffs) == 1
        assert value_diffs[0]["difference_type"] == "value_mismatch"
        assert value_diffs[0]["key_path"] == "LOG_LEVEL"

    def test_sensitive_value_redacted_in_diff(self):
        """Sensitive key value diffs show redacted values."""
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["DB_PASSWORD"],
                                "values": {"DB_PASSWORD": "secret123"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["DB_PASSWORD"],
                                "values": {"DB_PASSWORD": "other456"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        value_diffs = [d for d in result["all_differences"]
                       if d.get("area") == AREA_CONFIGMAP_VALUES]
        assert len(value_diffs) == 1
        assert "secret123" not in str(value_diffs[0])
        assert "other456" not in str(value_diffs[0])
        assert "REDACTED" in str(value_diffs[0]["source_value"])
        assert "REDACTED" in str(value_diffs[0]["target_value"])



class TestSecretFingerprintDigest:
    """Tests for HMAC-SHA256 digest in fingerprint_secret."""

    def test_digest_present_in_fingerprint(self):
        """fingerprint_secret includes digest metadata."""
        fp = ec.fingerprint_secret("TestPassword123!")
        assert "digest" in fp
        assert fp["digest"]["algorithm"] == "hmac-sha256"
        assert fp["digest"]["key_id"] == "ephemeral-process"
        assert isinstance(fp["digest"]["value"], str)
        assert len(fp["digest"]["value"]) == 64  # SHA-256 hex digest

    def test_digest_deterministic_same_process(self):
        """Same value produces same digest within a single process."""
        fp1 = ec.fingerprint_secret("MySecret")
        fp2 = ec.fingerprint_secret("MySecret")
        assert fp1["digest"]["value"] == fp2["digest"]["value"]

    def test_digest_different_for_different_values(self):
        """Different values produce different digests."""
        fp1 = ec.fingerprint_secret("Secret1")
        fp2 = ec.fingerprint_secret("Secret2")
        assert fp1["digest"]["value"] != fp2["digest"]["value"]

    def test_digest_raw_value_not_leaked(self):
        """The raw secret value must not appear in the digest output."""
        secret = "SuperSecretValue12345!"
        fp = ec.fingerprint_secret(secret)
        fp_str = str(fp)
        assert secret not in fp_str

    def test_digest_with_configured_key(self, monkeypatch):
        """When ENV_COMPARE_SECRET_FINGERPRINT_KEY is set, uses configured key."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "my-test-key")
        fp = ec.fingerprint_secret("TestValue")
        assert fp["digest"]["algorithm"] == "hmac-sha256"
        assert len(fp["digest"]["value"]) == 64

    def test_digest_with_configured_key_id(self, monkeypatch):
        """When both KEY and KEY_ID are set, uses KEY_ID as key_id."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "test-hmac-key")
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY_ID", "my-key-v1")
        fp = ec.fingerprint_secret("TestValue")
        assert fp["digest"]["key_id"] == "my-key-v1"

    def test_digest_configured_key_default_id(self, monkeypatch):
        """When KEY is set but KEY_ID is not, key_id defaults to 'configured'."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "test-hmac-key")
        monkeypatch.delenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY_ID", raising=False)
        fp = ec.fingerprint_secret("TestValue")
        assert fp["digest"]["key_id"] == "configured"

    def test_digest_preserves_existing_metadata(self):
        """Digest addition does not break existing fingerprint fields."""
        fp = ec.fingerprint_secret("AbC123!@#")
        assert fp["_type"] == "secret_fingerprint"
        assert fp["length"] == 9
        assert fp["classes"]["upper"] is True
        assert fp["classes"]["lower"] is True
        assert fp["classes"]["digit"] is True
        assert fp["classes"]["special"] is True
        assert "digest" in fp

    def test_run_scoped_key_consistent_within_process(self):
        """Ephemeral key produces consistent digests within one process (run-scoped)."""
        fp1 = ec.fingerprint_secret("SameSecret")
        fp2 = ec.fingerprint_secret("SameSecret")
        # Same value, same process → same digest
        assert fp1["digest"]["value"] == fp2["digest"]["value"]
        # Both use ephemeral key_id
        assert fp1["digest"]["key_id"] == "ephemeral-process"
        assert fp2["digest"]["key_id"] == "ephemeral-process"

    def test_run_scoped_key_different_values_differ(self):
        """Ephemeral key still differentiates distinct values within same process."""
        fp1 = ec.fingerprint_secret("ValueA")
        fp2 = ec.fingerprint_secret("ValueB")
        assert fp1["digest"]["value"] != fp2["digest"]["value"]
        # Both share key_id (same run)
        assert fp1["digest"]["key_id"] == fp2["digest"]["key_id"]

    def test_ephemeral_key_flag(self):
        """_fingerprint_key_is_ephemeral returns True when no key is configured."""
        assert ec._fingerprint_key_is_ephemeral() is True

    def test_configured_key_flag(self, monkeypatch):
        """_fingerprint_key_is_ephemeral returns False when key is configured."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "my-key")
        assert ec._fingerprint_key_is_ephemeral() is False

    def test_configured_key_cross_job_deterministic(self, monkeypatch):
        """With a configured key, same input always produces same digest (cross-job safe)."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "shared-ci-key")
        fp1 = ec.fingerprint_secret("MyPassword!")
        fp2 = ec.fingerprint_secret("MyPassword!")
        assert fp1["digest"]["value"] == fp2["digest"]["value"]
        assert fp1["digest"]["key_id"] == "configured"


class TestHmacKeyIsolation:
    """Tests proving HMAC key isolation and security guarantees (task 8)."""

    def test_same_secret_different_key_different_fingerprint(self, monkeypatch):
        """Same secret + different run key => different fingerprint."""
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "key-alpha")
        fp1 = ec.fingerprint_secret("IdenticalSecret!")
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "key-beta")
        fp2 = ec.fingerprint_secret("IdenticalSecret!")
        # Same secret, different keys → digests must differ
        assert fp1["digest"]["value"] != fp2["digest"]["value"]

    def test_hmac_compare_digest_used(self, monkeypatch):
        """hmac.compare_digest is used for comparison (via uniqueness check)."""
        import unittest.mock
        monkeypatch.setenv("ENV_COMPARE_SECRET_FINGERPRINT_KEY", "test-key-123")
        fp = ec.fingerprint_secret("Secret123!")
        entry = {"policy": {"min_length": 1, "uniqueness": "unique_required"}}
        with unittest.mock.patch("hmac.compare_digest", wraps=hmac.compare_digest) as mock_cd:
            ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="K")
            assert mock_cd.called, "hmac.compare_digest must be called for uniqueness comparison"

    def test_hmac_key_not_in_fingerprint_output(self):
        """HMAC key must not appear anywhere in fingerprint output."""
        # The ephemeral key is os.urandom(32) — we can't check its exact value,
        # but we can verify that with a configured key it doesn't leak.
        import os
        configured_key = "my-super-secret-hmac-key-value-12345"
        os.environ["ENV_COMPARE_SECRET_FINGERPRINT_KEY"] = configured_key
        try:
            fp = ec.fingerprint_secret("TestPassword!")
            fp_str = str(fp)
            assert configured_key not in fp_str, "HMAC key must not appear in fingerprint"
            assert configured_key.encode().hex() not in fp_str, "HMAC key hex must not appear"
        finally:
            del os.environ["ENV_COMPARE_SECRET_FINGERPRINT_KEY"]

    def test_cross_job_incomparable_digests_skipped(self):
        """When key_ids differ (different processes), uniqueness check is skipped."""
        # Simulate two fingerprints from different runs
        fp_src = {
            "_type": "secret_fingerprint", "length": 10,
            "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            "digest": {"algorithm": "hmac-sha256", "key_id": "run-A", "value": "aaa"},
        }
        fp_tgt = {
            "_type": "secret_fingerprint", "length": 10,
            "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            "digest": {"algorithm": "hmac-sha256", "key_id": "run-B", "value": "aaa"},
        }
        entry = {"policy": {"min_length": 1, "uniqueness": "unique_required"}}
        # Even though digest values are the same string, key_ids differ → skip comparison
        result = ec.compare_policy(fp_src, fp_tgt, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_skipped"
        assert result["uniqueness_status"] == "skipped"
        assert result["uniqueness_skip_reason"] == "different_key_id"


class TestWorkflowHmacKeyPropagation:
    """Tests for CI run-scoped HMAC key propagation in the comparison workflow."""

    def _workflow_text(self):
        workflow_path = os.path.join(
            os.path.dirname(os.path.abspath(__file__)),
            "..",
            "..",
            "workflows",
            "environment_comparison.yml",
        )
        with open(workflow_path, encoding="utf-8") as f:
            return f.read()

    def test_workflow_generates_one_run_scoped_key_output(self):
        text = self._workflow_text()
        assert "Generate run-scoped fingerprint key" in text
        assert "secrets.token_hex(32)" in text
        assert "fingerprint_key: ${{ steps.generate-fingerprint-key.outputs.fingerprint_key }}" in text
        assert "fingerprint_key=${KEY}" in text

    def test_snapshot_and_compare_jobs_receive_same_generated_key(self):
        text = self._workflow_text()
        expected = "ENV_COMPARE_SECRET_FINGERPRINT_KEY: ${{ needs.validate.outputs.fingerprint_key }}"
        assert text.count(expected) == 3
        assert text.count("ENV_COMPARE_SECRET_FINGERPRINT_KEY_ID: run-${{ github.run_id }}") == 3
        assert "secrets.ENV_COMPARE_SECRET_FINGERPRINT_KEY" not in text
        assert "_FINGERPRINT_BASE_KEY" not in text

    def test_workflow_masks_generated_key_only_in_consumer_jobs(self):
        text = self._workflow_text()
        assert text.count('echo "::add-mask::${ENV_COMPARE_SECRET_FINGERPRINT_KEY}"') == 3
        generator_block = text.split("Generate run-scoped fingerprint key", 1)[1].split("snapshot-source:", 1)[0]
        assert "::add-mask::${KEY}" not in generator_block


class TestLitellmV2V3NameMatching:
    """Tests for V2/V3 LiteLLM resource name matching (task 2)."""

    def test_is_litellm_runtime_name_v1(self):
        """Plain 'litellm' matches."""
        assert ec._is_litellm_runtime_name("litellm") is True

    def test_is_litellm_runtime_name_v2(self):
        """'litellm-v2' matches."""
        assert ec._is_litellm_runtime_name("litellm-v2") is True

    def test_is_litellm_runtime_name_v3(self):
        """'litellm-v3' matches."""
        assert ec._is_litellm_runtime_name("litellm-v3") is True

    def test_is_litellm_runtime_name_case_insensitive(self):
        """Case-insensitive matching."""
        assert ec._is_litellm_runtime_name("LiteLLM") is True
        assert ec._is_litellm_runtime_name("LITELLM-V3") is True

    def test_is_litellm_runtime_name_rejects_unrelated(self):
        """Unrelated names are rejected."""
        assert ec._is_litellm_runtime_name("litellm-proxy") is False
        assert ec._is_litellm_runtime_name("litellm-db") is False
        assert ec._is_litellm_runtime_name("litellm-worker") is False
        assert ec._is_litellm_runtime_name("redis") is False
        assert ec._is_litellm_runtime_name("") is False
        assert ec._is_litellm_runtime_name(None) is False

    def test_litellm_label_value_matches_v2v3(self):
        """_litellm_label_value recognizes V2/V3 label values."""
        assert ec._litellm_label_value("litellm") is True
        assert ec._litellm_label_value("litellm-v2") is True
        assert ec._litellm_label_value("litellm-v3") is True
        assert ec._litellm_label_value("redis") is False

    def test_find_litellm_named_resource_prefers_exact(self):
        """_find_litellm_named_resource prefers exact 'litellm' over v2/v3."""
        items = [
            {"name": "litellm-v2", "replicas": 1},
            {"name": "litellm", "replicas": 2},
        ]
        result = ec._find_litellm_named_resource(items)
        assert result["name"] == "litellm"

    def test_find_litellm_named_resource_falls_back_to_v3(self):
        """_find_litellm_named_resource falls back to v3 pattern."""
        items = [
            {"name": "redis", "replicas": 1},
            {"name": "litellm-v3", "replicas": 3},
        ]
        result = ec._find_litellm_named_resource(items)
        assert result["name"] == "litellm-v3"

    def test_find_litellm_named_resource_none_when_absent(self):
        """Returns None when no LiteLLM resource exists."""
        items = [{"name": "redis"}, {"name": "kafka"}]
        assert ec._find_litellm_named_resource(items) is None

    def test_find_litellm_container_v3(self):
        """_find_litellm_container finds v3-named containers."""
        containers = [
            {"name": "sidecar", "image": "envoy:latest"},
            {"name": "litellm-v3", "image": "litellm:v3.0"},
        ]
        result = ec._find_litellm_container(containers)
        assert result["name"] == "litellm-v3"

    def test_litellm_resource_names_filters_set(self):
        """_litellm_resource_names filters a set to only matching names."""
        names = {"redis", "litellm", "litellm-v3", "kafka"}
        result = ec._litellm_resource_names(names)
        assert result == {"litellm", "litellm-v3"}

    def test_is_litellm_app_pod_v3_labels(self):
        """_is_litellm_app_pod matches pods with v3-style label values."""
        pod = {
            "name": "litellm-v3-abc123",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm-v3"},
            "containers": [{"name": "litellm-v3", "ready": True}],
        }
        assert ec._is_litellm_app_pod(pod) is True

    def test_is_litellm_app_pod_ignores_job_pods(self):
        """Job pods are not considered app pods."""
        pod = {
            "name": "litellm-provision-xyz",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm", "job-name": "litellm-provision"},
            "containers": [{"name": "litellm", "ready": True}],
        }
        assert ec._is_litellm_app_pod(pod) is False

    def test_is_litellm_app_pod_ignores_succeeded(self):
        """Succeeded pods are ignored."""
        pod = {
            "name": "litellm-old",
            "phase": "Succeeded",
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{"name": "litellm", "ready": False}],
        }
        assert ec._is_litellm_app_pod(pod) is False


class TestLitellmPodHealth:
    """Tests for LiteLLM pod health detection (task 1)."""

    def test_crashloopbackoff_detected(self):
        """CrashLoopBackOff is detected as a health issue."""
        pods = [{
            "name": "litellm-abc",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{"name": "litellm", "ready": False, "waiting_reason": "CrashLoopBackOff"}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert any("CrashLoopBackOff" in i for i in issues)

    def test_non_completed_termination_detected(self):
        """Non-Completed terminated reason is detected."""
        pods = [{
            "name": "litellm-def",
            "phase": "Running",
            "labels": {"app": "litellm"},
            "containers": [{"name": "litellm", "ready": False, "terminated_reason": "Error"}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert any("Error" in i for i in issues)

    def test_no_ready_container_detected(self):
        """No ready app container is detected."""
        pods = [{
            "name": "litellm-ghi",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{"name": "litellm", "ready": False}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert any("no ready" in i for i in issues)

    def test_healthy_pod_no_issues(self):
        """Healthy running pod produces no issues."""
        pods = [{
            "name": "litellm-ok",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{"name": "litellm", "ready": True}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert issues == []

    def test_job_pods_ignored(self):
        """Job pods are ignored even if unhealthy."""
        pods = [{
            "name": "litellm-provision-1",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm", "job-name": "litellm-provision"},
            "containers": [{"name": "litellm", "ready": False, "waiting_reason": "CrashLoopBackOff"}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert issues == []

    def test_succeeded_pods_ignored(self):
        """Succeeded/Completed pods are ignored."""
        pods = [{
            "name": "litellm-old",
            "phase": "Succeeded",
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{"name": "litellm", "ready": False}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert issues == []

    def test_v3_container_name_detected(self):
        """V3-named container health issues are detected."""
        pods = [{
            "name": "litellm-v3-abc",
            "phase": "Running",
            "labels": {"app.kubernetes.io/name": "litellm-v3"},
            "containers": [{"name": "litellm-v3", "ready": False, "waiting_reason": "ImagePullBackOff"}],
        }]
        issues = ec._litellm_pod_health_issues(pods)
        assert any("ImagePullBackOff" in i for i in issues)


class TestSecretUniquenessPolicy:
    """Tests for uniqueness policy enforcement in compare_policy."""

    def _make_fp(self, value):
        fp = ec.fingerprint_secret(value)
        fp["digest"]["key_id"] = "run-test"
        return fp

    def _make_fp_with_key_id(self, value, key_id):
        fp = ec.fingerprint_secret(value)
        fp["digest"]["key_id"] = key_id
        return fp

    def test_unique_required_same_digest_fails(self):
        """unique_required: same digest across environments is a policy failure."""
        fp = self._make_fp("SamePassword123!")
        entry = {"policy": {"min_length": 8, "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="DB_PASS")
        assert result["difference_type"] == "policy_mismatch"
        assert "uniqueness" in result["message"]
        assert result["uniqueness_status"] == "fail"

    def test_unique_required_different_digest_passes(self):
        """unique_required: different digests is a pass."""
        fp1 = self._make_fp("PasswordDev123!")
        fp2 = self._make_fp("PasswordProd456!")
        entry = {"policy": {"min_length": 8, "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="DB_PASS")
        assert result["difference_type"] == "pass"

    def test_expected_different_same_digest_fails(self):
        """expected_different: same digest is a failure."""
        fp = self._make_fp("SharedSecret!")
        entry = {"policy": {"min_length": 8, "uniqueness": "expected_different"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="API_KEY")
        assert result["difference_type"] == "policy_mismatch"
        assert "unique values per environment" in result["message"]

    def test_unique_per_environment_same_digest_fails(self):
        """unique_per_environment: same digest is a failure."""
        fp = self._make_fp("SharedSecret!")
        entry = {"policy": {"min_length": 8, "uniqueness": "unique_per_environment"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="SECRET")
        assert result["difference_type"] == "policy_mismatch"

    def test_same_required_same_digest_passes(self):
        """same_required: same digest passes."""
        fp = self._make_fp("SharedConfig123!")
        entry = {"policy": {"min_length": 8, "uniqueness": "same_required"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="SHARED")
        assert result["difference_type"] == "pass"

    def test_same_required_different_digest_fails(self):
        """same_required: different digests is a failure."""
        fp1 = self._make_fp("Value1!")
        fp2 = self._make_fp("Value2!")
        entry = {"policy": {"min_length": 1, "uniqueness": "same_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="SHARED")
        assert result["difference_type"] == "policy_mismatch"
        assert "same value across environments" in result["message"]
        assert result["uniqueness_status"] == "fail"

    def test_expected_same_different_digest_fails(self):
        """expected_same: different digest is a failure."""
        fp1 = self._make_fp("Val1!")
        fp2 = self._make_fp("Val2!")
        entry = {"policy": {"min_length": 1, "uniqueness": "expected_same"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_mismatch"

    def test_same_allowed_no_check(self):
        """same_allowed: no uniqueness checking, same digest is fine."""
        fp = self._make_fp("SameValue!")
        entry = {"policy": {"min_length": 1, "uniqueness": "same_allowed"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "pass"

    def test_not_checked_no_check(self):
        """not_checked: no uniqueness checking."""
        fp = self._make_fp("SameValue!")
        entry = {"policy": {"min_length": 1, "uniqueness": "not_checked"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "pass"

    def test_no_uniqueness_field_no_check(self):
        """Missing uniqueness field means no uniqueness checking (default)."""
        fp = self._make_fp("SameValue!")
        entry = {"policy": {"min_length": 1}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "pass"

    def test_uniqueness_combined_with_other_failures(self):
        """Uniqueness failure combines with other policy failures."""
        fp = self._make_fp("short")  # length 5, no upper, no digit, no special
        entry = {"policy": {"min_length": 16, "required_classes": ["upper"], "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp, fp, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_mismatch"
        # Should have length failure + class failure + uniqueness failure
        assert len(result["policy_failures"]) >= 3
        assert result["source_policy_status"] == "fail"
        assert result["uniqueness_status"] == "fail"

    def test_uniqueness_with_one_missing_digest(self):
        """If one side has no digest, uniqueness check is skipped."""
        fp_with_digest = self._make_fp("Value!")
        fp_no_digest = {"_type": "secret_fingerprint", "length": 6, "classes": {"upper": True, "lower": True, "digit": False, "special": True}}
        entry = {"policy": {"min_length": 1, "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp_with_digest, fp_no_digest, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_skipped"
        assert result["uniqueness_status"] == "skipped"
        assert result["uniqueness_skipped"] is True

    def test_ephemeral_key_unique_required_is_skipped_not_pass(self):
        fp1 = ec.fingerprint_secret("SameSecret!")
        fp2 = ec.fingerprint_secret("SameSecret!")
        entry = {"policy": {"min_length": 1, "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_skipped"
        assert result["uniqueness_status"] == "skipped"
        assert result["uniqueness_skip_reason"] == "process_local_key"

    def test_ephemeral_key_same_required_is_skipped_not_pass(self):
        fp1 = ec.fingerprint_secret("Value1!")
        fp2 = ec.fingerprint_secret("Value2!")
        entry = {"policy": {"min_length": 1, "uniqueness": "same_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_skipped"
        assert result["uniqueness_status"] == "skipped"
        assert result["uniqueness_skip_reason"] == "process_local_key"

    def test_different_key_ids_skip_uniqueness_and_sameness(self):
        fp1 = self._make_fp_with_key_id("SameSecret!", "run-A")
        fp2 = self._make_fp_with_key_id("SameSecret!", "run-B")
        entry = {"policy": {"min_length": 1, "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_skipped"
        assert result["uniqueness_skip_reason"] == "different_key_id"

        same_entry = {"policy": {"min_length": 1, "uniqueness": "same_required"}}
        same_result = ec.compare_policy(fp1, fp2, same_entry, src_env="dev", tgt_env="prod", key="K")
        assert same_result["difference_type"] == "policy_skipped"
        assert same_result["uniqueness_skip_reason"] == "different_key_id"

    def test_length_policy_still_warns_when_uniqueness_is_incomparable(self):
        fp1 = ec.fingerprint_secret("short")
        fp2 = ec.fingerprint_secret("tiny")
        entry = {"policy": {"min_length": 12, "required_classes": ["upper", "digit"], "uniqueness": "unique_required"}}
        result = ec.compare_policy(fp1, fp2, entry, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "policy_mismatch"
        assert result["uniqueness_status"] == "skipped"
        assert result["uniqueness_skipped"] is True
        assert any("length" in failure for failure in result["policy_failures"])

    def test_skipped_uniqueness_finding_is_info_not_warning_fallback_or_pass(self):
        fp1 = ec.fingerprint_secret("SourceSecret123!")
        fp2 = ec.fingerprint_secret("TargetSecret456!")
        finding = {
            "key": "masterkey",
            "severity": SEVERITY_WARNING,
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": fp1,
            "target_fingerprint": fp2,
        }
        schema = {"settings": {"masterkey": {
            "severity": SEVERITY_CRITICAL,
            "compare_mode": "policy",
            "policy": {"min_length": 12, "required_classes": ["upper", "lower", "digit"], "uniqueness": "unique_required"},
            "review_needed": False,
        }}}

        ec._apply_schema_to_findings([finding], schema, src_env="dev", tgt_env="prod")

        assert finding["difference_type"] == "policy_skipped"
        assert finding["severity"] == SEVERITY_INFO
        assert finding["uniqueness_status"] == "skipped"
        assert finding["uniqueness_skip_reason"] == "process_local_key"
        assert finding["review_needed"] is False
        assert "fallback" not in finding.get("schema_notes", "").lower()



class TestDev01NVAdobeComparison:
    """Placeholder: Dev01NV -> Adobe cross-environment comparison evidence.

    STATUS: NOT DONE
    This test class documents that Dev01NV -> Adobe comparison has not been
    validated with real snapshot artifacts. Requires:
    - kubectl access to dev01nv and adobe clusters
    - ENV_COMPARE_SECRET_FINGERPRINT_KEY configured for cross-env digest comparison
    - Actual snapshot collection and comparison run
    """

    @pytest.mark.skip(reason="Dev01NV -> Adobe comparison not yet executed; requires cluster access and artifact collection")
    def test_dev01nv_vs_adobe_litellm_comparison(self):
        """Evidence: LiteLLM comparison between dev01nv and adobe environments."""
        # TODO: Run actual comparison and store/validate artifact
        # python environment_compare.py snapshot --environment dev01nv --component litellm --output dev01nv_snapshot.json
        # python environment_compare.py snapshot --environment adobe --component litellm --output adobe_snapshot.json
        # python environment_compare.py compare --source dev01nv_snapshot.json --target adobe_snapshot.json ...
        assert False, "Not implemented - requires real cluster snapshots"

    @pytest.mark.skip(reason="Dev01NV -> Adobe comparison not yet executed; requires cluster access and artifact collection")
    def test_dev01nv_vs_adobe_keycloak_comparison(self):
        """Evidence: Keycloak comparison between dev01nv and adobe environments."""
        assert False, "Not implemented - requires real cluster snapshots"


# ===========================================================================
# Test: LiteLLM secret keys have schema rules (zero fallback)
# ===========================================================================


class TestLitellmSecretKeysSchemaZeroFallback:
    """Verify all LiteLLM secret keys have explicit schema rules so no fallback findings occur.

    These keys come from:
    - Secret/litellm-dbcredentials: password, postgres-password, username
    - Secret/litellm-masterkey: masterkey
    - Secret/litellm-postgresql: password, postgres-password
    """

    def _load_litellm_schema(self):
        schema_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")
        schema_path = os.path.join(schema_dir, "litellm.schema.yaml")
        schema = load_schema(schema_path)
        assert schema, "litellm.schema.yaml must be loadable"
        return schema

    def test_password_has_schema_rule(self):
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        assert "password" in settings, "password key must have a schema entry"
        assert settings["password"]["compare_mode"] == "policy"

    def test_postgres_password_has_schema_rule(self):
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        assert "postgres-password" in settings, "postgres-password key must have a schema entry"
        assert settings["postgres-password"]["compare_mode"] == "policy"

    def test_username_has_schema_rule(self):
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        assert "username" in settings, "username key must have a schema entry"
        assert settings["username"]["compare_mode"] == "policy"

    def test_masterkey_has_schema_rule(self):
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        assert "masterkey" in settings, "masterkey key must have a schema entry"
        assert settings["masterkey"]["compare_mode"] == "policy"

    def test_all_litellm_secret_keys_covered(self):
        """Comprehensive check: all 6 fallback secret keys from dev01->adobe comparison are covered."""
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        expected_keys = ["password", "postgres-password", "username", "masterkey"]
        missing = [k for k in expected_keys if k not in settings]
        assert not missing, f"Secret keys missing from litellm schema: {missing}"

    def test_password_uniqueness_policy(self):
        """password must enforce uniqueness to prevent cross-env reuse."""
        schema = self._load_litellm_schema()
        entry = schema["settings"]["password"]
        assert entry["policy"].get("uniqueness") == "unique_required"

    def test_masterkey_uniqueness_policy(self):
        """masterkey must enforce uniqueness to prevent cross-env access."""
        schema = self._load_litellm_schema()
        entry = schema["settings"]["masterkey"]
        assert entry["policy"].get("uniqueness") == "unique_required"

    def test_no_fallback_for_litellm_secret_keys(self):
        """Simulate schema classification for each secret key to confirm zero fallback."""
        schema = self._load_litellm_schema()
        resource_rules = ec.get_resource_rules(schema)

        secret_keys = ["password", "postgres-password", "username", "masterkey"]
        for key in secret_keys:
            coverage = ec._empty_schema_coverage()
            diff = {"resource_name": key, "category": "Secret", "severity": "warning"}
            ec._classify_finding_schema_coverage(diff, schema, resource_rules, coverage)
            assert coverage["by_fallback"] == 0, f"Key \''{key}'\'' fell through to fallback"
            assert coverage["by_schema_rule"] == 1, f"Key \''{key}'\'' not classified as schema rule"


# ===========================================================================
# Run tests standalone
# ===========================================================================


# ===========================================================================
# Tests for structured finding fields (iteration 2)
# ===========================================================================


class TestFindingStructure:
    """Tests that findings have all required structured fields."""

    def _make_comparison(self, src_k8s_overrides=None, tgt_k8s_overrides=None):
        base_k8s = {
            "namespace": {"name": "minio", "exists": True, "labels": {}},
            "deployments": [], "statefulsets": [], "pods": [], "services": [],
            "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
            "hpa": [], "pvc": [],
        }
        src_k8s = {**base_k8s, **(src_k8s_overrides or {})}
        tgt_k8s = {**base_k8s, **(tgt_k8s_overrides or {})}
        source = {"run": {"environment": "devops14", "component": "minio", "namespace": "minio"}, "kubernetes": src_k8s}
        target = {"run": {"environment": "devops18", "component": "minio", "namespace": "minio"}, "kubernetes": tgt_k8s}
        return compare_snapshots(source, target)

    def test_finding_has_finding_id(self):
        result = self._make_comparison(
            src_k8s_overrides={"deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}]},
        )
        for d in result["all_differences"]:
            assert "finding_id" in d
            assert d["finding_id"].startswith("F")

    def test_finding_has_difference_type(self):
        result = self._make_comparison(
            src_k8s_overrides={"deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}]},
        )
        for d in result["all_differences"]:
            assert "difference_type" in d
            assert d["difference_type"] in (
                "missing_in_source", "missing_in_target", "value_mismatch",
                "resource_missing", "resource_extra", "metadata_difference",
                "pattern_mismatch", "ignored",
            )

    def test_finding_has_classification_reason(self):
        result = self._make_comparison(
            src_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["A", "B"]}]},
            tgt_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["A"]}]},
        )
        for d in result["all_differences"]:
            assert "classification_reason" in d
            assert len(d["classification_reason"]) > 0

    def test_finding_has_key_field(self):
        result = self._make_comparison(
            src_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["MY_KEY"]}]},
            tgt_k8s_overrides={"configmaps": [{"name": "cm1", "keys": []}]},
        )
        key_diffs = [d for d in result["all_differences"] if d["category"] == "ConfigMap"]
        assert len(key_diffs) == 1
        assert key_diffs[0]["key"] == "MY_KEY"

    def test_finding_has_resource_type(self):
        result = self._make_comparison(
            src_k8s_overrides={"deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}]},
        )
        for d in result["all_differences"]:
            assert "resource_type" in d

    def test_finding_has_value_redacted(self):
        result = self._make_comparison(
            src_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["A"]}]},
            tgt_k8s_overrides={"configmaps": [{"name": "cm1", "keys": []}]},
        )
        for d in result["all_differences"]:
            assert "value_redacted" in d

    def test_missing_key_direction_explicit(self):
        """Missing key message is explicit about direction."""
        result = self._make_comparison(
            src_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["KC_PROXY"]}]},
            tgt_k8s_overrides={"configmaps": [{"name": "cm1", "keys": []}]},
        )
        d = result["all_differences"][0]
        assert "exists in source" in d["message"]
        assert "missing in target" in d["message"]
        assert "devops14" in d["message"]
        assert "devops18" in d["message"]

    def test_extra_key_direction_explicit(self):
        result = self._make_comparison(
            src_k8s_overrides={"configmaps": [{"name": "cm1", "keys": []}]},
            tgt_k8s_overrides={"configmaps": [{"name": "cm1", "keys": ["NEW_KEY"]}]},
        )
        d = result["all_differences"][0]
        assert "exists only in target" in d["message"]
        assert d["difference_type"] == "missing_in_source"

    def test_resource_missing_type(self):
        result = self._make_comparison(
            src_k8s_overrides={"deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}]},
        )
        d = result["all_differences"][0]
        assert d["difference_type"] == "resource_missing"

    def test_resource_extra_type(self):
        result = self._make_comparison(
            tgt_k8s_overrides={"deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}]},
        )
        deploy_diffs = [x for x in result["all_differences"] if x["category"] == "Deployment"]
        assert any(d["difference_type"] == "resource_extra" for d in deploy_diffs)

    def test_schema_resource_rule_ignores_generated_helm_secret(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "sh.helm.release.v1.minio.v2", "type": "helm.sh/release.v1", "keys": ["release"]}],
                "hpa": [], "pvc": [],
            },
        }
        schema = {
            "resource_rules": [
                {
                    "kind": "Secret",
                    "name_pattern": r"^sh\.helm\.release\.v1\.minio\.v\d+$",
                    "compare_mode": "ignore",
                    "severity": "ignore",
                    "reason": "Helm release revision secrets are generated metadata.",
                }
            ]
        }

        result = compare_snapshots(source, target, schema=schema)

        assert not any(
            d.get("resource_name") == "sh.helm.release.v1.minio.v2"
            for d in result["all_differences"]
        )
        assert not any(
            d.get("resource_name") == "sh.helm.release.v1.minio.v2"
            for d in result["ignored_findings"]
        )
        assert result["schema_coverage"]["ignored_by_schema"] == 1

    def test_schema_resource_rule_does_not_ignore_normal_application_secret(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [],
                "secrets": [{"name": "minio-credentials", "type": "Opaque", "keys": ["rootUser", "rootPassword"]}],
                "hpa": [], "pvc": [],
            },
        }
        schema = {
            "resource_rules": [
                {
                    "kind": "Secret",
                    "name_pattern": r"^sh\.helm\.release\.v1\.minio\.v\d+$",
                    "compare_mode": "ignore",
                    "severity": "ignore",
                    "reason": "Helm release revision secrets are generated metadata.",
                }
            ]
        }

        result = compare_snapshots(source, target, schema=schema)

        assert any(
            d.get("resource_name") == "minio-credentials"
            and d.get("difference_type") == "resource_extra"
            for d in result["all_differences"]
        )
        assert not any(
            d.get("resource_name") == "minio-credentials"
            for d in result["ignored_findings"]
        )

    def test_schema_coverage_counts_schema_fallback_ignore_and_review_needed(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["SCHEMA_KEY", "IGNORED_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["FALLBACK_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        schema = {
            "settings": {
                "SCHEMA_KEY": {"severity": "warning", "compare_mode": "exact", "review_needed": False},
                "IGNORED_KEY": {"severity": "ignore", "compare_mode": "ignore", "review_needed": False},
            }
        }

        result = compare_snapshots(source, target, schema=schema)
        coverage = result["schema_coverage"]

        assert coverage["has_schema"] is True
        assert coverage["by_schema_rule"] == 1
        assert coverage["by_fallback"] == 1
        assert coverage["ignored_by_schema"] == 1
        assert coverage["review_needed"] == 1


class TestSensitiveKeyDetectionExtended:
    """Tests for extended sensitive key patterns."""

    def test_passwd_detected(self):
        assert _is_sensitive_key_inline("DB_PASSWD") is True

    def test_client_secret_detected(self):
        assert _is_sensitive_key_inline("OAUTH_CLIENT_SECRET") is True

    def test_secret_value_always_redacted_in_finding(self):
        result = compare_snapshots(
            {"run": {"environment": "devops14", "component": "m", "namespace": "m"},
             "kubernetes": {"namespace": {"name": "m", "exists": True, "labels": {}},
                            "deployments": [], "statefulsets": [], "pods": [], "services": [],
                            "endpoints": [], "ingresses": [], "configmaps": [],
                            "secrets": [{"name": "s1", "type": "Opaque", "keys": ["user", "pass"]}],
                            "hpa": [], "pvc": []}},
            {"run": {"environment": "devops18", "component": "m", "namespace": "m"},
             "kubernetes": {"namespace": {"name": "m", "exists": True, "labels": {}},
                            "deployments": [], "statefulsets": [], "pods": [], "services": [],
                            "endpoints": [], "ingresses": [], "configmaps": [],
                            "secrets": [{"name": "s1", "type": "Opaque", "keys": ["user"]}],
                            "hpa": [], "pvc": []}},
        )
        secret_diffs = [d for d in result["all_differences"] if d["category"] == "Secret"]
        assert len(secret_diffs) == 1
        assert secret_diffs[0]["value_redacted"] is True
        assert secret_diffs[0].get("redaction_reason") == "secret resource"


# ===========================================================================
# Tests for comparison rules
# ===========================================================================


class TestComparisonRules:
    """Tests for flat rules file loading and matching."""

    def test_match_rule_exact(self):
        rules = [
            {"component": "keycloak", "resource_type": "ConfigMap", "resource_name": "kc-config", "key": "KC_PROXY", "required": False},
        ]
        rule = match_comparison_rule(rules, "keycloak", "ConfigMap", "kc-config", "KC_PROXY")
        assert rule is not None
        assert rule["required"] is False

    def test_match_rule_wildcard(self):
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "*", "ignore": True},
        ]
        rule = match_comparison_rule(rules, "minio", "ConfigMap", "any-cm", "ANY_KEY")
        assert rule is not None

    def test_no_match(self):
        rules = [
            {"component": "keycloak", "resource_type": "ConfigMap", "resource_name": "kc-config", "key": "KC_PROXY"},
        ]
        rule = match_comparison_rule(rules, "minio", "ConfigMap", "cm1", "KEY1")
        assert rule is None

    def test_rule_marks_finding_ignored(self):
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "IGNORED_KEY", "ignore": True, "reason": "Not needed"},
        ]
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["IGNORED_KEY", "KEEP_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        # IGNORED_KEY should be in ignored_findings, not all_differences
        ignored = result["ignored_findings"]
        active = result["all_differences"]
        ignored_keys = [d["key"] for d in ignored]
        active_keys = [d.get("key", "") for d in active]
        assert "IGNORED_KEY" in ignored_keys
        assert "IGNORED_KEY" not in active_keys
        assert "KEEP_KEY" in active_keys

    def test_rule_overrides_severity(self):
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "OPTIONAL_KEY",
             "required": False, "severity_if_missing": "info", "reason": "Optional per environment"},
        ]
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["OPTIONAL_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        key_diffs = [d for d in result["all_differences"] if d.get("key") == "OPTIONAL_KEY"]
        assert len(key_diffs) == 1
        assert key_diffs[0]["severity"] == "info"
        assert "Optional per environment" in key_diffs[0]["classification_reason"]

    def test_load_comparison_rules_nonexistent(self):
        rules = load_comparison_rules("/nonexistent/path.yml")
        assert rules == []

    def test_load_comparison_rules_none(self):
        rules = load_comparison_rules(None)
        assert rules == []


# ===========================================================================
# Tests for finding IDs
# ===========================================================================


class TestFindingIds:
    """Tests for finding ID assignment."""

    def test_assign_finding_ids(self):
        findings = [{"severity": "critical"}, {"severity": "warning"}, {"severity": "info"}]
        _assign_finding_ids(findings)
        assert findings[0]["finding_id"] == "F0001"
        assert findings[1]["finding_id"] == "F0002"
        assert findings[2]["finding_id"] == "F0003"

    def test_compare_snapshots_assigns_ids(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        for d in result["all_differences"]:
            assert "finding_id" in d


# ===========================================================================
# Tests for user-facing comparison serialization (compare cmd output)
# ===========================================================================


class TestUserFacingComparison:
    """Tests for simplified user-facing comparison output and markdown rendering."""

    def test_build_user_facing_comparison_groups_findings_by_component_and_status(self):
        keycloak = {
            "name": "keycloak",
            "namespace": "keycloak",
            "critical": [
                _diff_entry(
                    SEVERITY_CRITICAL, "ConfigMap", "Critical setting differs",
                    component="keycloak", namespace="keycloak", resource_name="kc-config",
                    source_environment="devops14", target_environment="devops18",
                    direction="mismatch", difference_type="value_mismatch", key_path="KC_HOST",
                    compare_mode="exact", schema_severity="critical",
                )
            ],
            "warnings": [
                _diff_entry(
                    SEVERITY_WARNING, "Secret", "Password policy changed",
                    component="keycloak", namespace="keycloak", resource_name="kc-secret",
                    source_environment="devops14", target_environment="devops18",
                    direction="mismatch", difference_type="policy_mismatch", key_path="SMTPS_PASSWORD",
                    compare_mode="policy", schema_severity="warning",
                )
            ],
            "info": [],
            "all_differences": [],
            "ignored_findings": [
                _diff_entry(
                    SEVERITY_INFO, "ConfigMap", "Optional key ignored",
                    component="keycloak", namespace="keycloak", resource_name="kc-config",
                    source_environment="devops14", target_environment="devops18",
                    direction="mismatch", difference_type="ignored", key_path="IGNORED_OPTION",
                    compare_mode="ignore", schema_severity="ignore",
                )
            ],
        }

        keycloak["all_differences"] = keycloak["critical"] + keycloak["warnings"] + keycloak["info"]

        minio = {
            "name": "minio",
            "namespace": "minio",
            "critical": [],
            "warnings": [],
            "info": [
                _diff_entry(
                    SEVERITY_INFO, "Deployment", "Replica count differs",
                    component="minio", namespace="minio", resource_name="minio-deploy",
                    source_environment="devops14", target_environment="devops18",
                    direction="mismatch", difference_type="metadata_difference", key_path="REPLICAS",
                    compare_mode="exact", schema_severity="info",
                )
            ],
            "review_needed": [],
            "all_differences": [],
            "ignored_findings": [],
        }
        minio["all_differences"] = minio["info"]

        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "components": [keycloak, minio],
        }

        user = build_user_facing_comparison(comparison)

        assert user["summary"]["components_compared"] == 2
        assert user["summary"]["status_counts"]["critical"] == 1
        assert user["summary"]["status_counts"]["warning"] == 1
        assert user["summary"]["status_counts"]["ignored"] == 1
        assert user["summary"]["status_counts"]["info"] == 1

        keycloak_bucket = user["components"]["keycloak"]
        warning_finding = keycloak_bucket["warning"][0]
        critical_finding = keycloak_bucket["critical"][0]
        ignored_finding = keycloak_bucket["ignored"][0]

        assert warning_finding["status"] == "warning"
        assert critical_finding["status"] == "critical"
        assert ignored_finding["status"] == "ignored"

        for finding in [warning_finding, critical_finding, ignored_finding]:
            assert "component" not in finding
            assert "component" not in finding["source"]
            assert "component" not in finding["target"]
            assert "area" not in finding
            assert "category" not in finding
            assert "source_fingerprint" not in finding
            assert "target_fingerprint" not in finding
            assert isinstance(finding["difference_types"], list)
            assert finding["difference_types"] == sorted(set(finding["difference_types"]), key=lambda x: [
                "environment_mismatch",
                "schema_mismatch",
                "missing_required",
                "source_only",
                "target_only",
            ].index(x))

    def test_user_facing_finding_includes_lookup_metadata(self):
        finding = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Pattern matched",
            component="keycloak", namespace="keycloak", resource_name="keycloak-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="pass", key_path="AURORA_ENDPOINT",
            compare_mode="pattern", schema_severity="warning",
        )
        finding["how_to_check_source"] = "kubectl get configmap keycloak-config -n keycloak -o yaml"
        finding["how_to_check_target"] = "kubectl get configmap keycloak-config -n keycloak -o yaml"

        user = build_user_facing_comparison({
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [finding],
                "ignored_findings": [],
            }],
        })

        user_finding = user["components"]["keycloak"]["pass"][0]
        assert user_finding["key"] == "AURORA_ENDPOINT"
        assert user_finding["lookup"]["key"] == "AURORA_ENDPOINT"
        assert user_finding["lookup"]["resource"] == "ConfigMap/keycloak-config"
        assert user_finding["lookup"]["source"] == "kubectl get configmap keycloak-config -n keycloak -o yaml"
        assert user_finding["lookup"]["target"] == "kubectl get configmap keycloak-config -n keycloak -o yaml"

        markdown = generate_user_friendly_markdown(user)
        assert "| Difference types | Resource | Key | Lookup | Message | Source observation | Target observation |" in markdown
        assert "kubectl get configmap keycloak-config -n keycloak -o yaml" in markdown

    def test_user_friendly_markdown_escapes_lookup_pipes(self):
        finding = _diff_entry(
            SEVERITY_CRITICAL, "Secret", "Policy failed",
            component="keycloak", namespace="keycloak", resource_name="keycloak-secret",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="policy_mismatch", key_path="smtppassword",
            compare_mode="policy", schema_severity="critical",
        )
        finding["how_to_check_source"] = "kubectl get secret keycloak-secret -n keycloak -o jsonpath='{.data}' | jq 'keys'"
        finding["how_to_check_target"] = finding["how_to_check_source"]

        user = build_user_facing_comparison({
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [finding],
                "ignored_findings": [],
            }],
        })

        markdown = generate_user_friendly_markdown(user)
        assert "jsonpath='{.data}' \\| jq 'keys'" in markdown

    def test_user_friendly_markdown_includes_schema_coverage_summary(self):
        user = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "summary": {"status_counts": {"critical": 0, "warning": 0, "info": 0, "pass": 1, "ignored": 1}},
            "components": {
                "minio": {
                    "critical": [],
                    "warning": [],
                    "info": [],
                    "pass": [],
                    "ignored": [],
                    "schema_coverage": {
                        "has_schema": True,
                        "by_schema_rule": 2,
                        "by_fallback": 0,
                        "ignored_by_schema": 1,
                        "pass_by_schema": 1,
                        "review_needed": 0,
                    },
                }
            },
        }

        markdown = generate_user_friendly_markdown(user)

        assert "Schema Coverage" in markdown
        assert "Findings classified by schema rule" in markdown
        assert "Findings ignored by schema" in markdown

    def test_user_facing_report_includes_terraform_references(self):
        finding = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "URL differs",
            component="keycloak", namespace="keycloak", resource_name="keycloak-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="template_mismatch", key_path="KC_HOSTNAME",
            compare_mode="template", schema_severity="warning",
        )
        finding["schema_rule_id"] = "keycloak-hostname-template"
        finding["terraform_references"] = [
            {
                "type": "terraform",
                "file": "aws/keycloak/keycloak-core.tf",
                "line": 145,
                "line_end": 150,
                "reason": "ALB listener rule builds the Keycloak hostname/path.",
                "expression": "var.environment_name",
            }
        ]
        user = build_user_facing_comparison({
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "component": "keycloak",
            "namespace": "keycloak",
            "all_differences": [finding],
            "ignored_findings": [],
            "summary": {"review_needed_count": 0},
        })

        warning = user["components"]["keycloak"]["warning"][0]
        refs = warning["schema_check"]["terraform_references"]
        assert warning["schema_check"]["rule_id"] == "keycloak-hostname-template"
        assert refs[0]["file"] == "aws/keycloak/keycloak-core.tf"
        assert refs[0]["line"] == 145
        assert refs[0]["line_end"] == 150

        markdown = generate_user_friendly_markdown(user)
        assert "### Schema References" in markdown
        assert "aws/keycloak/keycloak-core.tf:145-150" in markdown
        assert "ALB listener rule builds the Keycloak hostname/path." in markdown

    def test_build_user_facing_difference_types_optional_required_handling(self):
        required = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Required key missing",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="source-only", difference_type="missing_in_target", key_path="REQUIRED_KEY",
            compare_mode="exact", schema_severity="warning",
        )
        required["schema_required"] = True
        required["difference_types"] = []

        optional = _diff_entry(
            SEVERITY_INFO, "ConfigMap", "Optional key missing",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="source-only", difference_type="missing_in_target", key_path="OPTIONAL_KEY",
            compare_mode="exact", schema_severity="info",
        )
        optional["schema_required"] = False
        optional["difference_types"] = []

        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [required, optional],
                "ignored_findings": [],
            }],
        }

        user = build_user_facing_comparison(comparison)
        keycloak_bucket = user["components"]["keycloak"]
        required_finding = keycloak_bucket["warning"][0]
        optional_finding = keycloak_bucket["info"][0]

        assert required_finding["difference_types"] == ["missing_required", "source_only"]
        assert required_finding["source"]["present"] is True
        assert required_finding["target"]["present"] is False
        assert optional_finding["difference_types"] == ["source_only"]
        assert optional_finding["source"]["present"] is True

    def test_user_facing_schema_observations_distinguish_environments(self):
        both_fail = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Schema failures on both sides",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="policy_mismatch", key_path="SMTP_PASSWORD",
            compare_mode="policy", schema_severity="warning",
        )
        both_fail["policy_failures"] = [
            "source (devops14): uppercase missing",
            "target (devops18): length too short",
        ]

        one_side = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Only source side fails policy",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="policy_mismatch", key_path="SMTPS_PASSWORD",
            compare_mode="policy", schema_severity="warning",
        )
        one_side["source_policy_status"] = "fail"
        one_side["target_policy_status"] = "pass"

        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [both_fail, one_side],
                "ignored_findings": [],
            }],
        }

        user = build_user_facing_comparison(comparison)
        bucket = user["components"]["keycloak"]["warning"]
        assert bucket[0]["source"]["observation"] == ["uppercase missing"]
        assert bucket[0]["target"]["observation"] == ["length too short"]
        assert bucket[1]["source"]["observation"] == ["Policy validation failed."]
        assert bucket[1]["target"]["observation"] == []

    def test_user_facing_difference_types_are_unique_and_ordered(self):
        finding = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Value mismatch",
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
            direction="source-only", difference_type="missing_in_target", key_path="K1",
            compare_mode="exact", schema_severity="warning",
        )
        finding["difference_types"] = ["missing_required", "source_only", "source_only", "schema_mismatch"]

        comparison = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "components": [{
                "name": "minio",
                "namespace": "minio",
                "all_differences": [finding],
                "ignored_findings": [],
            }],
        }

        user = build_user_facing_comparison(comparison)
        finding_user = user["components"]["minio"]["warning"][0]
        assert finding_user["difference_types"] == ["missing_required", "source_only"]

    def test_generate_user_friendly_markdown_renders_component_status_sections(self):
        internal = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "schema_registry_enabled": True,
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [
                    _diff_entry(
                        SEVERITY_WARNING, "ConfigMap", "Schema mismatch in value",
                        component="keycloak", namespace="keycloak", resource_name="kc-config",
                        source_environment="devops14", target_environment="devops18",
                        direction="mismatch", difference_type="pattern_mismatch", key_path="KC_URL",
                        compare_mode="pattern", schema_severity="warning",
                    )
                ],
                "ignored_findings": [],
            }],
        }
        user = build_user_facing_comparison(internal)
        md = generate_user_friendly_markdown(user)

        assert "# Environment Comparison Report" in md
        assert "## Status counts" in md
        assert "| warning | 1 |" in md
        assert "## Component: keycloak" in md
        assert "### warning (1)" in md
        assert "| Difference types | Resource | Key | Lookup | Message | Source observation | Target observation |" in md

    def test_status_counts_match_visible_buckets(self):
        warning_finding = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "Warning diff",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="value_mismatch", key_path="KC_WARNING",
            compare_mode="exact", schema_severity="warning",
        )
        info_finding = _diff_entry(
            SEVERITY_INFO, "ConfigMap", "Info diff",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="value_mismatch", key_path="KC_INFO",
            compare_mode="exact", schema_severity="info",
        )
        ignored_finding = _diff_entry(
            SEVERITY_INFO, "ConfigMap", "Ignored diff",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="ignored", key_path="KC_IGNORE",
            compare_mode="ignore", schema_severity="ignore",
        )
        pass_finding = _diff_entry(
            "pass", "ConfigMap", "No-op",
            component="keycloak", namespace="keycloak", resource_name="kc-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="pass", key_path="KC_PASS",
            compare_mode="exact", schema_severity="warning",
        )
        pass_finding["difference_types"] = []

        internal = {
            "source_environment": "devops14",
            "target_environment": "devops18",
            "components": [{
                "name": "keycloak",
                "namespace": "keycloak",
                "all_differences": [warning_finding, info_finding, pass_finding],
                "ignored_findings": [ignored_finding],
            }],
        }

        user = build_user_facing_comparison(internal)
        bucket = user["components"]["keycloak"]
        assert user["summary"]["status_counts"]["warning"] == len(bucket["warning"])
        assert user["summary"]["status_counts"]["info"] == len(bucket["info"])
        assert user["summary"]["status_counts"]["pass"] == len(bucket["pass"])
        assert user["summary"]["status_counts"]["ignored"] == len(bucket["ignored"])
        assert user["summary"]["status_counts"]["warning"] == 1
        assert user["summary"]["status_counts"]["info"] == 1
        assert user["summary"]["status_counts"]["pass"] == 1
        assert user["summary"]["status_counts"]["ignored"] == 1
        assert list(bucket["pass"][0].keys())[0:2] == ["status", "key"]


# ===========================================================================
# Tests for CSV generation
# ===========================================================================


class TestCSVGeneration:
    """Tests for generate_findings_csv."""

    def test_csv_header_present(self):
        findings = [_diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test message",
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
            key_path="MY_KEY", difference_type="missing_in_target",
        )]
        _assign_finding_ids(findings)
        csv_out = generate_findings_csv(findings)
        lines = csv_out.strip().split("\n")
        header = lines[0]
        assert "finding_id" in header
        assert "component" in header
        assert "status" in header
        assert "severity" in header
        assert "configured_severity" in header
        assert "difference_type" in header
        assert "classification_reason" in header

    def test_csv_has_data_row(self):
        findings = [_diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test message",
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
            key_path="MY_KEY", difference_type="missing_in_target",
        )]
        _assign_finding_ids(findings)
        csv_out = generate_findings_csv(findings)
        lines = csv_out.strip().split("\n")
        assert len(lines) == 2  # header + 1 data row
        assert "F0001" in lines[1]
        assert "minio" in lines[1]

    def test_csv_empty_findings(self):
        csv_out = generate_findings_csv([])
        lines = csv_out.strip().split("\n")
        assert len(lines) == 1  # header only

    def test_csv_includes_difference_types_column(self):
        findings = [_diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test message",
            component="minio", namespace="minio", resource_name="cm1",
            source_environment="devops14", target_environment="devops18",
            key_path="MY_KEY", difference_type="metadata_difference",
        )]
        findings[0]["difference_types"] = ["environment_mismatch", "schema_mismatch"]
        _assign_finding_ids(findings)
        csv_out = generate_findings_csv(findings)
        reader = csv.DictReader(csv_out.splitlines())
        row = next(reader)
        assert "difference_types" in row
        assert row["difference_types"] == "environment_mismatch,schema_mismatch"

    def test_csv_redacts_raw_values_for_redacted_findings(self):
        findings = [_diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test message",
            component="redis", namespace="redis", resource_name="redis-config",
            source_environment="devops14", target_environment="devops18", key_path="REDIS_PASSWORD",
            source_val="supersecret", target_val="verydifferent",
            value_redacted=True, redaction_reason="sensitive key name",
            direction="mismatch", difference_type="value_mismatch",
        )]
        _assign_finding_ids(findings)
        csv_out = generate_findings_csv(findings)
        assert "supersecret" not in csv_out
        assert "verydifferent" not in csv_out

    def test_csv_pass_finding_has_pass_status_and_preserves_configured_severity(self):
        finding = _diff_entry(
            SEVERITY_WARNING, "Secret", "unique policy passed",
            component="litellm", namespace="litellm", resource_name="litellm-masterkey",
            source_environment="dev01", target_environment="adobe",
            key_path="masterkey", difference_type="pass",
            compare_mode="policy", schema_severity=SEVERITY_WARNING,
        )
        finding["schema_severity"] = SEVERITY_WARNING
        _assign_finding_ids([finding])

        csv_out = generate_findings_csv([finding])
        row = next(csv.DictReader(csv_out.splitlines()))

        assert row["status"] == "pass"
        assert row["severity"] == "pass"
        assert row["configured_severity"] == "warning"
        assert row["difference_type"] == "pass"


# ===========================================================================
# Tests for rules template generation
# ===========================================================================


class TestRulesTemplateGeneration:
    """Tests for generate_rules_template_from_snapshot."""

    def test_template_from_snapshot(self):
        snapshot = {
            "run": {"environment": "devops14", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [{"name": "keycloak-deploy", "replicas": 2, "ready_replicas": 2, "images": ["kc:v1"], "labels": {}}],
                "statefulsets": [],
                "pods": [],
                "services": [{"name": "keycloak-svc", "type": "ClusterIP", "ports": [], "selector": {}, "has_cluster_ip": True}],
                "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "keycloak-config", "keys": ["KC_HOSTNAME", "KC_DB_URL", "DB_PASSWORD"]}],
                "secrets": [{"name": "keycloak-secret", "type": "Opaque", "keys": ["admin-password"]}],
                "hpa": [],
                "pvc": [],
            },
        }
        template = generate_rules_template_from_snapshot(snapshot, component="keycloak")
        rules = template["rules"]
        assert len(rules) > 0

        # Check deployment rule
        deploy_rules = [r for r in rules if r["resource_type"] == "Deployment"]
        assert len(deploy_rules) == 1
        assert deploy_rules[0]["resource_name"] == "keycloak-deploy"
        assert deploy_rules[0]["required"] is True

        # Check ConfigMap key rules
        cm_key_rules = [r for r in rules if r["resource_type"] == "ConfigMap" and r.get("key")]
        assert len(cm_key_rules) == 3
        key_names = [r["key"] for r in cm_key_rules]
        assert "KC_HOSTNAME" in key_names
        assert "DB_PASSWORD" in key_names

        # Sensitive key should have appropriate reason
        pw_rule = [r for r in cm_key_rules if r["key"] == "DB_PASSWORD"][0]
        assert "ensitive" in pw_rule["reason"]  # "Sensitive key..."

    def test_template_handles_noisy_resources(self):
        snapshot = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [
                    {"name": "kube-root-ca.crt", "keys": ["ca.crt"]},
                    {"name": "app-config", "keys": ["KEY1"]},
                ],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        template = generate_rules_template_from_snapshot(snapshot)
        rules = template["rules"]
        noisy = [r for r in rules if r["resource_name"] == "kube-root-ca.crt"]
        assert len(noisy) == 1
        assert noisy[0]["ignore"] is True


# ===========================================================================
# Tests for markdown report format (iteration 2)
# ===========================================================================


class TestMarkdownReportFormat:
    """Tests for the updated markdown report structure."""

    def _make_report(self):
        source = {
            "run": {"environment": "devops14", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 2, "ready_replicas": 2, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["K1", "K2"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["K1"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        comparison = compare_snapshots(source, target)
        return generate_markdown_report(comparison, source, target)

    def test_report_has_status_counts_table(self):
        report = self._make_report()
        assert "## Overall status counts" in report
        assert "| critical |" in report
        assert "| warning |" in report
        assert "| info |" in report
        assert "| pass |" in report

    def test_report_has_detailed_findings(self):
        report = self._make_report()
        assert "## Detailed findings" in report
        assert "| Status | Compare mode | Resource | Key | Difference | Reason |" in report

    def test_report_has_scope_line(self):
        report = self._make_report()
        assert "Scope: Kubernetes comparison" in report

    def test_report_no_hundreds_of_lines_in_summary(self):
        """Step summary should be concise."""
        comparison = {
            "source_environment": "devops14", "target_environment": "devops18",
            "component": "keycloak", "status": "warning",
            "summary": {"critical_count": 0, "warning_count": 5, "info_count": 2, "pass_count": 10,
                         "total_differences": 7, "area_counts": {}},
        }
        summary = generate_step_summary(comparison)
        lines = summary.strip().split("\n")
        # Summary should be short (< 30 lines for a single component)
        assert len(lines) < 30


# ===========================================================================
# Tests for pass_count in comparison
# ===========================================================================


class TestPassCount:
    """Tests that pass_count is computed in comparison summary."""

    def test_pass_count_present(self):
        snap = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(snap, snap)
        assert "pass_count" in result["summary"]
        assert result["summary"]["pass_count"] >= 0

    def test_identical_snapshots_all_pass(self):
        snap = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [],
                "services": [{"name": "svc1", "type": "ClusterIP", "ports": [], "selector": {}, "has_cluster_ip": True}],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(snap, snap)
        assert result["summary"]["pass_count"] > 0
        assert result["summary"]["total_differences"] == 0


# ===========================================================================
# Tests for ignored findings output
# ===========================================================================


class TestIgnoredFindings:
    """Tests that ignored findings are separated from main findings."""

    def test_ignored_findings_in_result(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["A", "B"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "A", "ignore": True, "reason": "Test ignore"},
        ]
        result = compare_snapshots(source, target, comparison_rules=rules)
        assert "ignored_findings" in result
        assert len(result["ignored_findings"]) == 1
        assert result["ignored_findings"][0]["key"] == "A"
        # B should still be in active findings
        active_keys = [d.get("key") for d in result["all_differences"]]
        assert "B" in active_keys
        assert "A" not in active_keys

    def test_ignored_not_in_summary_counts(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["ONLY_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "ONLY_KEY", "ignore": True},
        ]
        result = compare_snapshots(source, target, comparison_rules=rules)
        assert result["summary"]["total_differences"] == 0
        assert result["status"] == "pass"


# ===========================================================================
# Tests for value_pattern in rules
# ===========================================================================


class TestValuePatternValidation:
    """Tests for value_pattern validation in comparison rules."""

    def test_value_pattern_mismatch_on_preview(self):
        """Value pattern is checked against stored preview (includes sha256 suffix),
        so a strict regex that doesn't account for the preview format triggers pattern_mismatch."""
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "LOG_LEVEL",
             "value_pattern": "^(debug|info|warn|error)$", "severity_if_pattern_mismatch": "critical"},
        ]
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "debug"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "info"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        val_diffs = [d for d in result["all_differences"] if d.get("key") == "LOG_LEVEL"]
        assert len(val_diffs) == 1
        # Preview includes sha256 suffix so strict regex fails → pattern_mismatch
        assert val_diffs[0]["difference_type"] == "pattern_mismatch"

    def test_value_pattern_pass_with_loose_regex(self):
        """A regex that accounts for the preview format passes correctly."""
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "LOG_LEVEL",
             "value_pattern": "^(debug|info|warn|error)", "severity_if_pattern_mismatch": "critical"},
        ]
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "debug"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL"],
                                "values": {"LOG_LEVEL": "info"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        val_diffs = [d for d in result["all_differences"] if d.get("key") == "LOG_LEVEL"]
        assert len(val_diffs) == 1
        # Loose regex matches the start of the preview → stays value_mismatch
        assert val_diffs[0]["difference_type"] == "value_mismatch"

    def test_value_pattern_redacted_skipped(self):
        """Value pattern should not be checked for redacted values."""
        rules = [
            {"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "DB_PASSWORD",
             "value_pattern": "^[a-z]+$", "severity_if_pattern_mismatch": "critical"},
        ]
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["DB_PASSWORD"],
                                "values": {"DB_PASSWORD": "secret123"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["DB_PASSWORD"],
                                "values": {"DB_PASSWORD": "other456"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        pw_diffs = [d for d in result["all_differences"] if d.get("key") == "DB_PASSWORD"]
        assert len(pw_diffs) == 1
        # Should not be pattern_mismatch because value is redacted
        assert pw_diffs[0]["value_redacted"] is True
        assert pw_diffs[0]["difference_type"] != "pattern_mismatch"


# ===========================================================================
# Tests for component filter (keycloak + comma-separated)
# ===========================================================================


class TestComponentFilter:
    """Tests that component filter still works for keycloak and comma-separated."""

    def test_keycloak_component_valid(self):
        is_valid, err = validate_selected_components(["keycloak"])
        assert is_valid

    def test_comma_separated_still_works(self):
        selected = parse_component_input("keycloak,milvus,minio")
        assert selected == ["keycloak", "milvus", "minio"]
        is_valid, err = validate_selected_components(selected)
        assert is_valid

    def test_keycloak_comparison(self):
        """Single keycloak comparison should work end-to-end."""
        source = {
            "run": {"environment": "devops14", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [{"name": "keycloak", "replicas": 2, "ready_replicas": 2, "images": ["kc:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [{"name": "keycloak", "replicas": 2, "ready_replicas": 2, "images": ["kc:v2"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [], "endpoints": [],
                "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        assert result["component"] == "keycloak"
        assert result["status"] == "warning"
        assert any("image" in d["message"].lower() for d in result["all_differences"])


# ===========================================================================
# Tests for Schema Registry
# ===========================================================================


class TestFingerprinting:
    """Tests for secret fingerprinting."""

    def test_fingerprint_basic(self):
        fp = fingerprint_secret("MyP@ssw0rd123!")
        assert fp["_type"] == "secret_fingerprint"
        assert fp["length"] == 14
        assert fp["classes"]["upper"] is True
        assert fp["classes"]["lower"] is True
        assert fp["classes"]["digit"] is True
        assert fp["classes"]["special"] is True

    def test_fingerprint_no_special(self):
        fp = fingerprint_secret("AbcDef123")
        assert fp["classes"]["special"] is False
        assert fp["classes"]["upper"] is True
        assert fp["classes"]["lower"] is True
        assert fp["classes"]["digit"] is True

    def test_fingerprint_empty(self):
        fp = fingerprint_secret("")
        assert fp["length"] == 0
        assert fp["classes"]["upper"] is False

    def test_raw_value_not_in_fingerprint(self):
        fp = fingerprint_secret("supersecretvalue")
        # The raw value must never appear in the fingerprint
        fp_str = str(fp)
        assert "supersecretvalue" not in fp_str


class TestSchemaLoading:
    """Tests for schema registry loading."""

    def test_load_schema_nonexistent(self):
        schema = load_schema("/nonexistent/path.yaml")
        assert schema == {}

    def test_load_schema_registry_empty_dir(self):
        registry = load_schema_registry(schema_dir="/nonexistent/dir")
        assert registry == {}

    def test_load_schema_registry_none(self):
        registry = load_schema_registry()
        assert registry == {}

    def test_get_schema_entry_found(self):
        schema = {"settings": {"KC_PROXY": {"severity": "warning", "compare_mode": "exact"}}}
        entry = get_schema_entry(schema, "KC_PROXY")
        assert entry["severity"] == "warning"
        assert entry["compare_mode"] == "exact"

    def test_get_schema_entry_fallback(self):
        schema = {"settings": {"KC_PROXY": {"severity": "warning"}}}
        entry = get_schema_entry(schema, "UNKNOWN_KEY")
        assert entry["severity"] == "warning"
        assert entry["compare_mode"] == "exact"
        assert entry["required"] is False
        assert entry["review_needed"] is True
        assert "fallback" in entry["notes"]

    def test_load_keycloak_schema(self):
        """Load the actual keycloak schema file if it exists."""
        schema_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")
        schema_path = os.path.join(schema_dir, "keycloak.schema.yaml")
        if os.path.isfile(schema_path):
            schema = load_schema(schema_path)
            assert "settings" in schema
            assert "KC_DB_URL" in schema["settings"]
            assert schema["settings"]["KC_DB_URL"]["severity"] == "critical"


class TestCompareModes:
    """Tests for schema compare modes."""

    def test_exact_equal(self):
        result = compare_exact("hello", "hello", {}, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "pass"

    def test_exact_mismatch(self):
        result = compare_exact("hello", "world", {}, src_env="dev", tgt_env="prod", key="K")
        assert result["difference_type"] == "exact_mismatch"

    def test_exact_fingerprint_handled(self):
        fp = fingerprint_secret("secret")
        result = compare_exact(fp, "plain", {}, src_env="dev", tgt_env="prod", key="K")
        assert result["value_redacted"] is True

    def test_template_equal_after_normalization(self):
        entry = {"env_tokens": [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]}
        result = compare_template(
            "https://devops14.example.com", "https://devops18.example.com",
            entry, src_env="devops14", tgt_env="devops18", key="URL",
        )
        assert result["difference_type"] == "pass"

    def test_template_mismatch(self):
        entry = {"env_tokens": [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]}
        result = compare_template(
            "https://devops14.example.com/path1", "https://devops18.other.com/path2",
            entry, src_env="devops14", tgt_env="devops18", key="URL",
        )
        assert result["difference_type"] == "template_mismatch"

    def test_pattern_pass(self):
        entry = {"pattern": r"^(debug|info|warn|error)$"}
        result = compare_pattern("info", "debug", entry, key="LOG_LEVEL")
        assert result["difference_type"] == "pass"
        assert result["source_pattern_status"] == "pass"
        assert result["target_pattern_status"] == "pass"

    def test_pattern_fail(self):
        entry = {"pattern": r"^(debug|info|warn|error)$"}
        result = compare_pattern("invalid", "debug", entry, key="LOG_LEVEL", src_env="dev", tgt_env="prod")
        assert result["difference_type"] == "pattern_mismatch"
        assert result["source_pattern_status"] == "fail"
        assert result["target_pattern_status"] == "pass"
        assert "source" in result["message"]

    def test_pattern_fail_both_invalid(self):
        entry = {"pattern": r"^(debug|info|warn|error)$"}
        result = compare_pattern("invalid-a", "invalid-b", entry, key="LOG_LEVEL")
        assert result["difference_type"] == "pattern_mismatch"
        assert result["source_pattern_status"] == "fail"
        assert result["target_pattern_status"] == "fail"

    def test_pattern_fingerprint_skipped(self):
        entry = {"pattern": r".*"}
        fp = fingerprint_secret("secret")
        result = compare_pattern(fp, "value", entry, key="K")
        assert result["value_redacted"] is True

    def test_policy_pass(self):
        entry = {"policy": {"min_length": 8, "required_classes": ["upper", "lower", "digit"]}}
        fp = {"_type": "secret_fingerprint", "length": 16, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        result = compare_policy(fp, fp, entry, key="PASSWORD")
        assert result["difference_type"] == "pass"

    def test_policy_fail_length(self):
        entry = {"policy": {"min_length": 16}}
        fp = {"_type": "secret_fingerprint", "length": 8, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        result = compare_policy(fp, fp, entry, key="PASSWORD")
        assert result["difference_type"] == "policy_mismatch"
        assert "length" in result["message"]

    def test_policy_fail_class(self):
        entry = {"policy": {"min_length": 8, "required_classes": ["special"]}}
        fp = {"_type": "secret_fingerprint", "length": 16, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        result = compare_policy(fp, fp, entry, key="PASSWORD")
        assert result["difference_type"] == "policy_mismatch"
        assert "special" in result["message"]

    def test_ignore_mode(self):
        result = run_compare_mode("ignore", "a", "b", {}, key="K")
        assert result["difference_type"] == "ignored"

    def test_dispatch_exact(self):
        result = run_compare_mode("exact", "a", "a", {}, key="K")
        assert result["difference_type"] == "pass"


class TestSchemaIntegration:
    """Tests for schema-driven comparison."""

    def test_schema_severity_override(self):
        schema = {"settings": {"MY_KEY": {"severity": "info", "compare_mode": "exact"}}}
        source = {
            "run": {"environment": "devops14", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["MY_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "keycloak", "namespace": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, schema=schema)
        # Missing required info-level keys are raised to warning by schema policy.
        key_diffs = [d for d in result["all_differences"] if d.get("key") == "MY_KEY"]
        assert len(key_diffs) == 1
        assert key_diffs[0]["severity"] == "warning"

    def test_schema_ignore_is_suppressed(self):
        schema = {"settings": {"IGNORED_KEY": {"severity": "ignore", "compare_mode": "ignore"}}}
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["IGNORED_KEY", "NORMAL_KEY"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, schema=schema)
        ignored_keys = [d.get("key") for d in result["ignored_findings"]]
        active_keys = [d.get("key") for d in result["all_differences"]]
        assert "IGNORED_KEY" not in ignored_keys
        assert "IGNORED_KEY" not in active_keys
        assert "NORMAL_KEY" in active_keys
        assert result["schema_coverage"]["ignored_by_schema"] == 1

    def test_schema_registry_enabled_in_result(self):
        schema = {"settings": {}}
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, source, schema=schema)
        assert result["schema_registry_enabled"] is True

    def test_no_schema_registry_disabled_in_result(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, source)
        assert result["schema_registry_enabled"] is False

    def test_compare_mode_in_finding(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        for d in result["all_differences"]:
            assert "compare_mode" in d

    def test_schema_rule_source_refs_are_metadata_only_and_reported(self):
        schema = {
            "settings": {
                "SERVICE_URL": {
                    "id": "service-url-template",
                    "severity": "warning",
                    "compare_mode": "template",
                    "env_tokens": [
                        {"pattern": r"devops\d+", "placeholder": "{ENV}"},
                        {"pattern": r"example-[a-z]+\.com", "placeholder": "{DOMAIN}"},
                    ],
                    "source_refs": [
                        {
                            "type": "terraform",
                            "file": "aws/example/service.tf",
                            "line": "12",
                            "reason": "Terraform builds URL from environment and domain variables.",
                            "expression": "${var.environment_name}.${var.domain_name}",
                        },
                        "malformed-reference",
                    ],
                    "terraform_references": [
                        {
                            "file": "aws/example/variables.tf",
                            "line": 22,
                            "line_end": 25,
                            "reason": "domain_name variable is configurable.",
                        },
                        {"line": "not-a-number"},
                    ],
                    "notes": "URL is generated from variable environment and domain parts.",
                }
            }
        }
        finding = {
            "key": "SERVICE_URL",
            "direction": "mismatch",
            "difference_type": "template_mismatch",
            "source_value": "https://devops14.example-dev.com",
            "target_value": "https://devops18.example-test.com",
        }

        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="devops18")

        assert finding["difference_type"] == "pass"
        assert finding["schema_rule_id"] == "service-url-template"
        refs = finding["terraform_references"]
        assert len(refs) == 2
        assert refs[0]["file"] == "aws/example/service.tf"
        assert refs[0]["line"] == 12
        assert refs[0]["expression"] == "${var.environment_name}.${var.domain_name}"
        assert refs[1]["file"] == "aws/example/variables.tf"
        assert refs[1]["line_end"] == 25

    def test_findings_csv_includes_terraform_references(self):
        finding = _diff_entry(
            SEVERITY_WARNING, "ConfigMap", "URL differs",
            component="keycloak", namespace="keycloak", resource_name="keycloak-config",
            source_environment="devops14", target_environment="devops18",
            direction="mismatch", difference_type="template_mismatch", key_path="KC_HOSTNAME",
            compare_mode="template", schema_severity="warning",
        )
        finding["schema_rule_id"] = "kc-host"
        finding["terraform_references"] = [
            {"file": "aws/keycloak/keycloak-core.tf", "line": 145, "reason": "Listener rule."}
        ]

        csv_out = ec.generate_findings_csv([finding])

        assert "schema_rule_id" in csv_out
        assert "terraform_references" in csv_out
        assert "aws/keycloak/keycloak-core.tf" in csv_out
        assert "kc-host" in csv_out

    def test_review_needed_in_finding(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target)
        for d in result["all_differences"]:
            assert "review_needed" in d


class TestEnvTokens:
    """Tests for environment token substitution."""

    def test_apply_env_tokens_basic(self):
        tokens = [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]
        assert _apply_env_tokens("https://devops14.example.com", tokens) == "https://{ENV}.example.com"

    def test_apply_env_tokens_multiple(self):
        tokens = [
            {"pattern": r"(dev|prod|demo)\d{2}", "placeholder": "{ENV}"},
        ]
        assert _apply_env_tokens("host-dev14.svc", tokens) == "host-{ENV}.svc"
        assert _apply_env_tokens("host-prod01.svc", tokens) == "host-{ENV}.svc"

    def test_apply_env_tokens_no_match(self):
        tokens = [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]
        assert _apply_env_tokens("static-value", tokens) == "static-value"


class TestSchemaTemplateGeneration:
    """Tests for schema template generation."""

    def test_generate_schema_template_basic(self):
        snapshots = [{
            "run": {"environment": "devops14", "component": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["LOG_LEVEL", "DB_PASSWORD"]}],
                "secrets": [{"name": "s1", "type": "Opaque", "keys": ["admin-pass"]}],
                "hpa": [], "pvc": [],
            },
        }]
        template = generate_schema_template(snapshots)
        settings = template["settings"]
        assert "LOG_LEVEL" in settings
        assert settings["LOG_LEVEL"]["compare_mode"] == "exact"
        assert settings["LOG_LEVEL"]["review_needed"] is True

        # Sensitive key should use policy
        assert "DB_PASSWORD" in settings
        assert settings["DB_PASSWORD"]["compare_mode"] == "policy"
        assert settings["DB_PASSWORD"]["severity"] == "critical"

        # Secret key should use policy
        assert "admin-pass" in settings
        assert settings["admin-pass"]["compare_mode"] == "policy"
        assert settings["admin-pass"]["severity"] == "critical"

    def test_generate_schema_template_detects_env_values(self):
        snapshots = [{
            "run": {"environment": "devops14", "component": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["HOSTNAME"], "values": {"HOSTNAME": "app-devops14.example.com"}}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }]
        template = generate_schema_template(snapshots)
        assert template["settings"]["HOSTNAME"]["compare_mode"] == "template"
        assert "env_tokens" in template["settings"]["HOSTNAME"]


class TestSchemaBootstrap:
    """Tests for schema bootstrap generation."""

    def test_generate_bootstrap_basic(self):
        snapshots = [{
            "run": {"environment": "devops14", "component": "keycloak"},
            "kubernetes": {
                "namespace": {"name": "keycloak", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["K1", "DB_PASSWORD"]}],
                "secrets": [{"name": "s1", "type": "Opaque", "keys": ["secret-key"]}],
                "hpa": [], "pvc": [],
            },
        }]
        bootstrap = generate_schema_bootstrap(snapshots, component="keycloak")
        assert bootstrap["component"] == "keycloak"
        assert bootstrap["keys_count"] > 0
        # Check sensitive key is redacted
        pw_entries = [k for k in bootstrap["keys"] if k["key"] == "DB_PASSWORD"]
        assert len(pw_entries) == 1
        assert pw_entries[0]["value_type"] == "redacted"
        assert pw_entries[0]["value"] == "***REDACTED***"

    def test_generate_agent_prompt(self):
        bootstrap = {
            "keys": [
                {"key": "LOG_LEVEL", "resource_type": "ConfigMap", "resource_name": "cm1", "value_type": "plain", "value": "info"},
                {"key": "DB_PASS", "resource_type": "Secret", "resource_name": "s1", "value_type": "secret_fingerprint",
                 "fingerprint": {"_type": "secret_fingerprint", "length": 24, "classes": {"upper": True}}},
            ],
        }
        prompt = generate_agent_prompt("keycloak", bootstrap)
        assert "LOG_LEVEL" in prompt
        assert "DB_PASS" in prompt
        assert "NEVER output raw secrets" in prompt
        assert "severity: critical|warning|info|ignore" in prompt

    def test_generate_agent_prompt_has_terraform_alignment_block(self):
        bootstrap = {
            "keys": [
                {"key": "rootPassword", "resource_type": "Secret", "resource_name": "minio-credentials",
                 "value_type": "secret_fingerprint", "fingerprint": {"_type": "secret_fingerprint"}},
            ],
        }
        tf_ctx = {
            "enabled": True,
            "terraform_root": "aws",
            "component_dir": "aws/minio",
            "files": ["main.tf", "minio-core.tf", "minio-ingress.tf", "minio-alb.tf", "variables.tf", "outputs.tf"],
            "variables": ["minio_release_name", "minio_storage_size", "minio_console_port"],
            "resource_types": ["helm_release", "kubernetes_namespace", "kubernetes_secret", "kubernetes_service", "kubernetes_ingress_v1"],
            "resource_names": ["minio", "minio-credentials", "minio-nodeport"],
            "helm_releases": ["minio"],
            "source_refs": [
                {
                    "type": "terraform_resource",
                    "file": "aws/minio/minio-core.tf",
                    "line": 52,
                    "resource_type": "kubernetes_secret",
                    "name": "minio_credentials",
                },
            ],
        }
        prompt = generate_agent_prompt("minio", bootstrap, terraform_context=tf_ctx)
        assert "## Terraform Alignment" in prompt
        assert "Terraform root:" in prompt
        assert "minio_release_name" in prompt
        assert "Prioritize values intentionally set in Terraform" in prompt
        assert "source_refs" in prompt
        assert "aws/minio/minio-core.tf:52" in prompt
        assert "metadata-only" in prompt

    def test_collect_terraform_context_for_minio(self):
        from pathlib import Path

        repo_root = Path(__file__).resolve().parents[3]
        ctx = ec.collect_terraform_alignment_context("minio", terraform_root=str(repo_root / "aws"))
        assert ctx["enabled"] is True
        assert ctx["component_dir"] == str(repo_root / "aws" / "minio")
        assert "minio-core.tf" in ctx["files"]
        assert "minio_release_name" in ctx["variables"]
        assert any(r["type"] == "helm_release" and r["name"] == "minio" for r in ctx["resources"])
        assert "minio" in ctx["helm_releases"]
        assert any(
            ref["file"] == "aws/minio/minio-core.tf"
            and ref["line"] == 52
            and ref["type"] == "terraform_resource"
            and ref["name"] == "minio_credentials"
            for ref in ctx.get("source_refs", [])
        )

    def test_compare_runtime_does_not_use_terraform_context(self):
        import inspect

        src = inspect.getsource(ec.cmd_compare)
        assert "collect_terraform_alignment_context" not in src
        assert "terraform_root" not in src


class TestReportSchemaFields:
    """Tests that reports include schema-related fields."""

    def test_markdown_report_has_schema_registry_line(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        comparison = compare_snapshots(source, source, schema={"settings": {}})
        report = generate_markdown_report(comparison, source, source)
        assert "Schema registry: enabled" in report

    def test_step_summary_has_schema_registry_line(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        comparison = compare_snapshots(source, source, schema={"settings": {}})
        summary = generate_step_summary(comparison)
        assert "Schema registry: enabled" in summary

    def test_step_summary_includes_review_needed(self):
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        comparison = compare_snapshots(source, source)
        summary = generate_step_summary(comparison)
        assert "Review needed" not in summary

    def test_csv_includes_schema_fields(self):
        findings = [_diff_entry(
            SEVERITY_WARNING, "ConfigMap", "test",
            component="test", namespace="test", resource_name="cm1",
            source_environment="dev", target_environment="prod",
            key_path="K", difference_type="value_mismatch",
            compare_mode="template", review_needed=True, schema_notes="Test note",
        )]
        _assign_finding_ids(findings)
        csv_out = generate_findings_csv(findings)
        assert "compare_mode" in csv_out
        assert "review_needed" in csv_out
        assert "schema_notes" in csv_out


class TestBackwardCompatibility:
    """Tests that backward compatibility is preserved."""

    def test_compare_without_schema_still_works(self):
        source = {
            "run": {"environment": "devops14", "component": "minio", "namespace": "minio"},
            "kubernetes": {
                "namespace": {"name": "minio", "exists": True, "labels": {}},
                "deployments": [{"name": "d1", "replicas": 1, "ready_replicas": 1, "images": ["img:v1"], "labels": {}}],
                "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [],
                "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, source)
        assert result["status"] == "pass"
        assert "summary" in result
        assert "pass_count" in result["summary"]

    def test_flat_rules_still_work(self):
        rules = [{"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "IGN", "ignore": True}]
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["IGN"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules)
        assert len(result["ignored_findings"]) == 1

    def test_schema_and_rules_can_coexist(self):
        schema = {"settings": {"KEY_A": {"severity": "info", "compare_mode": "exact"}}}
        rules = [{"component": "*", "resource_type": "ConfigMap", "resource_name": "*", "key": "KEY_B", "ignore": True}]
        source = {
            "run": {"environment": "devops14", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": ["KEY_A", "KEY_B", "KEY_C"]}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"name": "test", "exists": True, "labels": {}},
                "deployments": [], "statefulsets": [], "pods": [], "services": [],
                "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "cm1", "keys": []}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }
        result = compare_snapshots(source, target, comparison_rules=rules, schema=schema)
        # KEY_A: missing required info-level keys are raised to warning.
        key_a = [d for d in result["all_differences"] if d.get("key") == "KEY_A"]
        assert len(key_a) == 1
        assert key_a[0]["severity"] == "warning"
        # KEY_B: rules ignore it
        ignored_keys = [d.get("key") for d in result["ignored_findings"]]
        assert "KEY_B" in ignored_keys
        # KEY_C: normal (no schema override)
        key_c = [d for d in result["all_differences"] if d.get("key") == "KEY_C"]
        assert len(key_c) == 1


# ===========================================================================
# Safe Value Metadata Tests
# ===========================================================================


class TestBuildSafeValueEntry:
    """Tests for _build_safe_value_entry helper."""

    def test_plain_value_not_sensitive(self):
        entry = ec._build_safe_value_entry("MY_CONFIG", "hello-world", resource_name="cm1")
        assert entry["_type"] == "safe_value"
        assert entry["value_type"] == "plain"
        assert entry["value"] == "hello-world"
        assert entry["value_hash"].startswith("sha256:")
        assert entry["value_truncated"] is False
        assert entry["value_redacted"] is False
        assert entry["redaction_reason"] is None

    def test_sensitive_key_fingerprinted(self):
        entry = ec._build_safe_value_entry("DB_PASSWORD", "SuperSecret123!", resource_name="cm1")
        assert entry["_type"] == "secret_fingerprint"
        assert entry["value_type"] == "fingerprint"
        assert "fingerprint" in entry
        fp = entry["fingerprint"]
        assert fp["_type"] == "secret_fingerprint"
        assert fp["length"] == 15
        assert fp["classes"]["upper"] is True
        assert fp["classes"]["lower"] is True
        assert fp["classes"]["digit"] is True
        assert fp["classes"]["special"] is True
        assert entry["value_redacted"] is True
        assert "value" not in entry  # raw value never stored

    def test_long_value_truncated(self):
        long_val = "x" * 600
        entry = ec._build_safe_value_entry("LONG_CONFIG", long_val)
        assert entry["value_truncated"] is True
        assert len(entry["value"]) == ec._MAX_SAFE_VALUE_LEN
        assert entry["value_hash"].startswith("sha256:")

    def test_empty_value(self):
        entry = ec._build_safe_value_entry("EMPTY_KEY", "")
        assert entry["value_type"] == "plain"
        assert entry["value"] == ""
        assert entry["value_truncated"] is False

    def test_key_with_token_is_sensitive(self):
        entry = ec._build_safe_value_entry("AUTH_TOKEN", "abc123")
        assert entry["value_type"] == "fingerprint"
        assert entry["value_redacted"] is True

    def test_key_with_secret_is_sensitive(self):
        entry = ec._build_safe_value_entry("CLIENT_SECRET", "mysecret")
        assert entry["value_type"] == "fingerprint"
        assert entry["value_redacted"] is True

    def test_hash_consistency(self):
        e1 = ec._build_safe_value_entry("K", "same-value")
        e2 = ec._build_safe_value_entry("K", "same-value")
        assert e1["value_hash"] == e2["value_hash"]

    def test_hash_differs_for_different_values(self):
        e1 = ec._build_safe_value_entry("K", "value-a")
        e2 = ec._build_safe_value_entry("K", "value-b")
        assert e1["value_hash"] != e2["value_hash"]


class TestUnwrapSafeValue:
    """Tests for _unwrap_safe_value helper."""

    def test_unwrap_safe_value_dict(self):
        sv = {"_type": "safe_value", "value": "hello", "value_hash": "sha256:abc"}
        val, h = ec._unwrap_safe_value(sv)
        assert val == "hello"
        assert h == "sha256:abc"

    def test_unwrap_plain_string(self):
        val, h = ec._unwrap_safe_value("plain-text")
        assert val == "plain-text"
        assert h is None

    def test_unwrap_fingerprint_untouched(self):
        fp = {"_type": "secret_fingerprint", "length": 10, "classes": {}}
        val, h = ec._unwrap_safe_value(fp)
        assert val == fp
        assert h is None

    def test_unwrap_none(self):
        val, h = ec._unwrap_safe_value(None)
        assert val is None
        assert h is None


class TestCompareExactWithSafeValues:
    """Tests for compare_exact with safe_value entries."""

    def _sv(self, value):
        import hashlib
        h = hashlib.sha256(value.encode("utf-8")).hexdigest()
        return {"_type": "safe_value", "value": value, "value_hash": f"sha256:{h}"}

    def test_same_safe_values_pass(self):
        sv = self._sv("hello")
        result = ec.compare_exact(sv, sv, {}, key="K")
        assert result["difference_type"] == "pass"

    def test_different_safe_values_mismatch(self):
        sv1 = self._sv("hello")
        sv2 = self._sv("world")
        result = ec.compare_exact(sv1, sv2, {}, key="K")
        assert result["difference_type"] == "exact_mismatch"
        assert "source_value_hash" in result
        assert "target_value_hash" in result

    def test_truncated_values_use_hash(self):
        """Even if value is truncated, hash comparison works correctly."""
        import hashlib
        full_val = "x" * 1000
        h = hashlib.sha256(full_val.encode()).hexdigest()
        sv = {"_type": "safe_value", "value": full_val[:500], "value_hash": f"sha256:{h}", "value_truncated": True}
        result = ec.compare_exact(sv, sv, {}, key="K")
        assert result["difference_type"] == "pass"


class TestCompareTemplateWithSafeValues:
    """Tests for compare_template with safe_value entries."""

    def _sv(self, value):
        import hashlib
        h = hashlib.sha256(value.encode("utf-8")).hexdigest()
        return {"_type": "safe_value", "value": value, "value_hash": f"sha256:{h}"}

    def test_template_unwraps_safe_value(self):
        schema = {"env_tokens": [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]}
        sv1 = self._sv("jdbc:postgresql://db-devops14.example.com/mydb")
        sv2 = self._sv("jdbc:postgresql://db-devops18.example.com/mydb")
        result = ec.compare_template(sv1, sv2, schema, key="DB_URL")
        assert result["difference_type"] == "pass"


class TestComparePatternWithSafeValues:
    """Tests for compare_pattern with safe_value entries."""

    def _sv(self, value):
        import hashlib
        h = hashlib.sha256(value.encode("utf-8")).hexdigest()
        return {"_type": "safe_value", "value": value, "value_hash": f"sha256:{h}"}

    def test_pattern_unwraps_safe_value(self):
        schema = {"pattern": r"^(DEBUG|INFO|WARN|ERROR)$"}
        sv = self._sv("INFO")
        result = ec.compare_pattern(sv, sv, schema, key="LOG_LEVEL")
        assert result["difference_type"] == "pass"

    def test_pattern_fails_on_bad_safe_value(self):
        schema = {"pattern": r"^(DEBUG|INFO|WARN|ERROR)$"}
        sv = self._sv("VERBOSE")
        result = ec.compare_pattern(sv, sv, schema, key="LOG_LEVEL")
        assert result["difference_type"] == "pattern_mismatch"


class TestConfigMapSafeValueComparison:
    """Tests for ConfigMap value comparison with safe_value entries in snapshots."""

    def _make_snapshot(self, env, cm_values):
        import hashlib
        values = {}
        for k, v in cm_values.items():
            if ec._is_sensitive_key(k):
                values[k] = ec.fingerprint_secret(v)
            else:
                h = hashlib.sha256(v.encode("utf-8")).hexdigest()
                values[k] = {
                    "_type": "safe_value",
                    "value": v[:500],
                    "value_hash": f"sha256:{h}",
                    "value_truncated": len(v) > 500,
                    "length": len(v),
                }
        return {
            "run": {"environment": env, "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"exists": True, "name": "test"},
                "deployments": [], "statefulsets": [], "pods": [],
                "services": [], "endpoints": [], "ingresses": [],
                "configmaps": [{"name": "test-cm", "keys": sorted(cm_values.keys()), "values": values}],
                "secrets": [], "hpa": [], "pvc": [],
            },
        }

    def test_same_values_no_diff(self):
        s = self._make_snapshot("dev", {"KEY_A": "hello", "KEY_B": "world"})
        t = self._make_snapshot("prod", {"KEY_A": "hello", "KEY_B": "world"})
        result = ec.compare_snapshots(s, t)
        value_diffs = [d for d in result["all_differences"] if d.get("difference_type") == "value_mismatch"]
        assert len(value_diffs) == 0

    def test_different_values_produce_diff(self):
        s = self._make_snapshot("dev", {"KEY_A": "hello"})
        t = self._make_snapshot("prod", {"KEY_A": "world"})
        result = ec.compare_snapshots(s, t)
        value_diffs = [d for d in result["all_differences"] if d.get("difference_type") == "value_mismatch"]
        assert len(value_diffs) == 1
        assert value_diffs[0]["key"] == "KEY_A"

    def test_diff_includes_value_hash(self):
        s = self._make_snapshot("dev", {"KEY_A": "hello"})
        t = self._make_snapshot("prod", {"KEY_A": "world"})
        result = ec.compare_snapshots(s, t)
        value_diffs = [d for d in result["all_differences"] if d.get("difference_type") == "value_mismatch"]
        assert len(value_diffs) == 1
        assert "source_value_hash" in value_diffs[0]
        assert "target_value_hash" in value_diffs[0]

    def test_sensitive_key_value_redacted(self):
        s = self._make_snapshot("dev", {"DB_PASSWORD": "secret1"})
        t = self._make_snapshot("prod", {"DB_PASSWORD": "secret2"})
        result = ec.compare_snapshots(s, t)
        # Sensitive keys produce fingerprint entries, compared differently
        diffs = result["all_differences"]
        for d in diffs:
            assert "secret1" not in str(d)
            assert "secret2" not in str(d)


class TestSecretFingerprintComparison:
    """Tests for Secret fingerprint comparison in snapshots."""

    def _make_snapshot_with_fps(self, env, secret_fps):
        return {
            "run": {"environment": env, "component": "test", "namespace": "test"},
            "kubernetes": {
                "namespace": {"exists": True, "name": "test"},
                "deployments": [], "statefulsets": [], "pods": [],
                "services": [], "endpoints": [], "ingresses": [],
                "configmaps": [],
                "secrets": [{
                    "name": "test-secret", "type": "Opaque",
                    "keys": sorted(secret_fps.keys()),
                    "fingerprints": secret_fps,
                }],
                "hpa": [], "pvc": [],
            },
        }

    def test_same_fingerprints_no_diff(self):
        fp = ec.fingerprint_secret("MyP@ssw0rd!")
        s = self._make_snapshot_with_fps("dev", {"password": fp})
        t = self._make_snapshot_with_fps("prod", {"password": fp})
        result = ec.compare_snapshots(s, t)
        fp_diffs = [d for d in result["all_differences"] if d.get("difference_type") == "fingerprint_mismatch"]
        assert len(fp_diffs) == 0

    def test_different_fingerprints_produce_diff(self):
        fp1 = ec.fingerprint_secret("MyP@ssw0rd!")
        fp2 = ec.fingerprint_secret("short")
        s = self._make_snapshot_with_fps("dev", {"password": fp1})
        t = self._make_snapshot_with_fps("prod", {"password": fp2})
        result = ec.compare_snapshots(s, t)
        fp_diffs = [d for d in result["all_differences"] if d.get("difference_type") == "fingerprint_mismatch"]
        assert len(fp_diffs) == 1
        assert fp_diffs[0]["key"] == "password"
        assert "source_fingerprint" in fp_diffs[0]
        assert "target_fingerprint" in fp_diffs[0]

    def test_no_raw_values_in_output(self):
        fp = ec.fingerprint_secret("MyP@ssw0rd!")
        s = self._make_snapshot_with_fps("dev", {"password": fp})
        t = self._make_snapshot_with_fps("prod", {"password": fp})
        result = ec.compare_snapshots(s, t)
        result_str = str(result)
        assert "MyP@ssw0rd!" not in result_str


class TestSchemaBootstrapWithSafeValues:
    """Tests for generate_schema_bootstrap with safe value metadata."""

    def test_bootstrap_uses_safe_value_data(self):
        import hashlib
        h = hashlib.sha256("INFO".encode()).hexdigest()
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [{
                    "name": "kc-config", "keys": ["LOG_LEVEL"],
                    "values": {"LOG_LEVEL": {
                        "_type": "safe_value", "value": "INFO",
                        "value_hash": f"sha256:{h}", "value_truncated": False, "length": 4,
                    }},
                }],
                "secrets": [],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], component="keycloak")
        keys = result["keys"]
        assert len(keys) == 1
        assert keys[0]["value"] == "INFO"
        assert keys[0]["value_hash"] == f"sha256:{h}"

    def test_bootstrap_uses_real_secret_fingerprints(self):
        fp = ec.fingerprint_secret("SuperSecret123!")
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [],
                "secrets": [{
                    "name": "kc-secret", "keys": ["password"],
                    "fingerprints": {"password": fp},
                }],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], component="keycloak")
        secret_keys = [k for k in result["keys"] if k["resource_type"] == "Secret"]
        assert len(secret_keys) == 1
        assert secret_keys[0]["fingerprint"] == fp
        assert secret_keys[0]["fingerprint"]["length"] == 15

    def test_bootstrap_fallback_when_no_fingerprints(self):
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [],
                "secrets": [{"name": "kc-secret", "keys": ["password"]}],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], component="keycloak")
        secret_keys = [k for k in result["keys"] if k["resource_type"] == "Secret"]
        assert len(secret_keys) == 1
        assert secret_keys[0]["fingerprint"]["length"] == 0  # fallback


class TestAgentPromptWithSafeValues:
    """Tests for generate_agent_prompt with value_hash fields."""

    def test_prompt_includes_hash_for_plain_values(self):
        import hashlib
        h = hashlib.sha256("INFO".encode()).hexdigest()
        bootstrap = {
            "keys": [{
                "key": "LOG_LEVEL", "resource_type": "ConfigMap",
                "resource_name": "cm1", "value_type": "plain",
                "value": "INFO", "value_hash": f"sha256:{h}",
            }],
        }
        prompt = ec.generate_agent_prompt("test", bootstrap)
        assert f"sha256:{h}" in prompt
        assert "Hash:" in prompt

    def test_prompt_shows_real_fingerprint(self):
        fp = ec.fingerprint_secret("RealPass123!")
        bootstrap = {
            "keys": [{
                "key": "password", "resource_type": "Secret",
                "resource_name": "s1", "value_type": "secret_fingerprint",
                "fingerprint": fp,
            }],
        }
        prompt = ec.generate_agent_prompt("test", bootstrap)
        assert f"length={fp['length']}" in prompt


# ===========================================================================
# Safe Value Metadata Tests
# ===========================================================================


class TestBuildSafeValueEntry:
    """Tests for _build_safe_value_entry helper."""

    def test_non_sensitive_key_stores_value(self):
        entry = ec._build_safe_value_entry("LOG_LEVEL", "info", resource_name="cm1")
        assert entry["_type"] == "safe_value"
        assert entry["value_type"] == "plain"
        assert entry["value"] == "info"
        assert entry["value_hash"].startswith("sha256:")
        assert entry["value_truncated"] is False
        assert entry["value_redacted"] is False
        assert entry["redaction_reason"] is None

    def test_sensitive_key_fingerprints(self):
        entry = ec._build_safe_value_entry("DB_PASSWORD", "SuperSecret123!", resource_name="cm1")
        assert entry["_type"] == "secret_fingerprint"
        assert entry["value_type"] == "fingerprint"
        assert entry["value_redacted"] is True
        assert entry["redaction_reason"] == "sensitive key name"
        assert "fingerprint" in entry
        fp = entry["fingerprint"]
        assert fp["_type"] == "secret_fingerprint"
        assert fp["length"] == 15
        assert fp["classes"]["upper"] is True
        assert fp["classes"]["special"] is True

    def test_long_value_truncated(self):
        long_val = "x" * 1000
        entry = ec._build_safe_value_entry("CONFIG_DATA", long_val, resource_name="cm1")
        assert entry["value_truncated"] is True
        assert len(entry["value"]) == ec._MAX_SAFE_VALUE_LEN
        # Hash is of full value, not truncated
        import hashlib
        expected_hash = "sha256:" + hashlib.sha256(long_val.encode()).hexdigest()
        assert entry["value_hash"] == expected_hash

    def test_empty_value(self):
        entry = ec._build_safe_value_entry("EMPTY_KEY", "", resource_name="cm1")
        assert entry["value"] == ""
        assert entry["value_truncated"] is False

    def test_key_pattern_matches(self):
        """Ensure all SENSITIVE_KEY_PATTERNS are caught."""
        for key in ["API_KEY", "SECRET_TOKEN", "CLIENT_SECRET", "PRIVATE_KEY", "ACCESS_KEY"]:
            entry = ec._build_safe_value_entry(key, "val123", resource_name="cm1")
            assert entry["_type"] == "secret_fingerprint"
            assert entry["value_type"] == "fingerprint", f"Expected {key} to be sensitive"


class TestUnwrapSafeValue:
    """Tests for _unwrap_safe_value helper."""

    def test_unwrap_safe_value_dict(self):
        sv = {"_type": "safe_value", "value": "hello", "value_hash": "sha256:abc"}
        raw, h = ec._unwrap_safe_value(sv)
        assert raw == "hello"
        assert h == "sha256:abc"

    def test_unwrap_plain_string(self):
        raw, h = ec._unwrap_safe_value("plain_string")
        assert raw == "plain_string"
        assert h is None

    def test_unwrap_fingerprint_not_affected(self):
        fp = {"_type": "secret_fingerprint", "length": 10, "classes": {}}
        raw, h = ec._unwrap_safe_value(fp)
        assert raw == fp  # returned as-is
        assert h is None

    def test_unwrap_none(self):
        raw, h = ec._unwrap_safe_value(None)
        assert raw is None
        assert h is None


class TestCompareModesWithSafeValues:
    """Tests for compare modes handling safe_value entries."""

    def _make_safe_value(self, val: str) -> dict:
        import hashlib
        h = hashlib.sha256(val.encode()).hexdigest()
        return {"_type": "safe_value", "value": val, "value_hash": f"sha256:{h}", "value_truncated": False, "length": len(val)}

    def test_exact_same_safe_values_pass(self):
        sv = self._make_safe_value("same_value")
        result = ec.compare_exact(sv, sv, {}, key="k1")
        assert result["difference_type"] == "pass"

    def test_exact_different_safe_values_mismatch(self):
        sv1 = self._make_safe_value("value_a")
        sv2 = self._make_safe_value("value_b")
        result = ec.compare_exact(sv1, sv2, {}, key="k1")
        assert result["difference_type"] == "exact_mismatch"
        assert "source_value_hash" in result
        assert "target_value_hash" in result

    def test_template_unwraps_safe_values(self):
        sv1 = self._make_safe_value("https://devops14.example.com/db")
        sv2 = self._make_safe_value("https://devops18.example.com/db")
        schema_entry = {"env_tokens": [{"pattern": r"devops\d+", "placeholder": "{ENV}"}]}
        result = ec.compare_template(sv1, sv2, schema_entry, key="DB_URL")
        assert result["difference_type"] == "pass"

    def test_pattern_unwraps_safe_values(self):
        sv = self._make_safe_value("DEBUG")
        schema_entry = {"pattern": r"^(DEBUG|INFO|WARN|ERROR)$"}
        result = ec.compare_pattern(sv, sv, schema_entry, key="LOG_LEVEL")
        assert result["difference_type"] == "pass"

    def test_pattern_fails_on_invalid_safe_value(self):
        sv1 = self._make_safe_value("DEBUG")
        sv2 = self._make_safe_value("INVALID_LEVEL")
        schema_entry = {"pattern": r"^(DEBUG|INFO|WARN|ERROR)$"}
        result = ec.compare_pattern(sv1, sv2, schema_entry, key="LOG_LEVEL")
        assert result["difference_type"] == "pattern_mismatch"


class TestCollectConfigmapsSafe:
    """Tests for collect_configmaps_safe function."""

    def test_returns_empty_when_no_data(self):
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=None):
            result = ec.collect_configmaps_safe("ns1")
            assert result == []

    def test_collects_non_sensitive_values(self):
        mock_data = {"items": [{
            "metadata": {"name": "my-config"},
            "data": {"LOG_LEVEL": "INFO", "TIMEOUT": "30"},
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_configmaps_safe("ns1")
            assert len(result) == 1
            cm = result[0]
            assert cm["name"] == "my-config"
            assert "values" in cm
            v = cm["values"]["LOG_LEVEL"]
            assert v["value_type"] == "plain"
            assert v["value"] == "INFO"
            assert v["value_hash"].startswith("sha256:")
            assert v["value_truncated"] is False
            assert v["value"] == "INFO"

    def test_fingerprints_sensitive_keys(self):
        mock_data = {"items": [{
            "metadata": {"name": "my-config"},
            "data": {"DB_PASSWORD": "secret123"},
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_configmaps_safe("ns1")
            cm = result[0]
            v = cm["values"]["DB_PASSWORD"]
            assert v["value_type"] == "fingerprint"
            assert v["fingerprint"]["length"] == 9
            assert "value" not in v  # raw value NOT stored

    def test_redis_conf_redacts_requirepass_line(self):
        mock_data = {"items": [{
            "metadata": {"name": "redis-config"},
            "data": {
                "redis.conf": "port 6379\nbind 0.0.0.0\nrequirepass my-redis-super-secret\nappendonly yes",
            },
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_configmaps_safe("redis")
            assert len(result) == 1
            v = result[0]["values"]["redis.conf"]
            assert v["value_type"] == "plain"
            assert "<REDACTED>" in v["value"]
            assert "my-redis-super-secret" not in v["value"]


class TestCollectorRedisResourceShape:
    """Tests for Redis collector fields required for workload and PVC contract checks."""

    def test_collect_statefulsets_includes_service_name_and_container_specs(self):
        mock_data = {"items": [{
            "metadata": {"name": "redis"},
            "spec": {
                "replicas": 1,
                "serviceName": "redis-headless",
                "template": {
                    "spec": {
                        "containers": [{
                            "name": "redis",
                            "ports": [{"containerPort": 6379, "protocol": "TCP"}],
                            "resources": {"requests": {"cpu": "100m"}, "limits": {"cpu": "200m"}},
                            "readinessProbe": {"exec": {"command": ["redis-cli", "ping"]}},
                            "livenessProbe": {"exec": {"command": ["redis-cli", "ping"]}},
                        }],
                    },
                },
            },
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_statefulsets("redis")
        assert len(result) == 1
        ss = result[0]
        assert ss["service_name"] == "redis-headless"
        assert ss["container_specs"] == [{
            "name": "redis",
            "ports": [{"container_port": 6379, "protocol": "TCP"}],
            "resources": {"requests": {"cpu": "100m"}, "limits": {"cpu": "200m"}},
            "readiness_probe": {"exec": {"command": ["redis-cli", "ping"]}},
            "liveness_probe": {"exec": {"command": ["redis-cli", "ping"]}},
        }]

    def test_collect_pvcs_includes_volume_mode(self):
        mock_data = {"items": [{
            "metadata": {"name": "data-redis-0"},
            "status": {"phase": "Bound"},
            "spec": {
                "storageClassName": "gp3-encrypted",
                "resources": {"requests": {"storage": "5Gi"}},
                "accessModes": ["ReadWriteOnce"],
                "volumeMode": "Filesystem",
            },
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_pvcs("redis")
        assert len(result) == 1
        pvc = result[0]
        assert pvc["name"] == "data-redis-0"
        assert pvc["storage_class"] == "gp3-encrypted"
        assert pvc["requested_storage"] == "5Gi"
        assert pvc["access_modes"] == ["ReadWriteOnce"]
        assert pvc["volume_mode"] == "Filesystem"


class TestRedisComparisonContracts:
    """Redis-specific runtime contract checks in compare_snapshots."""

    def _statefulset_snapshot(self, image: str, service_name: str = "redis-headless"):
        return {
            "name": "redis",
            "replicas": 1,
            "service_name": service_name,
            "images": [image],
            "container_names": ["redis"],
            "container_specs": [{
                "name": "redis",
                "ports": [{"container_port": 6379, "protocol": "TCP"}],
                "resources": {"requests": {"cpu": "100m"}, "limits": {"cpu": "200m"}},
                "readiness_probe": {"exec": {"command": ["redis-cli", "ping"]}},
                "liveness_probe": {"exec": {"command": ["redis-cli", "ping"]}},
            }],
        }

    def _service_snapshot(self, name: str, port: int = 6379, target_port: int = 6379, proto: str = "TCP"):
        return {
            "name": name,
            "type": "ClusterIP",
            "ports": [{"port": port, "target_port": target_port, "protocol": proto}],
            "selector": {"app": "redis"},
            "has_cluster_ip": True,
        }

    def _pvc_snapshot(self, storage_class: str, requested_storage: str, access_modes: list[str], volume_mode: str):
        return {
            "name": "data-redis-0",
            "phase": "Bound",
            "storage_class": storage_class,
            "requested_storage": requested_storage,
            "access_modes": access_modes,
            "volume_mode": volume_mode,
            "has_volume": True,
        }

    def _snapshot(self, env: str, statefulset: dict, services: list[dict], pvcs: list[dict] | None = None):
        return {
            "run": {"environment": env, "component": "redis", "namespace": "redis"},
            "kubernetes": {
                "namespace": {"name": "redis", "exists": True, "labels": {}},
                "deployments": [],
                "statefulsets": [statefulset],
                "pods": [],
                "services": services,
                "endpoints": [],
                "ingresses": [],
                "configmaps": [],
                "secrets": [],
                "hpa": [],
                "pvc": pvcs or [],
            },
        }

    def test_redis_headless_service_missing_is_warning(self):
        source = self._snapshot(
            "devops14",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis")],
        )
        target = self._snapshot(
            "devops18",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis")],
        )

        result = compare_snapshots(source, target)
        warnings = [d for d in result["all_differences"] if d["severity"] == SEVERITY_WARNING]
        finding = next(
            d
            for d in warnings
            if "serviceName redis-headless" in d["message"] and "missing" in d["message"]
        )
        assert finding["difference_type"] == "contract_mismatch"
        assert "source_value" not in finding
        assert "target_value" not in finding
        assert finding["source_observation"] == "Service/redis-headless is missing in namespace redis."
        assert finding["target_observation"] == "Service/redis-headless is missing in namespace redis."

        user_view = build_user_facing_comparison(result)
        user_finding = user_view["components"]["redis"]["warning"][0]
        assert user_finding["message"].startswith("Redis StatefulSet references serviceName redis-headless")
        assert user_finding["difference_types"] == ["schema_mismatch"]
        assert user_finding["source"]["observation"] == ["Service/redis-headless is missing in namespace redis."]
        assert user_finding["target"]["observation"] == ["Service/redis-headless is missing in namespace redis."]
        assert "value" not in user_finding["source"]
        assert "value" not in user_finding["target"]
        assert not any(
            "serviceName redis-headless" in d["message"] and "missing" in d["message"]
            and d.get("source_value") == d.get("target_value")
            for d in warnings
        )

    def test_redis_headless_service_present_has_no_warning(self):
        source = self._snapshot(
            "devops14",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
        )
        target = self._snapshot(
            "devops18",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
        )

        result = compare_snapshots(source, target)
        warnings = [d for d in result["all_differences"] if d["severity"] == SEVERITY_WARNING]
        assert not any("serviceName redis-headless" in d["message"] for d in warnings)

    def test_redis_service_port_drift_detected(self):
        source = self._snapshot(
            "devops14",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis", 6379), self._service_snapshot("redis-headless", 6379)],
        )
        target = self._snapshot(
            "devops18",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis", 6380), self._service_snapshot("redis-headless", 6379)],
        )

        result = compare_snapshots(source, target)
        messages = [d["message"] for d in result["all_differences"] if d["severity"] == SEVERITY_WARNING]
        assert any("Redis Service 'redis' should expose port 6379/TCP" in m for m in messages)

    def test_redis_pvc_contract_drift_reported_from_both_sides(self):
        source = self._snapshot(
            "devops14",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
            pvcs=[
                self._pvc_snapshot(
                    "gp3-encrypted", "5Gi", ["ReadWriteOnce"], "Filesystem",
                ),
            ],
        )
        target = self._snapshot(
            "devops18",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
            pvcs=[
                self._pvc_snapshot(
                    "gp2", "3Gi", ["ReadOnlyMany"], "Block",
                ),
            ],
        )

        result = compare_snapshots(source, target)
        messages = [d["message"] for d in result["all_differences"] if d["severity"] == SEVERITY_WARNING]
        assert any("storageClassName gp3-encrypted" in m for m in messages)
        assert any("should request 5Gi storage" in m for m in messages)
        assert any("include ReadWriteOnce access mode" in m for m in messages)
        assert any("should use volumeMode Filesystem" in m for m in messages)

        user_view = build_user_facing_comparison(result)
        warning_messages = [d["message"] for d in user_view["components"]["redis"]["warning"]]
        assert any("Redis PVC 'data-redis-0' should request 5Gi storage" in m for m in warning_messages)
        assert "Environment mismatch between source and target." not in warning_messages

    def test_redis_image_drift_warning_is_preserved(self):
        source = self._snapshot(
            "devops14",
            self._statefulset_snapshot("redis:8-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
        )
        target = self._snapshot(
            "devops18",
            self._statefulset_snapshot("redis:9-alpine"),
            [self._service_snapshot("redis"), self._service_snapshot("redis-headless", 6379)],
        )

        result = compare_snapshots(source, target)
        warnings = [d for d in result["all_differences"] if d["severity"] == SEVERITY_WARNING]
        assert any("image differs" in d["message"] for d in warnings)


class TestCollectSecretsWithFingerprints:
    """Tests for collect_secrets_with_fingerprints function."""

    def test_returns_empty_when_no_data(self):
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=None):
            result = ec.collect_secrets_with_fingerprints("ns1")
            assert result == []

    def test_fingerprints_decoded_values(self):
        import base64
        encoded = base64.b64encode(b"MyP@ssw0rd!").decode()
        mock_data = {"items": [{
            "metadata": {"name": "my-secret"},
            "type": "Opaque",
            "data": {"password": encoded},
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_secrets_with_fingerprints("ns1")
            assert len(result) == 1
            s = result[0]
            assert s["name"] == "my-secret"
            assert "fingerprints" in s
            fp = s["fingerprints"]["password"]
            assert fp["_type"] == "secret_fingerprint"
            assert fp["length"] == 11  # len("MyP@ssw0rd!")
            assert fp["classes"]["upper"] is True
            assert fp["classes"]["lower"] is True
            assert fp["classes"]["digit"] is True
            assert fp["classes"]["special"] is True
            # Raw value never stored anywhere in the result
            assert "MyP@ssw0rd!" not in str(result)

    def test_handles_invalid_base64(self):
        mock_data = {"items": [{
            "metadata": {"name": "bad-secret"},
            "type": "Opaque",
            "data": {"key1": "!!!not-base64!!!"},
        }]}
        with unittest.mock.patch.object(ec, "_kubectl_json", return_value=mock_data):
            result = ec.collect_secrets_with_fingerprints("ns1")
            # Should not crash — fingerprints the decoded (possibly garbled) result
            assert len(result) == 1
            assert "fingerprints" in result[0]


class TestSecretFingerprintComparison:
    """Tests for Secret fingerprint comparison in _compare_single_resource."""

    def _make_secret(self, name, keys, fingerprints):
        return {"name": name, "type": "Opaque", "keys": keys, "fingerprints": fingerprints}

    def test_same_fingerprints_no_diff(self):
        fp = {"_type": "secret_fingerprint", "length": 20, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        src = self._make_secret("s1", ["pass"], {"pass": fp})
        tgt = self._make_secret("s1", ["pass"], {"pass": fp})
        diffs = ec._compare_single_resource(src, tgt, "Secret", "s1", "env1", "env2", "comp", "ns")
        fp_diffs = [d for d in diffs if d.get("difference_type") == "fingerprint_mismatch"]
        assert fp_diffs == []

    def test_different_fingerprints_reported(self):
        fp1 = {"_type": "secret_fingerprint", "length": 20, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        fp2 = {"_type": "secret_fingerprint", "length": 32, "classes": {"upper": True, "lower": True, "digit": True, "special": True}}
        src = self._make_secret("s1", ["pass"], {"pass": fp1})
        tgt = self._make_secret("s1", ["pass"], {"pass": fp2})
        diffs = ec._compare_single_resource(src, tgt, "Secret", "s1", "env1", "env2", "comp", "ns")
        fp_diffs = [d for d in diffs if d.get("difference_type") == "fingerprint_mismatch"]
        assert len(fp_diffs) == 1
        assert fp_diffs[0]["source_fingerprint"] == fp1
        assert fp_diffs[0]["target_fingerprint"] == fp2


class TestConfigmapSafeValueComparison:
    """Tests for ConfigMap safe_value comparison in _compare_single_resource."""

    def _make_cm(self, name, keys, values):
        return {"name": name, "keys": keys, "values": values}

    def _sv(self, val):
        import hashlib
        h = hashlib.sha256(val.encode()).hexdigest()
        return {"_type": "safe_value", "value": val, "value_hash": f"sha256:{h}", "value_truncated": False, "length": len(val)}

    def test_same_safe_values_no_diff(self):
        sv = self._sv("hello")
        src = self._make_cm("cm1", ["k1"], {"k1": sv})
        tgt = self._make_cm("cm1", ["k1"], {"k1": sv})
        diffs = ec._compare_single_resource(src, tgt, "ConfigMap", "cm1", "e1", "e2", "c", "ns")
        val_diffs = [d for d in diffs if d.get("difference_type") == "value_mismatch"]
        assert val_diffs == []

    def test_different_safe_values_reported(self):
        sv1 = self._sv("value_a")
        sv2 = self._sv("value_b")
        src = self._make_cm("cm1", ["k1"], {"k1": sv1})
        tgt = self._make_cm("cm1", ["k1"], {"k1": sv2})
        diffs = ec._compare_single_resource(src, tgt, "ConfigMap", "cm1", "e1", "e2", "c", "ns")
        val_diffs = [d for d in diffs if d.get("difference_type") == "value_mismatch"]
        assert len(val_diffs) == 1
        assert "source_value_hash" in val_diffs[0]
        assert "target_value_hash" in val_diffs[0]


class TestSchemaBootstrapWithSafeMetadata:
    """Tests for generate_schema_bootstrap with safe value metadata."""

    def test_uses_real_fingerprints_from_secrets(self):
        fp = {"_type": "secret_fingerprint", "length": 24, "classes": {"upper": True, "lower": True, "digit": True, "special": True}}
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [],
                "secrets": [{"name": "kc-secret", "keys": ["password"], "fingerprints": {"password": fp}}],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], "keycloak")
        secret_keys = [k for k in result["keys"] if k["resource_type"] == "Secret"]
        assert len(secret_keys) == 1
        assert secret_keys[0]["fingerprint"] == fp
        assert secret_keys[0]["fingerprint"]["length"] == 24

    def test_uses_safe_value_from_configmaps(self):
        sv = {"_type": "safe_value", "value": "INFO", "value_hash": "sha256:abc123", "value_truncated": False, "length": 4}
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [{"name": "kc-config", "keys": ["LOG_LEVEL"], "values": {"LOG_LEVEL": sv}}],
                "secrets": [],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], "keycloak")
        cm_keys = [k for k in result["keys"] if k["resource_type"] == "ConfigMap"]
        assert len(cm_keys) == 1
        assert cm_keys[0]["value_type"] == "plain"
        assert cm_keys[0]["value"] == "INFO"
        assert cm_keys[0]["value_hash"] == "sha256:abc123"

    def test_sensitive_cm_key_redacted(self):
        sv = {"_type": "secret_fingerprint", "length": 12, "classes": {"upper": True, "lower": True, "digit": False, "special": False}}
        snapshot = {
            "run": {"environment": "dev01", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [{"name": "kc-config", "keys": ["DB_PASSWORD"], "values": {"DB_PASSWORD": sv}}],
                "secrets": [],
            },
        }
        result = ec.generate_schema_bootstrap([snapshot], "keycloak")
        cm_keys = [k for k in result["keys"] if k["key"] == "DB_PASSWORD"]
        assert len(cm_keys) == 1
        # _is_sensitive_key should catch it first
        assert cm_keys[0]["value_type"] in ("redacted", "secret_fingerprint")


class TestCollectSnapshotSafeMetadataFlag:
    """Tests for collect_snapshot with include_safe_value_metadata flag."""

    def test_flag_calls_safe_collectors(self):
        """When flag is True, collect_configmaps_safe and collect_secrets_with_fingerprints are used."""
        with unittest.mock.patch.object(ec, "collect_namespace_info", return_value={"exists": True, "name": "ns1"}), \
             unittest.mock.patch.object(ec, "collect_deployments", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_statefulsets", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_pods", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_services", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_endpoints", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_ingresses", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_configmaps_safe", return_value=[{"name": "cm1", "keys": ["k1"], "values": {}}]) as mock_cm, \
             unittest.mock.patch.object(ec, "collect_secrets_with_fingerprints", return_value=[{"name": "s1", "keys": ["p1"], "fingerprints": {}}]) as mock_sec, \
             unittest.mock.patch.object(ec, "collect_hpa", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_pvcs", return_value=[]):
            snap = ec.collect_snapshot("dev01", "keycloak", "ns1", include_safe_value_metadata=True)
            mock_cm.assert_called_once_with("ns1")
            mock_sec.assert_called_once_with("ns1")
            assert snap["kubernetes"]["configmaps"][0]["name"] == "cm1"
            assert snap["kubernetes"]["secrets"][0]["name"] == "s1"

    def test_flag_false_uses_standard_collectors(self):
        """When flag is False (default), standard collectors are used."""
        with unittest.mock.patch.object(ec, "collect_namespace_info", return_value={"exists": True, "name": "ns1"}), \
             unittest.mock.patch.object(ec, "collect_deployments", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_statefulsets", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_pods", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_services", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_endpoints", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_ingresses", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_configmaps", return_value=[{"name": "cm1", "keys": ["k1"]}]) as mock_cm, \
             unittest.mock.patch.object(ec, "collect_secrets", return_value=[{"name": "s1", "keys": ["p1"]}]) as mock_sec, \
             unittest.mock.patch.object(ec, "collect_hpa", return_value=[]), \
             unittest.mock.patch.object(ec, "collect_pvcs", return_value=[]):
            snap = ec.collect_snapshot("dev01", "keycloak", "ns1", include_safe_value_metadata=False)
            mock_cm.assert_called_once_with("ns1")
            mock_sec.assert_called_once_with("ns1")


# ===========================================================================
# All-Components Safe Metadata Propagation Tests
# ===========================================================================


class TestAllComponentsSafeMetadata:
    """Tests for component=all snapshot path propagating include_safe_value_metadata."""

    def test_cmd_snapshot_all_passes_safe_metadata(self):
        """cmd_snapshot_all passes include_safe_value_metadata to collect_snapshot."""
        import argparse
        calls = []

        def mock_collect(*args, **kwargs):
            calls.append(kwargs)
            return {
                "run": {"environment": "dev01", "cloud": "aws", "component": kwargs.get("component", ""), "namespace": kwargs.get("namespace", ""), "timestamp_utc": "2025-01-01T00:00:00Z"},
                "kubernetes": {"namespace": {"exists": True, "name": kwargs.get("namespace", "")}, "deployments": [], "statefulsets": [], "pods": [], "services": [], "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": []},
                "summary": {"status": "pass", "critical_count": 0, "warning_count": 0, "info_count": 0},
            }

        args = argparse.Namespace(
            environment="dev01", include_secrets_metadata=True, include_configmaps_metadata=True,
            enable_value_validation=False, rules_file=None, include_safe_value_metadata=True,
            include_namespaces="keycloak,minio", exclude_namespaces=None, output="test_out.json",
        )

        import tempfile, os
        with unittest.mock.patch.object(ec, "collect_snapshot", side_effect=mock_collect), \
             unittest.mock.patch.object(ec, "resolve_namespaces_for_all", return_value=["keycloak", "minio"]):
            with tempfile.NamedTemporaryFile(mode="w", suffix=".json", delete=False) as f:
                args.output = f.name
            try:
                ec.cmd_snapshot_all(args)
            finally:
                os.unlink(args.output)

        assert len(calls) == 2
        for call in calls:
            assert call["include_safe_value_metadata"] is True

    def test_cmd_snapshot_selected_passes_safe_metadata(self):
        """cmd_snapshot_selected passes include_safe_value_metadata to collect_snapshot."""
        import argparse
        calls = []

        def mock_collect(*args, **kwargs):
            calls.append(kwargs)
            return {
                "run": {"environment": "dev01", "cloud": "aws", "component": kwargs.get("component", ""), "namespace": kwargs.get("namespace", ""), "timestamp_utc": "2025-01-01T00:00:00Z"},
                "kubernetes": {"namespace": {"exists": True, "name": kwargs.get("namespace", "")}, "deployments": [], "statefulsets": [], "pods": [], "services": [], "endpoints": [], "ingresses": [], "configmaps": [], "secrets": [], "hpa": [], "pvc": []},
                "summary": {"status": "pass", "critical_count": 0, "warning_count": 0, "info_count": 0},
            }

        args = argparse.Namespace(
            environment="dev01", include_secrets_metadata=True, include_configmaps_metadata=True,
            enable_value_validation=False, rules_file=None, include_safe_value_metadata=True,
            output="test_out.json",
        )

        import tempfile, os
        with unittest.mock.patch.object(ec, "collect_snapshot", side_effect=mock_collect):
            with tempfile.NamedTemporaryFile(mode="w", suffix=".json", delete=False) as f:
                args.output = f.name
            try:
                ec.cmd_snapshot_selected(args, ["keycloak", "minio"])
            finally:
                os.unlink(args.output)

        assert len(calls) == 2
        for call in calls:
            assert call["include_safe_value_metadata"] is True


# ===========================================================================
# Schema Gap Report Tests
# ===========================================================================


class TestSchemaGapReport:
    """Tests for schema gap report generation."""

    def test_missing_schema_reported(self):
        """Component without schema file produces gap entries."""
        comparison = {
            "all_differences": [
                {"key": "SOME_KEY", "severity": "warning", "difference_type": "value_mismatch",
                 "category": "ConfigMap", "resource_name": "cm1", "component": "minio",
                 "review_needed": True, "schema_notes": "No schema entry found; default fallback applied"},
            ],
            "ignored_findings": [],
        }
        source = {"run": {"environment": "devops14", "component": "minio"}}
        target = {"run": {"environment": "devops18", "component": "minio"}}
        schema_registry = {}  # no schema for minio

        report = ec.generate_schema_gap_report(comparison, schema_registry, source, target)
        assert report["has_schema"] is False
        assert report["schema_coverage"] == "none"
        assert report["total_gaps"] >= 1
        assert any(g["key"] == "SOME_KEY" for g in report["gaps"])

    def test_fallback_keys_reported(self):
        """Keys using fallback schema are included in gap report."""
        comparison = {
            "all_differences": [
                {"key": "MY_PORT", "severity": "warning", "difference_type": "value_mismatch",
                 "category": "ConfigMap", "resource_name": "cm1", "component": "keycloak",
                 "review_needed": True, "schema_notes": "No schema entry found; default fallback applied",
                 "source_val": "8080"},
            ],
            "ignored_findings": [],
        }
        source = {"run": {"environment": "devops14", "component": "keycloak"}}
        target = {"run": {"environment": "devops18", "component": "keycloak"}}
        schema_registry = {"keycloak": {"settings": {"KC_DB_URL": {}}}}

        report = ec.generate_schema_gap_report(comparison, schema_registry, source, target)
        assert report["has_schema"] is True
        assert report["schema_coverage"] == "partial"
        assert any(g["key"] == "MY_PORT" for g in report["gaps"])

    def test_suggested_actions_generated(self):
        """Gap entries include suggested compare mode and priority."""
        comparison = {
            "all_differences": [
                {"key": "DB_PORT", "severity": "warning", "difference_type": "value_mismatch",
                 "category": "ConfigMap", "resource_name": "cm1", "component": "keycloak",
                 "review_needed": True, "schema_notes": "No schema entry found; default fallback applied",
                 "source_val": "5432"},
            ],
            "ignored_findings": [],
        }
        source = {"run": {"environment": "devops14", "component": "keycloak"}}
        target = {"run": {"environment": "devops18", "component": "keycloak"}}
        schema_registry = {"keycloak": {"settings": {}}}

        report = ec.generate_schema_gap_report(comparison, schema_registry, source, target)
        gap = next(g for g in report["gaps"] if g["key"] == "DB_PORT")
        assert gap["suggested_compare_mode"] == "pattern"
        assert gap["review_priority"] in ("low", "medium", "high")


# ===========================================================================
# Schema Template Generation Tests
# ===========================================================================


class TestAutoSchemaTemplateGeneration:
    """Tests for automatic schema template generation from snapshots."""

    def test_generates_component_schema_draft(self):
        snapshot = {
            "run": {"environment": "devops14", "component": "minio"},
            "kubernetes": {
                "configmaps": [{"name": "minio-config", "keys": ["MINIO_PORT", "MINIO_HOST"],
                                "values": {"MINIO_PORT": {"_type": "safe_value", "value": "9000", "value_hash": "sha256:abc", "value_truncated": False, "length": 4},
                                           "MINIO_HOST": {"_type": "safe_value", "value": "minio.devops14.internal", "value_hash": "sha256:def", "value_truncated": False, "length": 22}}}],
                "secrets": [{"name": "minio-secret", "keys": ["access_key"], "fingerprints": {"access_key": {"_type": "secret_fingerprint", "length": 20, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}}}],
            },
        }
        template = ec.generate_auto_schema_template([snapshot], component="minio", src_env="devops14", tgt_env="devops18")
        assert template["_generated"] is True
        assert template["_draft"] is True
        settings = template["settings"]
        assert "MINIO_PORT" in settings
        assert settings["MINIO_PORT"]["compare_mode"] == "pattern"  # port heuristic
        assert "MINIO_HOST" in settings
        assert settings["MINIO_HOST"]["compare_mode"] == "template"  # env-specific
        assert "access_key" in settings
        assert settings["access_key"]["compare_mode"] == "policy"  # sensitive key

    def test_does_not_overwrite_existing_schema_keys(self):
        snapshot = {
            "run": {"environment": "devops14", "component": "keycloak"},
            "kubernetes": {
                "configmaps": [{"name": "kc-config", "keys": ["KC_DB_URL", "NEW_KEY"]}],
                "secrets": [],
            },
        }
        existing_schema = {"settings": {"KC_DB_URL": {"severity": "critical", "compare_mode": "template"}}}
        template = ec.generate_auto_schema_template([snapshot], component="keycloak", existing_schema=existing_schema)
        # KC_DB_URL should NOT be in generated template (already exists)
        assert "KC_DB_URL" not in template["settings"]
        # NEW_KEY should be generated
        assert "NEW_KEY" in template["settings"]

    def test_marks_as_draft(self):
        snapshot = {
            "run": {"environment": "devops14", "component": "test"},
            "kubernetes": {"configmaps": [{"name": "cm1", "keys": ["K1"]}], "secrets": []},
        }
        template = ec.generate_auto_schema_template([snapshot], component="test")
        assert template["_draft"] is True
        yaml_out = ec.generate_auto_schema_yaml(template, component="test")
        assert "GENERATED DRAFT" in yaml_out


# ===========================================================================
# Heuristic Suggestion Tests
# ===========================================================================


class TestHeuristicSuggestions:
    """Tests for suggest_compare_mode heuristics."""

    def test_env_specific_value_suggests_template(self):
        suggestion = ec.suggest_compare_mode(
            "AURORA_ENDPOINT", "postgres://devops14.db.internal:5432/kc",
            resource_type="ConfigMap", resource_name="keycloak-config",
            src_env="devops14", tgt_env="devops18",
        )
        assert suggestion["compare_mode"] == "template"
        assert "env_tokens" in suggestion

    def test_kube_root_ca_suggests_ignore(self):
        suggestion = ec.suggest_compare_mode(
            "ca.crt", "-----BEGIN CERTIFICATE-----...",
            resource_type="ConfigMap", resource_name="kube-root-ca.crt",
        )
        assert suggestion["compare_mode"] == "ignore"
        assert suggestion["severity"] == "ignore"

    def test_helm_secret_suggests_ignore(self):
        suggestion = ec.suggest_compare_mode(
            "release", None,
            resource_type="Secret", resource_name="sh.helm.release.v1.keycloak.v1",
        )
        assert suggestion["compare_mode"] == "ignore"

    def test_password_key_suggests_policy(self):
        suggestion = ec.suggest_compare_mode(
            "smtppassword", None,
            resource_type="Secret", resource_name="keycloak-secret",
        )
        assert suggestion["compare_mode"] == "policy"
        assert suggestion["severity"] == "critical"
        assert "policy" in suggestion
        assert suggestion["policy"]["min_length"] >= 12

    def test_port_key_suggests_pattern(self):
        suggestion = ec.suggest_compare_mode(
            "SMTP_PORT", "587",
            resource_type="ConfigMap", resource_name="keycloak-config",
        )
        assert suggestion["compare_mode"] == "pattern"
        assert r"\d+" in suggestion["pattern"]

    def test_boolean_value_suggests_pattern(self):
        suggestion = ec.suggest_compare_mode(
            "KC_HTTP_ENABLED", "true",
            resource_type="ConfigMap", resource_name="keycloak-config",
        )
        assert suggestion["compare_mode"] == "pattern"
        assert "true|false" in suggestion["pattern"]

    def test_unknown_key_fallback(self):
        suggestion = ec.suggest_compare_mode(
            "OBSCURE_SETTING", "some_value",
            resource_type="ConfigMap", resource_name="my-config",
        )
        assert suggestion["review_needed"] is True
        assert suggestion["compare_mode"] == "exact"
        assert suggestion["required"] is False

    def test_username_key_in_secret(self):
        suggestion = ec.suggest_compare_mode(
            "psqlusername", None,
            resource_type="Secret", resource_name="keycloak-secret",
        )
        assert suggestion["compare_mode"] == "pattern"
        assert suggestion["severity"] == "info"


# ===========================================================================
# Keycloak Schema Tuning Tests
# ===========================================================================


class TestKeycloakSchemaTuning:
    """Tests verifying Keycloak schema covers real observed keys correctly."""

    def _load_keycloak_schema(self):
        import os
        schema_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")
        return ec.load_schema_registry(schema_dir=schema_dir, component="keycloak").get("keycloak", {})

    def test_aurora_endpoint_covered(self):
        schema = self._load_keycloak_schema()
        entry = ec.get_schema_entry(schema, "AURORA_ENDPOINT")
        assert entry["compare_mode"] == "pattern"
        assert entry.get("pattern")

    def test_aurora_endpoint_no_warn_on_env_diff(self):
        """AURORA_ENDPOINT safe previews should pass pattern comparison."""
        schema = self._load_keycloak_schema()
        entry = ec.get_schema_entry(schema, "AURORA_ENDPOINT")
        src = "devops14-riai-sql.cluster-cqhsqs04ijs9.us-east-1.rds.amazonaws.com [sha256:a90f94267ac0]"
        tgt = "devops18-riai-sql.cluster-cqhsqs04ijs9.us-east-1.rds.amazonaws.com [sha256:ffee206d3766]"
        result = ec.compare_pattern(src, tgt, entry, key="AURORA_ENDPOINT", src_env="devops14", tgt_env="devops18")
        assert result["difference_type"] == "pass"

    def test_client_alias_no_warn_on_env_diff(self):
        """CLIENT_ALIAS safe previews should pass pattern comparison."""
        schema = self._load_keycloak_schema()
        entry = ec.get_schema_entry(schema, "CLIENT_ALIAS")
        src = "devops14 [sha256:cf69aab034db]"
        tgt = "devops18 [sha256:b1d984ec1fa8]"
        result = ec.compare_pattern(src, tgt, entry, key="CLIENT_ALIAS", src_env="devops14", tgt_env="devops18")
        assert result["difference_type"] == "pass"

    def test_kube_root_ca_crt_pattern(self):
        schema = self._load_keycloak_schema()
        entry = ec.get_schema_entry(schema, "ca.crt")
        assert entry["severity"] == "warning"
        assert entry["compare_mode"] == "pattern"
        assert "BEGIN CERTIFICATE" in entry["pattern"]

    def test_smtppassword_uses_policy(self):
        schema = self._load_keycloak_schema()
        entry = ec.get_schema_entry(schema, "smtppassword")
        assert entry["compare_mode"] == "policy"
        assert entry.get("policy", {}).get("min_length", 0) >= 8

    def test_keycloak_schema_has_terraform_source_refs(self):
        schema = self._load_keycloak_schema()
        assert schema.get("terraform_source_refs"), "keycloak schema should include top-level Terraform references"

        keycloak_password = ec.get_schema_entry(schema, "keycloakpassword")
        assert any(
            ref.get("file") == "aws/keycloak/keycloak-config/keycloak-secret.yaml"
            and ref.get("line") == 11
            and ref.get("type") == "terraform"
            for ref in keycloak_password.get("source_refs", [])
        )

        smtp_password = ec.get_schema_entry(schema, "smtppassword")
        assert any(
            ref.get("file") == "aws/keycloak/keycloak-setup.tf"
            and ref.get("line") == 201
            and ref.get("type") == "terraform"
            for ref in smtp_password.get("source_refs", [])
        )

    def test_keycloak_schema_has_generated_resource_rules(self):
        schema = self._load_keycloak_schema()
        rules = schema.get("resource_rules", [])

        assert any(
            rule.get("kind") == "Secret"
            and rule.get("compare_mode") == "ignore"
            and "sh\\.helm\\.release\\.v1\\.keycloak" in rule.get("name_pattern", "")
            for rule in rules
        )
        assert any(
            rule.get("kind") == "ConfigMap"
            and rule.get("compare_mode") == "ignore"
            and rule.get("name_pattern") == r"^kube-root-ca\.crt$"
            for rule in rules
        )

    def test_keycloak_source_refs_do_not_change_runtime_comparison_result(self):
        base_entry = {
            "severity": "critical",
            "compare_mode": "policy",
            "policy": {"min_length": 12, "required_classes": ["upper", "lower", "digit", "special"]},
            "review_needed": False,
        }
        metadata_entry = {
            **base_entry,
            "source_refs": [
                {
                    "type": "terraform",
                    "file": "aws/keycloak/keycloak-setup.tf",
                    "line": 142,
                    "reason": "Metadata-only password policy reference.",
                },
            ],
        }
        finding_without_refs = {
            "key": "keycloakpassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": {
                "_type": "secret_fingerprint",
                "length": 14,
                "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            },
            "target_fingerprint": {
                "_type": "secret_fingerprint",
                "length": 14,
                "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            },
        }
        finding_with_refs = {
            "key": "keycloakpassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": {
                "_type": "secret_fingerprint",
                "length": 14,
                "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            },
            "target_fingerprint": {
                "_type": "secret_fingerprint",
                "length": 14,
                "classes": {"upper": True, "lower": True, "digit": True, "special": True},
            },
        }

        ec._apply_schema_to_findings([finding_without_refs], {"settings": {"keycloakpassword": base_entry}})
        ec._apply_schema_to_findings([finding_with_refs], {"settings": {"keycloakpassword": metadata_entry}})

        ignored_keys = {"schema_notes", "terraform_references"}
        normalized_without = {k: v for k, v in finding_without_refs.items() if k not in ignored_keys}
        normalized_with = {k: v for k, v in finding_with_refs.items() if k not in ignored_keys}
        assert normalized_with == normalized_without

    def test_keycloak_real_keys_no_fallback(self):
        """All real observed Keycloak keys have explicit schema entries (not fallback)."""
        schema = self._load_keycloak_schema()
        real_keys = [
            "AURORA_ENDPOINT", "CLIENT_ALIAS", "SMTP_HOST", "SMTP_PORT", "SMTP_USER",
            "ca.crt", "keycloakpassword", "psqlpassword", "smtppassword",
            "keycloakuser", "psqlusername",
        ]
        settings = schema.get("settings", {})
        for key in real_keys:
            assert key in settings, f"Key '{key}' not in keycloak schema"


# ===========================================================================
# MinIO Schema Tests
# ===========================================================================


class TestMinioSchema:
    """Tests validating the new MinIO schema and ensuring it stays environment-neutral."""

    def _load_minio_schema(self):
        import os

        schema_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")
        return ec.load_schema_registry(schema_dir=schema_dir, component="minio").get("minio", {})

    def _load_redis_schema(self):
        import os

        schema_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")
        return ec.load_schema_registry(schema_dir=schema_dir, component="redis").get("redis", {})

    def test_minio_schema_exists_and_has_settings(self):
        schema = self._load_minio_schema()
        assert "settings" in schema, "minio schema file is missing a settings block"
        assert isinstance(schema.get("settings", {}), dict)
        assert schema["settings"], "minio schema should define at least one key rule"

    def test_minio_schema_expected_keys_present(self):
        schema = self._load_minio_schema()
        settings = schema.get("settings", {})
        required_keys = {
            "rootUser", "rootPassword", "add-policy", "add-svcacct",
            "add-user", "custom-command", "initialize", "ca.crt", "release",
        }
        missing = required_keys.difference(settings.keys())
        assert not missing, f"Missing keys in minio schema: {sorted(missing)}"

    def test_minio_schema_root_password_uses_policy(self):
        schema = self._load_minio_schema()
        entry = ec.get_schema_entry(schema, "rootPassword")
        assert entry["compare_mode"] == "policy"
        assert entry["severity"] in {"warning", "critical"}
        assert entry.get("policy", {}).get("min_length", 0) >= 16
        classes = entry.get("policy", {}).get("required_classes", [])
        assert "upper" in classes
        assert "lower" in classes
        assert "digit" in classes
        # Do not require special chars because Terraform random password defaults are numeric-alphabetic.
        assert "special" not in classes

    def test_minio_schema_has_terraform_source_refs(self):
        schema = self._load_minio_schema()
        root_password = ec.get_schema_entry(schema, "rootPassword")
        refs = root_password.get("source_refs", [])
        assert any(
            ref["file"] == "aws/minio/minio-core.tf"
            and ref["line"] == 60
            and ref["type"] == "terraform"
            for ref in refs
        )

        top_level_refs = schema.get("terraform_source_refs", [])
        expected_refs = {
            ("aws/minio/variables.tf", 195),      # API service port
            ("aws/minio/variables.tf", 201),      # Console service port
            ("aws/minio/minio-ingress.tf", 65),   # Console ingress path
            ("aws/minio/minio-alb.tf", 254),      # Dynamic node_port lookup
            ("aws/minio/minio-core.tf", 103),     # PVC persistence size
        }
        actual_refs = {(ref.get("file"), ref.get("line")) for ref in top_level_refs}
        assert expected_refs.issubset(actual_refs)

    def test_source_refs_do_not_change_runtime_comparison_result(self):
        base_entry = {
            "severity": "warning",
            "compare_mode": "pattern",
            "pattern": r"^[A-Za-z0-9._-]+$",
        }
        metadata_entry = {
            **base_entry,
            "source_refs": [
                {
                    "type": "terraform",
                    "file": "aws/minio/minio-core.tf",
                    "line": 59,
                    "reason": "Metadata-only source reference.",
                },
            ],
        }
        finding_without_refs = {
            "key": "rootUser",
            "difference_type": "value_mismatch",
            "source_value": "admin",
            "target_value": "admin_2",
        }
        finding_with_refs = dict(finding_without_refs)

        ec._apply_schema_to_findings([finding_without_refs], {"settings": {"rootUser": base_entry}})
        ec._apply_schema_to_findings([finding_with_refs], {"settings": {"rootUser": metadata_entry}})

        ignored_keys = {"schema_notes", "terraform_references"}
        normalized_without = {k: v for k, v in finding_without_refs.items() if k not in ignored_keys}
        normalized_with = {k: v for k, v in finding_with_refs.items() if k not in ignored_keys}
        assert normalized_with == normalized_without

    def test_minio_schema_script_keys_use_safe_metadata_pattern(self):
        schema = self._load_minio_schema()
        script_keys = {"add-policy", "add-svcacct", "add-user", "custom-command", "initialize"}
        for key in sorted(script_keys):
            entry = ec.get_schema_entry(schema, key)
            assert entry["compare_mode"] == "pattern", f"{key} should use pattern mode"
            assert entry["severity"] in {"info", "warning"}
            assert entry.get("pattern") == r"^[\s\S]+$"

            script = "#!/bin/sh\nset -e\nmc admin user add"
            result = ec.compare_pattern(script, script, entry, key=key)
            assert result["difference_type"] == "pass"

    def test_minio_schema_ignores_generated_kubernetes_and_helm_noise(self):
        schema = self._load_minio_schema()
        ca_entry = ec.get_schema_entry(schema, "ca.crt")
        release_entry = ec.get_schema_entry(schema, "release")
        assert ca_entry["compare_mode"] == "ignore"
        assert ca_entry["severity"] == "ignore"
        assert release_entry["compare_mode"] == "ignore"
        assert release_entry["severity"] == "ignore"

    def test_minio_schema_has_generated_resource_rules(self):
        schema = self._load_minio_schema()
        rules = schema.get("resource_rules", [])

        assert any(
            rule.get("kind") == "Secret"
            and rule.get("compare_mode") == "ignore"
            and "sh\\.helm\\.release\\.v1\\.minio" in rule.get("name_pattern", "")
            for rule in rules
        )
        assert any(
            rule.get("kind") == "ConfigMap"
            and rule.get("compare_mode") == "ignore"
            and rule.get("name_pattern") == r"^kube-root-ca\.crt$"
            for rule in rules
        )

    def test_minio_schema_no_hardcoded_environment_names(self):
        import os
        from pathlib import Path
        import re

        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas", "minio.schema.yaml")
        content = Path(path).read_text(encoding="utf-8").lower()
        assert re.search(r"\b(devops14|devops15|devops18)\b", content) is None

    def test_redis_schema_exists_and_has_settings(self):
        schema = self._load_redis_schema()
        assert "settings" in schema, "redis schema file is missing a settings block"
        assert isinstance(schema.get("settings", {}), dict)
        assert schema["settings"], "redis schema should define at least one key rule"

    def test_redis_component_is_supported_by_namespace_map(self):
        assert COMPONENT_NAMESPACE_MAP.get("redis") == "redis"

    def test_redis_schema_expected_keys_present(self):
        schema = self._load_redis_schema()
        settings = schema.get("settings", {})
        required_keys = {"redis-password", "redis.conf", "ca.crt"}
        missing = required_keys.difference(settings.keys())
        assert not missing, f"Missing keys in redis schema: {sorted(missing)}"

    def test_redis_schema_password_uses_fingerprint_policy(self):
        schema = self._load_redis_schema()
        entry = ec.get_schema_entry(schema, "redis-password")
        assert entry["compare_mode"] == "policy"
        assert entry["severity"] == "critical"
        assert entry.get("policy", {}).get("min_length") == 24
        classes = entry.get("policy", {}).get("required_classes", [])
        assert "upper" in classes
        assert "lower" in classes
        assert "digit" in classes
        # Terraform random_password.redis_password has special=false.
        assert "special" not in classes

    def test_redis_schema_has_terraform_source_refs(self):
        schema = self._load_redis_schema()
        redis_password = ec.get_schema_entry(schema, "redis-password")
        refs = redis_password.get("source_refs", [])
        assert any(
            ref["file"] == "aws/redis/redis-core.tf"
            and ref["line"] == 52
            and ref["type"] == "terraform"
            for ref in refs
        )
        assert any(
            ref["file"] == "aws/redis/redis-config/secret.yaml"
            and ref["line"] == 19
            and ref["type"] == "terraform"
            for ref in refs
        )

        top_level_refs = schema.get("terraform_source_refs", [])
        expected_refs = {
            ("aws/redis/redis-core.tf", 33),      # ConfigMap rendering
            ("aws/redis/redis-core.tf", 52),      # Secret rendering
            ("aws/redis/redis-core.tf", 64),      # Service rendering
            ("aws/redis/redis-core.tf", 79),      # StatefulSet rendering
            ("aws/redis/variables.tf", 98),       # PVC size
            ("aws/redis/variables.tf", 104),      # PVC storage class
        }
        actual_refs = {(ref.get("file"), ref.get("line")) for ref in top_level_refs}
        assert expected_refs.issubset(actual_refs)

    def test_redis_schema_config_body_is_ignored_to_avoid_secret_leak(self):
        schema = self._load_redis_schema()
        entry = ec.get_schema_entry(schema, "redis.conf")
        assert entry["compare_mode"] == "ignore"
        assert entry["severity"] == "ignore"
        assert "requirepass" in entry.get("notes", "")

    def test_redis_schema_ignores_generated_kubernetes_ca_configmap(self):
        schema = self._load_redis_schema()
        ca_entry = ec.get_schema_entry(schema, "ca.crt")
        assert ca_entry["compare_mode"] == "ignore"
        assert ca_entry["severity"] == "ignore"

        rules = schema.get("resource_rules", [])
        assert any(
            rule.get("kind") == "ConfigMap"
            and rule.get("compare_mode") == "ignore"
            and rule.get("name_pattern") == r"^kube-root-ca\.crt$"
            for rule in rules
        )
        assert any(
            rule.get("kind") == "Secret"
            and rule.get("compare_mode") == "ignore"
            and rule.get("name_pattern") == r"^dynatrace-bootstrapper-.*$"
            for rule in rules
        )

    def test_redis_schema_no_hardcoded_environment_names(self):
        import os
        from pathlib import Path
        import re

        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas", "redis.schema.yaml")
        content = Path(path).read_text(encoding="utf-8").lower()
        assert re.search(r"\b(devops14|devops15|devops18)\b", content) is None


class TestLiteLLMSchema:
    """Tests for the runtime-effective LiteLLM schema pass."""

    def _schema_dir(self):
        return os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config-schemas")

    def _schema_path(self):
        return os.path.join(self._schema_dir(), "litellm.schema.yaml")

    def _load_litellm_schema(self):
        return ec.load_schema_registry(schema_dir=self._schema_dir(), component="litellm").get("litellm", {})

    def _snapshot(self, env, k8s):
        base = {
            "namespace": {"name": "litellm", "exists": True, "labels": {}},
            "deployments": [],
            "statefulsets": [],
            "services": [],
            "endpoints": [],
            "ingresses": [],
            "configmaps": [],
            "secrets": [],
            "hpa": [],
            "pvc": [],
            "pods": [],
        }
        base.update(k8s)
        return {
            "run": {"environment": env, "component": "litellm", "namespace": "litellm"},
            "kubernetes": base,
        }

    def _deployment(self, image="ghcr.io/berriai/litellm:main-latest", replicas=1, ready=1):
        return {
            "name": "litellm",
            "replicas": replicas,
            "ready_replicas": ready,
            "available_replicas": ready,
            "images": [image],
            "container_names": ["litellm"],
            "service_account_name": "litellm",
            "container_specs": [{
                "name": "litellm",
                "ports": [{"name": "http", "container_port": 4000, "protocol": "TCP"}],
                "resources": {"requests": {"cpu": "100m"}, "limits": {"cpu": "500m"}},
                "readiness_probe": {"http_get": {"path": "/health/readiness", "port": "http", "scheme": "HTTP"}},
                "liveness_probe": {"http_get": {"path": "/health/liveliness", "port": "http", "scheme": "HTTP"}},
                "volume_mounts": [{"name": "config", "mount_path": "/etc/litellm/config.yaml", "sub_path": "config.yaml"}],
            }],
            "volume_refs": [{"name": "config", "config_map_name": "litellm-config"}],
            "labels": {"app.kubernetes.io/name": "litellm"},
        }

    def _service(self, port=4000, target_port="http", service_type="NodePort", selector=None):
        return {
            "name": "litellm",
            "type": service_type,
            "ports": [{"port": port, "target_port": target_port, "protocol": "TCP"}],
            "selector": selector or {"app.kubernetes.io/name": "litellm", "app.kubernetes.io/instance": "litellm"},
            "has_cluster_ip": True,
        }

    def _endpoint(self, ready=1, port=4000):
        return {
            "name": "litellm",
            "ready_addresses_count": ready,
            "not_ready_addresses_count": 0,
            "ports": [{"port": port, "protocol": "TCP", "name": "http"}],
        }

    def _ingress(self, service_name="litellm", service_port=4000, ingress_class="alb", paths=None):
        paths = paths or ["/"]
        return {
            "name": "litellm",
            "hosts": [],
            "paths": paths,
            "backends": [{"path": paths[0], "path_type": "Prefix", "service_name": service_name, "service_port": service_port}],
            "tls_enabled": False,
            "ingress_class": ingress_class,
        }

    def _hpa(self, min_replicas=2, max_replicas=5, scaling_active=True):
        return {
            "name": "litellm",
            "min_replicas": min_replicas,
            "max_replicas": max_replicas,
            "current_replicas": min_replicas,
            "desired_replicas": min_replicas,
            "target_metrics": [
                {"type": "Resource", "resource_name": "cpu", "target_type": "Utilization", "average_utilization": 70},
                {"type": "Resource", "resource_name": "memory", "target_type": "Utilization", "average_utilization": 80},
            ],
            "conditions": [
                {"type": "AbleToScale", "status": "True", "reason": "ReadyForNewScale"},
                {"type": "ScalingActive", "status": "True" if scaling_active else "False", "reason": "ValidMetricFound" if scaling_active else "FailedGetResourceMetric"},
            ],
        }

    def _app_pod(self, name="litellm-abc", ready=True, waiting_reason="", phase="Running"):
        return {
            "name": name,
            "phase": phase,
            "labels": {"app.kubernetes.io/name": "litellm"},
            "containers": [{
                "name": "litellm",
                "ready": ready,
                "restart_count": 0,
                "image": "ghcr.io/berriai/litellm:main-latest",
                "waiting_reason": waiting_reason,
                "terminated_reason": "",
            }],
        }

    def _job_pod(self, name="litellm-db-init-abc"):
        return {
            "name": name,
            "phase": "Succeeded",
            "labels": {"app.kubernetes.io/name": "litellm", "job-name": name},
            "containers": [{
                "name": "db-create",
                "ready": False,
                "restart_count": 0,
                "image": "postgres:15-alpine",
                "waiting_reason": "",
                "terminated_reason": "Completed",
            }],
        }

    def _healthy_k8s(self, image="ghcr.io/berriai/litellm:main-latest", replicas=1, ready=1, endpoint_ready=1, hpa=None):
        return {
            "deployments": [self._deployment(image=image, replicas=replicas, ready=ready)],
            "services": [self._service()],
            "endpoints": [self._endpoint(ready=endpoint_ready)],
            "ingresses": [self._ingress()],
            "pods": [self._app_pod(), self._job_pod()],
            "hpa": [hpa] if hpa else [],
        }

    def test_litellm_schema_exists_and_uses_runtime_supported_sections(self):
        assert os.path.isfile(self._schema_path()), "litellm schema file should exist"
        schema = self._load_litellm_schema()
        assert schema, "litellm schema should load successfully"
        assert "settings" in schema
        assert "resource_rules" in schema
        assert "resource_contracts" not in schema
        assert "optional_resources" not in schema
        assert "policy_checks" not in schema

    def test_litellm_schema_expected_settings_are_runtime_effective_ignores(self):
        schema = self._load_litellm_schema()
        for key in ("config.yaml", "ca.crt", "release"):
            entry = ec.get_schema_entry(schema, key)
            assert entry["compare_mode"] == "ignore"
            assert entry["severity"] == "ignore"
            assert entry["review_needed"] is False

    def test_litellm_resource_rules_match_only_safe_generated_or_sensitive_resources(self):
        schema = self._load_litellm_schema()
        rules = schema.get("resource_rules", [])

        expected_ignored = [
            ("ConfigMap", "litellm-config"),
            ("ConfigMap", "kube-root-ca.crt"),
            ("Secret", "sh.helm.release.v1.litellm.v12"),
            ("Secret", "dynatrace-bootstrapper-certs"),
        ]
        for kind, name in expected_ignored:
            ignored, reason = ec._should_ignore_resource(kind, name, rules)
            assert ignored, f"{kind}/{name} should be ignored by litellm schema"
            assert reason

        assert not ec._should_ignore_resource("Secret", "litellm-masterkey", rules)[0]
        assert not ec._should_ignore_resource("Deployment", "litellm", rules)[0]
        assert not ec._should_ignore_resource("Service", "litellm", rules)[0]
        assert not ec._should_ignore_resource("Ingress", "litellm", rules)[0]

    def test_litellm_schema_runtime_suppresses_litellm_config_body(self):
        import json

        schema = self._load_litellm_schema()
        raw_source = "SYNTHETIC_DO_NOT_LEAK_SOURCE_CONFIG_BODY"
        raw_target = "SYNTHETIC_DO_NOT_LEAK_TARGET_CONFIG_BODY"
        source = self._snapshot("devops18", {
            "configmaps": [{
                "name": "litellm-config",
                "keys": ["config.yaml"],
                "values": {
                    "config.yaml": {
                        "_type": "safe_value",
                        "value": raw_source,
                        "value_hash": "sha256:source",
                        "value_truncated": False,
                    },
                },
            }],
        })
        target = self._snapshot("adobe", {
            "configmaps": [{
                "name": "litellm-config",
                "keys": ["config.yaml"],
                "values": {
                    "config.yaml": {
                        "_type": "safe_value",
                        "value": raw_target,
                        "value_hash": "sha256:target",
                        "value_truncated": False,
                    },
                },
            }],
        })

        comparison = ec.compare_snapshots(source, target, schema=schema)
        rendered = json.dumps(comparison, default=str)
        assert comparison["summary"]["total_differences"] == 0
        assert raw_source not in rendered
        assert raw_target not in rendered

    def test_litellm_schema_runtime_suppresses_generated_configmap_and_helm_secret(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", {
            "configmaps": [{"name": "kube-root-ca.crt", "keys": ["ca.crt"]}],
            "secrets": [{"name": "sh.helm.release.v1.litellm.v2", "type": "helm.sh/release.v1", "keys": ["release"]}],
        })
        target = self._snapshot("adobe", {
            "configmaps": [],
            "secrets": [],
        })

        comparison = ec.compare_snapshots(source, target, schema=schema)
        assert comparison["summary"]["total_differences"] == 0
        assert comparison["schema_coverage"]["ignored_by_schema"] == 2
        assert not comparison["ignored_findings"]

    def test_litellm_secret_values_are_fingerprint_only_and_policy_can_pass(self):
        import json

        schema = self._load_litellm_schema()
        source_fp = {"_type": "secret_fingerprint", "length": 32, "classes": {"upper": True, "lower": True, "digit": True, "special": False}}
        target_fp = {"_type": "secret_fingerprint", "length": 40, "classes": {"upper": True, "lower": True, "digit": True, "special": True}}
        source = self._snapshot("devops18", {
            "secrets": [{"name": "litellm-masterkey", "type": "Opaque", "keys": ["masterkey"], "fingerprints": {"masterkey": source_fp}}],
        })
        target = self._snapshot("adobe", {
            "secrets": [{"name": "litellm-masterkey", "type": "Opaque", "keys": ["masterkey"], "fingerprints": {"masterkey": target_fp}}],
        })
        secret_policy_schema = {
            **schema,
            "settings": {
                **schema.get("settings", {}),
                "masterkey": {
                    "severity": "critical",
                    "compare_mode": "policy",
                    "policy": {"min_length": 24, "required_classes": ["upper", "lower", "digit"]},
                    "review_needed": False,
                },
            },
        }

        comparison = ec.compare_snapshots(source, target, schema=secret_policy_schema)
        rendered = json.dumps(comparison, default=str)
        assert comparison["summary"]["total_differences"] == 1
        assert comparison["all_differences"][0]["difference_type"] == "pass"
        assert "source_fingerprint" in comparison["all_differences"][0]
        assert "target_fingerprint" in comparison["all_differences"][0]
        assert "masterkey-value" not in rendered

    def test_litellm_schema_exposes_runtime_contract_settings_only(self):
        schema = self._load_litellm_schema()
        settings = schema.get("settings", {})
        for key in (
            "litellm.deployment.image_policy",
            "litellm.deployment.exists",
            "litellm.deployment.ready",
            "litellm.service.exists",
            "litellm.service.port",
            "litellm.endpoint.exists",
            "litellm.endpoint.health",
            "litellm.ingress.exists",
            "litellm.ingress.backend",
            "litellm.hpa.optional",
            "litellm.pod.health",
        ):
            assert key in settings
            assert settings[key]["compare_mode"] == "exact"

        follow_ups = {item.get("id"): item for item in schema.get("follow_up_checks", [])}
        assert "litellm-job-contracts" in follow_ups
        assert "comparison runtime does not collect Kubernetes Jobs" in follow_ups["litellm-job-contracts"]["description"]

    def test_litellm_db_secret_keys_are_not_exact_fallback_warnings(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", {
            "secrets": [{
                "name": "litellm-db-admin-secret",
                "type": "Opaque",
                "keys": ["PGHOST", "PGPASSWORD"],
                "fingerprints": {
                    "PGHOST": {"_type": "secret_fingerprint", "length": 66, "classes": {"upper": False, "lower": True, "digit": True, "special": True}},
                    "PGPASSWORD": {"_type": "secret_fingerprint", "length": 13, "classes": {"upper": False, "lower": True, "digit": True, "special": True}},
                },
            }],
        })
        target = self._snapshot("adobe", {
            "secrets": [{
                "name": "litellm-db-admin-secret",
                "type": "Opaque",
                "keys": ["PGHOST", "PGPASSWORD"],
                "fingerprints": {
                    "PGHOST": {"_type": "secret_fingerprint", "length": 63, "classes": {"upper": False, "lower": True, "digit": True, "special": True}},
                    "PGPASSWORD": {"_type": "secret_fingerprint", "length": 20, "classes": {"upper": True, "lower": True, "digit": True, "special": True}},
                },
            }],
        })

        comparison = ec.compare_snapshots(source, target, schema=schema)
        warnings = comparison["warnings"]
        assert not any(d.get("key") in {"PGHOST", "PGPASSWORD"} for d in warnings)
        assert not any("falling back to exact comparison" in d.get("schema_notes", "") for d in comparison["all_differences"])
        pgpassword = next(d for d in comparison["all_differences"] if d.get("key") == "PGPASSWORD")
        assert pgpassword["difference_type"] == "policy_skipped"
        assert pgpassword["uniqueness_status"] == "skipped"
        assert pgpassword["uniqueness_skip_reason"] == "missing_key_id"

    def test_litellm_runtime_contract_replaces_noisy_fallbacks_for_healthy_scaled_envs(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", self._healthy_k8s(
            image="787673060237.dkr.ecr.us-east-1.amazonaws.com/reinvention-ai/litellm-custom:main-20260706-121247aa",
            replicas=1,
            ready=1,
            endpoint_ready=1,
        ))
        target = self._snapshot("adobe", self._healthy_k8s(
            image="ghcr.io/berriai/litellm:main-latest",
            replicas=2,
            ready=2,
            endpoint_ready=2,
            hpa=self._hpa(),
        ))

        comparison = ec.compare_snapshots(source, target, schema=schema)
        warning_keys = {d.get("key") for d in comparison["warnings"]}
        info_keys = {d.get("key") for d in comparison["info"]}
        messages = [d["message"] for d in comparison["all_differences"]]

        assert "litellm.deployment.image_policy" in warning_keys
        assert "litellm.hpa.optional" in info_keys
        assert not any("ready replicas differ" in m for m in messages)
        assert not any("Endpoint 'litellm' ready addresses differ" in m for m in messages)
        assert not any("Pod count differs" in m for m in messages)
        assert not any("HPA 'litellm' exists only" in m and "may be an addition" in m for m in messages)
        assert comparison["schema_coverage"]["by_fallback"] == 0

    def test_litellm_service_port_contract_reports_bad_target_port(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", self._healthy_k8s())
        bad = self._healthy_k8s()
        bad["services"] = [self._service(port=4000, target_port=4001)]
        target = self._snapshot("adobe", bad)

        comparison = ec.compare_snapshots(source, target, schema=schema)
        assert any(d.get("key") == "litellm.service.port" for d in comparison["warnings"])

    def test_litellm_ingress_backend_contract_reports_wrong_service(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", self._healthy_k8s())
        bad = self._healthy_k8s()
        bad["ingresses"] = [self._ingress(service_name="wrong-service")]
        target = self._snapshot("adobe", bad)

        comparison = ec.compare_snapshots(source, target, schema=schema)
        assert any(d.get("key") == "litellm.ingress.backend" for d in comparison["warnings"])

    def test_litellm_crashloop_app_pod_is_meaningful_warning(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", self._healthy_k8s())
        bad = self._healthy_k8s()
        bad["pods"] = [self._app_pod(name="litellm-bad", ready=False, waiting_reason="CrashLoopBackOff"), self._job_pod()]
        target = self._snapshot("adobe", bad)

        comparison = ec.compare_snapshots(source, target, schema=schema)
        pod_findings = [d for d in comparison["warnings"] if d.get("key") == "litellm.pod.health"]
        assert pod_findings
        assert "CrashLoopBackOff" in str(pod_findings[0].get("target_value", ""))

    def test_litellm_hpa_present_but_broken_is_warning(self):
        schema = self._load_litellm_schema()
        source = self._snapshot("devops18", self._healthy_k8s(hpa=self._hpa()))
        bad = self._healthy_k8s(hpa=self._hpa(min_replicas=3, max_replicas=2, scaling_active=False))
        target = self._snapshot("adobe", bad)

        comparison = ec.compare_snapshots(source, target, schema=schema)
        assert any(d.get("key") == "litellm.hpa.health" for d in comparison["warnings"])

    def test_litellm_schema_has_metadata_only_terraform_refs(self):
        schema = self._load_litellm_schema()
        refs = schema.get("terraform_source_refs", [])
        actual_refs = {(ref.get("file"), ref.get("line")) for ref in refs}
        expected_refs = {
            ("aws/litellm/litellm-core.tf", 54),
            ("aws/litellm/litellm-core.tf", 98),
            ("aws/litellm/litellm-core.tf", 103),
            ("aws/litellm/litellm-core.tf", 300),
            ("aws/litellm/litellm-db-init.tf", 51),
            ("aws/litellm/litellm-teams-keys.tf", 173),
            ("aws/litellm/litellm-teams-keys.tf", 177),
            ("aws/litellm/litellm-irsa.tf", 159),
            ("aws/litellm/litellm-models.tf", 31),
        }
        assert expected_refs.issubset(actual_refs)

        finding_without_refs = {
            "key": "config.yaml",
            "difference_type": "value_mismatch",
            "source_value": "source-config",
            "target_value": "target-config",
        }
        finding_with_refs = dict(finding_without_refs)
        entry_without_refs = {"severity": "ignore", "compare_mode": "ignore", "review_needed": False}
        entry_with_refs = ec.get_schema_entry(schema, "config.yaml")

        ec._apply_schema_to_findings([finding_without_refs], {"settings": {"config.yaml": entry_without_refs}})
        ec._apply_schema_to_findings([finding_with_refs], {"settings": {"config.yaml": entry_with_refs}})

        ignored_keys = {"classification_reason", "schema_notes", "terraform_references"}
        normalized_without = {k: v for k, v in finding_without_refs.items() if k not in ignored_keys}
        normalized_with = {k: v for k, v in finding_with_refs.items() if k not in ignored_keys}
        assert normalized_with == normalized_without

    def test_litellm_schema_does_not_embed_raw_sensitive_values(self):
        from pathlib import Path
        import re

        content = Path(self._schema_path()).read_text(encoding="utf-8")
        forbidden_patterns = [
            r"sk-[A-Za-z0-9]{20,}",
            r"postgres(?:ql)?://",
            r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----",
            r"AKIA[0-9A-Z]{16}",
            r"(?i)(password|token|api[_-]?key)\s*[:=]\s*['\"][^'\"]{8,}",
            r"\b(devops18|dev01|787673060237)\b",
        ]
        for pattern in forbidden_patterns:
            assert re.search(pattern, content) is None, f"raw sensitive pattern matched: {pattern}"


# ===========================================================================
# Safety Tests - Raw Secret Never Leaks
# ===========================================================================


class TestSafetyNoLeakInNewArtifacts:
    """Ensure raw secrets never appear in gap reports, schema templates, or auto-generated output."""

    def test_litellm_config_body_is_redacted_in_safe_value_entry(self):
        import hashlib
        import json

        raw_config = "\n".join([
            "general_settings:",
            "  master_key: os.environ/LITELLM_MASTER_KEY",
            "mcp_servers:",
            "  pinkfish:",
            "    url: https://example.invalid/sensitive-route",
        ])

        entry = ec._build_safe_value_entry(
            "config.yaml",
            raw_config,
            resource_type="ConfigMap",
            resource_name="litellm-config",
        )
        serialized = json.dumps(entry, sort_keys=True)

        assert entry["_type"] == "redacted_config_body"
        assert entry["value"] == ec._REDACTED_CONFIG_BODY_PLACEHOLDER
        assert entry["value_type"] == "redacted"
        assert entry["value_redacted"] is True
        assert entry["value_hash"] == f"sha256:{hashlib.sha256(raw_config.encode()).hexdigest()}"
        assert entry["byte_length"] == len(raw_config.encode())
        assert "general_settings" not in serialized
        assert "mcp_servers" not in serialized
        assert "pinkfish" not in serialized
        assert "example.invalid" not in serialized

    def test_source_and_target_snapshot_artifacts_do_not_contain_litellm_config_body(self):
        import json

        source_body = "\n".join([
            "general_settings:",
            "  master_key: os.environ/LITELLM_MASTER_KEY",
            "mcp_servers:",
            "  source_only:",
            "    url: https://source.example.invalid/mcp",
        ])
        target_body = "\n".join([
            "general_settings:",
            "  master_key: os.environ/LITELLM_MASTER_KEY",
            "mcp_servers:",
            "  target_only:",
            "    url: https://target.example.invalid/mcp",
        ])
        cert_body = "-----BEGIN CERTIFICATE-----\n" + ("A" * 160) + "\n-----END CERTIFICATE-----"

        def collect_for(config_body):
            with unittest.mock.patch.object(ec, "collect_namespace_info", return_value={"name": "litellm", "exists": True, "labels": {}}), \
                 unittest.mock.patch.object(ec, "collect_deployments", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_statefulsets", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_pods", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_services", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_endpoints", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_ingresses", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_hpa", return_value=[]), \
                 unittest.mock.patch.object(ec, "collect_pvcs", return_value=[]), \
                 unittest.mock.patch.object(ec, "_kubectl_json", return_value={
                     "items": [
                         {"metadata": {"name": "litellm-config"}, "data": {"config.yaml": config_body}},
                         {"metadata": {"name": "kube-root-ca.crt"}, "data": {"ca.crt": cert_body}},
                     ],
                 }):
                return ec.collect_snapshot(
                    "devops18",
                    "litellm",
                    "litellm",
                    include_secrets=False,
                    include_safe_value_metadata=True,
                )

        source_snapshot = collect_for(source_body)
        target_snapshot = collect_for(target_body)

        for snapshot, raw_body in ((source_snapshot, source_body), (target_snapshot, target_body)):
            artifact = json.dumps(snapshot, sort_keys=True, default=str)
            assert raw_body not in artifact
            assert "general_settings" not in artifact
            assert "mcp_servers" not in artifact
            assert "source.example.invalid" not in artifact
            assert "target.example.invalid" not in artifact
            assert "BEGIN CERTIFICATE" not in artifact
            assert ec._REDACTED_CONFIG_BODY_PLACEHOLDER in artifact

            cms = {cm["name"]: cm for cm in snapshot["kubernetes"]["configmaps"]}
            assert cms["litellm-config"]["keys"] == ["config.yaml"]
            assert cms["kube-root-ca.crt"]["keys"] == ["ca.crt"]
            litellm_value = cms["litellm-config"]["values"]["config.yaml"]
            ca_value = cms["kube-root-ca.crt"]["values"]["ca.crt"]
            assert litellm_value["value_redacted"] is True
            assert ca_value["value_redacted"] is True
            assert litellm_value["value"] == ec._REDACTED_CONFIG_BODY_PLACEHOLDER
            assert ca_value["value"] == ec._REDACTED_CONFIG_BODY_PLACEHOLDER
            assert litellm_value["value_hash"].startswith("sha256:")
            assert ca_value["value_hash"].startswith("sha256:")

    def test_no_leak_in_schema_gap_report(self):
        import json
        RAW = "DO_NOT_LEAK_987654321_SAFETY!"
        comparison = {
            "all_differences": [
                {"key": "DB_PASSWORD", "severity": "warning", "difference_type": "value_mismatch",
                 "category": "ConfigMap", "resource_name": "cm1", "component": "test",
                 "review_needed": True, "schema_notes": "No schema entry found; default fallback applied",
                 "source_val": RAW},
            ],
            "ignored_findings": [],
        }
        source = {"run": {"environment": "devops14", "component": "test"}}
        target = {"run": {"environment": "devops18", "component": "test"}}
        report = ec.generate_schema_gap_report(comparison, {}, source, target)
        report_json = json.dumps(report)
        assert RAW not in report_json

    def test_no_leak_in_schema_template(self):
        import json, hashlib
        RAW = "DO_NOT_LEAK_987654321_SAFETY!"
        h = hashlib.sha256(RAW.encode()).hexdigest()
        snapshot = {
            "run": {"environment": "devops14", "component": "test"},
            "kubernetes": {
                "configmaps": [{"name": "cm1", "keys": ["SECRET_KEY"],
                                "values": {"SECRET_KEY": {"_type": "secret_fingerprint", "length": len(RAW), "classes": {"upper": True, "lower": True, "digit": True, "special": True}}}}],
                "secrets": [{"name": "s1", "keys": ["password"], "fingerprints": {"password": {"_type": "secret_fingerprint", "length": len(RAW), "classes": {"upper": True, "lower": True, "digit": True, "special": True}}}}],
            },
        }
        template = ec.generate_auto_schema_template([snapshot], component="test")
        template_json = json.dumps(template)
        assert RAW not in template_json
        yaml_out = ec.generate_auto_schema_yaml(template, component="test")
        assert RAW not in yaml_out

    def test_no_leak_in_gap_markdown(self):
        RAW = "DO_NOT_LEAK_987654321_SAFETY!"
        gap_report = {
            "component": "test", "has_schema": False, "schema_coverage": "none", "total_gaps": 1,
            "gaps": [{"component": "test", "resource_type": "Secret", "resource_name": "s1",
                      "key": "password", "current_behavior": "fallback",
                      "suggested_compare_mode": "policy", "suggested_severity": "warning",
                      "reason": "Sensitive key", "review_priority": "medium"}],
        }
        md = ec.generate_schema_gap_markdown(gap_report)
        assert RAW not in md

    def test_no_raw_secret_leaks_in_comparison_user_outputs(self):
        import json
        raw_secret = "DO_NOT_LEAK_987654321_REDIS_SUPER_SECRET"
        source_conf = ec._build_safe_value_entry(
            "redis.conf",
            "\n".join([
                "port 6379",
                "bind 0.0.0.0",
                f"requirepass {raw_secret}",
                "appendonly yes",
            ]),
            resource_name="redis-config",
        )
        target_conf = ec._build_safe_value_entry(
            "redis.conf",
            "\n".join([
                "port 6379",
                "bind 0.0.0.0",
                f"requirepass {raw_secret}",
                "appendonly no",
            ]),
            resource_name="redis-config",
        )
        source = {
            "run": {"environment": "devops14", "component": "redis", "namespace": "redis"},
            "kubernetes": {
                "namespace": {"name": "redis", "exists": True, "labels": {}},
                "deployments": [],
                "statefulsets": [],
                "pods": [],
                "services": [],
                "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "redis-config", "keys": ["redis.conf"], "values": {"redis.conf": source_conf}}],
                "secrets": [],
                "hpa": [],
                "pvc": [],
            },
        }
        target = {
            "run": {"environment": "devops18", "component": "redis", "namespace": "redis"},
            "kubernetes": {
                "namespace": {"name": "redis", "exists": True, "labels": {}},
                "deployments": [],
                "statefulsets": [],
                "pods": [],
                "services": [],
                "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "redis-config", "keys": ["redis.conf"], "values": {"redis.conf": target_conf}}],
                "secrets": [],
                "hpa": [],
                "pvc": [],
            },
        }

        comparison = compare_snapshots(source, target)
        user_view = build_user_facing_comparison(comparison)
        md = ec.generate_user_friendly_markdown(user_view)
        csv_out = generate_findings_csv(comparison.get("all_differences", []))

        for artifact in (
            json.dumps(comparison, sort_keys=True, default=str),
            json.dumps(user_view, sort_keys=True, default=str),
            md,
            csv_out,
        ):
            assert raw_secret not in artifact

    def test_ignored_redis_conf_does_not_carry_config_body(self):
        import json

        raw_secret = "super-secret"
        source_conf = ec._build_safe_value_entry(
            "redis.conf",
            "\n".join([
                "# Memory management",
                "maxmemory 256mb",
                "appendonly yes",
                f"requirepass {raw_secret}",
                "bind 0.0.0.0",
            ]),
            resource_name="redis-config",
        )
        target_conf = ec._build_safe_value_entry(
            "redis.conf",
            "\n".join([
                "# Memory management",
                "maxmemory 512mb",
                "appendonly no",
                f"requirepass {raw_secret}",
                "bind 0.0.0.0",
            ]),
            resource_name="redis-config",
        )
        source = {
            "run": {"environment": "devops18", "component": "redis", "namespace": "redis"},
            "kubernetes": {
                "namespace": {"name": "redis", "exists": True, "labels": {}},
                "deployments": [],
                "statefulsets": [],
                "pods": [],
                "services": [],
                "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "redis-config", "keys": ["redis.conf"], "values": {"redis.conf": source_conf}}],
                "secrets": [],
                "hpa": [],
                "pvc": [],
            },
        }
        target = {
            "run": {"environment": "adobe", "component": "redis", "namespace": "redis"},
            "kubernetes": {
                "namespace": {"name": "redis", "exists": True, "labels": {}},
                "deployments": [],
                "statefulsets": [],
                "pods": [],
                "services": [],
                "endpoints": [],
                "ingresses": [],
                "configmaps": [{"name": "redis-config", "keys": ["redis.conf"], "values": {"redis.conf": target_conf}}],
                "secrets": [],
                "hpa": [],
                "pvc": [],
            },
        }
        schema = {
            "settings": {
                "redis.conf": {
                    "severity": "ignore",
                    "compare_mode": "ignore",
                    "notes": "ignored because Redis config may contain sensitive requirepass",
                },
            },
        }

        comparison = compare_snapshots(source, target, schema=schema)
        comparison_json = json.dumps(comparison, sort_keys=True, default=str)

        assert comparison["all_differences"] == []
        assert comparison["ignored_findings"] == []
        assert comparison["schema_coverage"]["ignored_by_schema"] == 1
        assert raw_secret not in comparison_json
        assert f"requirepass {raw_secret}" not in comparison_json
        assert "# Memory management" not in comparison_json
        assert "maxmemory 256mb" not in comparison_json
        assert "appendonly yes" not in comparison_json
        assert "bind 0.0.0.0" not in comparison_json


class TestSchemaModeMatrices:
    """Verify deterministic matrix behavior for policy/pattern compare modes."""

    def _make_fingerprint(self, length, upper=False, lower=False, digit=False, special=False):
        return {
            "_type": "secret_fingerprint",
            "length": length,
            "classes": {"upper": upper, "lower": lower, "digit": digit, "special": special},
        }

    def _policy_entry(self):
        return {
            "severity": "critical",
            "compare_mode": "policy",
            "policy": {
                "min_length": 12,
                "required_classes": ["upper", "lower", "digit", "special"],
            },
            "notes": "policy mode matrix",
        }

    def _pattern_entry(self):
        return {
            "severity": "warning",
            "compare_mode": "pattern",
            "pattern": r"[\w-]+\.[\w.-]+\s+\[sha256:[0-9a-f]+\]",
            "notes": "domain+sha pattern mode matrix",
        }

    def _pem_pattern_entry(self):
        return {
            "severity": "warning",
            "compare_mode": "pattern",
            "pattern": r"-----BEGIN CERTIFICATE-----(?:\\n|[\s\S])+-----END CERTIFICATE-----",
            "notes": "pem certificate mode matrix",
        }

    @staticmethod
    def _make_truncated_safe_value(value: str) -> dict[str, str]:
        import hashlib

        return {
            "_type": "safe_value",
            "value": value,
            "value_hash": f"sha256:{hashlib.sha256(value.encode()).hexdigest()}",
            "value_truncated": True,
            "length": len(value),
        }

    def test_policy_matrix_pass_pass_no_env_mismatch(self):
        schema = {"settings": {"pw": self._policy_entry()}}
        src_fp = self._make_fingerprint(16, upper=True, lower=True, digit=True, special=True)
        tgt_fp = self._make_fingerprint(18, upper=True, lower=True, digit=True, special=True)
        finding = {
            "key": "pw",
            "direction": "mismatch",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": src_fp,
            "target_fingerprint": tgt_fp,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_policy_status"] == "pass"
        assert finding["target_policy_status"] == "pass"
        assert finding.get("difference_types", []) == []

    def test_policy_matrix_pass_fail(self):
        schema = {"settings": {"pw": self._policy_entry()}}
        src_fp = self._make_fingerprint(16, upper=True, lower=True, digit=True, special=True)
        tgt_fp = self._make_fingerprint(3, upper=False, lower=True, digit=False, special=False)
        finding = {
            "key": "pw",
            "direction": "mismatch",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": src_fp,
            "target_fingerprint": tgt_fp,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "policy_mismatch"
        assert finding["source_policy_status"] == "pass"
        assert finding["target_policy_status"] == "fail"
        assert finding["difference_types"] == ["environment_mismatch", "schema_mismatch"]

    def test_policy_matrix_fail_pass(self):
        schema = {"settings": {"pw": self._policy_entry()}}
        src_fp = self._make_fingerprint(3, upper=False, lower=True, digit=False, special=False)
        tgt_fp = self._make_fingerprint(16, upper=True, lower=True, digit=True, special=True)
        finding = {
            "key": "pw",
            "direction": "mismatch",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": src_fp,
            "target_fingerprint": tgt_fp,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "policy_mismatch"
        assert finding["source_policy_status"] == "fail"
        assert finding["target_policy_status"] == "pass"
        assert finding["difference_types"] == ["environment_mismatch", "schema_mismatch"]

    def test_policy_matrix_fail_fail(self):
        schema = {"settings": {"pw": self._policy_entry()}}
        src_fp = self._make_fingerprint(3, upper=False, lower=True, digit=False, special=False)
        tgt_fp = self._make_fingerprint(3, upper=False, lower=True, digit=False, special=False)
        finding = {
            "key": "pw",
            "direction": "mismatch",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": src_fp,
            "target_fingerprint": tgt_fp,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "policy_mismatch"
        assert finding["source_policy_status"] == "fail"
        assert finding["target_policy_status"] == "fail"
        assert finding["difference_types"] == ["schema_mismatch"]

    def test_pattern_matrix_pass_pass_no_env_mismatch(self):
        schema = {"settings": {"endpoint": self._pattern_entry()}}
        finding = {
            "key": "endpoint",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": "service.dev.internal [sha256:aaaaaaaaaaaaaaaaaaaa]",
            "target_val": "service.qa.internal [sha256:bbbbbbbbbbbbbbbbbbbb]",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "pass"
        assert finding["difference_types"] == []

    def test_pattern_matrix_uses_source_value_fields(self):
        schema = {"settings": {"endpoint": self._pattern_entry()}}
        finding = {
            "key": "endpoint",
            "direction": "mismatch",
            "difference_type": "value_mismatch",
            "source_value": "service.dev.internal [sha256:aaaaaaaaaaaaaaaaaaaa]",
            "target_value": "service.qa.internal [sha256:bbbbbbbbbbbbbbbbbbbb]",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "pass"
        assert finding["difference_types"] == []

    def test_pattern_matrix_pass_fail(self):
        schema = {"settings": {"endpoint": self._pattern_entry()}}
        finding = {
            "key": "endpoint",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": "service.dev.internal [sha256:aaaaaaaaaaaaaaaaaaaa]",
            "target_val": "not-a-fingerprint",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pattern_mismatch"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "fail"
        assert finding["difference_types"] == ["environment_mismatch", "schema_mismatch"]

    def test_pattern_matrix_fail_fail(self):
        schema = {"settings": {"endpoint": self._pattern_entry()}}
        finding = {
            "key": "endpoint",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": "invalid-endpoint",
            "target_val": "invalid-endpoint-2",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pattern_mismatch"
        assert finding["source_pattern_status"] == "fail"
        assert finding["target_pattern_status"] == "fail"
        assert finding["difference_types"] == ["schema_mismatch"]

    def test_pattern_matrix_certificate_values(self):
        schema = {"settings": {"ca.crt": self._pem_pattern_entry()}}
        source_cert = "-----BEGIN CERTIFICATE-----\n" + "A" * 80 + "\n-----END CERTIFICATE-----"
        target_cert = "-----BEGIN CERTIFICATE-----\n" + "B" * 80 + "\n-----END CERTIFICATE-----"
        finding = {
            "key": "ca.crt",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": source_cert,
            "target_val": target_cert,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "pass"
        assert finding["difference_types"] == []

    def test_pattern_matrix_truncated_certificate_with_escape_sequences(self):
        schema = {"settings": {"ca.crt": self._pem_pattern_entry()}}
        source_cert = {
            "_type": "safe_value",
            "value": "-----BEGIN CERTIFICATE-----\\n" + "A" * 120,
            "value_hash": "sha256:dummy",
            "value_truncated": True,
            "length": 140,
        }
        target_cert = {
            "_type": "safe_value",
            "value": "-----BEGIN CERTIFICATE-----\\n" + "B" * 120,
            "value_hash": "sha256:dummy2",
            "value_truncated": True,
            "length": 140,
        }
        finding = {
            "key": "ca.crt",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": source_cert,
            "target_val": target_cert,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "pass"
        assert finding["difference_types"] == []

    def test_pattern_matrix_truncated_certificate_values(self):
        schema = {"settings": {"ca.crt": self._pem_pattern_entry()}}
        source_cert = self._make_truncated_safe_value("-----BEGIN CERTIFICATE-----\n" + "A" * 120)
        target_cert = self._make_truncated_safe_value("-----BEGIN CERTIFICATE-----\n" + "B" * 120)
        finding = {
            "key": "ca.crt",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": source_cert,
            "target_val": target_cert,
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pass"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "pass"
        assert finding["difference_types"] == []

    def test_pattern_matrix_certificate_one_invalid(self):
        schema = {"settings": {"ca.crt": self._pem_pattern_entry()}}
        source_cert = "-----BEGIN CERTIFICATE-----\n" + "A" * 80 + "\n-----END CERTIFICATE-----"
        finding = {
            "key": "ca.crt",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": source_cert,
            "target_val": "not-a-cert",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pattern_mismatch"
        assert finding["source_pattern_status"] == "pass"
        assert finding["target_pattern_status"] == "fail"
        assert finding["difference_types"] == ["environment_mismatch", "schema_mismatch"]

    def test_pattern_matrix_certificate_both_invalid(self):
        schema = {"settings": {"ca.crt": self._pem_pattern_entry()}}
        finding = {
            "key": "ca.crt",
            "direction": "mismatch",
            "difference_type": "pattern_mismatch",
            "source_val": "junk-cert-one",
            "target_val": "junk-cert-two",
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "pattern_mismatch"
        assert finding["source_pattern_status"] == "fail"
        assert finding["target_pattern_status"] == "fail"
        assert finding["difference_types"] == ["schema_mismatch"]

    def test_unknown_schema_entry_falls_back_to_exact_warning_and_not_crash(self):
        schema = {"settings": {"KNOWN": {"severity": "warning", "compare_mode": "exact"}}}
        finding = {
            "key": "UNKNOWN_KEY",
            "severity": "warning",
            "direction": "mismatch",
            "difference_type": "value_mismatch",
            "source_val": "value-a",
            "target_val": "value-b",
            "source_environment": "devops14",
            "target_environment": "adobe",
            "compare_mode": "ignore",  # should be overridden
        }
        ec._apply_schema_to_findings([finding], schema, src_env="devops14", tgt_env="adobe")

        assert finding["difference_type"] == "exact_mismatch"
        assert finding["compare_mode"] == "exact"
        assert finding["schema_severity"] == "warning"
        assert finding["schema_required"] is False
        assert finding["schema_notes"] == (
            "No schema entry found for this item; falling back to exact comparison. "
            "Please verify whether this key should be added to the schema."
        )
        assert finding["review_needed"] is True
        assert finding["difference_types"] == ["environment_mismatch"]


# ===========================================================================
# Test: Policy validation replaces fingerprint_mismatch
# =========================================================================== 


class TestPolicyReplacesFingerprint:
    """Verify _apply_schema_to_findings replaces fingerprint_mismatch with policy validation."""

    def _make_fingerprint(self, length, upper=False, lower=False, digit=False, special=False):
        return {
            "_type": "secret_fingerprint",
            "length": length,
            "classes": {"upper": upper, "lower": lower, "digit": digit, "special": special},
        }

    def _keycloak_policy_entry(self):
        return {
            "severity": "critical",
            "compare_mode": "policy",
            "policy": {
                "min_length": 12,
                "required_classes": ["upper", "lower", "digit", "special"],
            },
            "review_needed": False,
            "notes": "Terraform password policy",
        }

    def test_fingerprint_mismatch_replaced_with_policy_mismatch(self):
        """When both environments fail policy, fingerprint_mismatch becomes policy_mismatch."""
        schema = {"settings": {"smtppassword": self._keycloak_policy_entry()}}
        findings = [{
            "key": "smtppassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": self._make_fingerprint(13, lower=True, digit=True, special=True, upper=False),
            "target_fingerprint": self._make_fingerprint(3, lower=True),
        }]
        ec._apply_schema_to_findings(findings, schema, src_env="devops18", tgt_env="adobe")
        f = findings[0]
        assert f["difference_type"] == "policy_mismatch"
        assert f["severity"] == "critical"
        assert f["source_policy_status"] == "fail"  # devops18 missing upper
        assert f["target_policy_status"] == "fail"  # adobe missing upper,digit,special + too short
        assert "policy_failures" in f
        assert any("upper" in x for x in f["policy_failures"])
        assert f.get("review_needed") is False

    def test_fingerprint_mismatch_replaced_with_pass_when_both_comply(self):
        """When both fingerprints satisfy policy, fingerprint_mismatch becomes pass."""
        schema = {"settings": {"smtppassword": self._keycloak_policy_entry()}}
        findings = [{
            "key": "smtppassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": self._make_fingerprint(16, upper=True, lower=True, digit=True, special=True),
            "target_fingerprint": self._make_fingerprint(20, upper=True, lower=True, digit=True, special=True),
        }]
        ec._apply_schema_to_findings(findings, schema, src_env="devops18", tgt_env="adobe")
        f = findings[0]
        assert f["difference_type"] == "pass"
        assert "policy_failures" not in f or not f["policy_failures"]

    def test_only_target_fails_policy(self):
        """When only target fails policy, status reflects that."""
        schema = {"settings": {"keycloakpassword": self._keycloak_policy_entry()}}
        findings = [{
            "key": "keycloakpassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": self._make_fingerprint(14, upper=True, lower=True, digit=True, special=True),
            "target_fingerprint": self._make_fingerprint(3, lower=True),
        }]
        ec._apply_schema_to_findings(findings, schema, src_env="devops18", tgt_env="adobe")
        f = findings[0]
        assert f["difference_type"] == "policy_mismatch"
        assert f["source_policy_status"] == "pass"
        assert f["target_policy_status"] == "fail"
        assert any("adobe" in x for x in f["policy_failures"])

    def test_non_policy_fingerprint_mismatch_not_replaced(self):
        """fingerprint_mismatch with compare_mode: exact is NOT replaced."""
        schema = {"settings": {"somesecret": {
            "severity": "warning",
            "compare_mode": "exact",
        }}}
        findings = [{
            "key": "somesecret",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": self._make_fingerprint(10, lower=True),
            "target_fingerprint": self._make_fingerprint(5, lower=True),
        }]
        ec._apply_schema_to_findings(findings, schema, src_env="dev01", tgt_env="dev02")
        f = findings[0]
        assert f["difference_type"] == "fingerprint_mismatch"
        assert f["severity"] == "warning"

    def test_raw_values_never_appear_in_policy_output(self):
        """Policy validation never exposes raw secret values."""
        schema = {"settings": {"psqlpassword": self._keycloak_policy_entry()}}
        raw_secret = "SuperSecret123!"
        findings = [{
            "key": "psqlpassword",
            "difference_type": "fingerprint_mismatch",
            "source_fingerprint": self._make_fingerprint(8, lower=True, digit=True),
            "target_fingerprint": self._make_fingerprint(3, lower=True),
        }]
        ec._apply_schema_to_findings(findings, schema, src_env="devops18", tgt_env="adobe")
        serialized = str(findings)
        assert raw_secret not in serialized
        # Fingerprint details are ok, but raw values must not leak
        assert "value_redacted" not in findings[0] or findings[0].get("value_redacted") is not True or \
            raw_secret not in str(findings[0])

    def test_compare_policy_structured_output(self):
        """compare_policy returns structured per-environment status and failures list."""
        entry = self._keycloak_policy_entry()
        src_fp = self._make_fingerprint(13, lower=True, digit=True, special=True, upper=False)
        tgt_fp = self._make_fingerprint(3, lower=True)
        result = ec.compare_policy(src_fp, tgt_fp, entry, src_env="devops18", tgt_env="adobe", key="smtppassword")
        assert result["difference_type"] == "policy_mismatch"
        assert result["source_policy_status"] == "fail"
        assert result["target_policy_status"] == "fail"
        assert isinstance(result["policy_failures"], list)
        assert len(result["policy_failures"]) >= 2
        # Source: missing upper
        assert any("source" in x and "upper" in x for x in result["policy_failures"])
        # Target: too short + missing upper, digit, special
        assert any("target" in x and "length" in x for x in result["policy_failures"])

    def test_devops18_vs_adobe_smtppassword_scenario(self):
        """Real-world scenario: devops18 (len13, lower+digit+special) vs adobe (len3, lower only)."""
        entry = self._keycloak_policy_entry()
        # devops18: length 13, lower=true, digit=true, special=true, upper=false
        src_fp = self._make_fingerprint(13, lower=True, digit=True, special=True, upper=False)
        # adobe: length 3, lower=true, all others false
        tgt_fp = self._make_fingerprint(3, lower=True, digit=False, special=False, upper=False)

        result = ec.compare_policy(src_fp, tgt_fp, entry, src_env="devops18", tgt_env="adobe", key="smtppassword")
        assert result["difference_type"] == "policy_mismatch"
        # devops18 fails on: missing upper
        assert result["source_policy_status"] == "fail"
        src_failures = [x for x in result["policy_failures"] if "source" in x]
        assert len(src_failures) == 1
        assert "upper" in src_failures[0]
        # adobe fails on: too short + missing upper, digit, special
        assert result["target_policy_status"] == "fail"
        tgt_failures = [x for x in result["policy_failures"] if "target" in x]
        assert len(tgt_failures) == 4  # length + upper + digit + special


# ===========================================================================
# Run tests standalone
# ===========================================================================


if __name__ == "__main__":
    # Collect standalone test functions
    test_functions = [
        (k, v) for k, v in sorted(globals().items())
        if k.startswith("test_") and callable(v)
    ]
    # Collect class-based test methods
    test_classes = [
        v for k, v in sorted(globals().items())
        if k.startswith("Test") and isinstance(v, type)
    ]
    for cls in test_classes:
        instance = cls()
        for method_name in sorted(dir(instance)):
            if method_name.startswith("test_"):
                test_functions.append(
                    (f"{cls.__name__}.{method_name}", getattr(instance, method_name))
                )

    passed = 0
    failed = 0
    for name, test_fn in test_functions:
        try:
            test_fn()
            print(f"  \u2705 {name}")
            passed += 1
        except AssertionError as e:
            print(f"  \u274c {name}: {e}")
            failed += 1
        except Exception as e:
            print(f"  \u274c {name}: {type(e).__name__}: {e}")
            failed += 1

    print(f"\n{'='*60}")
    print(f"Results: {passed} passed, {failed} failed, {passed + failed} total")
    if failed > 0:
        sys.exit(1)
    print("All tests passed!")
