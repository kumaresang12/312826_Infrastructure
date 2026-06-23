# BuildKit — In-Cluster Agent Image Builder

Provides the platform infrastructure for building agent container images inside the EKS cluster using [BuildKit](https://github.com/moby/buildkit), replacing the AWS CodeBuild dependency.

## What this deploys

- **`agent-builds` namespace** — isolated namespace for build jobs
- **IRSA role** — grants BuildKit job pods permission to read S3 build contexts and push to ECR
- **Kubernetes ServiceAccount** — annotated with the IRSA role ARN
- **RBAC** — allows the Canvas backend ServiceAccount to create/watch/delete Jobs in this namespace
- **NetworkPolicy** — build jobs allow outbound HTTPS only; all ingress denied

## How it works

The Canvas backend creates a Kubernetes Job per agent build. The Job runs a BuildKit rootless container that:

1. Pulls the agent source zip from S3 (`builds_canvas_agent/build-{id}.zip`)
2. Builds the container image from the included `Dockerfile`
3. Pushes the image to ECR (`reinvention-ai/agent-source-code:{tag}`)

Concurrency is handled naturally — each build is an independent Job pod scheduled by K8s.

## Job spec (for Canvas team)

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: agent-build-{agent-id}
  namespace: agent-builds
spec:
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      serviceAccountName: buildkit
      restartPolicy: Never
      containers:
      - name: buildkit
        image: moby/buildkit:latest
        args:
        - --addr
        - unix:///run/buildkit/buildkitd.sock
        # build command passed via init container or entrypoint wrapper
        securityContext:
          seccompProfile:
            type: Unconfined  # required for rootless BuildKit
        env:
        - name: BUILDKITD_FLAGS
          value: --oci-worker-no-process-sandbox
```

See [BuildKit rootless K8s docs](https://github.com/moby/buildkit/blob/master/docs/rootless.md) for the full invocation pattern.

## Deployment

```bash
cd aws/buildkit
terraform init -backend-config="key={env}/buildkit/terraform.tfstate"
terraform plan  -var-file="tfvars/base.tfvars" -var="environment_name={env}" -var="aws_region=us-east-1" -var="s3_build_bucket={bucket}"
terraform apply -var-file="tfvars/base.tfvars" -var="environment_name={env}" -var="aws_region=us-east-1" -var="s3_build_bucket={bucket}"
```
