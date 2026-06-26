# Agent Builder — In-Cluster Agent Image Builder

Provides the platform infrastructure to support invocation of Kubernetes 'jobs'.  Since the first use case is building agent container images — pulling a source tarball from S3, building, and pushing to ECR — we've named it agent-builder, though the infrastructure (allow K8 jobs) has broader applicability.


The module is build-tool agnostic — it provisions the namespace, IAM identity, RBAC, and network policy. The triggering service supplies the Job spec and chooses the build tool (BuildKit, Kaniko, etc.).

This of course means that we can deprecate the use of CodeBuild, making the system more cloud agnostic.

## What this deploys

- **`agent-builds` namespace** — isolated namespace for build jobs. (Build job is the ephemeral pod th)
- **IRSA role** — grants build job pods permission to read S3 build contexts and push to ECR
- **Kubernetes ServiceAccount** — annotated with the IRSA role ARN
- **RBAC** — allows the triggering service's ServiceAccount to create/watch/delete Jobs in this namespace
- **NetworkPolicy** — build jobs allow outbound HTTPS only; all ingress denied

## How it works

The triggering service creates a Kubernetes Job per agent build. (An ephemeral pod executes the job). 

Build containers such as moby/buildkit can be instructed to:

1. Pulls the agent source zip from S3
2. Builds the container image from the included `Dockerfile`
3. Pushes the image to ECR (`{repo}:{tag}`)

Which is exactly what we need for 'agent building'


## Scaling

Concurrency is handled naturally — each build is an independent Job pod scheduled by K8s.



## Integration with ASL and similar RIAI application services

- Get the service account and namespace of this 'pod' either via SSM or config
- Invoke a Kubernetes job  with a job spec (container, s3 path, etc, see example below) targetting via this namespace and service account.
- Poll for service completion
- The ASL build_service will probably be the reference code for this pattern.

### Informational: typical job spec, in Yaml

(express the same in python, etc)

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
      serviceAccountName: agent-builder
      restartPolicy: Never
      containers:
      - name: build
        image: moby/buildkit:latest 
        securityContext:
          seccompProfile:
            type: Unconfined  # required for rootless BuildKit
        env:
        - name: BUILDKITD_FLAGS
          value: --oci-worker-no-process-sandbox
```