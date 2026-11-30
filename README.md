# Wisecow — Containerized Kubernetes Deployment on AWS EKS with CI/CD & TLS

Wisecow is a lightweight Bash HTTP server that displays random `fortune` quotes inside an ASCII `cowsay` speech bubble on TCP port `4499`. This repository implements the full **AccuKnox DevOps Trainee Practical Assessment**, including Dockerization, Kubernetes deployment manifests, Terraform infrastructure for Amazon ECR and Amazon EKS, HTTPS/TLS termination via AWS Application Load Balancer + ACM, GitHub Actions CI/CD using AWS IAM OIDC, and Linux/WSL Bash automation scripts.

![wisecow](https://github.com/nyrahul/wisecow/assets/9133227/8d6bfde3-4a5a-480e-8d55-3fef60300d98)

---

## Architecture Overview

```text
Developer (git push to main)
   │
   ▼
Private GitHub Repository (shared with nyrahul)
   │
   ▼
GitHub Actions CI/CD (.github/workflows/ci-cd.yml)
   │  ├── Validate scripts, Kubernetes YAML, and Docker build
   │  └── Assume AWS IAM Role via OIDC (no long-lived AWS keys)
   ▼
Amazon ECR (wisecow:<git-sha>)
   │
   ▼
Amazon EKS Cluster (us-east-1, VPC + Managed EC2 Nodes)
   │
   ▼
Kubernetes Namespace: wisecow
   ├── Deployment (2 replicas, non-root UID 10001, read-only rootfs + emptyDir FIFO)
   ├── Service (ClusterIP :80 -> Pod :4499)
   └── Ingress (AWS Load Balancer Controller -> ALB)
          │
          ├── Port 80  -> HTTP-to-HTTPS Redirect (301)
          └── Port 443 -> TLS Termination (ACM Certificate) -> Wisecow Pods (:4499)
```

### Why TLS Terminates at the Load Balancer
`wisecow.sh` is a minimal Bash script using `netcat` (`nc -lN 4499`) and only speaks plain HTTP. Terminating TLS at the **AWS Application Load Balancer (ALB)** using an **AWS Certificate Manager (ACM)** certificate gives clients encrypted HTTPS without embedding certificate management inside a Bash shell script.

---

## Technologies Used

- **Application:** Bash, `fortune-mod`, `fortunes-min`, `cowsay`, `netcat-openbsd`, `tini`
- **Containerization:** Docker (`debian:bookworm-slim`, non-root user `10001`, read-only rootfs compatible)
- **Orchestration:** Kubernetes (Namespace, Deployment, Service, Ingress), AWS Load Balancer Controller
- **Cloud & IaC:** Terraform (`hashicorp/aws`, `hashicorp/tls`), Amazon VPC, Amazon ECR, Amazon EKS, AWS ACM & ALB
- **CI/CD & Security:** GitHub Actions, AWS IAM OIDC (`sts:AssumeRoleWithWebIdentity`)
- **Automation:** Custom Bash monitoring scripts (`scripts/system-health.sh`, `scripts/app-health-check.sh`)

---

## Repository Structure

```text
wisecow/
├── .github/
│   └── workflows/
│       └── ci-cd.yml               # GitHub Actions CI/CD (validate, Docker build, OIDC ECR push, EKS rollout)
├── k8s/
│   ├── namespace.yaml              # Dedicated 'wisecow' namespace
│   ├── deployment.yaml             # 2-replica Deployment, non-root securityContext, emptyDir FIFO, probes
│   ├── service.yaml                # ClusterIP Service mapping port 80 -> container port 4499
│   └── ingress.yaml                # AWS ALB Ingress with HTTP->HTTPS redirect and ACM TLS placeholders
├── scripts/
│   ├── system-health.sh            # CPU, memory, disk, uptime, load, and process monitoring script
│   └── app-health-check.sh         # Configurable HTTP/HTTPS availability check with timeout & retries
├── terraform/
│   ├── versions.tf                 # Terraform & provider version constraints (with S3 backend example)
│   ├── variables.tf                # Configurable VPC, EKS, ECR, NAT Gateway, and OIDC inputs
│   ├── vpc.tf                      # Dedicated VPC, public/private subnets, IGW, optional NAT Gateway
│   ├── ecr.tf                      # Private ECR repository with immutable tags & lifecycle policy
│   ├── eks.tf                      # EKS cluster, OIDC provider, managed worker nodes, core add-ons
│   ├── iam-alb-controller.tf       # Least-privilege IAM policy & IRSA role for ALB Controller
│   ├── iam-github-oidc.tf          # GitHub OIDC provider, least-privilege CI/CD IAM role & EKS access
│   ├── outputs.tf                  # Cluster name, endpoint, ECR URI, IAM role ARNs, kubeconfig cmd
│   └── terraform.tfvars.example    # Template variables file (copy to terraform.tfvars locally)
├── .dockerignore                   # Excludes Git, IaC, docs, and secrets from Docker build context
├── .gitattributes                  # Enforces Unix LF line endings across shell scripts, YAML, TF, Dockerfiles
├── .gitignore                      # Ignores FIFO pipe ('response'), secrets, .terraform/, tfstate, logs
├── Dockerfile                      # Non-root Debian slim container image with tini and /usr/games in PATH
├── LICENSE                         # Apache License 2.0
├── README.md                       # Complete setup, architecture, and troubleshooting guide
└── wisecow.sh                      # Wisecow Bash HTTP server (port 4499)
```

---

## Prerequisites

- **Local Tools:** Git, Docker Desktop, AWS CLI v2, `kubectl`, `helm`, `terraform`, and WSL2/Linux Bash (on Windows).
- **AWS Account:** Configured credentials (`aws sts get-caller-identity`) with permissions to manage VPC, ECR, EKS, IAM, ACM, and ALB.
- **GitHub Repository:** A **private** GitHub repository under your account, with collaborator access granted to `nyrahul`.
- **Domain Name (for ACM TLS):** A registered domain you control to validate an ACM certificate via DNS. *(See [HTTPS / TLS Configuration](#httpstls-configuration-alb--acm) for alternatives if you do not own a domain.)*

---

## 1. Running Locally (Linux / WSL)

Install runtime packages on Debian/Ubuntu:

```bash
sudo apt update && sudo apt install -y fortune-mod fortunes-min cowsay netcat-openbsd
```

Ensure `/usr/games` is in your `PATH`, make the script executable, and start the server:

```bash
export PATH="/usr/games:${PATH}"
chmod +x wisecow.sh
./wisecow.sh
```

Access the application in a browser or via `curl`:

```bash
curl -i http://127.0.0.1:4499
```

---

## 2. Docker Build & Local Testing

Build the Docker image from the repository root:

```bash
docker build -t wisecow:local .
```

Run the container locally (port `4499`, non-root user UID `10001`, read-only root filesystem with writable `/var/run/wisecow` for the `response` FIFO):

```bash
docker run -d --name wisecow-local \
  --read-only \
  --tmpfs /var/run/wisecow:rw,nosuid,uid=10001,gid=10001 \
  -p 4499:4499 \
  wisecow:local
```

Verify response, user ID, logs, and clean shutdown:

```bash
curl -i http://127.0.0.1:4499
docker exec wisecow-local id
docker logs wisecow-local
docker stop wisecow-local && docker rm wisecow-local
```

---

## 3. AWS Infrastructure Setup (ECR & EKS via Terraform)

> **Cost Warning:** Provisioning Amazon EKS, EC2 nodes, NAT Gateway, and ALB incurs hourly AWS charges. Review `terraform plan` carefully before applying, and run `terraform destroy` when finished testing.

### Step 3.1: Prepare Terraform Variables

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and set github_repository = "<YOUR_GITHUB_USERNAME>/<YOUR_PRIVATE_REPO>"
```

*(Cost tip: Set `enable_nat_gateway = false` in `terraform.tfvars` to place worker nodes in public subnets and eliminate NAT Gateway hourly charges during short assessment runs.)*

### Step 3.2: Initialize, Validate, and Apply

```bash
terraform init
terraform validate
terraform plan
terraform apply
```

Note the Terraform outputs (`ecr_repository_url`, `eks_cluster_name`, `alb_controller_role_arn`, `github_actions_role_arn`).

### Step 3.3: Configure `kubectl`

```bash
aws eks update-kubeconfig --region us-east-1 --name wisecow-eks
kubectl get nodes
```

### Step 3.4: Install AWS Load Balancer Controller (Required for ALB Ingress)

```bash
helm repo add eks https://aws.github.io/eks-charts
helm repo update

# Create ServiceAccount annotated with Terraform's alb_controller_role_arn
kubectl apply -f - <<EOF
apiVersion: v1
kind: ServiceAccount
metadata:
  name: aws-load-balancer-controller
  namespace: kube-system
  annotations:
    eks.amazonaws.com/role-arn: <ALB_CONTROLLER_ROLE_ARN>
EOF

helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=wisecow-eks \
  --set serviceAccount.create=false \
  --set serviceAccount.name=aws-load-balancer-controller
```

---

## 4. Amazon ECR Image Publishing (Manual Bootstrap)

If creating the ECR repository outside Terraform via AWS CLI:

```bash
aws ecr create-repository \
  --repository-name wisecow \
  --image-tag-mutability IMMUTABLE \
  --image-scanning-configuration scanOnPush=true \
  --region us-east-1
```

Authenticate Docker, tag with your Git commit SHA, push, and verify:

```bash
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
GIT_SHA=$(git rev-parse --short HEAD)
ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com/wisecow"

aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.us-east-1.amazonaws.com"

docker build -t "${ECR_URI}:${GIT_SHA}" .
docker push "${ECR_URI}:${GIT_SHA}"

aws ecr list-images --repository-name wisecow --region us-east-1
```

---

## 5. Kubernetes Deployment

Bootstrap the namespace (required once with admin access so CI/CD can stay namespace-scoped):

```bash
kubectl apply -f k8s/namespace.yaml
```

Deploy the Workload and Service (replacing `<AWS_ACCOUNT_ID>` and `<IMAGE_TAG>`):

```bash
sed "s|<AWS_ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com/wisecow:<IMAGE_TAG>|${ECR_URI}:${GIT_SHA}|g" k8s/deployment.yaml | kubectl apply -f -
kubectl apply -f k8s/service.yaml

kubectl get pods,svc,endpoints -n wisecow
```

Validate Kubernetes manifests offline anytime using `kubeconform`:

```bash
docker run --rm -v "$(pwd)/k8s:/k8s:ro" ghcr.io/yannh/kubeconform:latest -summary -strict -verbose /k8s/
```

---

## 6. HTTPS/TLS Configuration (ALB + ACM)

### Standard AWS Production Setup (Requires a Domain You Control)
1. Request a public certificate in **AWS Certificate Manager (ACM)** in `us-east-1` for your domain (e.g., `wisecow.yourdomain.com`) using **DNS validation**.
2. Add the ACM validation CNAME record in Route 53 (or your DNS registrar) until status becomes `Issued`.
3. Update `k8s/ingress.yaml` placeholders (`<ACM_CERTIFICATE_ARN>` and `<APP_DOMAIN>`) and apply:
   ```bash
   sed -e "s|<APP_DOMAIN>|<YOUR_DOMAIN>|g" \
       -e "s|<ACM_CERTIFICATE_ARN>|<YOUR_ACM_ARN>|g" \
       k8s/ingress.yaml | kubectl apply -f -
   ```
4. Wait for the ALB hostname (`kubectl get ingress wisecow -n wisecow`) and create an Alias/CNAME DNS record pointing `<YOUR_DOMAIN>` to the ALB DNS name.
5. Verify HTTPS access and HTTP->HTTPS redirect:
   ```bash
   curl -I http://<YOUR_DOMAIN>
   curl -i https://<YOUR_DOMAIN>
   ```

### Alternatives If You Do Not Own a Custom Domain
- **Option 1 (Recommended for AWS ALB + ACM):** Register a low-cost personal domain (Route 53 / Cloudflare / Namecheap) so ACM can issue a trusted public certificate.
- **Option 2 (No custom domain, NGINX Ingress + `nip.io` / Let's Encrypt):** Replace ALB Ingress with `ingress-nginx` + `cert-manager` using `<ALB-or-NLB-IP>.nip.io` (subject to Let's Encrypt shared-domain rate limits on `nip.io`).
- **Option 3 (Self-signed testing only):** Import a self-signed certificate into ACM or Kubernetes TLS Secret; browsers will show a security warning because it is not trusted by a public CA.

---

## 7. GitHub Actions CI/CD & Private Repo Submission

The workflow at [.github/workflows/ci-cd.yml](.github/workflows/ci-cd.yml) runs on pushes/PRs to `main`:
1. **`validate-and-build`:** Checks Bash syntax (`bash -n`), validates `k8s/` with `kubeconform -strict`, builds the Docker image, and smoke-tests port `4499`.
2. **`deploy-to-eks`** *(push to `main` / manual dispatch)*:
   - Authenticates to AWS via **GitHub OIDC** (`aws-actions/configure-aws-credentials@v4`).
   - Logs in to Amazon ECR (`aws-actions/amazon-ecr-login@v2`), builds, and pushes `<ECR_REGISTRY>/wisecow:${{ github.sha }}`.
   - Updates `kubeconfig` for `wisecow-eks`, applies rendered `k8s/deployment.yaml` + `k8s/service.yaml` (and `k8s/ingress.yaml` if `APP_DOMAIN` & `ACM_CERTIFICATE_ARN` are set), and waits for `kubectl rollout status`.

### Required Private GitHub Repo Setup
1. Create a **private** repository under your GitHub account (e.g., `https://github.com/<YOUR_GITHUB_USERNAME>/wisecow.git`).
2. Under **Settings -> Collaborators**, invite GitHub user `nyrahul`.
3. Update your local remote without touching the upstream `nyrahul/wisecow` repo:
   ```bash
   git remote rename origin upstream
   git remote add origin https://github.com/<YOUR_GITHUB_USERNAME>/wisecow.git
   git push -u origin main
   ```
4. Configure **GitHub Actions Secrets & Variables** (`Settings -> Secrets and variables -> Actions`):
   - **Secret `AWS_ROLE_ARN`:** Terraform output `github_actions_role_arn`
   - **Secret `ACM_CERTIFICATE_ARN`:** *(Optional, for Ingress CI management)* ACM certificate ARN
   - **Variable `AWS_REGION`:** `us-east-1`
   - **Variable `ECR_REPOSITORY`:** `wisecow`
   - **Variable `EKS_CLUSTER_NAME`:** `wisecow-eks`
   - **Variable `K8S_NAMESPACE`:** `wisecow`
   - **Variable `APP_DOMAIN`:** *(Optional, for Ingress CI management)* Your domain name

### Automated Deployment Verification Procedure (Phase 8)
Once AWS infrastructure and GitHub Secrets are configured:
1. Make a small commit (e.g., adding a descriptive label or README/script tweak) and run `git push origin main`.
2. Verify in the GitHub **Actions** tab that `validate-and-build` and `deploy-to-eks` succeed.
3. Verify the new commit-SHA image tag exists in ECR (`aws ecr describe-images --repository-name wisecow`).
4. Verify the rolling update and running image on EKS (`kubectl describe deployment wisecow -n wisecow`).
5. Verify the public HTTPS endpoint (`./scripts/app-health-check.sh --url https://<YOUR_DOMAIN>`).

---

## 8. Bash Automation Scripts

### A. System Health Monitoring (`scripts/system-health.sh`)
Reports CPU, memory, disk usage, system uptime, load average, and top processes with configurable thresholds (`0` = healthy, `1` = threshold breached, `2` = error):

```bash
chmod +x scripts/system-health.sh
./scripts/system-health.sh
./scripts/system-health.sh -c 75 -m 80 -d 85 -n 5 -l /tmp/system-health.log
```

*Platform note:* Designed for Linux and WSL2 (reads `/proc/stat`, `/proc/meminfo`, `/proc/loadavg`, `df`, and `ps`). Under WSL2, `/` reflects the WSL virtual disk, while Windows drives appear under `/mnt/c`.

### B. Application Health Checker (`scripts/app-health-check.sh`)
Checks HTTP/HTTPS availability with configurable timeout, retries, expected status code, and diagnostic logging (`0` = healthy, `1` = failed, `2` = invalid input):

```bash
chmod +x scripts/app-health-check.sh
./scripts/app-health-check.sh -H 127.0.0.1 -p 4499 -t 5 -r 3 -d 2
./scripts/app-health-check.sh --url https://<YOUR_DOMAIN>/ -e 200 -t 5 -r 3
```

---

## 9. Troubleshooting

| Issue | Likely Cause | Fix |
| :--- | :--- | :--- |
| `/usr/bin/env: 'bash\r': No such file or directory` | Windows `CRLF` line endings in `.sh` files | Enforce `.gitattributes` (`eol=lf`), normalize locally, and keep `sed -i 's/\r$//'` in `Dockerfile`. |
| Container request hangs / `No fortunes found` | `fortune-mod` installed without `fortunes-min` quote database | Ensure both `fortune-mod` and `fortunes-min` are installed in `Dockerfile`. |
| `nc: invalid option -- 'N'` | Incompatible Netcat variant (e.g., GNU/BusyBox instead of OpenBSD) | Install `netcat-openbsd` in `Dockerfile`. |
| `cowsay: command not found` | `/usr/games` missing from `$PATH` | Keep `ENV PATH="/usr/games:${PATH}"` in `Dockerfile`. |
| `mkfifo: cannot create fifo 'response': Read-only file system` | Non-root / read-only rootfs cannot write to working directory | Mount Kubernetes `emptyDir` at `/var/run/wisecow` (matches `WORKDIR` in `Dockerfile`). |
| Strict HTTP client or ALB health check fails (`ResponseStatusLine`) | Original `HTTP/1.1 200` lacked `OK` reason phrase and CRLF headers | `wisecow.sh` now emits `HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n`. |

---

## 10. Cleanup & Cost Control

To stop all hourly AWS charges once assessment verification and screenshots are complete:

```bash
# 1. Delete Kubernetes Ingress first so AWS Load Balancer Controller deletes the ALB cleanly
kubectl delete -f k8s/ingress.yaml --ignore-not-found
kubectl delete -f k8s/ --ignore-not-found

# 2. Destroy all Terraform-managed AWS resources (EKS, EC2 nodes, NAT Gateway, VPC, ECR, IAM)
cd terraform
terraform destroy
```

Verify in the AWS Console (or via `aws eks list-clusters`, `aws ec2 describe-nat-gateways`, `aws elbv2 describe-load-balancers`) that no clusters, worker nodes, NAT Gateways, or ALBs remain active.

---

## Submission & Evidence Checklist

- [x] `Dockerfile` and `.dockerignore` created and tested locally (non-root, read-only rootfs, port `4499`)
- [x] `k8s/` manifests (`namespace.yaml`, `deployment.yaml`, `service.yaml`, `ingress.yaml`) validated with `kubeconform -strict`
- [x] `terraform/` EKS + VPC + ECR + ALB IRSA + GitHub OIDC configuration validated (`terraform validate` & `terraform plan`)
- [x] `.github/workflows/ci-cd.yml` OIDC CI/CD pipeline created and YAML-validated
- [x] `scripts/system-health.sh` and `scripts/app-health-check.sh` created and tested (success & failure scenarios)
- [ ] Private GitHub repository created and shared with `nyrahul`
- [ ] `terraform apply` executed and AWS Load Balancer Controller installed
- [ ] Custom domain + ACM TLS certificate applied and verified in browser (`https://`)
- [ ] Automated push-to-`main` CI/CD deployment verified with screenshots/logs
- [ ] Cleanup (`terraform destroy`) performed after evaluation
