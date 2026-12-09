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
| State | OpenTofu's record of what it created, kept in S3. |

## Architecture

```text
                Internet
                    |
             Internet gateway
                    |
  VPC 10.20.0.0/16  |  route table: 0.0.0.0/0 -> internet gateway
  +-----------------+-------------------------------------+
  |                                                       |
  |  public-a 10.20.1.0/24       public-b 10.20.2.0/24    |
  |  eu-north-1a                 eu-north-1b              |
  |  +-------------------+                                |
  |  | learning-server   |                                |
  |  | t3.micro, AL2023  |                                |
  |  | no inbound rules  |                                |
  |  +-------------------+                                |
  |                                                       |
  |  EKS cluster learning-eks: network interfaces in      |
  |  both subnets. Control plane is run by AWS.           |
  +-------------------------------------------------------+

  Laptop --(HTTPS to AWS APIs)--> Session Manager <--(agent, outbound 443)-- server
  Laptop --(Ansible over SSM, files via S3 transfer bucket)--> server
```

The diagram shows that nothing connects in to the server. The SSM agent on the server makes an outbound HTTPS connection to AWS, and my sessions and Ansible runs travel over that connection.

| Part | What it is | On-premises comparison |
|---|---|---|
| VPC and subnets | One network, two subnets in different zones | A site network with two VLANs in separate server rooms |
| Route table | Sends non-local traffic to the internet gateway | The default route on a router |
| Security group | Stateful firewall on the server: no inbound, HTTPS outbound only | A host firewall with a default-deny inbound policy |
| IAM role and instance profile | The server's identity, with temporary credentials | A service account, without a stored password |
| Session Manager | Shell access with no SSH port open | A jump host, without the jump host |
| EKS cluster | Kubernetes control plane run by AWS | The control-plane servers of a self-built cluster |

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
| `infra/eks.tf` | The EKS cluster, Kubernetes 1.37, API authentication mode |
| `infra/.terraform.lock.hcl` | Locks the exact provider build so every run uses the same one |
| `ansible/ansible.cfg` | Makes the dynamic inventory the default, so `-i` is not needed |
| `ansible/inventory.aws_ec2.yml` | Dynamic inventory: finds the running server by its Name tag |
| `ansible/group_vars/servers.yml` | How to connect: SSM, region, transfer bucket, profile, Python path |
| `ansible/site.yml` | The playbook. Installs git. |

The state bucket was created separately at the start of the project. It is not managed by this configuration, so destroying `infra` never deletes it.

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
kubectl --kubeconfig ~/.kube/learning-eks get nodes
```

Destroy, then check that nothing billable is left:

```bash
cd ../infra
tofu plan -destroy -out destroy.tfplan
tofu apply destroy.tfplan
rm destroy.tfplan ~/.kube/learning-eks
aws eks list-clusters --region eu-north-1 --query clusters --output text
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId' --output text
```

Both checks print nothing when the environment is gone.

### Measured timings

| Step | Time |
|---|---|
| EKS cluster create | 7m 14s |
| EKS cluster delete | 1m 44s |
| Server create | about 13s |
| S3 lifecycle rule create | about 1 minute |

## Cost controls

- The account is on the AWS Free plan, which runs on credits. I check the balance with `aws freetier get-account-plan-state --region us-east-1`.
- An AWS Budgets cost budget, `LearningBudgets`, has a limit of $20 a month. It sends alerts when actual cost goes over 50% ($10) and 100% ($20) of that limit.
- There is no NAT gateway. The server has a public address in a public subnet instead.
- The server is `t3.micro` with CPU credits set to `standard`, so it cannot run up extra CPU charges.
- I destroy everything at the end of each session and check that nothing is left.
- EKS costs $0.10 per cluster per hour on standard support (AWS published price). Old Kubernetes versions on extended support cost $0.60 per hour, so I use a version on standard support.

Measured cost: one session with the server and transfer bucket reduced the credit balance by about half a cent. The figure comes from the credit balance before and after, which AWS reports rounded to two decimal places.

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

**Node size `t3.small`.** Maximum pods per node = interfaces × (IPs per interface − 1) + 2. From `aws ec2 describe-instance-types`: `t3.small` has 3 interfaces with 4 IPs each, giving 11 pods. `t3.micro` has 2 with 2, giving 4, which the system pods would mostly fill.

## Known limitations

- The EKS API endpoint is public and open to all addresses (`0.0.0.0/0`, the default). Access still needs a valid IAM identity with an access entry. I plan to restrict it.
- `AmazonEKS_CNI_Policy` is on the node role, so every pod on a node can use it. AWS recommends a role for the CNI's own service account instead. I plan to move it.
- An Ansible run with no matching hosts exits with code 0. A pipeline would report success with nothing configured, so Stage 4 needs a check that the `servers` group is not empty.
- The `amazon.aws` inventory plugin prints a deprecation warning about the `tags` host variable. It comes from the plugin, not from my files.

## Progress

| Stage | Content | Status |
|---|---|---|
| 1 | Account, guardrails, budget alerts, state bucket | Done |
| 2 | VPC, server, Session Manager, Ansible | Done |
| 3 | EKS cluster, node group, Helm chart | Cluster done (no nodes yet) |
| 4 | GitHub Actions with OIDC, no stored keys | Not started |
| 5 | CloudWatch monitoring, timed destroy and rebuild | Not started |
| 6 | Write-up | Not started |

After Stage 6: AWS Certified Solutions Architect – Associate.
