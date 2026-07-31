"""Focused schema-contract tests for Kafka environment comparison."""
from __future__ import annotations
import json, os, sys
from pathlib import Path
import pytest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec

ROOT = Path(__file__).resolve().parents[3]
SCHEMA_PATH = ROOT / '.github' / 'config-schemas' / 'kafka.schema.yaml'

def _schema() -> dict:
    loaded = ec.load_schema(str(SCHEMA_PATH))
    assert loaded, f"Failed to load schema: {SCHEMA_PATH}"
    return loaded

def _service(name, ports, selector=None, service_type='ClusterIP'):
    return {'name': name, 'type': service_type, 'selector': selector or {}, 'has_cluster_ip': True, 'ports': [{'name': '', 'port': p, 'target_port': p, 'protocol': 'TCP'} for p in ports]}

def _workload(name, container, stateful=False):
    return {'name': name, 'replicas': 2, 'ready_replicas': 2, 'images': ['example:1'], 'container_names': [container], 'volume_refs': [], 'container_specs': [{'name': container, 'image': 'example:1', 'resources': {'limits': {'cpu': '2'}, 'requests': {'cpu': '1'}}}], 'labels': {}}

def _snapshot(env):
    return {'run': {'environment': env, 'component': 'kafka', 'namespace': 'kafka'}, 'kubernetes': {'namespace': {'name':'kafka','exists':True,'labels':{}}, 'deployments': [_workload('strimzi-cluster-operator','strimzi-cluster-operator'), _workload('kafka-cluster-entity-operator','topic-operator'), _workload('kafka-cluster-kafka-exporter','kafka-exporter')], 'statefulsets': [], 'services': [_service('kafka-cluster-kafka-bootstrap',[9092,9093]), _service('kafka-cluster-kafka-brokers',[9092]), _service('kafka-cluster-kafka-exporter',[9404], {'strimzi.io/cluster':'kafka-cluster','strimzi.io/name':'kafka-cluster-kafka-exporter'})], 'configmaps': [{'name':'kafka-metrics','keys':['kafka-metrics-config.yml']}], 'secrets': [], 'pods': [], 'endpoints': [], 'ingresses': [], 'hpa': [], 'pvc': [{'name':'data-kafka-cluster-kafka-brokers-0'}], 'serviceaccounts': []}}

def _compare(mutator=None):
    target = _snapshot('target')
    if mutator: mutator(target['kubernetes'])
    return ec.compare_snapshots(_snapshot('source'), target, schema=_schema())

def _finding(result, key):
    return next(item for item in result['all_differences'] if item.get('key_path') == key)

def test_kafka_schema_valid_and_matching_snapshots_pass():
    assert ec.validate_schema(_schema()) == []
    assert _compare()['status'] == 'pass'

@pytest.mark.parametrize(('collection','name','rule'), [('deployments','strimzi-cluster-operator','kafka.operator.exists'), ('pvc','data-kafka-cluster-kafka-brokers-0','kafka.brokers.storage'), ('services','kafka-cluster-kafka-bootstrap','kafka.bootstrap.exists'), ('configmaps','kafka-metrics','kafka.metrics_config.exists')])
def test_missing_required_kafka_resources_are_critical(collection, name, rule):
    result = _compare(lambda k: k.__setitem__(collection, [item for item in k[collection] if item['name'] != name]))
    assert _finding(result, rule)['severity'] == 'critical'

@pytest.mark.parametrize(('service','port','rule'), [('kafka-cluster-kafka-bootstrap',9092,'kafka.bootstrap.plain_port'), ('kafka-cluster-kafka-bootstrap',9093,'kafka.bootstrap.tls_port'), ('kafka-cluster-kafka-brokers',9092,'kafka.brokers.plain_port')])
def test_required_kafka_ports_are_critical(service, port, rule):
    def mutate(k): next(item for item in k['services'] if item['name'] == service)['ports'] = []
    assert _finding(_compare(mutate), rule)['severity'] == 'critical'

def test_exporter_selector_and_metrics_key_are_critical():
    def mutate(k):
        next(item for item in k['services'] if item['name'] == 'kafka-cluster-kafka-exporter')['selector'] = {}
        k['configmaps'][0]['keys'] = []
    result = _compare(mutate)
    assert _finding(result, 'kafka.exporter.service')['severity'] == 'critical'
    assert _finding(result, 'kafka.metrics_config.key')['severity'] == 'critical'

def test_operator_sizing_drift_is_warning_and_secrets_are_metadata_only(monkeypatch):
    def mutate(k): next(item for item in k['deployments'] if item['name'] == 'strimzi-cluster-operator')['container_specs'][0]['resources']['limits']['cpu'] = '4'
    assert _finding(_compare(mutate), 'kafka.operator.cpu_limit_drift')['severity'] == 'warning'
    monkeypatch.setattr(ec, '_kubectl_json', lambda _: {'items':[{'metadata':{'name':'kafka-secret'},'type':'Opaque','data':{'password':'forbidden'}}]})
    assert ec.collect_secrets('kafka') == [{'name':'kafka-secret','type':'Opaque','keys':['password']}]
    assert 'forbidden' not in json.dumps(_compare())

def test_platform_resources_do_not_create_noise():
    def mutate(k):
        k['configmaps'].append({'name':'kube-root-ca.crt','keys':['ca.crt']})
        k['secrets'].append({'name':'dynatrace-bootstrapper-config','type':'Opaque','keys':['x']})
        k['configmaps'].append({'name':'kafka-cluster-kafka-brokers-2','keys':['server.config']})
        k['secrets'].append({'name':'kafka-cluster-kafka-brokers-2','type':'Opaque','keys':['cluster-ca.crt']})
        k['pvc'].append({'name':'data-kafka-cluster-kafka-brokers-2'})
        k['pods'].append({'name':'generated','containers':[]})
    assert _compare(mutate)['all_differences'] == []
