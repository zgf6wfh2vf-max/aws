# AWS learning project

I build and destroy a small AWS environment from code to learn cloud infrastructure hands-on. Everything is defined in OpenTofu and configured with Ansible. I rebuild it at the start of a session and destroy it at the end, so nothing runs when I am not using it.

I started this project to close a gap in cloud experience. My background is on-premises infrastructure, so the notes below compare each AWS part with its on-premises equivalent where that helps.

## Contents

- Overview
- Architecture
- Repository layout
- Prerequisites
- Build, use and destroy
- Cost controls
- Security choices
- Decisions
- Fixed findings
- Known limitations
- Progress

## Glossary

| Term | Meaning |
|---|---|
| VPC | Virtual Private Cloud. A private network in AWS, like a site network with its own address range. |
| AZ | Availability Zone. One or more separate data centres inside a region. |
| IGW | Internet gateway. Connects a VPC to the internet. |
| NAT gateway | Lets servers with no public address reach the internet. Charged by the hour. Not used here. |
| IAM | Identity and Access Management. AWS users, roles and permissions. |
| IMDS | Instance Metadata Service. The address inside an EC2 server where it gets its temporary credentials. |
| SSM | AWS Systems Manager. Session Manager is the part that gives shell access. |
| EKS | Elastic Kubernetes Service. AWS runs the Kubernetes control plane; I supply the nodes. |
| CNI | Container Network Interface. The plugin that gives each pod an IP address. |
| Auto Scaling group | An AWS service that keeps a set number of EC2 instances running and replaces any that fail. |
| Node group | A set of EC2 worker nodes that EKS builds, joins to the cluster and replaces. It runs as an Auto Scaling group. |
| DaemonSet | A Kubernetes workload that runs one pod on every node. |
| EKS add-on | A cluster component, such as the VPC CNI, that EKS installs, versions and updates. |
| HPA | HorizontalPodAutoscaler. Adds or removes pods based on measured CPU. |
| State | OpenTofu's record of what it created, kept in S3. |
| OIDC | OpenID Connect. A standard for signed identity tokens. GitHub issues one to each workflow run, and AWS can trust it. |
| STS | AWS Security Token Service. Swaps a trusted identity for temporary AWS credentials. |

## Architecture

```mermaid
flowchart TB
    laptop["My laptop<br/>OpenTofu, Ansible, kubectl"]
    ssm["Session Manager<br/>AWS service"]
    s3["S3 transfer bucket<br/>files expire after 1 day"]
    eks["EKS control plane<br/>run by AWS"]

    subgraph vpc["VPC 10.20.0.0/16"]
        igw["Internet gateway"]
        rt["Route table<br/>0.0.0.0/0 to internet gateway"]
        subgraph a["public-a 10.20.1.0/24, eu-north-1a"]
            server["learning-server<br/>t3.micro, Amazon Linux 2023<br/>no inbound rules"]
            enia["EKS network interface"]
            nodea["EKS node<br/>t3.small"]
        end
        subgraph b["public-b 10.20.2.0/24, eu-north-1b"]
            enib["EKS network interface"]
            nodeb["EKS node<br/>t3.small"]
        end
    end

    rt --> igw
    laptop -->|"HTTPS to AWS APIs"| ssm
    laptop -->|"upload, presigned URLs"| s3
    laptop -->|"kubectl over HTTPS"| eks
    server -->|"SSM agent, outbound 443"| ssm
    server -->|"download by presigned URL"| s3
    eks --- enia
    eks --- enib
    enia --- nodea
    enib --- nodeb
```

Every arrow that touches the server points outwards: nothing connects in to it. The SSM agent on the server makes an outbound HTTPS connection to AWS, and my sessions and Ansible runs travel over that connection.

The EKS nodes are different. The control plane reaches them through the EKS network interfaces in each subnet, for example when I run `kubectl logs`. The node group has one node in each zone.

