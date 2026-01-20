import sys
import yaml

if len(sys.argv) != 2:
    print("Usage: load_vars.py <variables_file>")
    sys.exit(1)

variables_file = sys.argv[1]
with open(variables_file) as f:
    data = yaml.safe_load(f)

with open('env_vars.sh', 'w') as out:
    for k, v in data.get('variables', {}).items():
        out.write(f'{k}={v}\n')
