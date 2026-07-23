"""Focused Integration Hub schema tests."""
from __future__ import annotations
import os,sys
from pathlib import Path
import pytest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec
ROOT=Path(__file__).resolve().parents[3]; SCHEMA=ROOT/'.github/config-schemas/integration-hub.schema.yaml'
def schema() -> dict:
 loaded = ec.load_schema(str(SCHEMA))
 assert loaded, f"Failed to load schema: {SCHEMA}"
 return loaded
def snap(env): return {'run':{'environment':env,'component':'integration-hub','namespace':'integration-hub'},'kubernetes':{'namespace':{'name':'integration-hub','exists':True,'labels':{}},'deployments':[{'name':'integration-hub','replicas':1,'ready_replicas':1,'images':['example:1'],'container_names':['integration-hub'],'volume_refs':[],'container_specs':[{'name':'integration-hub','image':'example:1','resources':{'limits':{'cpu':'1'}}}],'labels':{}}],'statefulsets':[],'services':[{'name':'integration-hub','type':'ClusterIP','selector':{'app.kubernetes.io/component':'api','app.kubernetes.io/managed-by':'kustomize','app.kubernetes.io/name':'integration-hub','app.kubernetes.io/part-of':'integration-hub'},'has_cluster_ip':True,'ports':[{'name':'http','port':8000,'target_port':8000,'protocol':'TCP'}]}],'configmaps':[{'name':'integration-hub-config','keys':['APP_ENV','DB_NAME','KEYCLOAK_CLIENT_ID','KEYCLOAK_REALM','KEYCLOAK_URL','LITELLM_PROXY_URL','POSTGRES_DB','REDIS_URL','EXECUTOR_TEMPORAL_ADDRESS','EXECUTOR_TEMPORAL_NAMESPACE'],'values':{}}],'secrets':[{'name':'integration-hub-secrets','type':'Opaque','keys':['DATABASE_URL','DOCUMENT_API_KEY','KEYCLOAK_CLIENT_SECRET','LITELLM_API_KEY','VALID_API_KEYS']}],'pods':[],'endpoints':[],'ingresses':[],'hpa':[],'pvc':[],'serviceaccounts':[]}}
def compare(mut=None):
 t=snap('target'); mut and mut(t['kubernetes']); return ec.compare_snapshots(snap('source'),t,schema=schema())
def finding(r,key): return next(x for x in r['all_differences'] if x.get('key_path')==key)
def test_contract_passes_and_schema_is_valid(): assert ec.validate_schema(schema())==[] and compare()['status']=='pass'
@pytest.mark.parametrize(('collection','name','rule'),[('deployments','integration-hub','integration_hub.deployment'),('services','integration-hub','integration_hub.service')])
def test_required_resources_are_critical(collection,name,rule):
 r=compare(lambda k:k.__setitem__(collection,[x for x in k[collection] if x['name']!=name]));assert finding(r,rule)['severity']=='critical'
def test_port_and_cpu_drift():
 def mut(k): k['services'][0]['ports']=[]; k['deployments'][0]['container_specs'][0]['resources']['limits']['cpu']='2'
 r=compare(mut);assert finding(r,'integration_hub.service_port')['severity']=='critical';assert finding(r,'integration_hub.cpu_limit_drift')['severity']=='warning'
@pytest.mark.parametrize(('collection','key','rule'),[('configmaps','KEYCLOAK_URL','integration_hub.config_keycloak_url'),('secrets','KEYCLOAK_CLIENT_SECRET','integration_hub.secret_keycloak_client_secret')])
def test_required_configuration_and_secret_metadata_are_critical(collection,key,rule):
 def mut(k): k[collection][0]['keys'].remove(key)
 r=compare(mut);assert finding(r,rule)['severity']=='critical'
def test_environment_specific_and_legacy_resources_are_ignored():
 def mut(k):
  k['deployments'].append({'name':'integration-hub-redis','replicas':1,'ready_replicas':1,'images':['redis:7'],'container_specs':[],'labels':{},'volume_refs':[]})
  k['services'].append({'name':'integration-hub-redis','type':'ClusterIP','selector':{},'has_cluster_ip':True,'ports':[]})
  k['configmaps'][0]['keys'].append('ENVIRONMENT_URL');k['configmaps'][0]['values']['ENVIRONMENT_URL']={'value':'https://source.example'}
  k['secrets'][0]['keys'].append('GENWIZ_PASSWORD')
 assert compare(mut)['status']=='pass'
def test_platform_noise_is_ignored():
 def mut(k): k['configmaps'].append({'name':'kube-root-ca.crt','keys':['ca.crt']});k['secrets'].append({'name':'dynatrace-bootstrapper-config','type':'Opaque','keys':['x']});k['pods'].append({'name':'generated','containers':[]})
 assert compare(mut)['all_differences']==[]
