"""Unit tests for ALB ACM/listener extensions in alb_sanity_checks.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_alb_acm_listener_checks.py -v
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from functools import lru_cache
import importlib.util
import os
from pathlib import Path
import sys


@lru_cache(maxsize=1)
def _load_module():
    os.environ.setdefault("AWS_LAMBDA_FUNCTION_NAME", "pytest")

    module_path = Path(__file__).resolve().parents[1] / "alb_sanity_checks.py"
    module_name = f"alb_sanity_checks_test_{os.getpid()}_{id(module_path)}"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load module spec from {module_path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)
    return module


class _FakeElbProtocolMismatch:
    def describe_listeners(self, **kwargs):
        _ = kwargs
        return {
            "Listeners": [
                {
                    "Port": 443,
                    "Protocol": "HTTP",
                    "ListenerArn": "arn:aws:elasticloadbalancing:region:acct:listener/app/alb/123/456",
                }
            ]
        }


class _FakeAcmExpiry:
    def __init__(self, expires_in_days: int):
        self._days = expires_in_days

    def describe_certificate(self, **kwargs):
        _ = kwargs
        return {
            "Certificate": {
                "NotAfter": datetime.now(timezone.utc) + timedelta(days=self._days),
            }
        }



def _new_cfg(module, *, expected_cert_arn: str = ""):
    return module.AlbConfig(
        label="Main ALB",
        alb_name="demo-riai-alb",
        cname="demo.example.com",
        ssm_alb_dns="/demo/riai/alb/dns_name",
        ssm_base_domain="",
        expected_cert_arn=expected_cert_arn,
    )



def _checks(payload: dict):
    return payload.get("checks", [])



def test_t5_fails_when_port_443_protocol_is_not_https():
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    listener_arn = module.t5_https_listener_exists(
        cfg,
        alb_arn="arn:aws:elasticloadbalancing:region:acct:loadbalancer/app/demo/123",
        elb=_FakeElbProtocolMismatch(),
        run_results=local_results,
    )

    payload = local_results.to_dict()
    assert listener_arn is None
    assert payload["overall_status"] == "FAILED"
    assert any("expected 'HTTPS'" in str(c.get("details", "")) for c in _checks(payload))



def test_t10_fails_when_expected_cert_arn_mismatch():
    module = _load_module()
    cfg = _new_cfg(module, expected_cert_arn="arn:aws:acm:region:acct:certificate/expected")
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    module.t10_certificate_expected_arn(
        cfg,
        cert_arn="arn:aws:acm:region:acct:certificate/actual",
        run_results=local_results,
    )

    payload = local_results.to_dict()
    assert payload["overall_status"] == "FAILED"
    assert any("does not match expected" in str(c.get("details", "")) for c in _checks(payload))



def test_t11_warns_when_certificate_near_expiry(monkeypatch):
    module = _load_module()
    cfg = _new_cfg(module)
    local_results = module.TestResult("alb-sanity", "ALB DNS/TLS/Listener Configuration")

    monkeypatch.setattr(module, "ALB_CERT_EXPIRY_WARN_DAYS", 30)
    monkeypatch.setattr(module, "ALB_CERT_EXPIRY_FAIL_DAYS", 7)

    module.t11_certificate_expiry_window(
        cfg,
        cert_arn="arn:aws:acm:region:acct:certificate/soon",
        acm=_FakeAcmExpiry(expires_in_days=10),
        run_results=local_results,
    )

    payload = local_results.to_dict()
    assert payload["overall_status"] == "WARNED"
    assert payload["return_code"] == 2
    assert any("warning threshold" in str(c.get("details", "")) for c in _checks(payload))
