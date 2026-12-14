# PhotoShare | AWS Infrastructure with Terraform

**Infrastructure as Code · AWS · Linux · Security · Observability**

A hands-on cloud engineering project that recreates the infrastructure for a photo-sharing application using Terraform. The lab provisions a load-balanced web tier, a private PostgreSQL database, encrypted object storage, and CPU-driven Auto Scaling. It builds on a previous manual AWS deployment and demonstrates infrastructure automation, troubleshooting and operational validation.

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

- Terraform, AWS CLI, Git and an authorized AWS account.
- AWS credentials configured locally using an appropriate IAM identity. Do not embed credentials in the repository.
- This lab uses an existing customer-managed KMS key in `us-west-2` and an existing EC2 IAM role and instance profile named `photoshare-project2-ec2`. These were created in the AWS console, not provisioned by the current Terraform configuration.
- The instance role must have appropriate S3 bucket/object access, KMS key usage and Session Manager permissions. Configure the bucket-specific policy for the actual bucket created by your deployment and allow the deployment identity to pass the designated role. Review policies using least privilege. The exact manual IAM and KMS policies are not included in this documentation package; a fresh-account deployment is not yet fully automated.
- Supply the existing key ARN locally in `terraform.tfvars` (excluded from Git):

```hcl
kms_key_arn = "<your-existing-kms-key-arn>"
```

## Deploy and validate

Run from the Terraform project directory after reviewing the source and prerequisites:

```bash
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply
```

Review the plan before approving an apply. AWS resources incur charges. Do not use these commands on an unrelated account or environment.

```bash
curl -fsS --max-time 15 "$(terraform output -raw website_url)"
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names photoshare-asg \
  --region us-west-2 \
  --query 'AutoScalingGroups[0].{Desired:DesiredCapacity,Instances:length(Instances)}' \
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
├── README.md
├── architecture.mmd
└── screenshots/
```

Keep local state, state backups, variable values, saved plans and credentials out of version control. Review source files and screenshots before staging. Retain the provider lock file. The practice scratch file is not needed in the public portfolio.

## Lab trade-offs and next improvements

- The web tier uses public IPs and HTTP; a production deployment should consider private compute subnets, HTTPS and appropriate egress design.
- RDS is Single-AZ, with deletion protection disabled and final snapshot skipped for lab cleanup. Production use requires a deliberate backup, recovery and availability strategy.
- The web endpoint serves a demonstration page. Full photo upload, database-backed application behavior, and end-to-end application functionality are not verified.
- Move manual IAM and KMS setup into reproducible Terraform, use a secure remote state backend, and add automated checks and CI/CD.
- For cleanup, review `terraform plan -destroy` before using `terraform destroy`. Back up anything needed first. A versioned S3 bucket may need its test objects and versions removed before deletion; only remove data from the dedicated lab bucket after confirming ownership and intent. Manually created IAM/KMS resources require separate review and cleanup. Do not delete a key still needed for encrypted data or another workload.

## Skills demonstrated

Terraform (HCL), AWS VPC, EC2, ALB, Auto Scaling, RDS PostgreSQL, S3, IAM, KMS, Secrets Manager, CloudWatch, Systems Manager, Linux shell, AWS CLI, troubleshooting and infrastructure validation.
