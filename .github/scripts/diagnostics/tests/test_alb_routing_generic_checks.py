"""Unit tests for generic ALB listener routing sanity checks (T12-T16).

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_alb_routing_generic_checks.py -v
"""

from __future__ import annotations

from functools import lru_cache
import importlib.util
import os
from pathlib import Path
import sys


@lru_cache(maxsize=1)
def _load_module():
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "alb_sanity_checks.py"
    module_name = f"alb_sanity_checks_routing_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)
    return module


class _FakeElbRules:
    def __init__(self, rules: list[dict], tg_error: Exception | None = None):
        self._rules = rules
        self._tg_error = tg_error

    def describe_rules(self, **kwargs):
        _ = kwargs
        return {"Rules": self._rules}

    def describe_target_groups(self, **kwargs):
        _ = kwargs
        if self._tg_error:
            raise self._tg_error
        return {"TargetGroups": [{"TargetGroupArn": arn} for arn in kwargs.get("TargetGroupArns", [])]}



def _new_cfg(module):
    return module.AlbConfig(
        label="Main ALB",
        alb_name="demo-riai-alb",
        cname="demo.example.com",
        ssm_alb_dns="/demo/riai/alb/dns_name",
        ssm_base_domain="",
        expected_cert_arn="",
    )



def _checks(payload: dict):
    return payload.get("checks", [])



def test_t12_fails_when_default_rule_count_is_not_one():
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    rules = [
        {"Priority": "default", "RuleArn": "arn:rule/default1", "Actions": []},
        {"Priority": "default", "RuleArn": "arn:rule/default2", "Actions": []},
    ]

    returned = module.t12_listener_rules_retrievable(
        cfg,
        https_listener_arn="arn:listener/https",
        elb=_FakeElbRules(rules),
        run_results=local_results,
    )

    payload = local_results.to_dict()
    assert returned == rules
    assert payload["overall_status"] == "FAILED"
    assert any("Expected exactly one default rule" in str(c.get("details", "")) for c in _checks(payload))



def test_t13_fails_on_duplicate_priorities():
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    rules = [
        {"Priority": "default", "RuleArn": "arn:rule/default", "Actions": []},
        {"Priority": "10", "RuleArn": "arn:rule/10a", "Actions": []},
        {"Priority": "10", "RuleArn": "arn:rule/10b", "Actions": []},
    ]

    module.t13_rule_priorities_unique(cfg, rules, run_results=local_results)

    payload = local_results.to_dict()
    assert payload["overall_status"] == "FAILED"
    assert any("Duplicate listener priorities detected" in str(c.get("details", "")) for c in _checks(payload))



def test_t15_fails_when_forward_action_has_no_target_group():
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    rules = [
        {
            "Priority": "default",
            "RuleArn": "arn:rule/default",
            "Actions": [{"Type": "forward"}],
            "Conditions": [],
        }
    ]

    module.t15_rule_actions_well_formed(
        cfg,
        rules,
        elb=_FakeElbRules(rules),
        run_results=local_results,
    )

    payload = local_results.to_dict()
    assert payload["overall_status"] == "FAILED"
    assert any("forward action missing target group ARN" in str(c.get("details", "")) for c in _checks(payload))



def test_t16_warns_when_broad_rule_precedes_specific_rule():
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    rules = [
        {
            "Priority": "default",
            "RuleArn": "arn:rule/default",
            "Conditions": [],
            "Actions": [{"Type": "forward", "TargetGroupArn": "arn:tg/default"}],
        },
        {
            "Priority": "10",
            "RuleArn": "arn:rule/broad",
            "Conditions": [
                {"Field": "host-header", "Values": ["api.example.com"]},
                {"Field": "path-pattern", "Values": ["/*"]},
            ],
            "Actions": [{"Type": "forward", "TargetGroupArn": "arn:tg/broad"}],
        },
        {
            "Priority": "20",
            "RuleArn": "arn:rule/specific",
            "Conditions": [
                {"Field": "host-header", "Values": ["api.example.com"]},
                {"Field": "path-pattern", "Values": ["/v1/*"]},
            ],
            "Actions": [{"Type": "forward", "TargetGroupArn": "arn:tg/specific"}],
        },
    ]

    module.t16_broad_path_shadowing_heuristic(cfg, rules, run_results=local_results)

    payload = local_results.to_dict()
    assert payload["overall_status"] == "WARNED"
    assert payload["return_code"] == 2
    assert any("broad rule priority" in str(c.get("details", "")) for c in _checks(payload))
