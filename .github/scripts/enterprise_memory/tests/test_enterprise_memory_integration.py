"""Focused tests for Enterprise Memory integration safety and reuse."""
from __future__ import annotations

import json
import logging
import subprocess
import sys
import unittest
import uuid
from argparse import Namespace
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch
from urllib.error import HTTPError, URLError

SCRIPTS_ROOT = Path(__file__).resolve().parents[2]
REPO_ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SCRIPTS_ROOT))

from utilities.test_result import TestResult as ResultCollector  # noqa: E402
from utilities.validation_helpers import (  # noqa: E402
    get_logs,
    parse_consumer_group_description,
)
from utilities.utility import mask_sensitive_data  # noqa: E402
from enterprise_memory import (  # noqa: E402
    enterprise_memory_kafka_milvus_validation as integration,
)
from enterprise_memory import simulated_kafka_milvus_smoke_test as isolated  # noqa: E402


def valid_identity(**overrides: object) -> dict[str, object]:
    values: dict[str, object] = {
        "environment": "devops11",
        "environment_type": "sandbox",
        "requested_cluster": "devops11-riai-eks",
        "kubectl_context": (
            "arn:aws:eks:us-east-1:787673060237:"
            "cluster/devops11-riai-eks"),
        "resolved_eks_cluster": "devops11-riai-eks",
        "aws_account": "787673060237",
        "requested_region": "us-east-1",
        "active_region": "us-east-1",
        "confirmation": integration.WRITE_CONFIRM_PHRASE,
        "allowlist": ["devops11"],
    }
    values.update(overrides)
    return values


class FakeResponse:
    def __init__(self, body: bytes = b"", status: int = 200) -> None:
        self.body = body
        self.status = status

    def __enter__(self) -> "FakeResponse":
        return self

    def __exit__(self, *_args: object) -> None:
        return None

    def read(self) -> bytes:
        return self.body


class SafetyGateTests(unittest.TestCase):
    def test_environment_classification_is_fail_closed(self) -> None:
        for value in ("", "unknown", "production", "Sandbox"):
            allowed, reasons = integration.evaluate_mutation_identity(
                **valid_identity(environment_type=value))
            self.assertFalse(allowed)
            self.assertTrue(reasons)

    def test_exact_devops11_environment_and_cluster_are_required(self) -> None:
        for field, value in (
            ("environment", "devops12"),
            ("requested_cluster", "devops11"),
            ("resolved_eks_cluster", "devops11-riai-eks-copy"),
            ("kubectl_context", "devops12-riai-eks"),
        ):
            allowed, _ = integration.evaluate_mutation_identity(
                **valid_identity(**{field: value}))
            self.assertFalse(allowed, field)

    def test_exact_sandbox_confirmation_account_and_region_are_required(self) -> None:
        for field, value in (
            ("confirmation", ""),
            ("aws_account", "000000000000"),
            ("requested_region", "us-west-2"),
            ("active_region", ""),
        ):
            allowed, _ = integration.evaluate_mutation_identity(
                **valid_identity(**{field: value}))
            self.assertFalse(allowed, field)

    def test_allowlist_must_contain_only_devops11(self) -> None:
        for allowlist in ([], ["sandbox"], ["devops11", "sandbox"]):
            allowed, _ = integration.evaluate_mutation_identity(
                **valid_identity(allowlist=allowlist))
            self.assertFalse(allowed)

    def test_workflow_does_not_inject_confirmation_phrase(self) -> None:
        workflow = (
            REPO_ROOT / ".github/workflows/"
            "enterprise_memory_kafka_milvus_validation.yml"
        ).read_text(encoding="utf-8")
        self.assertNotIn(
            f'CMD+=(--confirm "{integration.WRITE_CONFIRM_PHRASE}")',
            workflow,
        )
        self.assertIn(
            'CMD+=(--confirm "${SAFETY_CONFIRMATION}")',
            workflow,
        )

    def test_workflow_dispatch_has_only_user_facing_inputs(self) -> None:
        workflow = (
            REPO_ROOT / ".github/workflows/"
            "enterprise_memory_kafka_milvus_validation.yml"
        ).read_text(encoding="utf-8")
        input_block = workflow.split("    inputs:\n", 1)[1].split(
            "\npermissions:", 1)[0]
        input_names = [
            line.strip().removesuffix(":")
            for line in input_block.splitlines()
            if line.startswith("      ") and not line.startswith("        ")
        ]
        self.assertEqual(
            input_names,
            [
                "environment",
                "script",
                "load_size",
                "confirm_data_creation",
            ],
        )
        for technical_input in (
            "kafka_topic:",
            "kafka_dlq_topic:",
            "kafka_consumer_group:",
            "kafka_namespace:",
            "milvus_namespace:",
            "enterprise_memory_namespace:",
            "minio_bucket:",
            "litellm_embedding_model:",
            "run_id:",
        ):
            self.assertNotIn(f"      {technical_input}", input_block)
        self.assertIn(
            "Readiness check (Enterprise Memory, Kafka, Milvus)",
            input_block,
        )
        self.assertIn(
            "Enterprise Memory integration test (API to Kafka to Milvus)",
            input_block,
        )
        self.assertIn(
            "Kafka and Milvus load test (isolated)",
            input_block,
        )
        self.assertNotIn(
            "Components (MinIO, Milvus, LiteLLM, Redis)",
            input_block,
        )

    def test_workflow_uses_existing_service_identity_without_user_secrets(
        self,
    ) -> None:
        workflow = (
            REPO_ROOT / ".github/workflows/"
            "enterprise_memory_kafka_milvus_validation.yml"
        ).read_text(encoding="utf-8")
        self.assertNotIn("ENTERPRISE_MEMORY_E2E_SUBJECT_TOKEN", workflow)
        self.assertNotIn("secrets.ENTERPRISE_MEMORY_E2E_AUTH_TOKEN", workflow)
        self.assertIn("service_token_exchange_completed", workflow)
        self.assertIn("Integration Hub", workflow)
        self.assertIn("enterprise-memory-backend-core", workflow)


