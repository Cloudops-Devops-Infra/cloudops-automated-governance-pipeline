# CloudOps Automated Governance & Security Pipeline

An event-driven, production-hardened cloud governance pipeline designed to enforce security compliance in real-time. This project uses Infrastructure as Code (IaC) via **Terraform** to provision a serverless architecture that automatically detects, isolates, and remediates publicly exposed S3 storage assets, logging every action to an immutable tracking ledger.

##  Architecture Overview

1. **Insecure Configuration Detection:** An asset is uploaded to an Amazon S3 bucket with an open `public-read` Access Control List (ACL).
2. **Event Router Trigger:** Amazon S3 detects the object creation event and instantly triggers an asynchronous AWS Lambda event.
3. **Automated Remediator:** A Python-based **AWS Lambda** function evaluates the incoming object payload, detects the security violation, and executes a corrective API policy to strip public access, converting it back to a secure `private` state.
4. **Audit Log Persistence:** The Lambda engine dynamically updates a secure **Amazon DynamoDB** database, logging a unique tracking Remediation ID, target metadata, and execution timestamps.
5. **Fault Isolation:** An Amazon SQS **Dead Letter Queue (DLQ)** handles pipeline resilience by capturing and isolating unprocessable processing events.

---

##  Technology Stack
* **Infrastructure as Code:** Terraform (~> 5.0)
* **Compute Layer:** AWS Lambda (Python 3.9 / Boto3 SDK)
* **Database Layer:** Amazon DynamoDB (On-Demand Capacity Mode)
* **Storage Layer:** Amazon S3 (Enabled Versioning & SSE-AES256 Encryption)
* **Resilience Framework:** Amazon SQS (Dead Letter Queues)

---

##  Production Validation Proof

### 1. Automated Execution Engine Success
When an event drops into the pipeline, the automated Python runtime evaluates data endpoints and successfully processes threat remediation parameters under 5 seconds.
![Lambda Execution](./images/01-lambda-test-success.png)

### 2. Immutable Compliance Database Records
The exact tracking state logged into the operational DynamoDB infrastructure showing compliance status overrides.
![DynamoDB Verification](./images/02-dynamodb-audit-ledger.png)

### 3. Secured S3 Asset Properties
Proof of the final configuration lifecycle, showcasing targeted objects operating securely within standard global bounds.
![S3 Verification](./images/03-s3-compliance-bucket.png)

---

##  Deployment Instructions

### Prerequisites
* Terraform installed locally
* AWS CLI configured with active credentials

### Local Initialization & Deployment
```powershell
# Initialize cloud provider plugins
terraform init

# Validate configuration scripts syntax
terraform validate

# Provision resources to live cloud accounts
terraform apply --auto-approve