| Part | What it is | On-premises comparison |
|---|---|---|
| VPC and subnets | One network, two subnets in different zones | A site network with two VLANs in separate server rooms |
| Route table | Sends non-local traffic to the internet gateway | The default route on a router |
| Security group | Stateful firewall on the server: no inbound, HTTPS outbound only | A host firewall with a default-deny inbound policy |
| IAM role and instance profile | The server's identity, with temporary credentials | A service account, without a stored password |
| Session Manager | Shell access with no SSH port open | A jump host, without the jump host |
| EKS cluster | Kubernetes control plane run by AWS | The control-plane servers of a self-built cluster |
| EKS managed node group | Two worker nodes that EKS builds from its own image and joins to the cluster | Worker VMs built from a template, then joined with `kubeadm join` |
| VPC CNI | Gives each pod a real address from the subnet | An overlay network, where pod addresses exist only inside the cluster |

## Repository layout

| Path | Purpose |
|---|---|
| `infra/versions.tf` | OpenTofu version, AWS provider version, and the S3 backend for state |
| `infra/network.tf` | VPC, two public subnets, internet gateway, route table and associations |
| `infra/security.tf` | Security group for the server: no inbound, HTTPS outbound |
| `infra/iam.tf` | Server role with `AmazonSSMManagedInstanceCore`, and its instance profile |
| `infra/server.tf` | Latest Amazon Linux 2023 image lookup, the server, and the `server_id` output |
| `infra/ansible.tf` | Private S3 bucket that Ansible uses to move files, with a one-day expiry rule |
| `infra/eks-iam.tf` | EKS cluster role and node role, with their policy attachments |
| `infra/eks.tf` | The EKS cluster, Kubernetes 1.37, API authentication mode, standard support upgrade policy |
| `infra/eks-addons.tf` | EKS add-ons managed in code: VPC CNI with network policy enforcement on, and Metrics Server |
| `infra/eks-nodes.tf` | Managed node group: 2 × `t3.small` On-Demand nodes across both subnets, Amazon Linux 2023 |
| `infra/.terraform.lock.hcl` | Locks the exact provider build so every run uses the same one |
| `charts/hello/` | Helm chart for a small nginx web page: Deployment, Service, ConfigMap, HPA, PodDisruptionBudget, NetworkPolicy and Ingress. It started in my local k3d lab. |
| `ci/versions.tf` | Same providers and state bucket as `infra`, with its own state key, `ci/terraform.tfstate` |
| `ci/github-oidc.tf` | IAM OIDC provider for GitHub, the `learning-github-actions` role that only `main` and pull requests in this repository can assume, and its read-only and state-lock permissions |
| `ci/.terraform.lock.hcl` | Provider lock for `ci` |
| `.github/workflows/aws-signin.yml` | Manual test workflow: signs in to AWS with OIDC and prints the assumed role |
| `.github/workflows/tofu-plan.yml` | Runs `tofu plan` for `infra` on every push to `main` and every pull request into `main`, and prints only the summary line |
| `ansible/ansible.cfg` | Makes the dynamic inventory the default, so `-i` is not needed |
| `ansible/inventory.aws_ec2.yml` | Dynamic inventory: finds the running server by its Name tag |
| `ansible/group_vars/servers.yml` | How to connect: SSM, region, transfer bucket, profile, Python path |
| `ansible/site.yml` | The playbook. Installs git. |

The state bucket was created separately at the start of the project. It is not managed by this configuration, so destroying `infra` never deletes it.

`ci` is never destroyed. The workflow needs its role whenever I push, including when nothing else is built. Its resources are IAM only, which costs nothing. It has its own state key, so a destroy in `infra` cannot touch it.

Files that must never be committed: `terraform.tfstate`, `*.tfplan` and `.terraform/`.

## Prerequisites

| Tool | Version I use | Notes |
|---|---|---|
| AWS CLI | 2.40.0 | Installed by me after checking its GPG signature |
| OpenTofu | 1.10 or later | Required by `versions.tf` |
| AWS provider | 6.x | Locked in `.terraform.lock.hcl` |
| Session Manager plugin | latest | Installed from the AWS `.deb` after checking its GPG signature |
| ansible-core | 2.20.1 | |
| amazon.aws collection | 12.1.0 | Installed in `~/.ansible/collections` |
| boto3 | 1.40.72 | |
| kubectl | any recent | For the EKS cluster |