class EvidenceTests(unittest.TestCase):
    def test_unavailable_committed_offsets_are_preserved(self) -> None:
        output = """\
GROUP TOPIC PARTITION CURRENT-OFFSET LOG-END-OFFSET LAG CONSUMER-ID HOST CLIENT-ID
em-group document.ingestion.events 0 - 14 - - - -
em-group document.ingestion.events 1 10 12 2 consumer-1 /10.0.0.2 client-1
"""
        parsed = parse_consumer_group_description(output)
        self.assertEqual(parsed["unavailable_committed_offsets"], 1)
        self.assertEqual(parsed["total_lag"], 2)
        first = parsed["assignments"][0]
        self.assertIsNone(first["current_offset"])
        self.assertEqual(first["current_offset_raw"], "-")
        self.assertFalse(first["committed_offset_available"])
        self.assertEqual(parsed["state"], "Stable")
        self.assertEqual(parsed["members"], 1)

    @patch("utilities.validation_helpers.run_kubectl")
    def test_since_is_propagated_for_relative_and_absolute_values(
        self, run_kubectl: Mock,
    ) -> None:
        run_kubectl.return_value = subprocess.CompletedProcess(
            ["kubectl"], 0, "logs", "")
        get_logs("ns", "pod", since="30m")
        self.assertIn("--since", run_kubectl.call_args.args)
        get_logs("ns", "pod", since="2026-07-27T10:00:00Z")
        self.assertIn("--since-time", run_kubectl.call_args.args)

    def test_secret_redaction(self) -> None:
        redacted = mask_sensitive_data(
            "Authorization: Bearer abc.def.ghi password=supersecret")
        self.assertNotIn("abc.def.ghi", redacted)
        self.assertNotIn("supersecret", redacted)

    def test_redaction_preserves_report_labels_and_plain_token_prose(
        self,
    ) -> None:
        text = (
            "automatic service token is not available; "
            "artifact=enterprise-memory-e2e-evidence.json; "
            "created=created-resource-manifest.json; "
            "metric=enterprise_memory_e2e_contract"
        )
        redacted = mask_sensitive_data(text)
        self.assertIn("service token is not available", redacted)
        self.assertIn("enterprise-memory-e2e-evidence.json", redacted)
        self.assertIn("created-resource-manifest.json", redacted)
        self.assertIn("enterprise_memory_e2e_contract", redacted)

    def test_run_id_correlation_survives_redaction(self) -> None:
        run_id = str(uuid.uuid4())
        topic = isolated.make_topic_name(run_id)
        redacted = mask_sensitive_data(
            f"run_id={run_id} topic={topic} password=supersecret")
        self.assertIn(run_id, redacted)
        self.assertIn(topic, redacted)
        self.assertNotIn("supersecret", redacted)


