# Terraform URL Shortener

A small serverless URL shortener on AWS, built step by step to learn Terraform.
It covers infrastructure as code, a reusable module, separate dev and prod
environments, CI/CD with GitHub Actions and OIDC, and automated quality checks.

The app itself stays small on purpose: two routes, one function, one table.
Most of the work is in how the infrastructure is defined, tested and deployed.

## What it does

| Request | Response |
|---|---|
| `POST /links` with `{"url": "https://..."}` | `201` with `{"code": "...", "short_url": "..."}` |
| `GET /{code}` | `302` redirect to the long URL, or `404` if the code is unknown |

```bash
API=$(terraform -chdir=envs/dev output -raw api_url)

curl -s -X POST "$API/links" \
  -H "Content-Type: application/json" \
  -d '{"url": "https://developer.hashicorp.com/terraform"}'

curl -i "$API/<code>"   # 302, Location: https://developer.hashicorp.com/terraform
```

## Architecture

![Architecture: a user calls API Gateway, which invokes a Lambda function that reads and writes DynamoDB; CloudWatch logs and alarms notify by email through SNS](docs/diagrams/architecture.svg)

| Piece | AWS service | Notes |
|---|---|---|
| HTTP entry point | API Gateway (HTTP API) | Routes `POST /links` and `GET /{code}`, throttled to 5 requests/s (burst 10), JSON access logs without client IPs |
| Application | Lambda | TypeScript bundled with esbuild, Node.js 24 on arm64, 128 MB, 5 s timeout |
| Storage | DynamoDB | On-demand table, partition key `code` |
| Permissions | IAM | Execution role limited to its own table and log group, plus a permissions boundary |
| Monitoring | CloudWatch + SNS | Logs kept 14 days; alarms on errors and on duration (80% of the timeout) send an email |

Everything above lives in one module, [`modules/url-shortener`](modules/url-shortener),
which is deployed twice: [`envs/dev`](envs/dev) and [`envs/prod`](envs/prod).
Resource names follow `url-shortener-<env>-*`. Each environment has its own
state file in S3 and its own alert addresses in SSM Parameter Store.

## CI/CD

![CI/CD: a pull request runs checks and a read-only plan; after the merge, GitHub Actions applies dev, then waits for approval before applying prod](docs/diagrams/cicd.svg)

- **On every pull request** ([`plan.yml`](.github/workflows/plan.yml)):
  `terraform fmt`, TFLint and a Trivy security scan, `terraform test` for the module,
  then `terraform plan` for dev and prod with a read-only AWS role.
- **On every push to `main`** ([`apply.yml`](.github/workflows/apply.yml)):
  plan and apply on dev, then the same for prod once the owner approves the
  `prod` environment in GitHub.
- **No AWS keys in GitHub.** Workflows get short-lived credentials through
  OpenID Connect. The plan role is read-only. The apply role can only touch
  `url-shortener-*` resources, and any IAM role it creates must carry the
  Lambda permissions boundary.
- **Supply chain.** Every action is pinned to a commit SHA, and Dependabot
  opens weekly pull requests for actions, Terraform providers and npm packages.
  Shared setup steps live in a local composite action,
  [`.github/actions/terraform-setup`](.github/actions/terraform-setup/action.yml).

## Repository layout

```text
app/                    Lambda code (TypeScript) and sample events
bootstrap/              S3 bucket for Terraform state (local state, created once)
global/                 GitHub OIDC provider, plan and apply roles, Lambda boundary
modules/url-shortener/  The application module, with its own tests in tests/
envs/dev, envs/prod     Root modules that call the module, one per environment
docs/diagrams/          Diagram sources (.html) and the exported .svg files
.github/                Workflows, the composite action and Dependabot config
NOTES.md                Study notes, in Romanian
```

## Run it yourself

You need an AWS account with the AWS CLI configured, Terraform 1.10 or newer
(CI uses 1.17.1), and Node.js 24.

1. **State bucket.** Run `terraform init` and `terraform apply` in `bootstrap/`.
   The bucket name includes your account ID, so update the `bucket` value in
   every `backend.tf` to match.
2. **CI roles (optional).** Only needed if you want the GitHub workflows. In
   `global/`, set `github_sub_prefix` to your repository, then run
   `terraform init` and `terraform apply`.
3. **Alert emails.** Store them as an encrypted JSON map, one parameter per
   environment:

   ```bash
   aws ssm put-parameter --name /url-shortener/dev/alert-emails \
     --type SecureString --value '{"main": "you@example.com"}'
   ```

   In Git Bash on Windows, prefix the command with `MSYS_NO_PATHCONV=1` so the
   parameter name is not turned into a Windows path.
4. **Build the app.**

   ```bash
   cd app && npm ci && npm run build && cd ..
   ```

5. **Deploy an environment.**

   ```bash
   terraform -chdir=envs/dev init
   terraform -chdir=envs/dev plan -out=tfplan
   terraform -chdir=envs/dev apply tfplan
   ```

   AWS sends a confirmation email for each alert address; the alarms can
   only reach it after you confirm.

To remove an environment, run `terraform -chdir=envs/dev destroy`. The state
bucket has `prevent_destroy` on purpose, so it stays.

## Checks you can run locally

```bash
terraform fmt -check -recursive
tflint --init && tflint --recursive --config "$(pwd)/.tflint.hcl"
terraform -chdir=modules/url-shortener init -backend=false
terraform -chdir=modules/url-shortener test
```

The module tests use mocked providers, so they need no AWS credentials and
create nothing. CI also runs the AWS TFLint ruleset (`.tflint-aws.hcl`) and
Trivy with the accepted findings listed in `.trivyignore.yaml`.

## Learning path

The project was built in stages, one pull request each.

| Stage | Topic | What it added |
|---|---|---|
| 1 | Setup | AWS account with MFA, CLI, Terraform, Git |
| 2 | Basics | First resources, `init` / `plan` / `apply` / `destroy` |
| 3 | Variables | Variables, outputs, locals, validation |
| 4 | Remote state | S3 backend with native locking, `bootstrap/` |
| 5 | The app | DynamoDB, Lambda in TypeScript, API Gateway, IAM, alarms |
| 6 | Modules | `modules/url-shortener`, `for_each`, `count`, `moved` blocks |
| 7 | Environments | `envs/dev` and `envs/prod`, drift, `import` |
| 8 | CI/CD | GitHub Actions, OIDC roles, environment approvals, SSM Parameter Store |
| 9 | Quality | TFLint, Trivy, `terraform test`, SHA pinning, Dependabot, permissions boundary |
| 10 | Docs | This README and the diagrams |
| 11 | Docker | Running the app locally in a container *(next)* |
| 12 | Containers on AWS | ECR, ECS Fargate, load balancer, VPC *(planned)* |

## Diagrams

The diagrams were made with the
[diagram-design](https://github.com/cathrynlavery/diagram-design) skill for
Claude Code. Each one has an HTML source in [`docs/diagrams`](docs/diagrams);
the `.svg` next to it is exported from that source, so edit the HTML first and
export again.
