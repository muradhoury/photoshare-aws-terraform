# PhotoShare | AWS Infrastructure with Terraform

**Infrastructure as Code · AWS · Linux · Security · Observability**

A hands-on cloud engineering project that recreates the infrastructure for a photo-sharing application using Terraform. The lab provisions a load-balanced web tier, a private PostgreSQL database, encrypted object storage, and CPU-driven Auto Scaling. It builds on a previous manual AWS deployment and demonstrates infrastructure automation, troubleshooting and operational validation.

## Project 3 | GitHub Actions deployment and teardown

On December 17, 2026, I used GitHub Actions to deploy and remove the PhotoShare lab in Oregon. The [lifecycle workflow](.github/workflows/photoshare-lab.yml) checks the request, requires approval through the `production` environment and rejects superseded commits. GitHub uses OIDC to obtain temporary AWS credentials. Planning and deployment use separate IAM roles.

```mermaid
flowchart TD
    A["Push to project-3-cicd"] --> B["Validate and plan with the planning role"]
    A --> C["Check explicit deploy or destroy request"]
    C --> D["Review in production environment"]
    D --> E["Assume deployment role via OIDC"]
    E --> F["Check saved plan against resource allowlist"]
    F --> G["Deploy and check HTTP response"]
    F --> H["Destroy and check for empty state"]
    B -.-> I["Versioned S3 state and lock file"]
    E -.-> I
```