class OwnershipAndCleanupTests(unittest.TestCase):
    def test_uuid_names_and_strict_ownership(self) -> None:
        run_id = str(uuid.uuid4())
        topic = isolated.make_topic_name(run_id)
        collection = isolated.make_collection_name(run_id)
        resources = [
            {"type": "kafka_topic", "name": topic, "run_id": run_id},
            {
                "type": "milvus_collection",
                "name": collection,
                "run_id": run_id,
            },
        ]
        self.assertTrue(isolated.validate_resource_ownership(
            "kafka_topic", topic, run_id, resources))
        self.assertTrue(isolated.validate_resource_ownership(
            "milvus_collection", collection, run_id, resources))
        self.assertFalse(isolated.validate_resource_ownership(
            "kafka_topic", "document.ingestion.events", run_id, resources))
        self.assertFalse(isolated.validate_resource_ownership(
            "kafka_topic", topic, str(uuid.uuid4()), resources))

    @patch.object(isolated.time, "sleep", return_value=None)
    @patch.object(isolated, "list_kafka_topics", side_effect=["topic\n", ""])
    @patch.object(isolated, "kubectl_exec")
    def test_kafka_topic_delete_verifies_absence(
        self, kubectl_exec: Mock, _list_topics: Mock, _sleep: Mock,
    ) -> None:
        kubectl_exec.return_value = subprocess.CompletedProcess(
            ["kubectl"], 0, "", "")
        self.assertTrue(isolated.step_kafka_delete_topic(
            "kafka", "broker", "kafka", "/opt/kafka/bin", "topic"))

    @patch.object(isolated.time, "sleep", return_value=None)
    def test_milvus_drop_verifies_absence(self, _sleep: Mock) -> None:
        client = Mock()
        client.has_collection.side_effect = [True, False]
        self.assertTrue(
            isolated.step_milvus_drop_collection(client, "run_collection"))
        client.drop_collection.assert_called_once_with("run_collection")

    def test_cleanup_manifest_is_serialized(self) -> None:
        run_id = str(uuid.uuid4())
        report = isolated.SmokeTestReport(
            environment="devops11", region="us-east-1", timestamp="now",
            run_id=run_id)
        report.created_resources.append(
            {"type": "kafka_topic", "name": "test", "run_id": run_id})
        report.cleanup_manifest.append({
            "type": "kafka_topic", "name": "test", "run_id": run_id,
            "ownership_validated": "true", "absence_verified": "true",
        })
        payload = report.to_dict()
        self.assertEqual(payload["created_resources"][0]["run_id"], run_id)
        self.assertEqual(
            payload["cleanup_manifest"][0]["absence_verified"], "true")


class MinioLifecycleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.minio = integration._load_component_module("minio")

    def test_ambiguous_put_always_attempts_and_verifies_cleanup(self) -> None:
        calls: list[str] = []

        def urlopen_side_effect(request: object, **_kwargs: object) -> FakeResponse:
            method = request.get_method()
            calls.append(method)
            if len(calls) == 1:
                raise HTTPError(request.full_url, 404, "not found", None, None)
            if len(calls) == 2:
                raise URLError("ambiguous PUT response")
            if method == "GET":
                raise HTTPError(request.full_url, 404, "not found", None, None)
            return FakeResponse(status=204)

        run_results = ResultCollector("minio-test", "MinIO Test")
        with patch.object(self.minio, "urlopen", side_effect=urlopen_side_effect):
            result = self.minio.check_s3_object_lifecycle(
                minio_endpoint="http://minio:9000",
                run_results=run_results,
                minio_root_user="user",
                minio_root_password="password",
                bucket_name="enterprise-memory",
                run_id=str(uuid.uuid4()),
                key_prefix="riai-test/devops11/enterprise-memory",
                require_explicit_bucket=True,
                run_logger=logging.getLogger("test"),
            )
        self.assertTrue(result["put_attempted"])
        self.assertTrue(result["cleanup_attempted"])
        self.assertTrue(result["cleanup_verified"])
        self.assertIn("DELETE", calls)
        self.assertIn("GET", calls)
        self.assertEqual(result["status"], "FAILED")

    def test_cleanup_failure_is_reflected_in_structured_result(self) -> None:
        calls = 0

        def urlopen_side_effect(_request: object, **_kwargs: object) -> FakeResponse:
            nonlocal calls
            calls += 1
            if calls == 1:
                raise HTTPError(
                    _request.full_url, 404, "not found", None, None)
            if calls == 2:
                raise URLError("ambiguous PUT")
            raise URLError("cleanup unavailable")

        run_results = ResultCollector("minio-test", "MinIO Test")
        with patch.object(self.minio, "urlopen", side_effect=urlopen_side_effect):
            result = self.minio.check_s3_object_lifecycle(
                minio_endpoint="http://minio:9000",
                run_results=run_results,
                minio_root_user="user",
                minio_root_password="password",
                bucket_name="enterprise-memory",
                run_id=str(uuid.uuid4()),
                key_prefix="riai-test/devops11/enterprise-memory",
                require_explicit_bucket=True,
                run_logger=logging.getLogger("test"),
            )
        self.assertFalse(result["cleanup_verified"])
        self.assertEqual(result["status"], "FAILED")
        self.assertIn("cleanup_error", result)