### Credentials

I sign in with `aws login`, which gives temporary credentials. There are no access keys.

boto3 1.40 cannot read the `aws login` session directly, so Ansible uses a second profile in `~/.aws/config` that asks the AWS CLI for the same credentials:

```ini
[profile tools]
credential_process = <path to aws> configure export-credentials --profile default --format process
region = eu-north-1
```

## Build, use and destroy

Sign in. This opens a browser, so run it in a normal terminal:

```bash
aws login --region eu-north-1
aws sts get-caller-identity --query Arn --output text
```

Build from a saved plan, so the apply does exactly what the plan showed:

```bash
cd infra
tofu plan -out infra.tfplan
tofu apply infra.tfplan
rm infra.tfplan
```

Use the server. Wait a minute or two after the build for the SSM agent to register:

```bash
aws ssm start-session --target <server_id>
cd ../ansible
ansible servers -m ansible.builtin.ping
ansible-playbook site.yml
```

Use the cluster. Keep its kubeconfig separate from any local cluster:

```bash
aws eks update-kubeconfig --region eu-north-1 --name learning-eks --kubeconfig ~/.kube/learning-eks
kubectl --kubeconfig ~/.kube/learning-eks get nodes -L topology.kubernetes.io/zone
kubectl --kubeconfig ~/.kube/learning-eks get pods -A -o wide
```

Expect 2 nodes in `Ready`, one in each zone, and 6 pods in `Running`: `aws-node` and `kube-proxy` on each node, and 2 CoreDNS pods.

Deploy the Helm chart in `charts/hello`, run from the repository root. Its image, `nginxinc/nginx-unprivileged`, comes from Docker Hub, which the nodes reach through the internet gateway:

```bash
helm --kubeconfig ~/.kube/learning-eks install hello charts/hello \
  --namespace hello --create-namespace --wait
kubectl --kubeconfig ~/.kube/learning-eks -n hello get deploy,pods,svc,hpa,ingress,networkpolicy,pdb -o wide
```

`--wait` makes Helm report success only when the pods are ready, not just when the API has accepted the objects. The destroy removes the release with the cluster, so there is no separate uninstall.

Test whether the NetworkPolicy is enforced. The policy allows only Traefik pods, so this test pod should be refused:

```bash
kubectl --kubeconfig ~/.kube/learning-eks -n hello run nettest --restart=Never \
  --image=busybox:1.36 -- wget -qO- -T 5 http://hello-hello
kubectl --kubeconfig ~/.kube/learning-eks -n hello logs nettest
```

HTML in the logs means the policy is not enforced. `download timed out` means the request was blocked.

A timeout alone could also come from a DNS or network fault. To prove the policy is the cause, run a control test from a pod the policy allows. It should get the page:

```bash
kubectl --kubeconfig ~/.kube/learning-eks -n kube-system run nettest-allowed --restart=Never \
  --labels=app.kubernetes.io/name=traefik --image=busybox:1.36 -- wget -qO- -T 5 http://hello-hello.hello
kubectl --kubeconfig ~/.kube/learning-eks -n kube-system logs nettest-allowed
```

Check that Metrics Server works and the HPA has figures:

```bash
kubectl --kubeconfig ~/.kube/learning-eks top nodes
kubectl --kubeconfig ~/.kube/learning-eks -n hello get hpa
```

### GitHub Actions sign-in

The workflow in `.github/workflows/aws-signin.yml` runs only from the **Run workflow** button. It tests sign-in on its own. The plan workflow signs in the same way on every push. It needs the role ARN in a repository secret named `AWS_ROLE_ARN`. The ARN contains the account ID, which is why it is a secret and not written in the file. Get it with:

```bash
aws iam get-role --role-name learning-github-actions --query Role.Arn --output text
```

A successful run prints `assumed-role/learning-github-actions/GitHubActions`. The step prints only that part of the ARN, so the account ID stays out of the log.

```mermaid
sequenceDiagram
    participant W as GitHub workflow
    participant G as GitHub token service
    participant S as AWS STS
    W->>G: Request an ID token
    G-->>W: Signed token naming the repository, and the branch or pull request
    W->>S: AssumeRoleWithWebIdentity with the token and role ARN
    S->>S: Check the signature, audience and sub against the role's trust policy
    S-->>W: Temporary credentials, about 1 hour
```

