"""Focused Temporal environment-comparison schema tests."""
from __future__ import annotations
import os, sys
from pathlib import Path
import pytest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import environment_compare as ec
ROOT=Path(__file__).resolve().parents[3]
SCHEMA=ROOT/'.github/config-schemas/temporal.schema.yaml'
def schema() -> dict:
 loaded = ec.load_schema(str(SCHEMA))
 assert loaded, f"Failed to load schema: {SCHEMA}"
 return loaded
def workload(name): return {'name':name,'replicas':1,'ready_replicas':1,'images':['temporalio/server:1.29.1'],'container_names':[name],'volume_refs':[],'container_specs':[{'name':name,'image':'temporalio/server:1.29.1','resources':{'limits':{'cpu':'1','memory':'1Gi'}}}], 'labels':{}}
def service(name,port,kind='ClusterIP'): return {'name':name,'type':kind,'selector':{},'has_cluster_ip':True,'ports':[{'name':'','port':port,'target_port':port,'protocol':'TCP'}]}
def snap(env): return {'run':{'environment':env,'component':'temporal','namespace':'temporal'},'kubernetes':{'namespace':{'name':'temporal','exists':True,'labels':{}},'deployments':[workload(x) for x in ['temporal-frontend','temporal-history','temporal-matching','temporal-worker','temporal-web']],'statefulsets':[],'services':[service('temporal-frontend',7233),service('temporal-web',8080,'NodePort')],'configmaps':[],'secrets':[{'name':'temporal-default-store','type':'Opaque','keys':['password']},{'name':'temporal-visibility-store','type':'Opaque','keys':['password']}],'pods':[],'endpoints':[],'ingresses':[],'hpa':[],'pvc':[],'serviceaccounts':[]}}
def compare(mut=None):
 t=snap('target'); mut and mut(t['kubernetes']); return ec.compare_snapshots(snap('source'),t,schema=schema())
def finding(r,key): return next(x for x in r['all_differences'] if x.get('key_path')==key)
def test_valid_temporal_contract_passes(): assert ec.validate_schema(schema())==[] and compare()['status']=='pass'
@pytest.mark.parametrize(('collection','name','rule'),[('deployments','temporal-frontend','temporal.frontend.exists'),('deployments','temporal-history','temporal.history.exists'),('services','temporal-frontend','temporal.frontend.service')])
def test_required_temporal_resources_are_critical(collection,name,rule):
 r=compare(lambda k:k.__setitem__(collection,[x for x in k[collection] if x['name']!=name])); assert finding(r,rule)['severity']=='critical'
def test_web_contract_and_sizing_drift():
 def mut(k):
  next(x for x in k['services'] if x['name']=='temporal-web')['type']='ClusterIP'; next(x for x in k['deployments'] if x['name']=='temporal-web')['container_specs'][0]['resources']['limits']['memory']='2Gi'
 r=compare(mut); assert finding(r,'temporal.web.service_type')['severity']=='critical'; assert finding(r,'temporal.web.memory_limit_drift')['severity']=='warning'
def test_store_secrets_are_metadata_only_and_required():
 r=compare(lambda k:k['secrets'][0].__setitem__('keys',[])); assert finding(r,'temporal.default_store_secret')['severity']=='critical'
def test_generated_platform_resources_do_not_create_noise():
 def mut(k): k['configmaps'].append({'name':'kube-root-ca.crt','keys':['ca.crt']}); k['secrets'].append({'name':'dynatrace-bootstrapper-config','type':'Opaque','keys':['x']}); k['pods'].append({'name':'generated','containers':[]})
 assert compare(mut)['all_differences']==[]