class ReuseOrchestrationTests(unittest.TestCase):
    def _args(self) -> Namespace:
        return Namespace(
            run_id=str(uuid.uuid4()),
            minio_bucket="enterprise-memory",
            litellm_embedding_model="text-embedding-3-large",
        )

    def _components(self, cleanup_ok: bool = True) -> dict[str, object]:
        run_id = self._args().run_id
        socket = Mock()
        return {
            "minio": SimpleNamespace(
                check_s3_object_lifecycle=Mock(return_value={
                    "status": "PASSED" if cleanup_ok else "FAILED",
                    "key": f"riai-test/{run_id}.json",
                    "cleanup_verified": cleanup_ok,
                })),
            "milvus": SimpleNamespace(
                check_vector_workflow=Mock(return_value={
                    "collection": f"riai_test_{run_id.replace('-', '_')}",
                    "cleanup_verified": cleanup_ok,
                    "result": {
                        "overall_status":
                            "PASSED" if cleanup_ok else "FAILED"},
                })),
            "litellm": SimpleNamespace(
                check_real_embedding=Mock(return_value={
                    "overall_status": "PASSED"})),
            "redis": SimpleNamespace(
                check_connectivity=Mock(return_value=socket),
                check_write_read_delete=Mock(return_value=True),
                results=SimpleNamespace(to_dict=lambda: {
                    "overall_status": "PASSED"}),
            ),
        }

    def test_orchestrator_invokes_existing_component_implementations(self) -> None:
        args = self._args()
        components = self._components()
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        written: dict[str, str] = {}
        with patch.object(
            integration, "_load_component_module",
            side_effect=lambda name: components[name],
        ), patch.object(
            integration, "_w",
            side_effect=lambda _out, name, content: written.__setitem__(
                name, content),
        ):
            code = integration.run_reusable_component_tests(
                report, args, Path("."))
            manifest = json.loads(written["cleanup-manifest.json"])
        self.assertEqual(code, 0)
        components["minio"].check_s3_object_lifecycle.assert_called_once()
        components["milvus"].check_vector_workflow.assert_called_once()
        components["litellm"].check_real_embedding.assert_called_once()
        components["redis"].check_write_read_delete.assert_called_once()
        self.assertEqual(manifest["status"], "PASSED")

    def test_cleanup_failure_affects_final_component_status(self) -> None:
        args = self._args()
        components = self._components(cleanup_ok=False)
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        with patch.object(
            integration, "_load_component_module",
            side_effect=lambda name: components[name],
        ), patch.object(integration, "_w"):
            code = integration.run_reusable_component_tests(
                report, args, Path("."))
        self.assertEqual(code, 2)
        self.assertEqual(report.status_summary["Cleanup result"],
                         integration.CRITICAL)

    def test_enterprise_orchestrator_contains_no_direct_kafka_producer(self) -> None:
        source = Path(integration.__file__).read_text(encoding="utf-8")
        self.assertNotIn("kafka-console-producer.sh", source)
        self.assertIn("check_s3_object_lifecycle(", source)
        self.assertIn("check_vector_workflow(", source)
        self.assertIn("check_real_embedding(", source)
        self.assertIn("check_write_read_delete(", source)

    def test_real_flow_reports_discovered_contract_and_blocks_before_post(
        self,
    ) -> None:
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        args = Namespace(
            test_tenant="emtenant1",
            test_context="sop",
            test_language="en",
        )
        written: dict[str, str] = {}
        with patch.dict(
            "os.environ",
            {
                integration.E2E_AUTH_DIAGNOSTIC_ENV:
                    "service_token_exchange_failed",
            },
            clear=True,
        ), patch.object(
            integration,
            "_w",
            side_effect=lambda _out, name, content: written.__setitem__(
                name, content),
        ):
            code = integration.run_write_flow_if_enabled(
                report, args, Path("."))

        self.assertEqual(code, 2)
        contract = report.metrics["enterprise_memory_e2e_contract"]
        self.assertEqual(contract["project_init"], "POST /v1/projects/init")
        self.assertEqual(contract["ingestion"], "POST /v1/ingestions")
        self.assertEqual(
            contract["status"], "GET /v1/ingestions/{ingestion_id}")
        self.assertEqual(contract["retrieval"], "POST /v1/retrieval")
        self.assertEqual(
            contract["deployed_keycloak_client_id"],
            "enterprise-memory-backend-core",
        )
        self.assertEqual(
            contract["required_token_audience"],
            "enterprise-memory-backend-core",
        )
        self.assertFalse(contract["service_token_exchange_available"])
        self.assertEqual(contract["deployed_embedding_dimension"], 1024)
        self.assertEqual(contract["deployed_project_ttl_days"], 90)
        self.assertTrue(contract["tenant_registration_verified"])
        self.assertEqual(
            contract["embedding_model_id"],
            "azure-openai-text-embedding-3-large",
        )
        self.assertFalse(contract["auth_token_configured"])
        blocker = next(
            finding.message for finding in report.findings
            if finding.section == "Real Enterprise Memory integration test"
        )
        self.assertIn("Integration Hub service identity", blocker)
        self.assertIn("exchange", blocker)
        self.assertEqual(
            json.loads(written["created-resource-manifest.json"]), [])
        cleanup = json.loads(written["cleanup-manifest.json"])
        self.assertEqual(cleanup["status"], "NOT_APPLICABLE")