No access key exists at any point. The credentials expire on their own.

### CI plan

`.github/workflows/tofu-plan.yml` runs on every push to `main`, on every pull request into `main`, and from the **Run workflow** button. The steps:

| Step | Detail |
|---|---|
| Check out | `actions/checkout` `v7.0.1`, locked to its commit |
| Sign in | `aws-actions/configure-aws-credentials` `v6.3.3`, locked to its commit |
| Install OpenTofu | `opentofu/setup-opentofu` `v2.0.2`, locked to its commit. Version 1.13.2, the same as on my laptop. The action checks the download against the release's SHA-256 sums. The wrapper is off, so plan output is not captured as step outputs. |
| `tofu init` | Installs the provider version in `infra/.terraform.lock.hcl` and connects to the S3 state |
| `tofu plan` | Writes all output to a file on the runner. Prints only the `Plan:` or `No changes` line. On failure, prints only lines that start with `Error`. |

With `infra` destroyed, the expected line is `Plan: 26 to add, 0 to change, 0 to destroy.` Any other result while nothing is built means something changed outside the code.

Each step's inputs were read from the action's own `action.yml` at the locked commit before use.

On a pull request, the plan shows what `main` would look like after the merge. GitHub creates a trial merge of the branch into `main`, and the workflow checks that out, not the branch alone. The result appears as a check on the pull request, before anything is merged.

Tested with pull request #1:

| Step | Runs observed | Trigger |
|---|---|---|
| Push the branch `plan-on-pr` | 0 | `push` covers only `main` |
| Open the pull request into `main` | 1, green, `Plan: 26 to add` | `pull_request` |
| Merge | 1, green, `Plan: 26 to add` | `push` to `main`, from the merge commit |

A pull request run cannot match the `main` value of `sub`, so the green run also confirms the pull request value.

Destroy, then check that nothing billable is left:

```bash
cd ../infra
tofu plan -destroy -out destroy.tfplan
tofu apply destroy.tfplan
rm destroy.tfplan ~/.kube/learning-eks
aws eks list-clusters --region eu-north-1 --query clusters --output text
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId' --output text
aws autoscaling describe-auto-scaling-groups --region eu-north-1 \
  --query 'AutoScalingGroups[].AutoScalingGroupName' --output text
```

All three checks print nothing when the environment is gone. The instance and Auto Scaling group checks matter because OpenTofu never created those: EKS did, so they are not in the state file.

### Measured timings

| Step | Time |
|---|---|
| EKS cluster create | 7m 14s, 8m 3s, 7m 23s, 8m 13s (four runs) |
| EKS node group create | 2m 28s, 1m 17s, 1m 48s (three runs), after the cluster is active |
| VPC CNI add-on create | 8s, in parallel with the node group |
| Metrics Server add-on create | 45s, after the node group |
| Full apply with nodes | 10m 52s and 9m 0s. With add-ons: 11m 3s |
| EKS node group delete | 8m 13s and 8m 12s (two runs) |
| EKS cluster delete | 1m 44s, 1m 31s, 2m 8s, 2m 0s (four runs) |
| Internet gateway delete | 6m 41s with nodes, against about 1s without. Inferred cause: the gateway cannot detach while the nodes still hold public addresses, so it waits for them to terminate. |
| Full destroy with nodes | 9m 58s and 10m 45s. With add-ons: 10m 30s |
| Server create | about 13s |
| S3 lifecycle rule create | about 1 minute |

## Cost controls