| Run | Verified result |
| --- | --- |
| [Deploy #3](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50198250693) | Terraform applied a create-only plan for 32 expected addresses. The load balancer returned the PhotoShare demonstration page. |
| [Destroy #4](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50206759490) | Terraform applied the deletion plan and `terraform state list` returned no entries. |

The HTTP check covered web delivery only.

### Post-teardown audit · December 17, 2026

I checked AWS directly in Oregon (`us-west-2`) after Terraform reported an empty state. The CloudShell queries returned zero matches across eight checks.

| Area | Resources checked |
| --- | --- |
| Compute | Pending, running, stopping or stopped EC2 instances, EBS volumes and Auto Scaling groups |
| Networking | Elastic IP allocations, ELBv2 load balancers and pending, available or deleting NAT gateways |
| Database | RDS DB instances and DB snapshots |

I retained the versioned S3 backend and the IAM roles outside the lab stack. All six versions of the Terraform state object used S3-managed encryption (SSE-S3). I scheduled the separate application KMS key for deletion on January 16, 2027. A future deployment requires an enabled key and an updated key ARN.

The regional checks cover the resources listed above. I reviewed account billing separately because credits can offset usage charges.

## Business challenge and measurable outcomes

A photo-sharing service needs to accommodate fluctuating demand, protect stored data and expose operational health indicators without requiring operators to manually provision servers for each traffic spike. This portfolio lab models those requirements using repeatable infrastructure automation and demand-responsive capacity management.

| Business objective | Observed lab outcome | Engineering value |
| --- | --- | --- |
| Elastic capacity | 2 to 3 healthy EC2 instances (+50%) under controlled CPU load | Adds capacity in response to demand |
| Operational efficiency | 32 Terraform-managed resources provisioned and destroyed | Repeatable infrastructure lifecycle |
| Cost control | CPU policy reduced desired capacity from 3 to 2; termination succeeded after draining | Avoids retaining unnecessary compute capacity |
| Availability | Load-balanced web tier across two Availability Zones | Reduces dependence on one web-tier AZ |
| Observability | Five custom CloudWatch alarms | Surfaces compute, HTTP, target-health and database risks |
| Consistency | Final Terraform plan reported no changes | Helps detect configuration drift |
| Data protection | KMS-encrypted S3 object readback and TLS-verified PostgreSQL query | Demonstrates secure storage and authenticated connectivity |

These are lab observations, not production service-level results. Request throughput, uptime, deployment-time savings and percentage cost savings were not measured. The web workload is an Apache demonstration page, not a complete photo-sharing application; the RDS instance is Single-AZ.

## Architecture

```mermaid
flowchart TB
    U[Internet users] -->|HTTP 80| ALB
    subgraph REGION["AWS Region: us-west-2 (Oregon)"]
      subgraph VPC["Custom VPC"]
        IGW[Internet gateway]
        ALB[Application Load Balancer across public subnets]
        TG[Target group and HTTP health checks]
        ALB --> TG
        subgraph WEB["EC2 Auto Scaling Group: min 2 / max 3"]
          subgraph A["Public subnet A / AZ A"]
            E1[Amazon Linux EC2]
          end
          subgraph B["Public subnet B / AZ B"]
            E2[Amazon Linux EC2]
          end
        end
        TG --> E1
        TG --> E2
        IGW -. Public routes .-> WEB
        subgraph DBNET["DB subnet group: private subnets A and B"]
          DB[(RDS PostgreSQL - Single-AZ)]
        end
        E1 -->|TLS / TCP 5432| DB
        E2 -. Database access path .-> DB
      end
      S3[(S3 - private, versioned)]
      KMS[AWS KMS customer-managed key]
      IAM[EC2 IAM role / instance profile]
      SM[Secrets Manager - RDS master secret]
      CW[CloudWatch metrics and alarms]
      SSM[Systems Manager Session Manager]
      WEB -->|IAM-authorized object operations| S3
      S3 -->|SSE-KMS| KMS
      IAM -. Temporary credentials .-> WEB
      DB -. Managed master password .-> SM
      WEB -. CPU metrics .-> CW
      ALB -. Health and error metrics .-> CW
      DB -. CPU and storage metrics .-> CW
      CW -. Target tracking policy .-> WEB
      SSM -. Administrative sessions .-> WEB
    end
```

The diagram represents the lab's logical architecture, not a physical inventory. The database subnet group spans two Availability Zones, but the database itself is Single-AZ. Regional services sit outside the VPC boundary. The database and object-storage tests were performed from one web instance; application-level integration across all instances was not established.

## Infrastructure and security

| Component | Implementation |
| --- | --- |
| Networking | Custom VPC, two public and two private subnets, route tables and security groups |
| Compute | Amazon Linux EC2 launch template; encrypted gp3 root volumes; instance profile; detailed monitoring |
| Availability | Application Load Balancer, HTTP target health checks and EC2 Auto Scaling across two AZs |
| Scaling | Target tracking at 50% average group CPU; minimum/initial desired 2, maximum 3 |
| Database | RDS PostgreSQL, private network access, encrypted storage, Secrets Manager-managed master password |
| Object storage | S3 Block Public Access, versioning, customer-managed SSE-KMS, S3 Bucket Key |
| Observability | CloudWatch alarms for web CPU, HTTP errors, unhealthy targets, database CPU and low storage |
| Administration | IAM instance profile and Systems Manager Session Manager |

## Deployment prerequisites

- Terraform >= 1.4, AWS provider ~> 6.0 (retain the committed provider lock file), AWS CLI v2, Git and an authorized AWS sandbox account with an approved budget and sufficient quotas.
- A local AWS credential profile named `terraform-local`, configured using an approved authentication method, preferably temporary credentials. The deployment identity needs permissions for the resources in the configuration, including narrowly scoped `iam:PassRole` and any required service-linked role creation.
- An existing EC2 role and instance profile named `photoshare-project2-ec2`, and an enabled symmetric customer-managed KMS key in `us-west-2`. These are manual prerequisites, not Terraform-managed resources.

### Prepare IAM and KMS

1. Create an IAM role for the EC2 service with the name above and trust principal `ec2.amazonaws.com`. Verify that the same-named instance profile contains the role. When using the CLI, create the instance profile and add the role separately.
2. Attach the AWS-managed `AmazonSSMManagedInstanceCore` policy for Session Manager. Ensure SSM Agent is running and the instance can reach the required Systems Manager endpoints.
3. Create a dedicated symmetric encrypt/decrypt KMS key in Oregon. Maintain authorized key administration access and grant the EC2 role only required cryptographic usage, not key administration. Record the new key ARN privately; the original lab key was scheduled for deletion.
4. Supply the key ARN in your local Terraform configuration as described below.
5. After Terraform creates the S3 bucket, retrieve its actual generated name with `terraform output -raw s3_bucket_name`. Configure a bucket-specific policy on the EC2 role granting `s3:ListBucket` only if needed and `s3:PutObject`/`s3:GetObject` on intended object paths. Allow `kms:GenerateDataKey` and `kms:Decrypt` for the specific KMS key through IAM and the key policy as applicable. Do not grant unrestricted S3 or KMS access. The initial Apache health check does not depend on S3 access.

The exact original manual policies are not included in this repository. These instructions describe the required setup, not a tested turnkey policy. Fresh-account deployment has not been independently retested.

## Environment variables and configuration

| Setting | Value / source | Purpose |
| --- | --- | --- |
| `AWS_PROFILE` | `terraform-local` | Selects a local AWS profile. GitHub Actions uses temporary credentials from OIDC. |
| `AWS_DEFAULT_REGION` | `us-west-2` | Default CLI region; Terraform specifies the region separately |
| `instance_type` | `t3.micro` (default) | x86_64 EC2 web instance size |
| `kms_key_arn` | Required, no default | ARN of an enabled customer-managed key in Oregon |
| `terraform.tfvars` | Local only | Supplies input values without committing them |
| `TF_VAR_instance_type`, `TF_VAR_kms_key_arn` | Optional | Alternative Terraform input mechanism; a local tfvars file takes precedence |

RDS generates and manages its master password in Secrets Manager; do not supply a database password in Terraform. The demonstration page does not require application environment variables. Keep real credentials, private tfvars files, state and saved plans out of Git.

## Deploy and validate

Clone the repository and verify your AWS identity and region:

```bash
git clone https://github.com/muradhoury/photoshare-aws-terraform.git
cd photoshare-aws-terraform
export AWS_PROFILE=terraform-local
export AWS_DEFAULT_REGION=us-west-2
aws sts get-caller-identity
cp terraform.tfvars.example terraform.tfvars
```

Only copy the example on a fresh checkout; do not overwrite an existing private configuration. Edit the local file and replace the placeholder KMS ARN with your own enabled key ARN. Complete the manual prerequisites above before provisioning.

```bash
terraform init -backend-config="bucket=${TF_STATE_BUCKET:?Set TF_STATE_BUCKET first}"
terraform fmt -check
terraform validate
terraform plan
```

If formatting differs, run `terraform fmt` and review the changes before validation. Inspect the plan before applying. AWS compute, database, public IPv4, load balancer, storage, monitoring and KMS resources can incur charges.

```bash
terraform apply
terraform output
```

Approve only the intended sandbox deployment. Configure the bucket-scoped EC2 role policy once the bucket is created.

```bash
curl -fsS --max-time 15 "$(terraform output -raw website_url)"
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names photoshare-asg \
  --region us-west-2 \
  --query 'AutoScalingGroups[0].{Desired:DesiredCapacity,Instances:length(Instances)}' \
  --output table --no-cli-pager
aws cloudwatch describe-alarms --alarm-name-prefix photoshare- \
  --query 'MetricAlarms[].{Name:AlarmName,State:StateValue}' \
  --output table --no-cli-pager
terraform plan
```

## Operational validation

| Test | Observed result |
| --- | --- |
| Web endpoint | HTTP response returned the PhotoShare deployment heading |
| Instance refresh | Completed; two instances reported the intended IAM instance profile |
| S3 integration | Uploaded and retrieved a test object using the EC2 role |
| KMS encryption | New test object reported `aws:kms` and Bucket Key enabled; readback succeeded |
| PostgreSQL | TCP connectivity and authenticated SQL query succeeded from EC2; TLS 1.3 reported with certificate verification configured |
| Monitoring | Five custom CloudWatch alarms reported `OK` before the load test |
| Scale-out | Capacity increased from two to three instances during a controlled CPU test; all three reported `Healthy` and `InService` in the ASG |
| Scale-in | CPU policy reduced desired capacity from three to two; ELB draining and successful termination were observed |
| Terraform consistency | Final `terraform plan` reported no changes, including after parameterizing the KMS key ARN |

### Auto Scaling demonstration — December 13, 2026

A bounded internal CPU stress test exercised the target-tracking policy. The group increased capacity by 50%, from two to three instances. After load subsided, the CPU policy initiated scale-in and AWS successfully terminated a selected instance after load-balancer draining.

**Three healthy instances**

![Three healthy instances in the Auto Scaling Group](screenshots/autoscaling-scale-out.png)

**Scale-in policy and connection draining**

![Policy-driven capacity reduction and connection draining](screenshots/autoscaling-scale-in-policy.png)

**Successful instance termination**

![Successful scale-in termination](screenshots/autoscaling-scale-in-complete.png)

**Final Terraform consistency check**

![Terraform plan reports no changes](screenshots/terraform-no-changes.png)

Evidence images are cropped and infrastructure identifiers masked where necessary. The exact scale-out activity cause and final post-scale-in instance count were not captured in the evidence included here; the final no-change plan and successful termination support the observed scaling lifecycle.

## Troubleshooting guide

This runbook combines issues encountered during the original lab with recommended diagnostic checks for future deployments.

| Symptom | Diagnose | Resolve or verify |
| --- | --- | --- |
| AWS CLI or Terraform authentication fails | Verify the active identity using aws sts get-caller-identity and the terraform-local profile | Refresh approved credentials; never embed access keys in code |
| ALB errors or unhealthy targets | Inspect target health, listener, security groups and /var/log/cloud-init-output.log | Verify Apache is running, HTTP 80 is permitted from the ALB and / returns 200 |
| Auto Scaling does not respond | Inspect group-average CPU, scaling activities, capacity limits, warmup and evaluation periods | Enable detailed monitoring in the launch template; existing instances may need monitoring enabled or a controlled refresh; verify replacement health |
| CloudWatch INSUFFICIENT_DATA | Verify metric namespace, dimensions, sampling and emitted datapoints | Allow sufficient evaluation periods and check actual datapoints; missing data is not evidence of health |
| S3 or KMS AccessDenied | Check EC2 role, bucket/object policy, key policy and key state | Grant only needed permissions; verify encrypted upload and readback |
| PostgreSQL authentication fails | Distinguish TCP timeout from password rejection; verify endpoint and username | Retrieve current RDS-managed credentials with an authorized identity and use TLS hostname verification |
| IAM inventory AccessDenied | Identify the principal and missing permission | Use an authorized administrator session rather than broadening the deployment identity unnecessarily |
| Versioned S3 bucket prevents teardown | Inspect object versions and delete markers | Back up required data; empty only the dedicated test bucket and retry destruction |
| Git push authentication fails | Check remote URL and supported GitHub authentication | Use a credential manager, SSH or scoped token; never commit tokens |

### Project 3 preflight check for a missing EC2 instance profile

The [Terraform plan](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50190447161) succeeded with 32 proposed additions, but a pre-deployment check in AWS CloudShell returned `NoSuchEntity` for `GetInstanceProfile`. Project 2 cleanup had removed the role and instance profile. The [launch template](autoscaling.tf) still referenced the profile by name, so the successful plan alone did not establish that EC2 could use it.

**Resolution.** I recreated `photoshare-project2-ec2` in the IAM console with EC2 as the trusted service and attached `AmazonSSMManagedInstanceCore`. The console created the matching instance profile.

**Verification.** I ran both checks before deployment. The first confirmed the role inside the profile. The second confirmed the attached Systems Manager policy.

```bash
aws iam get-instance-profile \
  --instance-profile-name photoshare-project2-ec2 \
  --query 'InstanceProfile.Roles[].RoleName' --output text
# photoshare-project2-ec2

aws iam list-attached-role-policies \
  --role-name photoshare-project2-ec2 \
  --query 'AttachedPolicies[].PolicyName' --output text
# AmazonSSMManagedInstanceCore
```

### Project 3 Linux provider checksum failure

[Deployment 2](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50197518972) authenticated to AWS and initialized the S3 backend, but validation failed before apply. The read-only dependency lock file lacked the unpacked Linux checksum for AWS provider 6.75.0.

I reproduced the issue with a backend-free initialization on Ubuntu. Terraform verified HashiCorp's signature and generated one additional `h1:` checksum. I [committed that checksum](https://github.com/muradhoury/photoshare-aws-terraform/commit/2b5ac25a02f61933d4e34bb3f5dfa1cd91342bd9) while preserving the provider version, prior checksums and read-only deployment setting. [CI](.github/workflows/terraform-validate.yml) now checks the lock file for changes after initialization.

[Deployment 3](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50198250693) passed the production approval gate and applied a plan covering all 32 expected resource addresses. The HTTP check retrieved the PhotoShare test page through the load balancer. This check covers web delivery only. See the [S3 lock history](screenshots/project-3-terraform-state-locking.png) for evidence of lock acquisition and release during planning.

### Project 3 planning role could not refresh deployed resources

The [independent plan job](https://github.com/muradhoury/photoshare-aws-terraform/actions/runs/50206759511) failed while refreshing live infrastructure. AWS denied `ec2:DescribeVpcs`, `s3:GetBucketPublicAccessBlock`, `s3:GetBucketVersioning` and `s3:GetEncryptionConfiguration`. The approved teardown used a separate deployment role and succeeded.

I added `PhotoshareProject3PlanRefresh` to the planning role and verified that the deployment role no longer carried that policy. The policy scopes VPC discovery to Oregon and bucket configuration reads to same-account buckets matching `photoshare-project2-*`.

**Verification pending.** Retest the planning role with refresh enabled during the next authorized deployment. A plan against empty state cannot exercise those reads.

### Useful diagnostic commands

```bash
TG_ARN=$(aws elbv2 describe-target-groups --names photoshare-web-tg \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn "$TG_ARN"
aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name photoshare-asg --max-items 5
aws cloudwatch describe-alarms --alarm-name-prefix TargetTracking-photoshare-asg
BUCKET=$(terraform output -raw s3_bucket_name)
aws s3api get-bucket-encryption --bucket "$BUCKET"
```

For PostgreSQL verification, use Session Manager to reach a web instance, install a PostgreSQL client if needed and retrieve the AWS RDS CA bundle:

```bash
sudo dnf install -y postgresql15
curl -fsSL https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -o /tmp/rds-ca.pem
# Replace with the hostname only (no :5432) from your Terraform output.
DB_HOST='your-rds-endpoint'
PGSSLMODE=verify-full PGSSLROOTCERT=/tmp/rds-ca.pem \
  psql -h "$DB_HOST" -p 5432 -U dbadmin -d postgres -W
```

Enter the current master password retrieved via an authorized Secrets Manager session only at the password prompt. Inside psql, run:

```sql
SELECT current_database(), current_user, NOW();
```

Then run `\conninfo` to inspect connection details and `\q` to exit. Do not publish credentials or private identifiers in screenshots.

### Monitoring reference

| Custom alarm | Threshold | Evaluation |
| --- | --- | --- |
| Web CPU | Average >80% | 2 × 5 minutes |
| Unhealthy targets | Minimum >0 | 2 × 1 minute |
| Target HTTP 5xx | Sum >=5 | 1 × 5 minutes |
| Database CPU | Average >80% | 2 × 5 minutes |
| Database free storage | Minimum <2 GiB | 2 × 5 minutes |

The custom alarms do not configure notification actions. The CPU target-tracking policy separately manages its own alarms. The HTTP 5xx alarm treats missing data as not breaching, which does not establish successful request handling.

## Resource cleanup and cost management

**Original deployment:** dismantled December 13, 2026. Terraform reported 32 resources destroyed and an empty state. The dedicated IAM role and instance profile were removed; the dedicated KMS key was scheduled for deletion on December 20, 2026. Regional checks reported no remaining Project #2 EC2 instances or EBS volumes, RDS instances, ALB/NLB resources or Elastic IP addresses in the checked region. The original demo URL is no longer live.

For a new deployment, back up required data and verify resource ownership before deletion. The lab database skips the final snapshot and has deletion protection disabled. The versioned S3 bucket has force_destroy set to false.

```bash
BUCKET=$(terraform output -raw s3_bucket_name)
aws s3api list-object-versions --bucket "$BUCKET"
terraform plan -destroy
```

After reviewing the plan and confirming that all targeted data can be removed, empty the dedicated test bucket (including versions and delete markers) if needed. Run `terraform destroy` and verify with `terraform state list`. Separately remove only the dedicated manual IAM role/profile and schedule deletion of the dedicated KMS key only if no retained data or other workloads depend on it. Review AWS Billing for residual charges, including snapshots, other regions and services. An empty Terraform state does not establish a zero bill.

## Repository structure

```text
terraform-project-2/
├── .gitignore
├── .terraform.lock.hcl
├── main.tf
├── autoscaling.tf
├── database.tf
├── storage.tf
├── monitoring.tf
├── variables.tf
├── terraform.tfvars.example
├── README.md
├── architecture.mmd
└── screenshots/
```

Keep local state, state backups, variable values, saved plans and credentials out of version control. Review source files and screenshots before staging. Retain the provider lock file. The practice scratch file is not needed in the public portfolio.

## Lab trade-offs and next improvements

- The web tier uses public IPs and HTTP; a production deployment should consider private compute subnets, HTTPS and appropriate egress design.
- RDS is Single-AZ, with deletion protection disabled and final snapshot skipped for lab cleanup. Production use requires a deliberate backup, recovery and availability strategy.
- The web endpoint serves a demonstration page. Full photo upload, database-backed application behavior, and end-to-end application functionality are not verified.
- Move manual IAM and KMS setup into reproducible Terraform and verify planning permissions against deployed infrastructure.
- Add alert notifications, application-specific least-privilege database credentials, tested rollback/backup recovery, and measured availability, throughput and cost baselines. The launch template uses the latest matching AMI; pin and test runtime versions for reproducibility.

## Skills demonstrated

Terraform (HCL), AWS VPC, EC2, ALB, Auto Scaling, RDS PostgreSQL, S3, IAM, KMS, Secrets Manager, CloudWatch, Systems Manager, Linux shell, AWS CLI, Git, GitHub, troubleshooting, infrastructure validation and resource lifecycle management.