class EnterpriseMemoryDiagnosticTests(unittest.TestCase):
    def _args(self) -> Namespace:
        return Namespace(
            test_tenant="emtenant1",
            test_context="sop",
            test_language="en",
            allow_cleanup_pending=True,
            run_id="11111111-2222-4333-8444-555555555555",
            write_max_wait=30,
            kafka_namespace="kafka",
            kafka_topic="document.ingestion.events",
            enterprise_memory_namespace="enterprise-memory",
            milvus_namespace="milvus",
            tail=200,
            since="30m",
        )

    def test_normalizes_bearer_and_ingestion_states(self) -> None:
        self.assertEqual(
            integration._normalize_bearer_token(" Bearer a.b.c "),
            "a.b.c",
        )
        self.assertEqual(
            integration._ingestion_state({
                "total_documents": 1,
                "completed_count": 1,
                "pending_count": 0,
            }),
            "COMPLETED",
        )
        self.assertEqual(
            integration._ingestion_state({
                "documents": [{"status": "FAILED"}],
            }),
            "FAILED",
        )

    def test_functional_flow_passes_with_cleanup_pending(self) -> None:
        args = self._args()
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        ingestion_id = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
        project_id = "PR_123456_78"
        collection = "emtenant1_sop_en_PR_123456_78"
        written: dict[str, str] = {}

        def api_json(
            method: str,
            path: str,
            **_kwargs: object,
        ) -> tuple[int, dict[str, object]]:
            if method == "GET" and ingestion_id not in path:
                return 404, {"detail": "not found"}
            if path == integration.E2E_PROJECT_INIT_PATH:
                return 201, {
                    "project_id": project_id,
                    "milvus_collection_name": collection,
                    "status": "ACTIVE",
                }
            if method == "GET":
                return 200, {
                    "ingestion_id": ingestion_id,
                    "total_documents": 1,
                    "completed_count": 1,
                    "failed_count": 0,
                    "pending_count": 0,
                    "source_id": project_id,
                    "collection_name": collection,
                    "documents": [{
                        "document_id": "doc-1",
                        "filename": "test.txt",
                        "status": "COMPLETED",
                        "source_id": project_id,
                        "collection_name": collection,
                        "minio_path": "emtenant1/sop/en/test.txt",
                        "kafka_published": True,
                        "chunks_count": 1,
                    }],
                }
            return 200, {
                "total_results": 1,
                "chunks": [{
                    "ingestion_id": ingestion_id,
                    "chunk_text": "diagnostic marker",
                }],
            }

        with patch.dict(
            "os.environ",
            {integration.E2E_AUTH_TOKEN_ENV: "Bearer a.b.c"},
            clear=True,
        ), patch.object(
            integration, "_api_json_request", side_effect=api_json,
        ), patch.object(
            integration,
            "_api_multipart_ingestion",
            return_value=(202, {
                "ingestion_id": ingestion_id,
                "ingestion_status": "PENDING",
                "source_id": project_id,
                "collection_name": collection,
                "documents": [{"kafka_published": True}],
            }),
        ), patch.object(
            integration,
            "_capture_e2e_topic_offsets",
            side_effect=[
                {"available": True, "partitions": {"0": 188}, "total": 188},
                {"available": True, "partitions": {"0": 189}, "total": 189},
            ],
        ), patch.object(
            integration, "get_pods",
            return_value=["enterprise-memory-app-abc"],
        ), patch.object(
            integration, "get_logs",
            return_value=f"completed ingestion_id={ingestion_id}",
        ), patch.object(
            integration, "milvus_search_in_pod",
            return_value=(True, ""),
        ), patch.object(
            integration, "milvus_count_in_pod", return_value=1,
        ), patch.object(
            integration,
            "_w",
            side_effect=lambda _out, name, content: written.__setitem__(
                name, content),
        ):
            code = integration.run_write_flow_if_enabled(
                report, args, Path("."))

        self.assertEqual(code, 1)
        evidence = json.loads(
            written["enterprise-memory-e2e-evidence.json"])
        self.assertEqual(evidence["functional_flow"], "PASSED")
        cleanup = json.loads(written["cleanup-manifest.json"])
        self.assertEqual(cleanup["status"], "PENDING")
        self.assertFalse(cleanup["minio_cleanup_verified"])
        resource_types = {
            resource["type"] for resource in report.created_resources}
        self.assertTrue({
            "enterprise_memory_project",
            "enterprise_memory_ingestion",
            "kafka_event",
            "milvus_collection",
            "minio_object",
        } <= resource_types)
        self.assertEqual(
            report.status_summary["Cleanup result"],
            integration.WARNING,
        )

    def test_rejected_token_blocks_before_project_post(self) -> None:
        args = self._args()
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        written: dict[str, str] = {}
        with patch.dict(
            "os.environ",
            {integration.E2E_AUTH_TOKEN_ENV: "a.b.c"},
            clear=True,
        ), patch.object(
            integration,
            "_api_json_request",
            return_value=(401, {"detail": "Invalid Bearer token"}),
        ), patch.object(
            integration, "_api_multipart_ingestion",
        ) as multipart, patch.object(
            integration,
            "_w",
            side_effect=lambda _out, name, content: written.__setitem__(
                name, content),
        ):
            code = integration.run_write_flow_if_enabled(
                report, args, Path("."))

        self.assertEqual(code, 2)
        multipart.assert_not_called()
        self.assertEqual(report.created_resources, [])

    def test_report_has_stable_required_sections(self) -> None:
        report = integration.ValidationReport(
            "devops11", "us-east-1", "now")
        integration.finalize_report_sections(report)
        self.assertEqual(
            list(integration.REPORT_SECTION_ORDER),
            [
                "Safety and identity",
                "Component readiness",
                "Reusable component behavioral tests",
                "Isolated Kafka and Milvus infrastructure test",
                "Real Enterprise Memory integration test",
                "Kafka declarative drift",
                "Observability warnings",
                "Cleanup result",
            ],
        )
        self.assertTrue(
            set(integration.REPORT_SECTION_ORDER)
            <= set(report.status_summary))


if __name__ == "__main__":
    unittest.main()