- The account is on the AWS Free plan, which runs on credits. I check the balance with `aws freetier get-account-plan-state --region us-east-1`.
- An AWS Budgets cost budget, `LearningBudgets`, has a limit of $20 a month. It sends alerts when actual cost goes over 50% ($10) and 100% ($20) of that limit.
- There is no NAT gateway. The server has a public address in a public subnet instead.
- The server is `t3.micro` with CPU credits set to `standard`, so it cannot run up extra CPU charges.
- I destroy everything at the end of each session and check that nothing is left.
- EKS costs $0.10 per cluster per hour on standard support (AWS published price). Old Kubernetes versions on extended support cost $0.60 per hour, so I use a version on standard support.
- The node group is fixed at 2 nodes (minimum, desired and maximum all 2), so it cannot scale up and add cost. Each node also has a 20 GiB disk.
- The cluster's upgrade policy is set to `STANDARD`. When a version leaves standard support, AWS upgrades the cluster instead of moving it to extended support at $0.60 an hour. Without this setting the default is `EXTENDED`.

Measured cost: one session with the server and transfer bucket reduced the credit balance by about half a cent. The figure comes from the credit balance before and after, which AWS reports rounded to two decimal places.

Between 27 November and 14 December 2026 the balance fell from $139.995384 to $139.979413, about 1.6 cents. That period included about 9 minutes of an EKS cluster with no nodes, which at $0.10 an hour is $0.015. The link between the two is inferred: the balance is one figure, not a breakdown by service.

## Security choices

| Choice | Why |
|---|---|
| No access keys, no root keys | `aws login` gives short-lived credentials. Nothing long-lived can leak. |
| No inbound rules on the server | Session Manager connects outbound, so there is no SSH port to attack. |
| HTTPS-only egress | The server needs only Session Manager and package downloads. OpenTofu removes the default allow-all outbound rule. |
| IMDSv2 required (`http_tokens = "required"`) | Credentials can only be read with a session token, which blocks a common server-side request forgery attack. |
| Encrypted root disk | Uses the AWS-managed `aws/ebs` key. |
| Least-privilege server role | Only `AmazonSSMManagedInstanceCore`. Ansible's S3 transfers use presigned URLs signed on my laptop, so the server needs no S3 permission. |
| Transfer bucket locked down | All public access blocked, files expire after one day. |
| Separate EKS roles | The cluster role is trusted by `eks.amazonaws.com`. The node role is trusted by `ec2.amazonaws.com`. AWS does not allow the node role to be the role that created the cluster. |
| ECR pull-only for nodes | Nodes can download images but cannot push or delete them. |
| EKS API authentication mode | Access is granted with access entries through the EKS API, not the older `aws-auth` ConfigMap, which can lock everyone out if mistyped. |
| Account ID kept out of the repository | It appears only in local files and command output. |
| GitHub Actions signs in with OIDC | No access key is stored in GitHub. The trust policy requires the audience `sts.amazonaws.com` and one of two exact `sub` values for this repository: `main`, or a pull request. Without the `sub` check, any GitHub repository could assume the role. Tested both ways: a run on `main` signed in, and the same workflow run on a branch called `oidc-control-test` failed with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. The branch appears only in `sub`, so the `sub` check caused the refusal. |
| `sub` uses numeric IDs | GitHub documents that repositories created after 15 July 2026 use `repo:OWNER@OWNER-ID/REPO@REPO-ID:ref:refs/heads/main`. IDs never change, so a renamed or reused account name cannot match. The pull request value ends in `:pull_request` instead of the branch. |
| Pull requests from forks | The pull request `sub` names the target repository, not where the pull request came from. A pull request from a fork carries the same value as one from my own branch, so the trust policy cannot tell them apart. GitHub keeps forks out: it passes no secrets to runs from forks, so they have no role ARN, and their `GITHUB_TOKEN` is read-only. `id-token: write` is one of that token's permissions, so I infer that they cannot request an OIDC token. GitHub's documentation does not state this directly. The workflow uses `pull_request`, never `pull_request_target`, which runs with the repository's secrets. The fork case is not tested. |
| CI role can read, not change | AWS managed `ReadOnlyAccess`, so `tofu plan` can refresh every resource and read the state. An inline policy, `tofu-state-lock`, allows `s3:PutObject` and `s3:DeleteObject` on one key only: `infra/terraform.tfstate.tflock`. CI can take the plan lock but cannot overwrite the state file. |
| Plan output kept out of public logs | The repository is public, so anyone can read the Actions logs. A plan of a built environment shows ARNs containing the account ID, plus addresses and resource IDs. The CI plan will print only its summary line. |
| Workflow action locked to a commit | `aws-actions/configure-aws-credentials` is referenced by the commit hash of `v6.3.3`, with the version in a comment. A tag can be moved to new code. A commit hash cannot. To find a release's commit, run `git ls-remote --tags` on the action's repository. If a tag also has a line ending in `^{}`, it is annotated, and the `^{}` line holds the commit. |
| Public repository checked | After making the repository public, I searched the whole history: the account ID appears in 0 lines of any commit, and no state or plan file was ever committed. The workflows run on `push` to `main`, on pull requests into `main`, and from the **Run workflow** button. Pushing and the button need write access. Pull requests from forks are covered in the row above. |
| Downloads verified | The AWS CLI and Session Manager plugin were checked with GPG against the fingerprint AWS publishes. |

