# Connecting to a Kubernetes Pod on EKS from Windows

Step-by-step guide to install the required tools, authenticate to AWS, and get an interactive shell into a running pod on an EKS cluster.

---

## 1. Install AWS CLI on Windows

Official download page: [https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)

Download and run the official MSI installer:

```powershell
# Option A: Download via PowerShell
msiexec.exe /i https://awscli.amazonaws.com/AWSCLIV2.msi

# Option B: Using winget
winget install Amazon.AWSCLI
```

After installation, close and reopen your terminal, then verify:

```powershell
aws --version
```

Expected output (version may vary):

```
aws-cli/2.x.x Python/3.x.x Windows/10 exe/AMD64
```

---

## 2. Install kubectl on Windows

Official download page: [https://kubernetes.io/docs/tasks/tools/install-kubectl-windows/](https://kubernetes.io/docs/tasks/tools/install-kubectl-windows/)

```powershell
# Option A: Using winget
winget install Kubernetes.kubectl

# Option B: Using chocolatey
choco install kubernetes-cli

# Option C: Manual download
curl.exe -LO "https://dl.k8s.io/release/v1.31.0/bin/windows/amd64/kubectl.exe"
```

If you downloaded manually, move `kubectl.exe` to a folder like `C:\kubectl\`.

Then add that folder to your system PATH:

1. Open Start and search for "Environment Variables"
2. Click "Edit the system environment variables"
3. Click "Environment Variables..."
4. Under "User variables" (or "System variables" if you want it for all users), select `Path` and click "Edit..."
5. Click "New" and add the folder where `kubectl.exe` lives, e.g. `C:\kubectl\`
6. Click OK on all dialogs
7. Close and reopen your terminal for the change to take effect

Alternatively, via PowerShell (run as Administrator):

```powershell
# Add to user PATH permanently
[Environment]::SetEnvironmentVariable("Path", $env:Path + ";C:\kubectl", "User")
```

Verify:

```powershell
kubectl version --client
```

---

## 3. Verify Both Tools Work

Run both checks in the same terminal to confirm everything is on PATH:

```powershell
aws --version
kubectl version --client
```

If either command fails with "not recognized", close and reopen your terminal or check your `PATH` environment variable.

---

## 4. Connect to the AWS Console (Web)

1. Open your browser and go to the AWS Console: [https://console.aws.amazon.com](https://console.aws.amazon.com)
2. Log in with your credentials (SSO, IAM user, etc.)
3. Verify you can see the correct account and region (e.g. `us-east-1`) in the top-right corner

This confirms your account access is working before moving to the CLI.

---

## 5. Log In via AWS CLI

Now authenticate from your terminal:

```powershell
aws login
```

This will open a browser window for you to authenticate. Follow the prompts to complete the login.

---

## 6. Verify AWS Access

Check that you can see your account:

```powershell
aws sts get-caller-identity
```

Expected output:

```json
{
    "UserId": "AIDAEXAMPLE",
    "Account": "123456789012",
    "Arn": "arn:aws:iam::123456789012:user/your-username"
}
```

If this fails, re-run `aws login` and try again.

---

## 7. Connect kubectl to the EKS Cluster

First, list all available EKS clusters in the region to find the one you need:

```powershell
aws --region us-east-1 eks list-clusters
```

Expected output:

```json
{
    "clusters": [
        "devops11-riai-eks",
        "staging-riai-eks",
        "production-riai-eks"
    ]
}
```

Then update your kubeconfig to point at the target cluster:

```powershell
aws --region us-east-1 eks update-kubeconfig --name <cluster-name>
```

For example:

```powershell
aws --region us-east-1 eks update-kubeconfig --name devops11-riai-eks
```

Verify the connection:

```powershell
kubectl cluster-info
```

---

## 8. Explore the Cluster

List namespaces to see what's running:

```powershell
kubectl get namespaces
```

List pods in a specific namespace:

```powershell
kubectl get pods -n <namespace>
```

For example:

```powershell
kubectl get pods -n litellm
```

---

## 9. Connect to a Pod (Interactive Shell)

Once you've identified the pod name from the previous step, exec into it:

```powershell
kubectl exec -it <pod-name> -n <namespace> -- /bin/bash
```

Concrete example:

```powershell
kubectl exec -it litellm-75fd79d9b8-6ncgj -n litellm -- /bin/bash
```

If the pod doesn't have bash, try `sh` instead:

```powershell
kubectl exec -it <pod-name> -n <namespace> -- /bin/sh
```

To exit the interactive shell, type `exit` or press `Ctrl+D`.

---

## Quick Reference

| Step | Command |
|---|---|
| Check AWS CLI | `aws --version` |
| Check kubectl | `kubectl version --client` |
| Verify AWS identity | `aws sts get-caller-identity` |
| Connect to EKS cluster | `aws --region us-east-1 eks update-kubeconfig --name <cluster>` |
| List EKS clusters | `aws --region us-east-1 eks list-clusters` |
| List namespaces | `kubectl get namespaces` |
| List pods | `kubectl get pods -n <namespace>` |
| Shell into pod | `kubectl exec -it <pod> -n <namespace> -- /bin/bash` |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `aws: command not found` | Restart terminal or add AWS CLI to PATH |
| `kubectl: command not found` | Restart terminal or add kubectl.exe to PATH |
| `Unable to connect to the server` | Check VPN, proxy settings, or security group rules |
| `error: You must be logged in` | Re-run `aws login` |
| `OCI runtime exec failed: exec failed: container_linux.go: not found` | Pod doesn't have `/bin/bash` — use `/bin/sh` instead |
