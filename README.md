# Amazon Connect DevOps Platform (DEV / TEST / PROD)

A portfolio starter demonstrating version-controlled Amazon Connect inbound IVR deployment with Terraform, Lambda, DynamoDB, GitHub Actions and optional AWS CDK.

## Architecture
- Three pre-created Amazon Connect instances (one per AWS account/environment recommended).
- Terraform deploys a customer lookup Lambda, DynamoDB table, Connect-Lambda association, and a DTMF inbound contact flow into each instance.
- GitHub Actions authenticates to each AWS account using GitHub OIDC and an environment-specific IAM role.
- `develop` -> DEV, `release/test` -> TEST, `main` -> PROD. Promote the same commit by merging branches; do not rebuild or hand-edit production artifacts.

## Important limitations / prerequisites
1. This starter expects the three Amazon Connect instances and two queues in each instance to exist already. Create instances, queues, and at least one staffed agent/routing profile in the Connect console or manage those separately. The sample flow uses the supplied Sales and Support queue ARNs.
2. The IVR plays a welcome message, invokes Lambda, asks the caller to press 1 for Sales or 2 for Support, sets the corresponding working queue, and transfers the caller. Test in a non-production instance first.
3. The customer lookup table uses synthetic phone numbers only. Populate a test record before demonstrating the lookup. Do not put real customer data in this public repository.
4. Contact flow JSON must be in Amazon Connect Flow language. The console's visual import/export JSON format is not interchangeable with Flow language used by Terraform's `aws_connect_contact_flow` resource. Build/test the flow in Connect and use `DescribeContactFlow` when you need to extract Flow language.
5. Terraform creates billable resources. Review `terraform plan`, service quotas, phone-number charges, and regional availability before applying. Do not destroy production Connect resources as a cleanup exercise.
6. This is a portfolio starter, not a production-certified module. Add policy review, automated integration tests, backups, alarms, and organization-specific controls before production use.

## Workstation setup (Windows / Git Bash)
Install Git, Python 3, AWS CLI v2, Terraform 1.10 or later (the workflow uses 1.10.5 for S3 native state locking), Node.js LTS, and npm. Then:

```bash
git clone https://github.com/YOUR-ORG/amazon-connect-devops-platform.git
cd amazon-connect-devops-platform
python --version
aws --version
terraform version
node --version
npm --version
```

Authenticate locally to the DEV account (for local testing only):

```bash
aws configure sso
aws sso login --profile connect-dev
aws sts get-caller-identity --profile connect-dev
```

Set the profile for Terraform commands in Git Bash:

```bash
export AWS_PROFILE=connect-dev
export AWS_REGION=us-east-1
```

## Repository setup
Create GitHub repository `amazon-connect-devops-platform`, then push this project:

```bash
git init
git add .
git commit -m "Initial Amazon Connect DevOps platform"
git branch -M main
git remote add origin https://github.com/YOUR-ORG/amazon-connect-devops-platform.git
git push -u origin main
```

Create branches:

```bash
git checkout -b develop
git push -u origin develop
git checkout -b release/test
git push -u origin release/test
git checkout main
```

Recommended branch protection: require pull requests and status checks on `develop`, `release/test`, and `main`; disallow force pushes; restrict direct production pushes.

## Terraform configuration
For each environment copy `terraform/environments/<env>/terraform.tfvars.example` to `terraform.tfvars` and fill in:
- `aws_region`
- `connect_instance_id`
- the queue, prompt, Lambda and AI assistant ARNs listed in `terraform.tfvars.example`

The instance ID must belong to the Connect instance in that account and region. Terraform looks up the instance ARN and grants that Connect instance permission to invoke the Lambda function, then associates the function with the instance. Queue ARNs must belong to that same instance. Do not commit filled-in production values if they are sensitive to your organization.

For a local DEV deployment:

```bash
cd terraform
tfenv=dev
terraform init -backend=false
terraform fmt -recursive
terraform validate
terraform plan -var-file="environments/$tfenv/terraform.tfvars"
terraform apply -var-file="environments/$tfenv/terraform.tfvars"
```

`backend=false` is for a disposable local demo only. For shared/team environments, configure the remote S3 backend in the GitHub workflow and use a versioned, encrypted state bucket with state locking. Never share one state key across environments.

## GitHub OIDC and environment variables
Create GitHub Environments named `dev`, `test`, and `prod` under Settings -> Environments. Configure these environment variables in each:
- `AWS_ROLE_ARN`: the deployment role ARN in the corresponding AWS account
- `AWS_REGION`: e.g. `us-east-1`
- `TF_STATE_BUCKET`: dedicated encrypted/versioned Terraform state bucket name
- `CONNECT_INSTANCE_ID`: instance ID (UUID) for that environment
- `QUEUE_ARN_LEASING`, `QUEUE_ARN_MAINTENANCE`, `QUEUE_ARN_FRONT_DESK_OPERATORS`: queue ARNs in that instance
- `PROMPT_ARN_CUSTOMER_QUEUE`: ARN of the CustomerQueue.wav prompt in that instance
- `APARTMENT_DATA_BUCKET`, `APARTMENT_DATA_KEY`: S3 location of the apartment availability CSV
- `CALLBACK_TABLE_NAME`: existing DynamoDB callback table (e.g. `CallbackNumbers`)
- `WISDOM_ASSISTANT_ARN`: Amazon Connect AI assistant ARN for that environment