## Decisions

**Saved plans.** I apply a saved plan file, not a fresh `tofu apply`. A fresh apply makes a new plan, which could differ from the one I reviewed. OpenTofu refuses a saved plan that has gone stale.

**Remote state with locking.** State lives in S3 with `use_lockfile`, so two runs cannot change it at once. Each project has its own state key, so destroying one project cannot touch another.

**Session Manager instead of SSH.** No inbound port, no key pairs, and every session goes through IAM. The alternative was SSH with a key and a security group rule for my address, which changes at home.

**Public subnet instead of NAT gateway or VPC endpoints.** The SSM agent needs outbound HTTPS. A NAT gateway or endpoints would keep the server private but charge by the hour. With no inbound rules, a public address gives an attacker nothing to connect to.

**Dynamic inventory.** The instance ID changes on every rebuild. The `aws_ec2` inventory asks AWS for the running server tagged `learning-server`, so no ID is stored in the repository.

**Separate rule resources.** Security group rules are separate resources (`aws_vpc_security_group_egress_rule`), which are easier to change one at a time than rules inside the group.

**`for_each` for policy attachments.** Each attachment is keyed by its policy ARN. Removing one policy from the list destroys only that attachment. With `count`, the remaining items would be renumbered and OpenTofu would show changes to attachments that had not changed.

**`depends_on` on the EKS cluster.** Nothing in the cluster refers to the policy attachment, so OpenTofu would not know the order. Without it, the permissions could be removed before EKS has cleaned up what it created in the VPC.

**Managed node group, fixed at 2 nodes.** EKS builds, joins and replaces the nodes, so I do not maintain a node image or a join process. Minimum, desired and maximum are all 2, which gives one node per zone and a predictable cost. `ami_type` and `capacity_type` are set even where they match the default, so the code records the choice. On-Demand, not Spot, because AWS can take Spot capacity back at short notice.

**`depends_on` on the node group.** For the same reason as the cluster. The provider documentation says the role permissions must exist before the node group is created and still exist when it is deleted, or EKS cannot properly delete the instances and network interfaces.

**Take over only the add-on that needs a setting.** EKS installs the VPC CNI, kube-proxy and CoreDNS itself when `bootstrap_self_managed_addons` is `true`, the default. Setting it to `false` would put all three in code, but the provider documentation says changing it forces a new cluster. Instead, `aws_eks_addon` takes over the VPC CNI with `resolve_conflicts_on_create = "OVERWRITE"`, which lets EKS replace the settings it created. No `addon_version` is set. On the first run EKS chose `vpc-cni` `v1.23.3-eksbuild.2` and `metrics-server` `v0.9.1-eksbuild.2`.

**Metrics Server waits for the nodes.** It is a Deployment, so its pods need nodes, and `depends_on` makes OpenTofu create it after the node group. The VPC CNI is a DaemonSet, which needs no pods when there are no nodes, so it is created in parallel with the node group. Metrics Server is a community add-on: AWS validates it for version compatibility but does not build it.

**Node size `t3.small`.** Maximum pods per node = interfaces × (IPs per interface − 1) + 2. From `aws ec2 describe-instance-types`: `t3.small` has 3 interfaces with 4 IPs each, giving 11 pods. `t3.micro` has 2 with 2, giving 4, which the system pods would mostly fill.

**Separate `ci` state.** The OIDC role must outlive each session's destroy. Putting it in `ci` with its own state key keeps it out of `infra`'s destroy. Copying `versions.tf` from `infra` without changing the key would have pointed both at the same state. With `infra` destroyed, that plan would have looked harmless, and the next `infra` apply would have deleted the OIDC resources.

**No thumbprint.** `thumbprint_list` is left out. The provider documentation says AWS checks GitHub's certificate against its own library of trusted certificate authorities, and ignores any thumbprint for GitHub.

## Fixed findings

| Finding | Evidence before | Fix | Evidence after |
|---|---|---|---|
| NetworkPolicy accepted but not enforced on a new cluster. The `aws-node` pods ran 2 containers, one of them the policy agent, so the agent being present did not mean enforcement was on. | A pod the policy does not allow fetched the page through the Service. | VPC CNI add-on with `"enableNetworkPolicy": "true"` | The same pod got `download timed out`. A control pod the policy allows got the page, so the network works and the policy is the cause. |
| GitHub warned that the locked `configure-aws-credentials` commit targets Node.js 20 and was being forced onto Node.js 24. | The warning in the run's annotations | Moved to the commit of `v6.3.3`, after checking the tag was lightweight | The run went green with no warning, using the same inputs. |
| HPA showed `cpu: <unknown>/50%` and could not scale. EKS does not install Metrics Server by default (AWS documentation). | `kubectl get hpa` | Metrics Server add-on | `kubectl top nodes` works and the HPA shows `cpu: 2%/50%`. The percentage is of each pod's CPU request, not of the node. |

## Known limitations

- The EKS API endpoint is public and open to all addresses (`0.0.0.0/0`, the default). Access still needs a valid IAM identity with an access entry. I plan to restrict it.
- `AmazonEKS_CNI_Policy` is on the node role, so every pod on a node can use it. AWS recommends a role for the CNI's own service account instead. I plan to move it.
- An Ansible run with no matching hosts exits with code 0. A pipeline would report success with nothing configured, so Stage 4 needs a check that the `servers` group is not empty.
- The `amazon.aws` inventory plugin prints a deprecation warning about the `tags` host variable. It comes from the plugin, not from my files.
- The chart's Ingress gets no address, because the cluster has no ingress controller. An AWS load balancer is charged by the hour. `kubectl port-forward` is the free alternative, not yet tested on this cluster.
- The chart is installed by hand with `helm install`, not from code.
- The sign-in action prints the role's unique ID (`AROA...`) in the public log. It is not the account ID. My roles' unique IDs all share the same prefix, so part of it appears to be tied to the account. Whether the account ID can be decoded from it is unverified. AWS does not treat account IDs as secret.
- An `Error` line from a failed CI plan could include an ARN with the account ID.
- The CI role's `ReadOnlyAccess` can read any S3 object in the account, including state files, which can hold resource details. It was chosen for simplicity. Narrowing it to the Describe and Get calls the code needs, plus the state key, is planned.
- Both CoreDNS pods can land on the same node. After a `rollout restart` both moved to the `eu-north-1b` node. The add-on spreads its pods by preference, not by requirement. Fixing this means managing CoreDNS as an `aws_eks_addon` with its own configuration.
- The nodes are in public subnets and get public addresses. I have not yet reviewed the security group rules that EKS applies to them.

## Progress

| Stage | Content | Status |
|---|---|---|
| 1 | Account, guardrails, budget alerts, state bucket | Done |
| 2 | VPC, server, Session Manager, Ansible | Done |
| 3 | EKS cluster, node group, Helm chart | Cluster, nodes and add-ons done. Network policy enforced and HPA working, both tested. Helm chart deployed by hand. |
| 4 | GitHub Actions with OIDC, no stored keys | Sign-in works from `main` and is refused from other branches, both tested. `tofu plan` runs in CI on every push to `main` and every pull request into `main`, with summary-only output. Next: a CI apply decision. |
| 5 | CloudWatch monitoring, timed destroy and rebuild | Not started |
| 6 | Write-up | Not started |

After Stage 6: AWS Certified Solutions Architect – Associate.