The deploy workflow fails fast with a clear error if any of these is missing.

The deployment role trust policy must restrict `token.actions.githubusercontent.com` to this repository and the intended GitHub Environment subject, e.g. `repo:YOUR-ORG/amazon-connect-devops-platform:environment:dev`. Use a separate role per AWS account. Grant only the required Terraform deployment permissions. For a real implementation, create a least-privilege policy from the resources/actions actually managed and review IAM permissions before use. Also pre-create the remote state bucket with versioning, encryption, and tightly restricted access; the workflow assumes that bucket already exists.

For production, configure required reviewers on the `prod` GitHub Environment and prevent self-review where available. GitHub plan availability for required reviewers varies; check current GitHub documentation for private-repository plan limitations.

## Deployment flow
- Commit / PR into `develop`: validate and deploy to DEV.
- After DEV acceptance, merge the same commit into `release/test`: deploy to TEST and perform UAT.
- After UAT and change approval, merge the same commit into `main`: GitHub Environment approval gates PROD deployment.

The workflow runs `terraform fmt`, `validate`, `plan`, and `apply`. For regulated production, separate plan and apply jobs, retain the exact plan artifact, require review of the plan, and apply that exact artifact after approval.

## Contact flows (Live Right Community)
All flows are Flow language JSON with `${...}` placeholders; Terraform `templatefile()` injects each environment's ARNs.

| File | Type | Deployed as |
|---|---|---|
| `contact-flows/inbound/live-right-community-inbound.json` | CONTACT_FLOW | `LiveRight-Inbound-<ENV>` |
| `contact-flows/customer-queue/liveright-customer-queue.json` | CUSTOMER_QUEUE | `LiveRight-CustomerQueue-<ENV>` |
| `contact-flows/customer-hold/live-right-community-customer-hold.json` | CUSTOMER_HOLD | `LiveRight-CustomerHold-<ENV>` |
| `contact-flows/post-contact/post-contact-customer-survey.json` | CONTACT_FLOW | `LiveRight-PostContactSurvey-<ENV>` |

`python scripts/validate-flow.py` checks every flow's structure and rejects hard-coded ARNs. After the first deploy, assign the environment's phone number to `LiveRight-Inbound-<ENV>`.

## Live Right Lambda functions (Terraform-managed)
| Folder | Function name | Used by | Data access |
|---|---|---|---|
| `lambda/check-callback-eligibility` | `connect-<env>-check-callback-eligibility` | Inbound flow, first step | Query the `CallbackNumber-index` of the existing callback table |
| `lambda/get-available-apartments` | `connect-<env>-get-available-apartments` | Inbound flow, future residents option 1 | GetObject on the apartment CSV |
| `lambda/write-callback-number` | `connect-<env>-write-callback-number` | Callback recording | PutItem on the callback table |
| `lambda/update-callback-status` | `connect-<env>-update-callback-status` | Callback completion | UpdateItem / Query on the callback table |

The callback table already exists and is read by Terraform as a data source, so the pipeline never modifies or deletes it. Each function gets its own execution role, a Connect invoke permission scoped to the instance, and an instance association. The inbound flow's Lambda ARNs come from these resources. `python -m pytest -q lambda` runs all unit tests. The deployment role policy is in `docs/iam/GitHubConnectDevDeployPolicy.json`.

## Populate synthetic test data
After Terraform creates the table, insert a fake record:

```bash
aws dynamodb put-item \
  --table-name connect-dev-customer-lookup \
  --item '{"phone_number":{"S":"+15555550100"},"customer_name":{"S":"Demo Customer"},"customer_tier":{"S":"Gold"}}'
```

Use the test phone number configured in your telephony test. The Lambda gracefully returns `customerFound=false` when there is no matching item.

## Optional CDK example
The `cdk/` folder is an alternative example for deploying a contact flow with AWS CDK/CloudFormation. Do not deploy the same flow from both Terraform and CDK into the same instance; choose one owner for each resource to avoid drift and conflicting management.

```bash
cd cdk
npm install
npx cdk synth
```

The CDK stack expects `CONNECT_INSTANCE_ARN`, `SALES_QUEUE_ARN`, `SUPPORT_QUEUE_ARN`, and `LAMBDA_ARN` environment variables. The CDK example still uses the original two-queue sample flow and is independent of the Terraform-managed Live Right flows; Terraform is the complete deployment path for this project.

## Demo checklist
- Show the GitHub repository, branch strategy, PR review, and workflow run.
- Show DEV, TEST, and PROD as separate Connect instances/accounts.
- Show the Lambda association and DynamoDB synthetic lookup record.
- Call the DEV number and test DTMF 1, 2, invalid input, and timeout.
- Merge the same commit into TEST and PROD (with approvals).
- Show CloudWatch Lambda logs and the GitHub Actions deployment history.
- Explain environment-specific identifiers, IAM/OIDC, remote state, change control, and rollback.

## Rollback
For this starter, revert the Git commit and redeploy the previous approved revision. Retain prior Terraform plans/artifacts and flow source in Git history. For production, create an explicit rollback runbook, preserve prior Lambda published versions, and test restoration of the prior contact-flow definition. Terraform state rollback is not a substitute for a resource-level rollback plan.
