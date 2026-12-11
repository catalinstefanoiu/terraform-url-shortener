# Notițe: Terraform, AWS, GitHub

Ce am învățat pe parcursul proiectului, pe scurt. Se actualizează la fiecare etapă.

## Harta proiectului (sfârșitul etapei 6)

```
LAPTOP (D:\Projects\terraform-url-shortener)          AWS (eu-north-1, IAM e global)
┌──────────────────────────────────────┐
│ bootstrap/  (state LOCAL)            │ ── apply ──►  url-shortener-tfstate-…  (versioning, criptare,
│   main.tf, outputs.tf                │                 └─ dev/terraform.tfstate  fără acces public)
└──────────────────────────────────────┘                    ▲
┌──────────────────────────────────────┐                    │ citește/scrie state (+ .tflock cât rulează)
│ rădăcina  (state REMOTE, în S3)      │ ───────────────────┘
│   versions backend providers         │
│   variables locals outputs           │
│   main.tf → module "app", moved.tf   │ ── apply ──►  client ──► API Gateway HTTP API ($default, 5/10 cereri/s)
│ modules/url-shortener/  (modulul)    │                             │  routes["POST /links"]  routes["GET /{code}"]
│   dynamodb iam lambda apigateway     │                             ▼
│   monitoring variables outputs moved │               Lambda url-shortener-dev-api  (rol IAM …-lambda)
│ terraform.tfvars (nu urcă în Git)    │                  │ PutItem/GetItem     │ loguri          │ metricile Errors, Duration
│ app/  handler.ts → esbuild → zip     │                  ▼                     ▼                 ▼
└──────────────────────────────────────┘          DynamoDB …-links    CloudWatch Logs   2 alarme → SNS → email["main"]
        │ git push → PR → squash merge                                 (14 zile)        (Duration: cu count, opțională)
        ▼
GITHUB: catalinstefanoiu/terraform-url-shortener   (codul, fără state și fără secrete)
```

## Fișierele proiectului

| Fișier | Ce conține | Pe scurt |
|---|---|---|
| `versions.tf` | blocul `terraform { required_version, required_providers }` | ce versiune de Terraform și de provider AWS cere proiectul |
| `backend.tf` | blocul `backend "s3"` | unde stă state-ul: `s3://url-shortener-tfstate-…/dev/terraform.tfstate`, cu lock |
| `providers.tf` | `provider "aws"` | regiunea și tag-urile puse automat pe toate resursele |
| `variables.tf` | `aws_region`, `project_name`, `environment`, `alert_emails`, `enable_duration_alarm` | intrările: valori care se pot schimba din exterior, cu validări |
| `locals.tf` | `data "aws_caller_identity"` + `locals` | calcule interne: ID-ul contului, tag-urile comune |
| `main.tf` | `module "app" { source = "./modules/url-shortener" … }` | cheamă modulul și îi dă valorile (etapa 6) |
| `moved.tf` | 14 blocuri `moved` | mutările din 6A: adresele vechi din rădăcină → `module.app.…` |
| `outputs.tf` | `account_id` + 4 valori din `module.app.*` | ce afișează Terraform după `apply` |
| `modules/url-shortener/` | `versions`, `variables`, `locals`, `outputs`, `moved` + fișierele de resurse de mai jos | modulul aplicației: resursele sunt private, comunică doar prin `variables` (intrare) și `outputs` (ieșire) |
| ↳ `dynamodb.tf` | `resource "aws_dynamodb_table" "links"` | baza de date: cod scurt → URL lung |
| ↳ `iam.tf` | 2 × `data "aws_iam_policy_document"`, `aws_iam_role`, `aws_iam_role_policy` | identitatea lui Lambda (cine o poate purta) + ce are voie să facă |
| ↳ `lambda.tf` | `data "archive_file"`, `aws_cloudwatch_log_group`, `aws_lambda_function` | zip-ul codului, logurile (14 zile) și funcția |
| ↳ `apigateway.tf` | API, integrare, rute cu `for_each` peste `local.route_keys`, stage `$default`, `aws_lambda_permission` | adresa publică care trimite cererile la funcție (blocurile vechi, comentate, rămân ca reper) |
| ↳ `monitoring.tf` | topic SNS, abonări cu `for_each` pe etichete, alarma `Errors`, alarma `Duration` cu `count` | email când funcția dă erori sau se apropie de timeout |
| `terraform.tfvars` | `alert_emails = { main = "…" }`, `enable_duration_alarm = true` | valorile mele personale; **nu** urcă pe GitHub (`*.tfvars` în `.gitignore`) |
| `app/` | `src/handler.ts`, `events/*.json`, `package.json`, `tsconfig.json` | codul TypeScript al funcției + evenimente de test |
| `bootstrap/main.tf` | bucket de state + versioning, criptare, acces public blocat | rulat o singură dată, cu state local |
| `bootstrap/outputs.tf` | `state_bucket_name` | numele bucket-ului de state (copiat în `backend.tf`) |
| `.gitignore` | ce NU urcă pe GitHub | state, `.terraform/`, `*.tfvars`, planuri salvate |
| `.terraform.lock.hcl` | versiunea exactă a providerilor + hash-uri | generat de `init`; se pune în Git, ca toți să folosească aceeași versiune |
| `NOTES.md` / `README.md` | documentație | notițele mele / prezentarea proiectului (refăcută în etapa 10) |

## Cum se compun valorile

**Numele bucket-ului**
```
variables.tf   project_name = "url-shortener"   environment = "dev"
     ↓                          ↓
locals.tf      name_prefix = "${var.project_name}-${var.environment}" = "url-shortener-dev"
     ↓
locals.tf      account_id  = data.aws_caller_identity.current.account_id = "145050022460"
     ↓
main.tf        bucket = "${local.name_prefix}-${local.account_id}-first"
               = "url-shortener-dev-145050022460-first"
```

**ID-ul contului**
```
~/.aws/credentials  (cheia userului admin)
     ↓
locals.tf      data "aws_caller_identity" "current"   ← întreabă AWS „cine sunt?”
     ↓
locals.tf      account_id = "145050022460"
     ↓                                ↓
main.tf        numele bucket-ului     outputs.tf   output "account_id"
```

**Tag-urile**
```
variables.tf   project_name = "url-shortener"   environment = "dev"
     ↓
locals.tf      common_tags = { Project = "url-shortener", Environment = "dev", ManagedBy = "terraform" }
     ↓
providers.tf   default_tags { tags = local.common_tags }
     ↓
ORICE resursă  tags_all = cele 3 tag-uri   (fără să scrii `tags` în main.tf)
```

**Regiunea**
```
variables.tf   aws_region = "eu-north-1"
     ↓
providers.tf   region = var.aws_region
     ↓
ORICE resursă  e creată în eu-north-1
(backend.tf are regiunea scrisă separat: backend-ul nu poate folosi variabile)
```

**Outputs**
```
main.tf        aws_s3_bucket.first   ── apply ──►  AWS creează bucket-ul
     ↓
               .bucket = "url-shortener-dev-…-first"     .arn = "arn:aws:s3:::url-shortener-dev-…-first"
     ↓
outputs.tf     bucket_name, bucket_arn
     ↓
terminal       terraform output  /  terraform output -raw bucket_name
```

**Bucket-ul de state și backend-ul**
```
bootstrap/main.tf   bucket = "url-shortener-tfstate-${data.aws_caller_identity.current.account_id}"
     ↓
bootstrap/outputs   state_bucket_name = "url-shortener-tfstate-145050022460"
     ↓  (copiat de mână: backend-ul nu acceptă variabile)
backend.tf          bucket = "url-shortener-tfstate-145050022460"
                    key    = "dev/terraform.tfstate"
     ↓
S3                  s3://url-shortener-tfstate-145050022460/dev/terraform.tfstate
```

**Ordinea în care lucrează Terraform**

Fișierele `.tf` din folder sunt citite **toate odată**, ca unul singur. Nu există ordine între fișiere; contează doar fazele comenzii și dependențele.

```
terraform init
  └─ citește blocurile terraform { } și backend "s3" { }
     (de aici: providerii de descărcat și unde e state-ul)

terraform plan / apply
  1. variabilele primesc valori   (default → TF_VAR_ → .tfvars → -var)
  2. validation                    (se oprește aici dacă o valoare e greșită)
  3. data sources + locals         (după dependențe)
  4. resursele                     (după dependențe, în paralel unde se poate)
  5. outputs
```

- Numele trebuie să fie unice în tot folderul (două `variable "environment"` în fișiere diferite = eroare).
- Subfolderele (`bootstrap/`) nu intră: fiecare folder e un proiect separat.

**Cine depinde de cine (ordinea calculată de Terraform)**
```
var.project_name ─┐
var.environment  ─┼─► local.name_prefix ─┐
                  └─► local.common_tags ─┼─► provider default_tags ─┐
data.aws_caller_identity ─► local.account_id ─┴─────────────────────┼─► aws_s3_bucket.first ─► outputs
var.aws_region ─► provider region ──────────────────────────────────┘
```

---

## Documentație (unde mă uit)

**Terraform Registry**: o pagină pentru fiecare resursă și data source.
- Adresa: `registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/<tip-fără-aws_>`, iar pentru data sources `.../docs/data-sources/<tip>`.
- Secțiunile unei pagini:
  - **Example Usage**: cod gata de adaptat.
  - **Argument Reference**: ce **scrii** în bloc (*Required* = obligatoriu, *Optional* = opțional).
    - *Optional* nu înseamnă „pot să-l ignor”. Citesc **descrierea** fiecăruia și caut două lucruri:
      - **condiții**: *„Must be specified if…”*. Exemplu: `integration_method` e Optional, dar obligatoriu dacă tipul nu e `MOCK`.
      - **valoarea implicită**: *„Default is…”*. Exemplu: la `payload_format_version` e `1.0`, dar codul meu are nevoie de `2.0`.
    - Exemplu: la `aws_apigatewayv2_integration` doar 2 argumente sunt Required (`api_id`, `integration_type`), însă eu scriu 5.
  - **Attribute Reference**: ce poți **citi** după creare (`.arn`, `.id`, `.json`).
  - **Import**: cum aduci în Terraform o resursă creată manual.
  - Pe paginile generate automat (de exemplu providerul `archive`), aceleași informații stau sub **Schema**: *Required* + *Optional* = ce scrii, *Read-Only* = ce citești.
- Metoda mea: copiez din **Example Usage** exemplul cel mai apropiat, apoi verific fiecare linie în Argument Reference (sau Schema). Example Usage arată adesea și alte resurse legate între ele, de exemplu Lambda + rol + zip.
- Versiunea providerului se alege din meniul din stânga sus. `latest` e ok cât timp suntem pe 6.x.
- În VS Code: mouse-ul pe tipul resursei arată descrierea și un link spre documentație.
- **Cum adaug un provider nou** (de exemplu `archive`):
  - Pe pagina providerului (`registry.terraform.io/providers/hashicorp/archive`), butonul **USE PROVIDER** (dreapta sus) dă blocul gata făcut pentru `required_providers`.
  - Acolo versiunea e fixată exact (`"2.8.1"`). Eu o schimb în `"~> 2.8"`, ca să accept versiunile noi compatibile (2.8.x, 2.9…), dar nu 3.0, care poate strica ceva.
  - Al doilea bloc din snippet, `provider "archive" {}`, poate lipsi dacă pagina **Overview** spune *„requires no configuration”*. AWS, în schimb, are nevoie de `region`, deci de `providers.tf`.
  - Fără declarare, Terraform ghicește singur `hashicorp/archive` (după prefixul `archive_` din `archive_file`), dar fără limită de versiune. De aceea îl declarăm explicit.

**Limbajul Terraform**: developer.hashicorp.com/terraform/language (variabile, data sources, `lifecycle`…).

**AWS**:
- docs.aws.amazon.com: ghidul fiecărui serviciu.
- **Service Authorization Reference**: lista exactă de acțiuni IAM ale unui serviciu (de exemplu `dynamodb:GetItem`) și pe ce ARN-uri se aplică.
- **Rețeta pentru un `statement` IAM** (exemplu: logurile Lambda):
  1. **Ce acțiuni?** Ghidul serviciului sau politica gestionată de AWS pentru cazul meu. `AWSLambdaBasicExecutionRole` = `logs:CreateLogGroup`, `CreateLogStream`, `PutLogEvents` pe `"*"`.
  2. **Pe ce ARN?** Service Authorization Reference, secțiunea **Actions** (nu *Operations*: acolo scrie doar ce permisiuni cere un apel API). Steluța din `log-group*` înseamnă **obligatoriu** (antetul coloanei e *Resource types (\*required)*), nu „orice”. Coloana *Resource types* spune pe ce resursă lucrează acțiunea: `CreateLogStream` și `PutLogEvents` → `log-stream*`, cu ARN-ul `…:log-group:<grup>:log-stream:<stream>`. De aici vine `"${…log_group.arn}:*"`.
  3. **Cum scriu în Terraform?** Pagina `aws_iam_policy_document` (statement, sid, effect, actions, resources) + Attribute Reference la resursa țintă (`aws_cloudwatch_log_group.arn`, fără `:*` la final).
  4. **Strâng drepturile:** exemplele din documentație sunt largi (`"*"`, `arn:aws:logs:*:*:*`). Eu scot ce face deja Terraform (`CreateLogGroup`) și limitez resursa la grupul meu.

| Subiect | Link |
|---|---|
| `aws_caller_identity` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity |
| `aws_iam_policy_document` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document |
| `aws_iam_role` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role |
| `aws_iam_role_policy` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy |
| `aws_dynamodb_table` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/dynamodb_table |
| `aws_lambda_function` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function |
| `aws_cloudwatch_log_group` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group |
| `archive_file` | https://registry.terraform.io/providers/hashicorp/archive/latest/docs/data-sources/file |
| `aws_apigatewayv2_api` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/apigatewayv2_api |
| `aws_apigatewayv2_integration` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/apigatewayv2_integration |
| `aws_apigatewayv2_route` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/apigatewayv2_route |
| `aws_apigatewayv2_stage` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/apigatewayv2_stage |
| `aws_lambda_permission` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission |
| Throttling HTTP API | https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-throttling.html |
| Providerul `archive` (USE PROVIDER) | https://registry.terraform.io/providers/hashicorp/archive/latest |
| `required_providers` | https://developer.hashicorp.com/terraform/language/providers/requirements |
| Variabilele puse automat de Lambda | https://docs.aws.amazon.com/lambda/latest/dg/configuration-envvars-runtime.html |
| Constrângeri de versiune (`~>`) | https://developer.hashicorp.com/terraform/language/expressions/version-constraints |
| Data sources (limbaj) | https://developer.hashicorp.com/terraform/language/data-sources |
| `TF_LOG` (debugging) | https://developer.hashicorp.com/terraform/internals/debugging |
| Module: root și child (secțiunea Hierarchy) | https://developer.hashicorp.com/terraform/language/modules |
| Blocul `module` (`source`, argumente) | https://developer.hashicorp.com/terraform/language/block/module |
| `path.module` / `path.root` (secțiunea Filesystem and Workspace Info) | https://developer.hashicorp.com/terraform/language/expressions/references |
| Blocul `moved` (refactoring) | https://developer.hashicorp.com/terraform/language/modules/develop/refactoring |
| Output-urile unui child module (`module.<NUME>.<OUTPUT>`) | https://developer.hashicorp.com/terraform/language/values/outputs |
| `for_each` (secțiunile Usage și Referring to instances) | https://developer.hashicorp.com/terraform/language/meta-arguments/for_each |
| `toset` | https://developer.hashicorp.com/terraform/language/functions/toset |
| `moved` pentru `for_each` (Enable count or for_each for a resource) | https://developer.hashicorp.com/terraform/language/modules/develop/refactoring |
| `for_each` și valorile sensibile (secțiunea Limitations on values) | https://developer.hashicorp.com/terraform/language/meta-arguments/for_each |
| `nonsensitive` | https://developer.hashicorp.com/terraform/language/functions/nonsensitive |
| Expresia `for` | https://developer.hashicorp.com/terraform/language/expressions/for |
| `alltrue` | https://developer.hashicorp.com/terraform/language/functions/alltrue |
| `keys` | https://developer.hashicorp.com/terraform/language/functions/keys |
| `count` (secțiunea How to choose between count and for_each) | https://developer.hashicorp.com/terraform/language/meta-arguments/count |
| Expresia condițională (`? :`, Create a resource conditionally) | https://developer.hashicorp.com/terraform/language/expressions/conditionals |
| `one` | https://developer.hashicorp.com/terraform/language/functions/one |
| Metricile Lambda (`Duration`, secțiunea Performance metrics) | https://docs.aws.amazon.com/lambda/latest/dg/monitoring-metrics-types.html |
| Workspaces: când NU le folosești (When Not to Use Multiple Workspaces) | https://developer.hashicorp.com/terraform/cli/workspaces |
| `-chdir` (rulezi Terraform pentru alt folder) | https://developer.hashicorp.com/terraform/cli/commands |
| `source` cu căi locale (`./`, `../`) | https://developer.hashicorp.com/terraform/language/block/module |
| `plan`: Planning Modes (normal, `-refresh-only`) | https://developer.hashicorp.com/terraform/cli/commands/plan |
| Tutorial: refresh-only și drift | https://developer.hashicorp.com/terraform/tutorials/state/refresh |
| Retenția logurilor din consolă (Change log data retention) | https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html |
| Import: prezentare (Workflows) | https://developer.hashicorp.com/terraform/language/import |
| Blocul `import` (`to`, `id`, `for_each`) | https://developer.hashicorp.com/terraform/language/block/import |
| ID-ul de import al unui log group (secțiunea Import) | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group |
| Parameter Store (tipuri: String, StringList, SecureString) | https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html |
| Standard vs Advanced (cost, mărime) | https://docs.aws.amazon.com/systems-manager/latest/userguide/parameter-store-advanced-parameters.html |
| `aws ssm put-parameter` (`--type`, `--key-id`) | https://docs.aws.amazon.com/cli/latest/reference/ssm/put-parameter.html |
| `aws_ssm_parameter` (data source) | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssm_parameter |
| `jsondecode` | https://developer.hashicorp.com/terraform/language/functions/jsondecode |
| GitHub OIDC în AWS (URL provider, audiență, trust policy) | https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws |
| GitHub OIDC: formatul `sub` (environment, pull_request, imutabil) | https://docs.github.com/en/actions/reference/security/oidc |
| `aws_iam_openid_connect_provider` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_openid_connect_provider |
| Politica AWS `ReadOnlyAccess` | https://docs.aws.amazon.com/aws-managed-policy/latest/reference/ReadOnlyAccess.html |
| Lock-ul S3 (`use_lockfile`) și permisiunile lui | https://developer.hashicorp.com/terraform/language/backend/s3 |
| Condiții cu mai multe chei sau valori (ȘI / SAU) | https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-logic-multiple-context-keys-or-values.html |
| `iam:PassRole` și `iam:PassedToService` | https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_passrole.html |
| Acțiuni, resurse și ARN-uri pe servicii (Service Authorization Reference) | https://docs.aws.amazon.com/service-authorization/latest/reference/reference_policies_actions-resources-contextkeys.html |
| Permissions boundaries | https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_boundaries.html |
| `aws iam simulate-principal-policy` (simulatorul de politici) | https://docs.aws.amazon.com/cli/latest/reference/iam/simulate-principal-policy.html |
| GitHub Environments: pașii din UI | https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments |
| Regulile unui environment (branch-uri, reviewers, bypass) | https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments |
| Aprobarea workflow-urilor din fork-uri | https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository |
| API-ul REST pentru environments (`gh api …/environments`) | https://docs.github.com/en/rest/deployments/environments |
| Sintaxa workflow-urilor GitHub Actions | https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax |
| OIDC cu AWS în GitHub Actions | https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws |
| `aws-actions/configure-aws-credentials` | https://github.com/aws-actions/configure-aws-credentials |
| `hashicorp/setup-terraform` | https://github.com/hashicorp/setup-terraform |
| `environment` și `needs` într-un job | https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idenvironment |
| Aprobarea unui deployment (Review deployments) | https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments |
| `terraform apply` cu plan salvat | https://developer.hashicorp.com/terraform/cli/commands/apply |
| TFLint | https://github.com/terraform-linters/tflint |
| Configurația TFLint (`.tflint.hcl`) | https://github.com/terraform-linters/tflint/blob/master/docs/user-guide/config.md |
| Regulile Terraform din TFLint | https://github.com/terraform-linters/tflint-ruleset-terraform/blob/main/docs/rules/README.md |
| Regulile AWS din TFLint | https://github.com/terraform-linters/tflint-ruleset-aws/blob/master/docs/rules/README.md |
| Trivy: filtrarea problemelor (`.trivyignore.yaml`) | https://trivy.dev/latest/docs/configuration/filtering/ |
| `aquasecurity/trivy-action` | https://github.com/aquasecurity/trivy-action |
| Logurile de acces pentru HTTP API (și permisiunile lor) | https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-logging.html |
| Variabilele `$context` pentru HTTP API | https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-logging-variables.html |
| Alarme CloudWatch cu topic SNS criptat | https://repost.aws/knowledge-center/cloudwatch-configure-alarm-sns |
| `terraform test`: `run`, `assert`, `expect_failures` | https://developer.hashicorp.com/terraform/language/tests |
| Provideri falși (`mock_provider`, `mock_data`) | https://developer.hashicorp.com/terraform/language/tests/mocking |
| Comanda `terraform test` | https://developer.hashicorp.com/terraform/cli/commands/test |
| `needs` și `always()` în GitHub Actions | https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idneeds |
| Acțiuni fixate pe SHA (securitate) | https://docs.github.com/en/actions/reference/security/secure-use#using-third-party-actions |
| Opțiunile `dependabot.yml` | https://docs.github.com/en/code-security/dependabot/working-with-dependabot/dependabot-options-reference |
| Acțiune compusă (composite action) | https://docs.github.com/en/actions/tutorials/create-actions/create-a-composite-action |
| Securitatea workflow-urilor (script injection) | https://docs.github.com/en/actions/reference/security/secure-use |
| Permissions boundaries în IAM | https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_boundaries.html |
| `aws_iam_policy` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy |
| `permissions_boundary` pe `aws_iam_role` | https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role |
| Comenzile Dependabot în comentarii (`@dependabot ignore …`) | https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-pull-request-comment-commands |
| Despre README pe GitHub | https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-readmes |
| Markdown pe GitHub (tabele, imagini, text alternativ) | https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax |
| Skill-ul `diagram-design` | https://github.com/cathrynlavery/diagram-design |
| Simulatorul de politici IAM | https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html |
| Roluri IAM | https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles.html |
| Chei temporare (STS) | https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_temp.html |
| Rolul de execuție Lambda | https://docs.aws.amazon.com/lambda/latest/dg/lambda-intro-execution-role.html |
| Elementele unei politici JSON | https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_elements.html |
| Acțiunile IAM pentru DynamoDB | https://docs.aws.amazon.com/service-authorization/latest/reference/list_dynamodb.html |
| Acțiunile IAM pentru CloudWatch Logs | https://docs.aws.amazon.com/service-authorization/latest/reference/list_logs.html |
| Politica `AWSLambdaBasicExecutionRole` | https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AWSLambdaBasicExecutionRole.html |
| Formatul ARN | https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_identifiers.html |

---

## Terraform

### Piesele de bază

Terraform lucrează cu trei piese:

- **Provider**: plugin-ul care știe să vorbească cu un anumit serviciu. Pentru AWS e `hashicorp/aws` și transformă codul tău în apeluri către API-ul AWS.
- **Resource**: un obiect real pe care Terraform îl creează și îl administrează, de exemplu un bucket S3.
- **State**: fișierul `terraform.tfstate`, în care Terraform ține minte ce a creat. La fiecare rulare compară trei lucruri: codul (ce vrei), state-ul (ce știe că a creat) și realitatea din AWS. Din diferența lor rezultă planul.

### Sintaxa

- **HCL** (HashiCorp Configuration Language) = limbajul fișierelor `.tf`. E **declarativ**: descrii *ce* vrei să existe, nu pașii prin care se creează.
- Blocul `terraform { ... }` spune ce versiune de Terraform și ce provideri folosește proiectul.
- Blocul `provider "aws" { ... }` configurează providerul (de exemplu regiunea). Cheile de acces **nu** se scriu aici: providerul le citește singur din `~/.aws`.
- `resource "aws_s3_bucket" "first"`: primul nume e **tipul** (definit de provider), al doilea e **numele local**, ales de tine. Împreună formează adresa resursei: `aws_s3_bucket.first`.
- Constrângeri de versiune: `~> 6.0` înseamnă „orice 6.x, dar nu 7.0”. Versiunile majore pot aduce schimbări incompatibile, de aceea le limităm.

### Organizarea fișierelor

- Terraform citește **toate** fișierele `.tf` din folder și le tratează ca pe unul singur. Numele fișierelor sunt doar o convenție, pentru oameni.
- Convenția uzuală: `versions.tf`, `providers.tf`, `variables.tf`, `locals.tf`, `main.tf`, `outputs.tf`.

### Module (etapa 6)

```
rădăcina proiectului = ROOT MODULE        modules/url-shortener/ = CHILD MODULE
  main.tf:   module "app" { ... }  ──────►  variables.tf  (ușa de INTRARE)
             project_name = ...             dynamodb.tf, lambda.tf, ... (private)
  outputs.tf: module.app.table_name ◄────  outputs.tf    (ușa de IEȘIRE)
  moved.tf:  adresă veche → adresă nouă
```

- **Modul** = un folder cu fișiere `.tf`. Orice proiect Terraform e deja un modul.
- **Root module** = folderul în care rulezi `terraform plan/apply`. La noi: rădăcina proiectului. Doar el are `backend.tf` și `providers.tf`.
- **Child module** = un folder chemat dintr-un bloc `module "<nume>" { source = "./..." }`. La noi: `modules/url-shortener`, chemat cu numele `app`.
- `source` = unde stă codul modulului: un folder local (`./...`) sau o sursă din Registry/Git.
- **Cele două uși**: modulul primește valori **doar** prin variabilele lui (`variables.tf`) și dă valori **doar** prin output-urile lui (`outputs.tf`). Restul e privat: rădăcina nu poate scrie `aws_dynamodb_table.links`, ci doar `module.app.table_name`.
- **`path.module`** = folderul modulului **în care e scrisă** expresia. În `main.tf` din rădăcină → rădăcina proiectului. În `lambda.tf` din modul → `modules/url-shortener`.
- **`path.root`** = mereu folderul root module, oriunde ai scrie expresia.
- De aceea căile spre `app/dist/index.js` și `build/lambda.zip` se calculează în rădăcină și intră în modul ca variabile (`lambda_source_file`, `lambda_zip_file`).
- **Adresa unei resurse** din modul primește prefixul modulului: `aws_dynamodb_table.links` devine `module.app.aws_dynamodb_table.links`. Pentru Terraform e altă adresă.
- **Blocul `moved`** (`from` = adresa veche, `to` = adresa nouă) îi spune lui Terraform că e același obiect, doar mutat. Fără el, planul ar fi: distruge la adresa veche și creează la cea nouă, adică tabela s-ar pierde cu tot cu date. Cu el: `has moved to`, `0 to destroy`.
- `apply` după mutare: *„0 added, 0 changed, 0 destroyed”*, dar **scrie noile adrese în state**. Verific cu `terraform state list` (toate încep cu `module.app.`). Planurile următoare nu mai arată `has moved`, ci *„No changes”*.
- Data sources (`archive_file`, `aws_iam_policy_document`) nu au nevoie de `moved`: nu stau în AWS, se recitesc la fiecare plan.
- Blocurile `moved` se păstrează: documentația recomandă să nu le ștergi (ștergerea e o schimbare incompatibilă pentru cine n-a aplicat încă).
- Modulul are `required_providers` (în `versions.tf`), dar **nu** are bloc `provider` și nici `backend`: le moștenește din rădăcină.
- Validările stau **și în modul**: modulul trebuie să fie sigur și dacă îl cheamă altcineva.
- După ce adaugi sau schimbi un bloc `module`, rulezi `terraform init` (instalează modulul în `.terraform/modules`).

### for_each și count (etapa 6B)

- **`for_each`** = un singur bloc `resource` creează **mai multe instanțe**, câte una pentru fiecare element dintr-un **map** sau dintr-un **set de stringuri**.
- O listă nu e acceptată direct. O transform cu `toset([...])` (elimină și duplicatele, fără ordine).
- În bloc: `each.key` = cheia elementului curent. La un set, `each.value` e același lucru cu `each.key`.
- Adresa unei instanțe: `aws_apigatewayv2_route.routes["POST /links"]`, adică tip.nume[cheie].
- **De ce `for_each` și nu `count`**: `count` numerotează instanțele `[0]`, `[1]`... Dacă scot primul element, toate cele de după se renumerotează, iar Terraform le distruge și le recreează. Cu `for_each`, cheia e un text stabil, deci scot o rută și doar ea dispare.
- `count` rămâne bun pentru „0 sau 1 bucăți” (o resursă opțională): `count = var.x ? 1 : 0`.
- Trecerea de la două resurse separate la una cu `for_each` se face tot cu `moved`, de la `...route.create_link` la `...route.routes["POST /links"]`.
- Un bloc `moved` scris **în modul** folosește adrese relative la modul, fără `module.app.`. Plan-ul le afișează cu prefix.
- Blocurile `moved` se pot înlănțui (A → B, apoi B → C). Documentația recomandă asta ca istoric al mutărilor.

### for_each cu valori sensibile (etapa 6C: mai multe emailuri)

- `for_each` **nu acceptă valori `sensitive`**. Cheia apare în adresa instanței (`email["main"]`), iar Terraform afișează mereu adresele în plan. Eroarea e *„Invalid for_each argument: Sensitive values… cannot be used”*.
- Soluția: un **map cu etichete** (`{ main = "adresa" }`). `for_each` primește doar **cheile** (etichetele), iar adresa rămâne secretă:
  - `keys(map)` = lista cheilor;
  - `nonsensitive(...)` scoate marcajul „sensibil”. Îl folosesc **doar** pe ce nu e secret: aici etichetele, nu emailurile.
  - în bloc: `endpoint = var.alert_emails[each.key]` → în plan apare `(sensitive value)`.
- **Expresia `for`** construiește o listă din alta: `[for email in values(var.alert_emails) : can(regex(..., email))]` dă `[true, true, …]`.
- `alltrue([...])` = `true` doar dacă toate elementele sunt `true`. Cu `for`, validez **fiecare** email din map.
- Eticheta din `terraform.tfvars` trebuie să fie **exact** cea din `moved` (`main`). Altfel planul ar șterge abonarea veche și ar crea alta nouă, neconfirmată.

### count pentru o resursă opțională (etapa 6D)

- `count = N` creează N instanțe, numerotate de la 0: `alarm[0]`, `alarm[1]`…
- **Resursă opțională**: `count = var.enable_x ? 1 : 0`. Cu `true` ai 1 instanță, cu `false` ai 0, adică resursa nu există deloc.
- **Expresia condițională**: `condiție ? valoare_dacă_true : valoare_dacă_false`.
- Variabila de tip `bool` cu `default = false`: resursa e oprită până o pornești din `terraform.tfvars` (`enable_duration_alarm = true`).
- Referința la o resursă cu `count` are nevoie de index: `aws_x.y[0].arn`. Cu `count = 0`, `[0]` dă eroare.
- Varianta sigură: `one(aws_x.y[*].arn)`. `[*]` (splat) face o listă cu 0 sau 1 elemente, iar `one()` dă elementul sau `null` dacă lista e goală. Un output cu `null` nu apare deloc.
- **Când `count` și când `for_each`**: `count` pentru instanțe aproape identice sau pentru „0 sau 1”; `for_each` când fiecare instanță are valori proprii (rute, emailuri).
- Pragul alarmei e calculat din timeout-ul funcției: `aws_lambda_function.api.timeout * 1000 * 0.8` = 4000 ms. Dacă schimb timeout-ul, pragul se schimbă singur.
- Metrica `Duration` e în **milisecunde**. `Maximum` = cea mai lentă invocare din perioadă.

### Medii separate: dev și prod (etapa 7)

```
modules/url-shortener/   aplicația, scrisă O SINGURĂ dată
envs/dev/    root module → module "app" { source = "../../modules/url-shortener" }   state: dev/terraform.tfstate
envs/prod/   root module → același modul, alte valori                               state: prod/terraform.tfstate
```

- **Un folder pentru fiecare mediu.** Fiecare e un root module separat, cu backend-ul lui (alt `key` în același bucket), cu `.terraform/` și cu `terraform.tfvars` propriu.
- **De ce nu workspaces:** toate workspace-urile unui folder folosesc același backend și aceleași chei. Documentația spune că nu sunt potrivite pentru separarea dev/prod (*„not a suitable isolation mechanism”*).
- Avantaj: un `apply` în `envs/dev` **nu poate** atinge `prod`, pentru că are alt state.
- Comenzile se rulează din folderul mediului (`cd envs/dev`) sau din rădăcină cu `terraform -chdir=envs/dev plan`.
- Căile relative pornesc din folderul mediului: modulul e la `../../modules/url-shortener`, codul la `${path.module}/../../app/dist/index.js`.
- Mutarea fișierelor `.tf` din rădăcină în `envs/dev` **nu** schimbă state-ul. Backend-ul are același `key`, iar adresele (`module.app.…`) rămân la fel.
- `.terraform/` (≈805 MB, providerii) se poate muta cu tot cu folderul. Altfel `init` îl descarcă din nou.
- `git add .` adaugă doar folderul **curent**, cu subfolderele lui. Rulat din `envs/dev`, nu prinde `NOTES.md` din rădăcină. Commit-urile le fac din rădăcină.
- **Valorile fiecărui mediu sunt împărțite în două fișiere:**
  - `settings.auto.tfvars`: setări care **nu** sunt secrete (`environment`, `enable_duration_alarm`). **Urcă în Git**, ca să se vadă ce rulează în fiecare mediu.
  - `terraform.tfvars`: date personale (`alert_emails`). **Nu** urcă în Git.
  - `.gitignore` le ignoră pe toate `*.tfvars`, cu o excepție: `!envs/*/settings.auto.tfvars`. `!` = „nu ignora”.
- `environment` **nu mai are `default`**. Dacă lipsește din `settings.auto.tfvars`, Terraform se oprește și cere valoarea, în loc să ghicească „dev”.
- State-urile se văd în S3: bucket-ul de state, folderele `dev/` și `prod/`. **Show versions** arată istoricul, iar `.tflock` apare cât rulează o comandă. Nu le editez și nu le șterg de mână. Conțin emailul în clar: `sensitive` ascunde valoarea doar în output, nu și în fișier.
- În Git Bash: căile se scriu cu `/`; `\` e caracter de escape (`mkdir envs\prod` creează `envsprod`). `Copy-Item`/`Move-Item` sunt PowerShell; în Bash folosesc `cp`/`mv`.

### Drift (etapa 7C)

- **Drift** = realitatea din AWS nu mai seamănă cu ce știe Terraform, fiindcă cineva a schimbat ceva din consolă sau din CLI, nu prin cod.
- La fiecare `plan`, Terraform citește resursele din AWS (refresh) și compară trei lucruri: **codul**, **state-ul** și **realitatea**.
- `terraform plan -refresh-only`: arată **doar** ce s-a schimbat în afara lui Terraform (*„Objects have changed outside of Terraform”*). Nu propune nicio modificare în AWS.
- `terraform plan` normal: propune să aducă realitatea înapoi la **cod** (`~ update in-place`).
- Două variante:
  1. **Codul câștigă** (de obicei): `terraform apply` anulează modificarea manuală.
  2. **Păstrez modificarea**: o scriu în cod. Planul devine „No changes”. Schimbarea manuală devine oficială, cu istoric în Git.
- `terraform apply -refresh-only` doar actualizează state-ul. Codul rămâne cu valoarea veche, deci următorul `plan` ar vrea tot s-o schimbe înapoi.
- Drift-ul dintr-un mediu nu atinge celălalt: au state-uri separate.

### Import (etapa 7D)

- **Import** = Terraform „adoptă” o resursă care există deja în AWS, creată de mână. N-o șterge și n-o recreează. O trece doar în state.
- Am nevoie de **două lucruri**:
  1. un bloc `resource` în cod, care descrie resursa;
  2. un bloc `import { to = <adresa din cod>, id = <ID-ul din AWS> }`.
- `id` diferă de la o resursă la alta. Îl găsesc în pagina resursei din Registry, la secțiunea **Import**. La un log group, ID-ul e **numele** lui.
- `to` poate arăta și în modul: `module.app.aws_cloudwatch_log_group.api_access`. Blocul `import` îl pun în folderul mediului (`envs/dev/imports.tf`), fiindcă resursa manuală există doar în dev.
- Planul arată `will be imported`, apoi rezumatul *„Plan: 1 to import, …”*. Dacă resursa din AWS diferă de cod (de exemplu retenția), același plan o și modifică (`~`).
- Importul adoptă resursa **așa cum e**. Apoi codul câștigă, ca la drift.
- Dacă `id` e greșit: *„Cannot import non-existent remote object”*. Nu se creează și nu se strică nimic.
- Alternativă: `terraform plan -generate-config-out=generated.tf` scrie singur blocul `resource` pornind de la `import`. E util pentru resurse cu multe setări.
- În `prod` nu există resursa manuală, deci același cod o **creează** (`1 to add`). Blocul `import` stă doar în `envs/dev`.
- Un log group **nu poate fi redenumit**: un nume nou înseamnă alt log group.

### CI/CD cu GitHub Actions și OIDC (etapa 8)

```
PR ──► GitHub Actions ──(token OIDC)──► AWS STS ──► rol „plan” (citire)   ──► fmt, validate, plan dev + prod
merge în main ──────────(token OIDC)──► AWS STS ──► rol „apply” (proiect) ──► apply dev ──► [aprobarea mea] ──► apply prod
emailul: SSM Parameter Store (SecureString) ◄── citit de Terraform; nu stă nici în Git, nici în GitHub
```

- **8A**: emailul se mută în **SSM Parameter Store**.
- **8B**: `global/`: providerul OIDC și cele două roluri IAM.
- **8C**: workflow-ul pentru PR (plan).
- **8D**: workflow-ul după merge (apply).

#### Parameter Store (8A)

- **Parameter Store** = un depozit de valori cu nume, în contul AWS: `/url-shortener/dev/alert-emails`.
- **SecureString** = valoare criptată cu KMS. Fără `--key-id`, se folosește cheia gestionată de AWS (`aws/ssm`). Toți utilizatorii din cont o pot folosi la decriptare, deci nu e nevoie de permisiuni KMS separate.
- Parametrii **Standard** sunt gratuiți (maxim 4 KB). **Advanced** costă.
- Pentru parole, chei API sau token-uri, AWS recomandă **Secrets Manager**. Pentru un email, Parameter Store e suficient.
- În Terraform: `data "aws_ssm_parameter"` citește valoarea (`.value` e marcată sensibilă), iar `jsondecode(...)` transformă textul JSON `{"main":"…"}` într-un map.
- Numele care încep cu `/` trebuie protejate în Git Bash: `MSYS_NO_PATHCONV=1 aws ssm …`. Altfel Bash le transformă în căi Windows.
- După mutare, `terraform.tfvars` nu mai e necesar. Emailul stă doar în AWS (și în state, ca înainte).
- În Registry există două pagini cu același nume. **Resource** `aws_ssm_parameter` creează parametrul și cere `name` + `type`. **Data source** `aws_ssm_parameter` doar citește și cere doar `name`; `type` vine înapoi ca atribut.
- Validarea emailului a rămas doar în **modul** (`modules/url-shortener/variables.tf`). Rulează la `plan`, după ce SSM e citit. `validate` nu o poate verifica, pentru că nu citește din AWS.
- Atenție: `parameters.tf` stă în `envs/<mediu>/`, nu în modul. Pus din greșeală în modul, SSM era citit de **două ori** (`module.app.data.aws_ssm_parameter…`), iar `prod` nu-și găsea data source-ul.

#### OIDC și rolul „plan” (8B)

- `global/` = al treilea root, pentru resursele comune ambelor medii: providerul OIDC și rolurile pentru GitHub Actions. Are state-ul lui (`global/terraform.tfstate`) și îl aplic **doar eu, local**, niciodată din CI.
- **Providerul OIDC** (`token.actions.githubusercontent.com`, audiența `sts.amazonaws.com`) îi spune contului AWS: „am încredere în biletele semnate de GitHub”. Unul singur pe cont, pentru același URL.
- Thumbprint-ul nu mai e necesar pentru GitHub: AWS verifică certificatul cu propria listă de autorități (CA). Dacă nu-l dai, AWS completează singur unul (apare în consolă), dar nu-l folosește.
- În consolă: IAM → **Identity providers** (providerul), IAM → **Roles** → tab-urile **Permissions** și **Trust relationships**. IAM e global: în dreapta sus scrie „Global”, nu o regiune.
- **Trust policy** = cine are voie să preia rolul. Condiții: `aud` = `sts.amazonaws.com` și `sub` = exact identitatea job-ului.
- Formatul `sub`: repo-urile create după **15 iulie 2026** au format **imutabil**, cu ID-uri: `repo:catalinstefanoiu@126771145/terraform-url-shortener@1455251711:pull_request`. Prefixul real se vede cu `gh api repos/<owner>/<repo>/actions/oidc/customization/sub`. Exemplele vechi (`repo:owner/repo:…`) nu s-ar potrivi.
- `sub` după eveniment: `…:pull_request` (PR), `…:environment:dev` (job cu environment; are prioritate), `…:ref:refs/heads/main` (branch).
- Rolul **plan**: `ReadOnlyAccess` (politică AWS) + voie să scrie/șteargă doar fișierele de lock `dev/…tflock` și `prod/…tflock`.
- Numele rolurilor CI încep cu `github-actions-`, nu cu `url-shortener-`, ca rolul „apply” (8B-2) să nu se poată modifica singur.
- Logica în `Condition`: **chei diferite** (`aud`, `sub`) = **ȘI**; **mai multe valori** în aceeași cheie = **SAU**. Cuvintele „și”/„sau” nu apar în JSON, sunt implicite.

#### Rolul „apply” (8B-2)

- Trust: `sub` = `…:environment:dev` **SAU** `…:environment:prod`. Doar job-urile care folosesc un GitHub Environment.
- Permisiuni (inline, `deploy-url-shortener`): limitate **după nume** la `url-shortener-*` (tabele, funcții, roluri, topic-uri, alarme, log groups, parametri `/url-shortener/*`), dar largi **după acțiune** (`dynamodb:*`, `lambda:*` …). IAM are o listă explicită de acțiuni.
- `iam:PassRole` doar către `lambda.amazonaws.com` (condiția `iam:PassedToService`).
- API Gateway: ID-urile sunt aleatorii, deci limita e „toate HTTP API-urile din eu-north-1”.
- State: citire/scriere doar `dev/*` și `prod/*`, **niciodată** `global/*`.
- Verificare fără să rulez nimic cu rolul: `aws iam simulate-principal-policy --policy-source-arn <rol> --action-names <acțiune> --resource-arns <arn>` → `allowed` sau `implicitDeny` (refuzat pentru că nicio regulă nu permite).
- Limită cunoscută: rolul poate scrie orice politică pe rolurile `url-shortener-*`, deci în teorie își poate lărgi drepturile prin Lambda. Protecția: rulează doar din `main` (după merge), prod cere aprobarea mea. Soluția completă = **permissions boundary** (idee pentru etapa 9).

#### Porțile dev și prod (8C-1)

- Un **GitHub Environment** e o „poartă” setată în GitHub (Settings → Environments), nu în cod. Un job cu `environment: dev` pornește doar după ce trece regulile porții; abia atunci token-ul OIDC are `sub = …:environment:dev`, adică ce cere rolul apply.
- De ce înaintea workflow-ului: un environment care nu există e creat automat, **fără reguli**, la prima folosire. Am închis poarta înainte să existe drumul.
- `dev`: regula de branch `main` (Selected branches and tags). Se compară cu `GITHUB_REF`: `refs/heads/main` după merge trece, `refs/pull/<nr>/merge` dintr-un PR nu.
- `prod`: aceeași regulă `main` + **Required reviewers** = eu. Jobul stă în „Waiting” până aprob. „Prevent self-review” e oprit, altfel nu mi-aș putea aproba propriul deploy.
- La amândouă am debifat „Allow administrators to bypass…” (implicit e bifat), ca regulile să se aplice și mie. Atenție: bifa se salvează doar cu butonul „Save protection rules”, separat de regula de branch.
- Fără environment secrets: cu OIDC nu există chei de păstrat.
- Fork-uri: Settings → Actions → General → „Require approval for all external contributors”. Un PR dintr-un fork nu rulează nimic până nu apăs „Approve and run”.
- Verificare (doar citire): `gh api repos/<owner>/<repo>/environments --jq '.environments[] | {name, can_admins_bypass, rules: [.protection_rules[].type]}'` → dev `["branch_policy"]`, prod `["required_reviewers","branch_policy"]`, ambele `can_admins_bypass: false`.
- Jobul de plan (8C-2) **nu** folosește environment, deci `sub = …:pull_request` → primește doar rolul plan.

#### Workflow-ul de plan (8C-2)

- Fișier: `.github/workflows/plan.yml`. Pornește la fiecare `pull_request` către `main` și rulează o dată pentru `dev` și o dată pentru `prod` (`matrix`).
- Pași: checkout → Node 24 → `npm ci` + typecheck + build (`dist/` nu e în Git) → Terraform 1.17.1 → `fmt -check` → rolul plan prin OIDC → `init` → `validate` → `plan`.
- `permissions: id-token: write` = workflow-ul poate cere token-ul OIDC. Fără chei AWS în GitHub.
- `if: …head.repo.full_name == github.repository` = PR-urile din fork-uri nu rulează job-ul.
- `concurrency` per PR + `cancel-in-progress` = un push nou anulează rularea veche.
- Primul rezultat (PR #6): ambele job-uri verzi, „Assuming role with OIDC”, „No changes” la dev și la prod → același cod pe Linux ca pe Windows, inclusiv zip-ul Lambda.
- YAML: nivelul e dat de spații (fără tab-uri). `steps:` trebuie să fie în interiorul job-ului; `matrix:` sub `strategy:`.
- VS Code: punctul ● pe tab = modificări nesalvate; dacă fișierul s-a schimbat pe disc, „File: Revert File” îl reîncarcă.
- Logurile sunt publice (repo public); valorile `sensitive` apar ca `(sensitive value)`.

#### Workflow-ul de apply (8D)

- Fișier: `.github/workflows/apply.yml`. Pornește la `push` pe `main` (un merge de PR e un push) sau de mână (`workflow_dispatch`, butonul „Run workflow”). Nu pornește dacă s-au schimbat doar `**.md` sau `docs/**` (`paths-ignore`).
- Două job-uri: `dev` (`environment: dev`) și `prod` (`environment: prod`, `needs: dev`). Prod pornește doar dacă dev a reușit și doar după ce aprob eu („Review deployments” → „Approve and deploy”).
- `environment:` e cheia: abia cu el token-ul are `sub = …:environment:dev|prod` și primește rolul apply.
- `plan -out=tfplan` apoi `apply tfplan`: se aplică exact planul din log, fără „yes”. Dacă AWS s-a schimbat între timp, Terraform refuză planul vechi.
- `concurrency: terraform-apply` cu `cancel-in-progress: false`: niciodată două apply-uri deodată și nu se oprește un apply la jumătate; următorul așteaptă la coadă.
- Aprob prod înainte să-i văd planul în rulare, deci planul de prod îl citesc în PR (`plan (prod)`) înainte de merge.
- Un workflow nou cu `push` pe `main` apare în Actions abia după ce ajunge pe `main` (`gh run list --workflow terraform-apply` nu-l găsește înainte de merge).
- Simulatorul IAM nu poate evalua `sns:GetSubscriptionAttributes` (refuză chiar și cu `"Resource": "*"` dacă îi dau un ARN). Primul apply real pe dev e testul adevărat.
- Idee pentru etapa 9: pașii comuni dev/prod într-un *reusable workflow* (`workflow_call`).

- Primul apply din CI (PR #6, 2026-12-04): `apply (dev)` automat, `apply (prod)` după aprobare („First deploy to prod”); ambele „Apply complete! 0 added, 0 changed, 0 destroyed”. ID-ul rolului din log diferă de cel de la plan → a primit rolul apply.

#### Schimbări doar pe dev, fără prod

| Vrei | Cum |
|---|---|
| ceva ce rămâne doar pe dev, permanent | o setare în `envs/dev/settings.auto.tfvars` (cum e `enable_duration_alarm`), iar prod rămâne cu valoarea lui. Planul de prod arată „No changes”, așa că aprobarea nu strică nimic |
| să încerci rapid ceva pe dev, din branch | `terraform apply` local din `envs/dev`, de pe branch-ul tău, cum făceam înainte de CI |

- Apply-ul local rămâne în dev doar până la următorul merge: apply-ul din GitHub aduce dev înapoi la ce e pe `main`.
- Dacă totuși nu vreau ca un merge să ajungă în prod: **Reject**, nu las rularea în „Waiting”. O rulare care așteaptă aprobarea ține ocupat grupul `concurrency`, iar următorul deploy (inclusiv dev) stă la coadă în spatele ei.
- Prod nu sare peste modificări, le **adună**: planul de prod compară `main` cu ce rulează în prod. După mai multe Reject, următoarea aprobare aplică tot ce s-a strâns, deci citesc `plan (prod)` înainte.
- Regula de bază: `main` = ce poate ajunge în prod.

### Calitate (etapa 9)

#### TFLint (9A)

- `terraform validate` verifică dacă e scris corect; **TFLint** verifică dacă are sens (provider declarat degeaba, modul fără `required_version`, runtime Lambda inexistent etc.). Citește doar fișierele, nu se conectează la AWS.
- Instalare: `winget install --id TerraformLinters.tflint -e`. După instalare trebuie repornit **tot VS Code** (terminalele lui primesc PATH-ul de la pornirea VS Code, un tab nou nu ajunge).
- Două configurații:
  - `.tflint.hcl`: regulile Terraform (presetul `recommended` + documented_variables/outputs, naming_convention, unused_required_providers). Local + CI.
  - `.tflint-aws.hcl`: doar pluginul AWS (`tflint-ruleset-aws` 0.50.0). Doar în CI: pe Windows, **Smart App Control** blochează pluginul nesemnat („An Application Control policy has blocked this file”). Smart App Control rămâne pornit (odată oprit nu se mai poate reporni fără reinstalare).
- Rulare: `tflint --recursive --config "$(pwd)/.tflint.hcl"`. Cu `--recursive`, o cale relativă la `--config` e căutată în fiecare folder, de aceea calea completă.
- Fără output = nicio problemă. Codul de ieșire: `0` ok, `2` probleme găsite, `1` eroare (`echo $?`).
- Ce a găsit la prima rulare și ce am făcut:
  - `archive` declarat în `envs/*/versions.tf` dar folosit doar în modul → scos din root; Terraform adună singur providerii ceruți de module, lock file-ul îl păstrează.
  - modulul fără `required_version` → adăugat `>= 1.10`.
  - blocul `/* */` din `apigateway.tf` (regula `terraform_comment_syntax`) → îl păstrez intenționat, deci regula nu e pornită.
- După modificări: `terraform plan` → „No changes” la dev și prod (doar declarații, nicio resursă).

#### Trivy (9B)

- **Trivy** caută configurări nesigure în codul Terraform (criptare lipsă, loguri oprite, acces public). Ca TFLint, citește doar fișierele. Rulează doar în CI (pe Windows l-ar bloca tot Smart App Control).
- Acțiunea `aquasecurity/trivy-action` e fixată pe **SHA-ul commit-ului** (v0.36.0), nu pe tag: în martie 2026 un atacator a mutat aproape toate tag-urile ei spre cod care fura chei (advisory GHSA-69fq-xp46-6x23). Un tag se poate muta, un SHA nu.
- 9B-1: doar raport (`exit-code: "0"`). A găsit 3 probleme:
  - AWS-0001 (MEDIUM): stage-ul API fără loguri de acces → **reparat**: `access_log_settings` scrie câte un rând JSON pe cerere în `/aws/apigateway/url-shortener-<env>-access`. IP-ul vizitatorului nu e logat (dată personală).
  - AWS-0095 (HIGH): topic SNS necriptat → **acceptat**: alarmele CloudWatch nu pot publica într-un topic criptat cu cheia AWS `alias/aws/sns`; ar trebui o cheie KMS proprie (~1 USD/lună), iar topic-ul duce doar mesaje de alarmă.
  - AWS-0132 (HIGH): bucket-ul de state fără cheie KMS proprie → **acceptat**: e privat și deja criptat cu SSE-S3 (AES-256).
- Logurile de acces cer permisiuni noi pe rolul apply (regula `ApiAccessLogDelivery`: `logs:*LogDelivery*`, `PutResourcePolicy`, `DescribeResourcePolicies` pe `*`, pentru că AWS nu le acceptă pe o resursă anume). Ordinea contează: întâi `global` aplicat local, abia apoi merge, altfel apply-ul din CI pică.
- `.trivyignore.yaml`: lista problemelor acceptate, fiecare cu `id`, `paths` (doar fișierul acela; aceeași problemă în alt fișier tot e raportată) și `statement` (motivul). În workflow: `trivyignores: .trivyignore.yaml`.
- 9B-2: Trivy strict (`exit-code: "1"`) → orice problemă nouă MEDIUM+ face job-ul `lint` roșu și planul nu mai rulează.
- `TRIVY_SHOW_SUPPRESSED` nu afișează nimic la scanarea de configurări (a fost testat în CI); lista acceptată se vede totuși în log, la începutul pasului Trivy („Using YAML ignorefile”).
- Rezultat în CI: toate țintele cu 0 probleme; plan dev și prod: „1 to change” (stage-ul API, actualizat pe loc). Apply-ul îl face CI-ul după merge.

#### terraform test (9C)

- `terraform test` rulează modulul cu valori de test și verifică reguli scrise de noi (`assert`). Fișierul: `modules/url-shortener/tests/url_shortener.tftest.hcl`; fiecare bloc `run` = un test, rulate în ordine.
- **Provideri falși** (`mock_provider "aws"`, `mock_provider "archive"`): aceeași schemă ca providerul real, dar zero apeluri → fără cont AWS, fără chei, nu se creează nimic, câteva secunde.
- Ce a ieșit la probe:
  - providerul fals inventează texte de 8 caractere; IAM vrea JSON valid („not a JSON object”) → `mock_data "aws_iam_policy_document"` cu o politică goală dar validă;
  - valorile date de AWS (ARN-uri, ID-uri) nu sunt cunoscute la `plan` („Unknown condition value”) → testele verifică doar ce scriem noi în cod (nume, prag, număr de abonați, formatul logurilor).
- Cele 7 teste: numele resurselor, alarma de durată oprită implicit, pragul ei = 80% din timeout (4000 ms), un abonat per email, stage-ul API cu loguri de acces + throttling 5/s, și 2 teste negative (`expect_failures`): `environment = "staging"` și un email fără @ trebuie respinse de validări.
- Dovada că prind greșeli: cu `* 0.9` în loc de `* 0.8` testul de prag pică, cu mesajul lui.
- Rulare locală, din rădăcina repo-ului:
  - o singură dată: `cp envs/dev/.terraform.lock.hcl modules/url-shortener/` (aceleași versiuni de provideri ca dev) și `terraform -chdir=modules/url-shortener init -backend=false` (~800 MB în `.terraform/`, ignorat de Git);
  - apoi: `terraform -chdir=modules/url-shortener test` → „Success! 7 passed, 0 failed.”
- Lock file-ul din modul se commite, ca CI-ul să instaleze aceleași versiuni (aws 6.73.0, archive 2.8.1).
- În CI: job separat `test`, în paralel cu `lint`, doar `contents: read` (fără `id-token` → nici n-ar putea intra în AWS). `plan` are `needs: [lint, test]`.

#### Acțiuni fixate pe SHA (9D-1)

- Un tag (`@v7`) e o etichetă pe care proprietarul repo-ului o poate muta oricând pe alt cod (atacul pe `trivy-action` din martie 2026). Un SHA de commit (40 de caractere) e amprenta codului și nu se mută. Comentariul `# v7.0.1` de după e doar pentru oameni.
- Toate acțiunile din `plan.yml` și `apply.yml` sunt acum fixate: checkout v7.0.1, setup-node v7.2.0, setup-terraform v4.0.1, configure-aws-credentials v6.3.2, setup-tflint v6.3.2, trivy-action v0.36.0. Tag-urile majore indicau exact aceste versiuni, deci codul rulat nu s-a schimbat.
- Cum afli SHA-ul unui tag (doar citire): `gh api repos/actions/checkout/commits/v7.0.1 --jq .sha`. Endpoint-ul `commits/` dă direct commit-ul (la un tag adnotat, `git/refs/tags` ar da SHA-ul obiectului tag, nu al commit-ului).
- Dovada în log: „Download action repository 'actions/checkout@3d3c42e…'”. Acolo se vede și că `trivy-action` folosește la rândul lui alte acțiuni (`setup-trivy`, `actions/cache`), fixate tot pe SHA de autorii lui.
- Tot aici: `-no-color` la toate cele 4 comenzi `init` (log fără coduri `^[[0m`) și scos `TRIVY_SHOW_SUPPRESSED` (nu avea efect la scanarea de configurări).
- Dezavantaj: un SHA nu primește singur versiuni noi → de asta urmează Dependabot (9D-2).

#### Dependabot (9D-2)

- `.github/dependabot.yml`: o dată pe săptămână (luni, 08:00 ora României) GitHub verifică versiuni noi și deschide **un PR** cu actualizarea; PR-ul trece prin lint, test și plan ca oricare altul. Merge doar eu.
- E citit **doar de pe `main`** → începe să lucreze după merge-ul PR-ului de etapă. Starea și erorile: Insights → Dependency graph → Dependabot.
- Trei blocuri:
  - `github-actions`: actualizează SHA-urile din workflow-uri; toate într-un singur PR (`groups` cu `patterns: ["*"]`).
  - `terraform`: providerii din `envs/dev`, `envs/prod`, `modules/url-shortener`, `global`, `bootstrap`; `group-by: dependency-name` → un singur PR pentru aws în toate folderele (versiunile rămân la fel peste tot).
  - `npm` în `app/`: minor + patch împreună; fiecare versiune majoră separat.
- `cooldown`: o versiune nouă trebuie să aibă 7 zile (30 pentru majore la npm) → timp ca o versiune stricată sau compromisă să fie descoperită. Fără `cooldown`, implicit sunt 3 zile. `semver-major-days` merge doar unde Dependabot înțelege SemVer (npm da; Actions și Terraform doar `default-days`).
- Documentația spune că Dependabot suportă Terraform până la 1.15.x (noi: 1.17.1, cod cu `>= 1.10`) → dacă apare o eroare, se vede în pagina de mai sus.
- De confirmat la primul PR: dacă actualizează și comentariul `# v…` de lângă SHA și dacă `plan` reușește să intre în AWS (workflow-urile pornite de Dependabot au permisiuni restrânse).
- După un PR care schimbă lock file-ul din `global` sau `bootstrap`: local, întâi `terraform init`, altfel Terraform spune că providerul instalat nu se potrivește cu lock file-ul.

#### Acțiune locală compusă (9D-3)

- Pașii de pregătire (Node → `npm ci` / `typecheck` / `build` → Terraform → chei AWS → `init`) erau scriși de 3 ori: `plan` din `plan.yml`, `dev` și `prod` din `apply.yml`. Acum stau o singură dată în `.github/actions/terraform-setup/action.yml`.
- O **acțiune compusă** (`runs: using: composite`) e ca o funcție: o apelezi cu `uses: ./.github/actions/terraform-setup` și îi dai parametri cu `with:` (`stack`, `role-arn`, `aws-region`). Același cod, alt rol: plan → rolul de citire, apply → rolul de apply.
- Checkout-ul rămâne în workflow: acțiunea locală stă în repo, deci repo-ul trebuie descărcat înainte.
- Într-o acțiune compusă, fiecare pas `run` trebuie să aibă `shell: bash`.
- `env: STACK: ${{ inputs.stack }}` + `"envs/$STACK"` în loc de `${{ inputs.stack }}` direct în comandă: GitHub lipește `${{ }}` în script înainte să-l ruleze (risc de **script injection**); ca variabilă de mediu, valoarea rămâne doar text.
- În log, acțiunea apare ca un singur pas („Build, Terraform, AWS credentials, init”), cu pașii ei grupați înăuntru.
- Bonus: `typecheck` rulează acum și la apply (înainte doar la plan).
- Dependabot cu `directory: "/"` caută doar în `.github/workflows` și în `action.yml` din rădăcină → `directories: ["/", "/.github/actions/*"]`, ca să actualizeze și SHA-urile din acțiunea noastră.
- `apply.yml` cu acțiunea nouă rulează prima dată după merge (plan-ul din PR a testat deja aceeași acțiune).

#### Permissions boundary (9E)

- Problema găsită: rolul de apply putea crea un rol `url-shortener-*`, să-i scrie **orice** politică (`"Action": "*"`) și să-l dea unei funcții Lambda `url-shortener-*` → codul funcției rula cu drepturi de admin pe tot contul (**escaladare de privilegii**). Fiecare permisiune era limitată la proiect, dar combinate ieșeau din proiect.
- **Permissions boundary** = o politică managed care **nu dă nimic**, ci pune un plafon: permisiuni efective = politica rolului **ȘI** boundary-ul (intersecția). Ex.: boundary-ul permite `DeleteItem`, politica nu → refuzat.
- 9E-1 (`global/`, aplicat local):
  - `global/iam-boundary.tf`: politica `url-shortener-lambda-boundary` (date în tabelele `url-shortener-*` + loguri în `/aws/lambda/url-shortener-*`);
  - rolul de apply: `CreateRole`, `PutRolePolicy`, `PutRolePermissionsBoundary` doar cu condiția `iam:PermissionsBoundary` = ARN-ul plafonului;
  - nu primește `DeleteRolePermissionsBoundary`, `AttachRolePolicy`, `CreatePolicyVersion` → nu poate scoate, ocoli sau modifica plafonul (în IAM, ce nu e permis e interzis).
- Verificat cu **simulatorul IAM** (`aws iam simulate-principal-policy`, `--context-entries` pentru `iam:PermissionsBoundary`): `CreateRole` cu plafonul nostru = allowed; fără plafon sau cu `AdministratorAccess` ca plafon = implicitDeny; `DeleteRolePermissionsBoundary`, `AttachRolePolicy`, `CreatePolicyVersion` = implicitDeny.
- 9E-2 (modul, aplicat de CI după merge): `aws_iam_role.lambda` are `permissions_boundary`, construit din `data "aws_caller_identity"` + numele `<project>-lambda-boundary` (același ca în `global/`). Test nou cu `mock_data "aws_caller_identity"` (ID fals `123456789012`) → 8 teste.
- Înainte de merge: simulatorul cu `--permissions-boundary-policy-input-list` a confirmat că rolurile Lambda pot în continuare `GetItem`, `PutItem`, `PutLogEvents` → aplicația nu se strică.
- Ordinea: întâi `global` (plafonul și condiția), apoi modulul. Între cele două, rolul de apply nu poate modifica politica rolurilor Lambda fără plafon (nu aveam nimic în așteptare).

#### Ce rulează la fiecare push pe un PR

- Fiecare `git push` pe branch-ul unui PR deschis pornește din nou workflow-ul `terraform-plan`, de la zero. Un run vechi încă pornit e anulat (`concurrency` + `cancel-in-progress`).
- Ordinea: `lint` (fmt → TFLint → Trivy) și `test` (7 teste cu provideri falși) în paralel → dacă trec amândouă, `plan (dev)` și `plan (prod)` în paralel (build-ul aplicației + `init`, `validate`, `plan` cu rolul de citire).
- `needs`: dacă un job din `needs` pică sau e sărit, job-urile care depind de el sunt sărite și ele. Ca să ruleze oricum, job-ul dependent are nevoie de o condiție în `if`, de exemplu `always()`.
- Nimic nu se schimbă în AWS: planul doar arată ce s-ar schimba. Apply-ul rulează doar după merge pe `main` (`apply.yml`).
- Butonul „Squash and merge” e activ chiar și cu verificări în lucru, pentru că nu am setat verificări obligatorii pe `main`; aștept să fie toate verzi.

#### Întreținere cu Dependabot (după etapa 9)

- Dependabot deschide PR-uri mici: le citesc (Files changed + planul din verificări), dau „Squash and merge” și aprob prod. Un PR odată, pentru că fiecare merge pornește un apply.
- Provider nou (de exemplu aws 6.75.0): se schimbă doar lock file-urile → apply cu „0 changed”. Local rulez apoi `terraform init` în fiecare folder, altfel primesc „Required plugins are not installed”.
- Pachet npm nou: se reconstruiește codul → apply cu „1 changed” (funcția Lambda).
- Un upgrade major nepotrivit (de exemplu `@types/node` 26, când Lambda rulează Node.js 24): comentez pe PR `@dependabot ignore this major version`. Dependabot îl închide și nu mai propune versiunea aceea.

### Documentație (etapa 10)

- `README.md` e pagina de prezentare a repo-ului: ce face aplicația, arhitectura, CI/CD, cum o rulezi, verificările locale, etapele. Scris în engleză, ca restul codului.
- Diagramele sunt făcute cu skill-ul `diagram-design` (plugin pentru Claude Code). Sursa e un fișier HTML cu SVG în el (`docs/diagrams/*.html`); README-ul folosește fișierul `.svg` exportat din sursă.
- Pentru o modificare: întâi schimb HTML-ul, apoi exportez din nou SVG-ul. Nu editez SVG-ul direct.
- Skill-ul are două verificări automate: `self_check.py` (accesibilitate: `<title>`, `<desc>`, `role="img"`) și `verify_geometry.py` (săgeți care se suprapun, etichete lipite de linii, noduri peste noduri).
- GitHub afișează SVG-ul ca imagine (`<img>`), deci nu încarcă fonturi de pe internet. Am exportat cu `--system-fonts`, ca diagrama să arate peste tot ca pe GitHub.
- Imaginile din README au text alternativ (`![text](cale)`): îl citesc cititoarele de ecran și apare dacă imaginea nu se încarcă.
- Calea către imagine e relativă (`docs/diagrams/architecture.svg`), deci merge și pe branch-uri, nu doar pe `main`.

### Variabile, locals, outputs, data sources

- **`variable`**: o valoare de intrare, care se poate schimba fără să editezi codul. Are `type`, `description`, `default` și, opțional, `validation`. Se folosește cu `var.nume`.
- **`validation`**: o regulă verificată înainte de orice schimbare. Dacă nu e respectată, Terraform se oprește cu mesajul tău de eroare.
- **`locals`**: valori calculate o singură dată și refolosite (prefixe de nume, tag-uri comune). Se folosesc cu `local.nume`. Nu pot fi schimbate din exterior.
- **`output`**: o valoare afișată după `apply`, pe care o citești cu `terraform output`. Pe outputs se bazează legătura cu alte unelte și, mai târziu, cu alte module.
- **`data`** (data source): **citește** informații care există deja (de exemplu ID-ul contului), fără să creeze nimic. Se folosește cu `data.tip.nume.atribut`.
- Data sources de două feluri: unele **întreabă AWS** (`aws_caller_identity` face un apel STS `GetCallerIdentity` la fiecare `plan`), altele doar **calculează local** (`aws_iam_policy_document`, `archive_file`, care face zip-ul pe laptop). Cum le deosebești:
  - **Regula:** dacă rezultatul conține ceva ce n-ai scris nicăieri (ID-ul contului), vine din AWS. Dacă e făcut doar din ce i-ai dat, e calcul local.
  - **Documentația** (registry.terraform.io): „Use this data source to **get**…” înseamnă că întreabă AWS, „**Generates**…” înseamnă că calculează local.
  - **Dovada:** `TF_LOG=DEBUG terraform plan 2>&1 | grep "HTTP Request Sent" | grep -o "rpc.method=[^ ]*" | sort | uniq -c` listează fiecare apel API pe care îl face planul.
- Un `plan` face apeluri pentru: citirea state-ului din S3 (`S3/GetObject`), verificarea identității (`STS/GetCallerIdentity`) și **refresh**, adică citirea fiecărei resurse din state ca să vadă dacă s-a schimbat ceva în AWS (`DynamoDB/DescribeTable`).
- `data "aws_iam_policy_document"`: scrii politica IAM în HCL în loc de JSON, iar `.json` ți-o dă gata convertită. Nu întreabă AWS nimic, doar generează text local, verificat de Terraform.
- **Interpolare**: `"${var.a}-${local.b}"` construiește un string din alte valori.
- Poți avea **mai multe blocuri `locals`**, în fișiere diferite. Terraform le adună pe toate.
- `path.module` = folderul în care stă fișierul `.tf`. Se folosește la căi relative (`"${path.module}/app/dist/index.js"`).
- `depends_on = [...]` = dependență explicită, pentru cazul în care Terraform nu o poate deduce din referințe.
- Resursele **independente** se creează **în paralel** (până la 10 odată). La C3, funcția Lambda a început să se creeze înainte să se termine actualizarea politicii, pentru că nu depinde de ea. De aceea exemplul oficial pune și politica în `depends_on`: funcția nu poate rula fără drepturile de log.
- Un **provider nou** (de exemplu `hashicorp/archive`) cere `terraform init`, care îl descarcă și îl adaugă în lock file.
- **`default_tags`** în provider: tag-uri puse automat pe **toate** resursele, ca să nu le repeți la fiecare.
- Variabilă **fără `default`** = obligatorie: Terraform cere valoarea la `plan`.
- Prefixe: `var.x`, `local.x`, `data.tip.nume.atribut`. O resursă se referă fără prefix: `aws_s3_bucket.first.arn`.
- **`tip.nume.atribut`**: `aws_dynamodb_table.links.name` = tipul (din provider) + numele local (ales de mine, `"links"`) + atributul citit (din Attribute Reference).
  - Orice **argument** pe care îl scriu se poate citi și ca atribut: `aws_lambda_function.api.function_name`. La Attribute Reference scrie *„…exports the following attributes in addition to the arguments above”*.
  - Blocul conține doar ce **trimit eu** la AWS (argumentele). Ce **generează AWS** la creare (`id`, `arn`, `api_endpoint`) nu se scrie în bloc: Terraform îl primește înapoi, îl salvează în state și îl pot citi ca atribut. Exemplu: `aws_apigatewayv2_api.http.id`, unde id-ul e *„API identifier”*, ceva de forma `aabbccddee`.
  - În `plan`, aceste valori apar ca `(known after apply)`: încă nu există, pentru că AWS le dă abia la creare. Le văd după apply cu `terraform state show <tip.nume>`.
  - **Cum verific dacă un atribut există:**
    - **Înainte de creare:** Attribute Reference din docs. `terraform validate` verifică numele după schema providerului; un nume greșit dă *Unsupported attribute*.
    - **După creare:** `terraform state list` (adresele din state), apoi `terraform state show <adresă>` (toate atributele, cu valori reale). Pe o resursă încă necreată: *No instance found for the given address!*
  - Data sources au în plus prefixul `data.`, deci 4 bucăți: `data.archive_file.lambda.output_path`.
  - Ce atribut pun într-un argument îmi spune **Argument Reference**-ul resursei care îl primește. Exemple: `aws_lambda_function.role` cere **ARN**-ul rolului (`.arn`), iar `aws_iam_role_policy.role` cere **numele** (`.id`, care la rol e chiar numele).
- `local` vs `variable`: variabila vine din exterior, local-ul e un calcul intern, pe care nu-l poate suprascrie nimeni.

### Valori pentru variabile (de la cea mai slabă la cea mai puternică)

1. `default` din `variables.tf`
2. variabilă de mediu `TF_VAR_environment=prod`
3. fișierul `terraform.tfvars` (citit automat)
4. fișiere `*.auto.tfvars` (citite automat)
5. `-var="environment=prod"` sau `-var-file=prod.tfvars` în linia de comandă

Ultima sursă câștigă.

### Tipuri

- `string` (text), `number`, `bool` (`true`/`false`).
- `list(string)`: listă ordonată, `["dev", "prod"]`.
- **`map(string)`**: set de perechi cheie = valoare, `{ Project = "x", Environment = "dev" }`.
- `object({...})`: structură cu câmpuri de tipuri diferite.

### Funcții utile

- `contains(listă, valoare)`: `true` dacă valoarea e în listă.
- `regex(tipar, text)`: verifică textul după un tipar; **dă eroare** dacă nu se potrivește. `^` = început, `$` = sfârșit, `[a-z0-9-]` = un caracter permis, `+` = unul sau mai multe.
- `can(expresie)`: `true` dacă expresia merge, `false` dacă dă eroare. Se folosește des cu `regex` în `validation`.
- `\"` = ghilimele în interiorul unui text.
- `jsondecode(text)`: text JSON → valoare Terraform (map, listă). Inversa e `jsonencode`. Se testează în `terraform console`.

### Graful de dependențe

- Ordinea fișierelor nu contează. Terraform deduce ordinea din **referințe**: dacă A folosește o valoare din B, B se face întâi (*dependență implicită*).
- Fluxul logic: `variables` (intrări) → `locals` + `data` (calcule, citiri) → `resource` (creare) → `output` (ieșiri).
- Exemplu, numele bucket-ului:

```
variables.tf:  environment = "dev" (default)
     ↓
locals.tf:     name_prefix = "${var.project_name}-${var.environment}" = "url-shortener-dev"
     ↓
main.tf:       bucket = "${local.name_prefix}-${local.account_id}-first" = "url-shortener-dev-145050022460-first"
     ↓
outputs.tf:    bucket_name = aws_s3_bucket.first.bucket
```

- `plan` cu altă valoare nu schimbă nimic; `terraform output` arată mereu ce e creat de fapt (din state).
- `terraform console` → `var.environment`: vezi ce valoare folosește Terraform acum.
- `No changes. Your infrastructure matches the configuration.` = codul, state-ul și AWS sunt identice.
- Cu un singur state, `dev` și `prod` nu pot exista în același timp: schimbarea mediului înlocuiește resursele (rezolvăm în etapa 7).

### Remote state

- State-ul local, ținut pe laptop, are trei probleme: se pierde odată cu laptopul, nu-l poate folosi altcineva (coleg, CI) și poate conține secrete.
- **Backend**: locul unde Terraform ține state-ul. `backend "s3"` îl ține într-un bucket S3.
- **Locking**: cât timp o rulare modifică state-ul, alta nu poate. Cu `use_lockfile = true` (Terraform 1.10+), lock-ul e un fișier `.tflock` în S3.
- **Problema oul-găina**: bucket-ul pentru state trebuie să existe *înainte* ca vreun proiect să-și pună state-ul în el. De aceea se creează separat, dintr-un folder `bootstrap/` cu state local.
- Bucket-ul de state nu e administrat de proiectul care își ține state-ul în el: un `destroy` ar șterge și locul unde e ținută evidența.

- Blocul `backend` **nu acceptă** variabile sau locals: valorile se scriu direct.
- `key` = calea fișierului de state în bucket (de exemplu `dev/terraform.tfstate`). Un bucket poate ține state-urile mai multor proiecte sau medii, fiecare la alt `key`.
- `terraform init -migrate-state` mută state-ul existent din vechiul backend (local) în cel nou (S3). După migrare, `terraform.tfstate` local rămâne gol (0 bytes), iar `.backup` are copia veche; amândouă se pot șterge.
- `.terraform/terraform.tfstate` **nu** e state-ul: e doar notița lui Terraform despre ce backend folosește folderul.
- Comenzile Terraform lucrează în folderul curent: verifică promptul înainte de `init`, `plan`, `apply`.
- Lock-ul apare în S3 ca `dev/terraform.tfstate.tflock` doar cât rulează o comandă; cu versioning, rămâne vizibil în istoric (Show versions).
- Cum funcționează lock-ul în S3: Terraform scrie `.tflock` cu condiția „doar dacă nu există deja”. Dacă există, S3 răspunde `412 PreconditionFailed` și Terraform afișează `Error acquiring the state lock`.
- Eroarea arată cine ține lock-ul: `Who` (user@calculator), `Operation` (apply, plan), `Created` (de când, în UTC), `ID` (pentru `force-unlock`).
- `apply` fără schimbări nu cere `yes` și eliberează lock-ul imediat.
- `-lock=false` dezactivează lock-ul: nu se folosește în practică.
- `terraform force-unlock <LOCK_ID>`: scoate un lock rămas blocat (de exemplu după un crash). Doar dacă ești sigur că nu mai rulează nimeni.

### Lifecycle

- `lifecycle { prevent_destroy = true }`: Terraform refuză orice plan care ar șterge resursa. Pentru resurse critice (state, baze de date).

### Comenzi

| Comandă | Ce face |
|---|---|
| `terraform init` | Descarcă providerii în `.terraform/` și creează lock file-ul. Se rulează prima dată și după orice schimbare de provideri. |
| `terraform fmt` | Formatează codul (indentare, aliniere). |
| `terraform validate` | Verifică sintaxa, fără să contacteze AWS. |
| `terraform plan` | Arată ce **ar** schimba. Nu modifică nimic. |
| `terraform apply` | Calculează planul, cere confirmare (`yes`) și execută schimbările. |
| `terraform output` | Afișează toate outputs-urile. Cu `-raw <nume>` afișează doar valoarea, fără ghilimele (bun pentru scripturi). |
| `terraform destroy` | Șterge **tot** ce administrează proiectul, după confirmare (`yes`). |
| `terraform state list` | Listează adresele resurselor din state. Doar citește. |
| `terraform state show <adresă>` | Arată tot ce știe state-ul despre o resursă. Doar citește. |
| `terraform plan -detailed-exitcode` | Răspunde prin codul de ieșire: `0` = nicio schimbare, `2` = există schimbări, `1` = eroare. Util în scripturi și în CI (etapa 8). |

- **Nu modifica din consolă resursele făcute cu Terraform.** Orice „Save” din consolă e **drift**: următorul `plan` arată `~` și `apply` readuce resursa la ce scrie în cod. Consola o folosim doar ca să ne uităm.

### Tag-uri

- Etichete `cheie = valoare` puse pe resurse. Nu schimbă numele sau comportamentul resursei.
- Folosite pentru a găsi resursele, a vedea costurile pe proiect și a ști cine deține ce.
- `tags` = ce scrii tu pe resursă; `tags_all` = acestea plus tag-urile comune din provider (`default_tags`, etapa 3).

- `terraform fmt` nu afișează nimic dacă fișierele erau deja formatate; altfel afișează numele fișierelor modificate.

### Citirea planului

- Simbolul din fața resursei spune ce se va întâmpla: `+` creare, `~` modificare pe loc (resursa rămâne aceeași, se schimbă doar un atribut).
- `-/+` înlocuire: unele atribute nu se pot schimba pe o resursă existentă (de exemplu numele unui bucket), așa că Terraform o șterge și o creează din nou. Atributul vinovat e marcat în plan cu `# forces replacement`.
- **Atenție la `-/+`**: resursa veche dispare cu tot cu datele din ea. Într-o firmă, un `-/+` neașteptat pe o bază de date e motiv de oprire.
- `- destroy`: resursa va fi ștearsă.
- **Ștergi blocul `resource` din cod → Terraform șterge resursa din AWS** la următorul `apply`. Codul descrie tot ce trebuie să existe; ce lipsește din cod dispare.
- O valoare care **depinde** de o resursă încă necreată apare tot `(known after apply)`, de exemplu `bucket = aws_s3_bucket.state.id`.
- Planul listează resursele **alfabetic**, nu în ordinea execuției. Ordinea reală o vezi la `apply`.
- Data source-urile apar ca `Reading...` la începutul planului: sunt citite înainte de orice altceva.
- **`<=` read (data resources)** + *„will be read during apply (config refers to values not yet known)”*: data source-ul depinde de o valoare care nu există încă. Exemplu: `lambda_permissions` are nevoie de ARN-ul log group-ului, care încă nu e creat. Terraform îl citește abia la `apply`.
  - Efect secundar: resursa care îl folosește (`aws_iam_role_policy`) arată tot JSON-ul vechi cu `-` și `-> (known after apply)`. Pare că se șterge tot, dar e doar „noul conținut încă nu se știe”. Noua politică va conține ambele reguli.
- `Changes to Outputs`: ce outputs se vor schimba după `apply`.
- `Refreshing state...`: înainte de plan, Terraform citește starea reală din AWS. Așa observă și schimbările făcute de altcineva din consolă.
- Ultimul rând e rezumatul, de citit mereu: `Plan: 1 to add, 0 to change, 0 to destroy.`
- `(known after apply)`: valori pe care le stabilește AWS abia la creare (ARN, ID, nume de domeniu). Ce ai scris tu în cod (numele bucket-ului, regiunea) apare deja în plan.
- `terraform plan -out=plan.tfplan` salvează planul, iar `terraform apply plan.tfplan` execută exact acel plan. Fără `-out`, `apply` recalculează planul, iar între timp ceva se poate schimba. CI/CD-ul din etapa 8 folosește varianta cu `-out`.

### Fișierele generate

| Fișier | Pe GitHub? | De ce |
|---|---|---|
| `.terraform/` | Nu | Providerii descărcați, pot avea sute de MB. Se recreează cu `init`. |
| `.terraform.lock.hcl` | **Da** | Fixează versiunea exactă a providerilor, ca toată lumea (și CI-ul) să folosească aceeași. |
| `terraform.tfstate` | Nu | Poate conține date sensibile. În etapa 4 îl mutăm în S3. Nu se editează niciodată de mână. |

---

## AWS

### Contul

- **Free plan**: primești credite, iar AWS nu te taxează; dacă se termină creditele, contul se oprește în loc să plătești. Se închide după 6 luni dacă nu faci upgrade la Paid.
- **Root user**: emailul cu care ai creat contul. Poate face orice, inclusiv să închidă contul. Îl folosești doar pentru urgențe și facturare.
- **MFA**: al doilea factor la login (cod din aplicația de autentificare). O parolă furată nu mai e suficientă.
- **Budgets**: un buget „Zero spend” trimite email la primul cost real.

### Regiuni

- Majoritatea resurselor (S3, Lambda, DynamoDB) trăiesc într-o **regiune** anume. Noi folosim `eu-north-1` (Stockholm).
- Dacă schimbi regiunea în consolă, nu-ți mai vezi resursele, deși ele există în continuare.
- **IAM e global**: userii, rolurile și politicile sunt aceleași în toate regiunile.

### IAM (Identity and Access Management)

- **User IAM**: o identitate pentru o persoană sau o aplicație. Lucrăm cu userul `admin`, nu cu root.
- **Politică (policy)**: document JSON care spune ce **acțiuni** sunt permise pe ce **resurse**. `AdministratorAccess` = orice acțiune pe orice resursă (`"Action": "*"`, `"Resource": "*"`).
- **AWS managed** vs **customer managed**: politici scrise de AWS vs politici scrise de tine (pe cele proprii le scriem în Terraform).
- **Grupuri**: pui politicile pe un grup și userii în grup. Util când ai mulți useri cu aceleași drepturi.
- **Roluri**: identități pe care le „preia” un serviciu (de exemplu Lambda). *Service-linked roles* sunt create automat de AWS: nu le șterge.
- Un rol are **două** politici:
  - **Trust policy** (`assume_role_policy`): **cine** poate purta rolul. Pentru noi, doar `lambda.amazonaws.com`.
  - **Permissions policy**: **ce** poate face cine îl poartă.
- Rolul nu are parolă și nici chei permanente. Cine îl preia primește de la **STS** chei **temporare**, care expiră singure. E mai sigur decât cheile unui user.
- **STS** (Security Token Service) e serviciul AWS care emite chei temporare: access key (`ASIA…`, nu `AKIA…` ca la chei permanente), secret și session token. `aws sts get-caller-identity` e tot un apel STS („cine sunt?”).
- La Lambda, AWS cere singur cheile de la STS și le pune în variabilele de mediu ale funcției (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`). SDK-ul le citește automat, deci codul nu atinge nicio cheie.
- `principals.type`: `Service` (un serviciu AWS), `AWS` (un cont, user sau rol), `Federated` (identitate din afară, de exemplu GitHub prin OIDC, în etapa 8).
- **Least privilege** (drepturi minime): dai doar acțiunile necesare, doar pe resursele necesare. Exemplu: `dynamodb:GetItem` + `PutItem` doar pe ARN-ul tabelului, nu `dynamodb:*` pe `*`.
- În Service Authorization Reference, `table*` la *Resource types* înseamnă că acțiunea se aplică obligatoriu pe un ARN de tabel. Coloana *Condition keys* (de exemplu `dynamodb:LeadingKeys`) permite restricții și mai fine, până la nivel de cheie.
- `max_session_duration = 3600` pe rol: cheile temporare de la STS țin cel mult 1 oră (se poate între 1 și 12 ore). Lambda le reînnoiește singură.
- În JSON-ul politicii, ordinea din `Action` nu contează (e o mulțime), iar o listă cu un singur element apare ca text simplu (`"Resource": "arn:..."`).
- Pagina unui rol în consolă: **Last activity** (când l-a folosit cineva ultima dată), **Tags** (din `default_tags`), **Generate policy based on CloudTrail events** (propune o politică minimă din ce a folosit rolul de fapt). O politică *Customer inline* are „Attached entities 0”, pentru că nu e un obiect separat.
- `effect` în `aws_iam_policy_document` e opțional, implicit `Allow`. Îl scriem totuși, ca să se citească mai ușor.
- **Inline policy** (`aws_iam_role_policy`): trăiește și moare odată cu rolul, ca o politică „personală”. **Managed policy** (`aws_iam_policy` + attachment): se poate atașa la mai multe roluri.
- Dacă IAM refuză o acțiune, eroarea e `AccessDenied` / `is not authorized to perform`.
- Datele de facturare sunt ascunse userilor IAM până când root-ul activează „IAM user and role access to Billing information”.

### S3

- Un bucket nou are implicit criptare (`AES256`), versionare oprită și acces doar pentru contul tău.
- În providerul AWS v4+, setările unui bucket sunt resurse separate: `aws_s3_bucket_versioning`, `aws_s3_bucket_server_side_encryption_configuration`, `aws_s3_bucket_public_access_block`. Se leagă de bucket prin `bucket = aws_s3_bucket.x.id`.
- **Versioning**: S3 păstrează fiecare versiune a unui fișier. Pentru state, înseamnă că poți reveni la o versiune bună dacă cea curentă se strică.
- **Public access block**: patru setări care blochează orice formă de acces public. Pentru state, toate pe `true`.
- Un bucket nu poate fi redenumit. Pentru alt nume se creează un bucket nou.
- `force_destroy = false` (implicit): Terraform refuză să șteargă un bucket care conține fișiere. E o plasă de siguranță împotriva pierderii datelor.
- ARN-ul unui bucket nu are regiune și cont (`arn:aws:s3:::nume`), pentru că numele e deja unic în toată lumea.

### DynamoDB

- Bază de date NoSQL, cheie-valoare. Un **tabel** conține **item-uri**, iar fiecare item e găsit după **cheia de partiție** (`hash_key`), aici `code`.
- Cheia de partiție e unică per item. DynamoDB îi aplică o funcție hash (un calcul care transformă textul într-un număr: același text dă mereu același număr) ca să decidă în ce **partiție** (zonă de stocare) pune item-ul, de aici numele `hash_key`. Așa știe direct unde să caute, oricât de mare ar fi tabelul.
- **`GetItem`** (după cheie) = rapid și ieftin. **`Scan`** (după alt câmp, de exemplu `url`) = citește tot tabelul, deci e lent și scump. Cheia o alegi după întrebarea pe care o pune aplicația cel mai des.
- `code` e `S` (string), pentru că `abc123` conține litere. Cu `N` ai avea doar cifre și ai pierde zerourile din față (`007` → `7`).
- În Terraform declari doar atributele care fac parte din chei. Restul câmpurilor (`url`, `created_at`) le adaugă aplicația, fără schemă.
- `billing_mode = "PAY_PER_REQUEST"`: plătești pe fiecare citire/scriere, fără capacitate de administrat. Ideal pentru trafic mic sau imprevizibil.
- **PITR** (point-in-time recovery): poți readuce tabelul la orice secundă din ultimele 35 de zile.
- În plan apar și opțiuni pe care nu le folosim încă: `global_secondary_index` (a doua cheie de căutare), `ttl` (item-urile expiră singure), `stream` (flux cu toate modificările). `read_capacity`/`write_capacity` contează doar la `PROVISIONED`.
- Un tabel nou e criptat automat cu o cheie deținută de AWS. De aceea `describe-table` arată `SSEDescription` gol: e criptarea implicită, nu lipsa ei.
- CLI: `put-item --item` (tot rândul), `get-item --key` / `delete-item --key` (doar cheia). Fără eroare = succes. `get-item` pe o cheie inexistentă dă răspuns gol, nu eroare.
- `put-item` cu o cheie care există deja **suprascrie** item-ul, fără avertisment. Ca să previi asta: condiția `attribute_not_exists(code)`, pe care o folosim în Lambda.
- `ResourceNotFoundException` = tabelul nu există: numele e greșit sau ești în altă regiune.
- Tipuri în DynamoDB JSON: `S` = string, `N` = număr, `BOOL`. Exemplu de item: `{"code": {"S": "abc123"}, "url": {"S": "https://..."}}`.

### Lambda

- O funcție Lambda = cod care rulează doar când e chemat (de un **eveniment**). Plătești per execuție, nu ai server de administrat.
- **Handler-ul** e funcția exportată pe care o cheamă Lambda (`export async function handler(event)`). Primește evenimentul și întoarce răspunsul.
- **Mediul de execuție** e refolosit între cereri. Ce e în afara handler-ului (clientul DynamoDB) se creează o singură dată, la *cold start*, apoi e refolosit, deci cererile următoare sunt mai rapide.
- Evenimentul de la API Gateway HTTP API (payload 2.0): `routeKey` („POST /links”), `pathParameters`, `body` (text), `isBase64Encoded`, `requestContext.domainName`.
- Răspunsul: `{ statusCode, headers, body }`. `302` + header-ul `location` = redirect temporar: browserul nu-l ține minte, deci fiecare click trece prin Lambda.
- `return` cu 4xx = răspuns normal. `throw` = **eroare de funcție**: API Gateway răspunde 500 și crește metrica **Errors**, pe care o urmărește alarma din partea E.
- **Scriere condiționată**: `ConditionExpression: "attribute_not_exists(code)"` scrie doar dacă cheia nu există. Altfel DynamoDB aruncă `ConditionalCheckFailedException`, iar codul încearcă alt cod.
- În Terraform (`lambda.tf`):
  - `data "archive_file"` face zip-ul din `app/dist/index.js`, chiar în timpul lui `plan`. Trebuie rulat `npm run build` înainte.
  - `output_file_mode = "0666"`: aceleași permisiuni de fișier în zip pe Windows și pe Linux (CI-ul din etapa 8), deci aceeași amprentă. Altfel planul ar cere update fără motiv.
  - `code_sha256` = amprenta zip-ului (`output_base64sha256`). Cod nou → amprentă nouă → Terraform urcă noua versiune. Terraform o compară cu amprenta reală din AWS (`CodeSha256`), deci vede și codul urcat manual din consolă (drift). Varianta veche, `source_code_hash`, e ținută doar în state și nu vede asta. `code_sha256` e opțional din providerul AWS 6.27.
  - `handler = "index.handler"` = fișierul `index.js` + funcția exportată `handler`.
- **De la Terraform la TypeScript** (Terraform nu rulează niciodată codul, doar îl urcă și îl configurează):
  1. **Build** (`npm run build`): esbuild face din `src/handler.ts` un singur fișier JavaScript, `dist/index.js`, cu tot cu SDK-ul AWS. Lambda nu rulează `.ts`, ci doar `.js`. Numele `index` vine din `--outfile=dist/index.js`, nu din sursă.
  2. **Deploy** (`terraform apply`): `archive_file` face `lambda.zip`, iar `aws_lambda_function` urcă zip-ul și salvează în AWS setările `runtime = nodejs24.x` și `handler = index.handler`.
  3. **Run** (la fiecare cerere): API Gateway apelează **Invoke**. Lambda pornește Node 24 (la cold start), despachetează zip-ul și încarcă `index.js`. Apoi ia funcția exportată `handler` și o apelează cu evenimentul: `handler(event)`. Obiectul returnat (`statusCode`, `headers`, `body`) ajunge la API Gateway, care îl transformă în răspuns HTTP.
  - `architectures = ["arm64"]` = procesoare Graviton, mai ieftine decât x86.
  - Log group-ul `/aws/lambda/<nume>` îl creăm noi, cu `retention_in_days`. Altfel Lambda l-ar crea singură, fără limită de timp și în afara Terraform.
  - API-ul AWS dă ARN-ul grupului **cu** `:*` la final (`aws logs describe-log-groups`). Terraform îl scoate din atributul `.arn`, deci în politică îl pui tu înapoi.
  - Verificare după apply: `CodeSha256` din `aws lambda get-function-configuration` = `code_sha256` din plan, adică AWS are exact zip-ul de pe laptop.
- **Test din terminal, fără API Gateway:** `aws lambda invoke --function-name <nume> --payload fileb://app/events/<fișier>.json build/response.json`.
  - Evenimentul de test e un JSON care **imită** ce trimite API Gateway (`routeKey`, `body`, `requestContext`…). Îl țin în `app/events/`.
  - `fileb://` = trimite fișierul exact cum e (bytes). Cu `file://`, CLI v2 ar crede că e base64.
  - **Două coduri de stare diferite:** `"StatusCode": 200` pe ecran = Lambda a rulat funcția. `"statusCode": 201` în `response.json` = ce a returnat **codul meu** (API Gateway îl va trimite browserului).
- **Logurile unei rulări** (`aws logs tail`, în Git Bash cu `MSYS_NO_PATHCONV=1`):
  - `INIT_START` = **cold start**: o instanță nouă pornește și încarcă `index.js`. Apare doar la prima rulare a instanței.
  - `START` / `END` = începutul și sfârșitul unei cereri. `RequestId` e ID-ul **Lambda**, diferit de `requestId` din eveniment (al API Gateway).
  - Liniile mele (`console.log`) primesc în față ora, RequestId și `INFO`.
  - `REPORT`: `Duration` = cât a rulat handler-ul. `Init Duration` = cold start-ul. `Billed Duration` ≈ Init + Duration, rotunjit în sus (din 2025, AWS taxează și init-ul). `Max Memory Used` din `Memory Size`.
  - Prima rulare: aproximativ 800 ms doar pentru primul `PutItem` (conexiune nouă, chei, TLS). Rulările următoare pe aceeași instanță („warm”) sunt mult mai rapide.
  - Numele log stream-ului: `2026/11/20/[$LATEST]<id>` = un stream pentru fiecare instanță. E bucata acoperită de `:*` din politică.
    - **Stream nou = instanță nouă, nu cerere nouă.** Toate cererile servite de o instanță „warm” se adaugă în **același** stream. La D, cererile de la 17:15 până la 17:20 sunt toate într-un singur stream.
    - Coloana **Last event time** din consolă se actualizează cu întârziere, de obicei sub o oră (*„eventual consistency”*, din documentația `LogStream`). Pentru loguri proaspete: deschid stream-ul, folosesc **Search log group** sau rulez `aws logs tail`.
  - **Cold vs warm, măsurat la C4:**

    | Apel | Instanță | Duration |
    |---|---|---|
    | redirect, după 9 minute de pauză | **nouă** (alt log stream, `INIT_START`) | 959 ms: prima conexiune la DynamoDB |
    | 404, câteva secunde mai târziu | aceeași, **warm** | 65 ms: un `GetItem` pe conexiune deja deschisă |
    | 400 (`javascript:`) | aceeași, warm | 5 ms: nu ajunge deloc la DynamoDB |
  - O instanță nefolosită câteva minute e oprită de Lambda. Următorul apel are din nou cold start. Timpul nu e garantat.
- **Consola Lambda:**
  - **Code**: în *Explorer* dai click pe `index.js` ca să-l deschizi. E codul minificat de esbuild, nu `handler.ts`. Nu apăsa **Deploy**: ar însemna drift.
  - **Code properties**: *SHA256 hash* = `code_sha256`. Zip-ul e păstrat de Lambda într-un S3 al lui AWS, nu al meu.
  - **Configuration → Permissions** are două politici diferite:
    - *Execution role → Resource summary*: ce are voie **funcția** să facă (DynamoDB, loguri). E politica din rol.
    - *Resource-based policy*: **cine** are voie să apeleze funcția. E goală până în partea D, când API Gateway primește dreptul (`aws_lambda_permission`).
- Variabilele de mediu (`process.env.TABLE_NAME`) sunt setate din Terraform. Codul nu conține nume de resurse scrise direct. Le vezi în consolă (Lambda → Configuration → Environment variables) sau cu `aws lambda get-function-configuration --function-name <nume> --query Environment`. Pe laptop nu există, deci `process.env.TABLE_NAME` e `undefined`.
- **`process.env`**: `process` = obiectul global Node.js care descrie programul pornit. `env` = **variabilele de mediu**, perechi `NUME=valoare` primite de program la pornire, de la cine îl lansează (Windows, Lambda). E același lucru ca `$env:USERNAME` în PowerShell.
- Lambda pune singură și variabile proprii: `AWS_REGION` (de aici știe `new DynamoDBClient({})` regiunea) și `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_SESSION_TOKEN`, adică cheile temporare **ASIA…** ale rolului, din STS. SDK-ul le citește singur, deci în cod nu apar chei.
- Rutele HTTP API au **șabloane**: `GET /{code}`. Pentru adresa `/k3x9Qa`, evenimentul conține `routeKey: "GET /{code}"` (șablonul), `rawPath: "/k3x9Qa"` (adresa reală) și `pathParameters: { code: "k3x9Qa" }` (ce a „umplut” golul `{code}`). `routeKey` trebuie scris exact, cu spațiu: `"GET /{code}"`.
- `{code}` prinde **o singură** bucată de drum (`/k3x9Qa`, dar nu `/a/b`). Ca să prinzi mai multe bucăți există `{proxy+}`. Dacă nicio rută nu se potrivește, API Gateway răspunde singur `404 {"message":"Not Found"}`, iar Lambda nici nu e chemată.
- `GET /links` se potrivește cu `GET /{code}` (cu `code = "links"`), pentru că metoda contează: `POST /links` e altă regulă.

### API Gateway (HTTP API)

- **Ușa publică** a aplicației: primește cereri HTTP de pe internet, le transformă în **evenimente** (payload 2.0) pentru Lambda și trimite înapoi răspunsul funcției.
- Piesele, fiecare cu resursa ei în Terraform (`apigateway.tf`):
  - **API** (`aws_apigatewayv2_api`): containerul, cu adresa `https://<id>.execute-api.<regiune>.amazonaws.com` (`api_endpoint`).
  - **Integration** (`aws_apigatewayv2_integration`): **unde** trimite cererile. `AWS_PROXY` = toată cererea merge la Lambda, iar răspunsul funcției vine înapoi neschimbat.
  - **Route** (`aws_apigatewayv2_route`): `METODĂ /drum` → integrare. `route_key` e exact `routeKey` din eveniment.
  - **Stage** (`aws_apigatewayv2_stage`): versiunea publicată. `$default` = API-ul e servit direct la rădăcină, fără `/dev` în adresă. `auto_deploy = true` = orice schimbare intră imediat.
    - `auto_deploy` are implicit `false`. Fără el, rutele și integrarea există, dar nu sunt **publicate**: ar trebui creat manual un **deployment** (`aws_apigatewayv2_deployment`) și refăcut la fiecare schimbare.
- Pe scurt, ca o clădire: **API** = adresa clădirii, **route** = plăcuța de pe ușă (`POST /links`), **integration** = biroul unde ajunge cererea (Lambda), **stage** = clădirea deschisă publicului, cu program și limită de vizitatori (throttling), **lambda_permission** = ecusonul care îl lasă pe API Gateway să intre la Lambda.
- **Capcane din documentație:**
  - `target` are formatul `integrations/<id>`, **cu `s`**. `validate` și `plan` nu verifică textul din interiorul unui string, iar în plan `target` apare oricum ca `(known after apply)`. O greșeală acolo iese la iveală abia la apply sau la primul apel.
  - `payload_format_version` are implicit `"1.0"`. Codul meu așteaptă **2.0**, deci trebuie scris explicit.
  - `integration_method = "POST"` e obligatoriu și nu are legătură cu metoda clientului: API Gateway apelează Lambda prin API-ul `Invoke`, care e mereu POST.
  - `integration_uri` primește `invoke_arn`, nu `arn` (Attribute Reference la `aws_lambda_function`: *„to be used for invoking Lambda Function from API Gateway”*).
    - `arn` = **numele** funcției: `arn:aws:lambda:eu-north-1:<cont>:function:url-shortener-dev-api`.
    - `invoke_arn` = **adresa de apel** pentru API Gateway: `arn:aws:apigateway:eu-north-1:lambda:path/2015-03-31/functions/<arn-ul de mai sus>/invocations`. E calea API-ului Lambda **Invoke** (`POST /2015-03-31/functions/<fn>/invocations`), de aici și `integration_method = "POST"`.
    - Le văd pe amândouă cu `terraform state show aws_lambda_function.api`.
- **Throttling** pe stage (`default_route_settings`): `rate_limit` = cereri pe secundă în medie, `burst_limit` = vârf scurt permis. Peste limită, clientul primește **429 Too Many Requests**, iar Lambda nu e apelată, deci nu plătesc.
  - Limita implicită a **contului**, pe regiune, comună pentru **toate** API-urile (HTTP, REST, WebSocket): **10.000 cereri/s**, cu burst de **5.000**. În eu-north-1 e cea standard; unele regiuni noi au 2.500/1.250.
  - Limita de pe stage sau rută nu poate depăși limita contului. Valoarea reală: `aws service-quotas get-service-quota --service-code apigateway --quota-code L-8A5B8E43` (*Throttle rate*, 10000 la mine).
  - De ce 5/10 la mine: fără o limită proprie, un singur API poate consuma toată limita contului, adică până la 10.000 de apeluri Lambda pe secundă, pe banii mei.
- **`aws_lambda_permission`** = politica **resource-based** a funcției: *cine* o poate apela. `principal = "apigateway.amazonaws.com"` + `source_arn = "${…execution_arn}/*"` = doar **acest** API, din orice stage, metodă sau drum. Fără `source_arn`, orice API Gateway din orice cont ar putea-o apela, dacă îi știe ARN-ul.
  - `principal` = **CINE** apelează: un *service principal*, adică un nume fix, dat de AWS, de forma `<serviciu>.amazonaws.com`. Nu îl inventez eu. Același tip de nume e și `lambda.amazonaws.com` din trust policy.
  - `source_arn` = **DE UNDE** vine apelul: ARN-ul API-ului **meu**, de forma `arn:aws:execute-api:eu-north-1:<cont>:<api-id>/*`. Fiecare cerere are un ARN de forma `<api-id>/$default/POST/links`, iar `/*` le acoperă pe toate.
- **Unde se apelează Invoke:** nici în Terraform, nici în codul meu, ci **în serverele API Gateway**. La fiecare cerere care se potrivește cu o rută, API Gateway face apelul HTTP `POST /2015-03-31/functions/<arn>/invocations` către serviciul Lambda, cu evenimentul ca body. Adresa e chiar `integration_uri` (`invoke_arn`).
  - E același API **Invoke** ca la `aws lambda invoke`. Diferă doar cine apelează: atunci eram **eu** (verificat prin drepturile mele IAM), acum e **API Gateway** (verificat prin politica resource-based a funcției).
  - Verificare: `aws apigatewayv2 get-integrations --api-id <id>` arată `IntegrationUri`; `aws lambda get-policy --function-name <fn>` arată regula, cu `Condition` → `ArnLike` → `AWS:SourceArn`.
- `auto_deploy = true` a creat singur un **deployment** (`DeploymentId` în `aws apigatewayv2 get-stage`), fără resursă separată în Terraform.
- **Testare cu curl:**
  - În **Git Bash**, JSON-ul se scrie între apostrofuri, fără backslash: `-d '{"url": "https://..."}'`. Între apostrofuri, bash nu interpretează nimic, deci `\"` ar ajunge la server exact ca `\"`, adică JSON invalid → **400** de la codul meu.
  - În **PowerShell 5.1**: `curl.exe` (simplul `curl` e alias pentru `Invoke-WebRequest`), iar ghilimelele din JSON trebuie scrise `\"`.
  - Headerul `Apigw-Requestid` din răspuns = `event.requestContext.requestId` din logul Lambda, deci așa găsesc logul unei cereri.

### CloudWatch Alarms și SNS (partea E: alertă pe email)

```
Lambda ──► metrica AWS/Lambda Errors ──► alarma (Sum ≥ 1 în 60 s?) ──► topic SNS ──► email
```

- **SNS** (Simple Notification Service) = un **topic**, ca o cutie poștală: cine publică în el (alarma) trimite un mesaj, iar fiecare **abonat** (subscription: email, SMS, Lambda, SQS…) primește o copie.
- Abonarea pe **email** trebuie **confirmată**. AWS trimite emailul „AWS Notification - Subscription Confirmation" (uită-te și în Spam). Până dau click pe „Confirm subscription", abonarea e `PendingConfirmation` și nu primesc nimic.
  - Terraform **nu poate șterge** o abonare neconfirmată: la `destroy` o scoate din state, dar ea rămâne în AWS. Dacă șterg topic-ul, SNS șterge și abonările lui.
- **Alarma** urmărește o **metrică**, adică un număr măsurat la intervale: `namespace = "AWS/Lambda"`, `metric_name = "Errors"`, filtrat cu `dimensions = { FunctionName = … }`. La fiecare `period` (60 s) calculează `statistic` (`Sum`) și îl compară cu `threshold` (1).
  - Stări: `OK`, `ALARM`, `INSUFFICIENT_DATA`. `alarm_actions` rulează la intrarea în ALARM, iar `ok_actions` la revenirea în OK.
  - `treat_missing_data = "notBreaching"`: fără trafic nu există puncte de date, și le consider „bune". Implicit e `missing`, iar alarma ar sta în `INSUFFICIENT_DATA`.
  - `actions_enabled` (implicit `true`) e întrerupătorul general. La **orice** schimbare de stare rulează lista potrivită: `ok_actions`, `alarm_actions` sau `insufficient_data_actions`. Cu `false`, alarma își schimbă în continuare starea, dar nu trimite nimic, ceea ce e util la mentenanță.
  - Verificare:
    - `aws cloudwatch describe-alarm-history --alarm-name <nume>` arată istoria alarmei: `ConfigurationUpdate` (creată), `StateUpdate` (de exemplu INSUFFICIENT_DATA → OK) și `Action` („Successfully executed action arn:aws:sns:…").
    - `aws sns list-subscriptions-by-topic --topic-arn <arn>` arată `PendingConfirmation` până la click, apoi ARN-ul abonării.
- **Testul alarmei:** `aws lambda invoke … --payload fileb://app/events/create-link-error.json`. Evenimentul nu are `requestContext`, deci `handler.ts:58` aruncă `TypeError`.
  - Pe ecran apare `"StatusCode": 200` + `"FunctionError": "Unhandled"`: Lambda a rulat funcția, dar funcția a crăpat.
  - În `response.json` apar `errorType`, `errorMessage`, `trace` (lista de apeluri, numită `stackTrace` în documentația generală AWS) și `requestId`.
  - În log apare linia `ERROR Invoke Error {…}`, cu același `requestId`.
  - Emailul vine de la `no-reply@sns.amazonaws.com`, cu subiectul `ALARM: "<alarmă>" in EU (Stockholm)` și motivul `Threshold Crossed: 1 datapoint [1.0 …]`.
- **ALARM nu revine în OK imediat.** La fiecare evaluare, alarma citește mai multe puncte în urmă, nu doar ultimul. Fereastra asta se numește **evaluation range**. Cât timp punctul cu eroarea e încă în fereastră, alarma decide după el și rămâne în ALARM. După ce iese din fereastră, toate punctele lipsesc, `notBreaching` le consideră bune și alarma trece în OK. La testul meu: eroarea în minutul 10:12, ALARM la 10:13:56, OK la 10:19:56 (UTC), adică două emailuri la 6 minute unul după altul.
- **Eșec parțial:** `PutItem` s-a făcut **înainte** de linia care a crăpat, deci itemul există în tabel, dar clientul a primit eroare și nu știe codul. O eroare nu anulează ce s-a scris deja.
  - La noi **nu cere reparat**. Prin API Gateway, `requestContext` există mereu. Cel mai rău caz e un link „orfan”: câțiva bytes pe care nu-i folosește nimeni, fără date stricate și fără risc de securitate.
  - Regula generală: **întâi tot ce poate eșua, scrierea la final**. Validezi și calculezi înainte de `PutItem`, ca o eroare să vină înainte de scriere, nu după.
  - Când contează cu adevărat (plăți, comenzi):
    - **idempotență**: clientul trimite o cheie unică, iar a doua cerere cu aceeași cheie primește același răspuns, fără o a doua scriere. Biblioteca Powertools for AWS Lambda are un utilitar pentru asta.
    - **tranzacții** DynamoDB (`TransactWriteItems`): mai multe scrieri care reușesc toate sau niciuna.
- **Nu da click pe „unsubscribe”** din email. Abonarea s-ar șterge din AWS, iar următorul `plan` ar vrea s-o creeze din nou, cu încă un email de confirmare.
- **Ce numără `Errors`:** doar invocările care se termină cu **eroare**: o excepție aruncată de cod, un timeout, o eroare de runtime. Răspunsurile **400/404** date de codul meu **nu** sunt erori pentru Lambda, pentru că funcția a mers și doar răspunsul e „nu". În `handler.ts`, metrica crește din `throw err` și `throw new Error(...)`.
- `sensitive = true` pe o variabilă o ascunde în plan/apply (`(sensitive value)`), dar în **state** valoarea stă în clar, deci state-ul trebuie ținut privat (al meu e în S3, fără acces public).
- O variabilă **fără `default`** se citește din `terraform.tfvars` (ignorat de Git, regula `*.tfvars`). Dacă nu o găsește, Terraform o cere la tastatură.
- În regex, `.` înseamnă orice caracter, iar `[.]` înseamnă chiar punctul. E mai simplu decât `\\.`, care în HCL trebuie scris cu două backslash-uri.
- Costul intră în nivelul gratuit: 10 alarme standard și 1.000 de emailuri SNS pe lună.

### ARN (Amazon Resource Name)

Adresa unică a oricărei resurse din AWS:

```
arn:aws:<serviciu>:<regiune>:<cont>:<resursă>
arn:aws:iam::145050022460:user/admin
```

Câmpul de regiune e gol la IAM, pentru că IAM e global. Exemplu cu toate câmpurile: `arn:aws:dynamodb:eu-north-1:145050022460:table/url-shortener-dev-links`. În politicile IAM, `resources` primește ARN-uri.

### API, SDK, CLI

- Orice acțiune în AWS e un apel **API** prin HTTPS (de exemplu `dynamodb:GetItem`).
- **SDK** (Software Development Kit) = biblioteca unui limbaj de programare care face aceste apeluri. Lambda va folosi `@aws-sdk/client-dynamodb` (TypeScript).
- Consola web, AWS CLI, Terraform și SDK-urile sunt toate doar clienți ai aceluiași API.

### CloudTrail

- Jurnalul contului: cine, ce apel API, când, de unde. **Event history** păstrează gratuit ultimele 90 de zile.
- Exemplu: fiecare `terraform plan` apare ca `GetCallerIdentity` (sursa `sts.amazonaws.com`), cu user agent-ul `Terraform/1.17.1`.
- Filtrare: **Lookup attributes**, un singur atribut odată (Event source, Event name, User name, Read-only…). `Read-only = false` arată doar modificările. Apelurile de citire, ca `GetCallerIdentity`, nu apar cu filtrul ăsta.
- **CloudTrail ≠ logurile aplicației.** CloudTrail răspunde la „cine a făcut ce în contul AWS”. Ce scrie codul tău (`console.log`, erori) ajunge în **CloudWatch Logs**. Event history arată doar *management events* (creare, ștergere, configurare), nu și *data events* precum `GetItem`/`PutItem`. Pe acelea le poți activa separat, cu plată.
- Data events pentru DynamoDB = operațiile pe item-uri (`GetItem`, `PutItem`, `UpdateItem`, `DeleteItem`, `Query`, `Scan`, `Batch*`). Se activează pe un *trail* și costă aproximativ 0,10 USD la 100.000 de evenimente.
- Evenimentele serviciilor globale (IAM, `CreateRole`) apar în Event history din regiunea **us-east-1** (N. Virginia), nu din eu-north-1.
- În eveniment, `accessKeyId` arată tipul de cheie: `AKIA…` = cheie permanentă a unui user, `ASIA…` = cheie temporară de la STS (rol).
- Se înregistrează și apelurile eșuate (`errorCode`). Exemplu: la crearea tabelului, `UpdateContinuousBackups` a eșuat de 5 ori („Please retry later”), iar providerul a reîncercat singur până a mers. De aici cele 34 de secunde.
- **Ce lasă o rulare Lambda în Event history:**
  - `AssumeRole` (sts), făcut de `lambda.amazonaws.com` (userIdentity `AWSService`): Lambda ia chei **ASIA…** pentru rol. *Role session name* = numele funcției.
  - `CreateLogStream` (logs), făcut de `AssumedRole` `url-shortener-dev-lambda/url-shortener-dev-api`, cu cheia ASIA… de mai sus = **funcția însăși**.
  - **Nu apar:** `Invoke`, `PutItem`, `GetItem`, `PutLogEvents`. Sunt **data events**, care nu intră în Event history.
  - **Request ID**-ul din `AssumeRole` = `RequestId`-ul din logul Lambda (`START RequestId: …`). Așa legi CloudTrail de CloudWatch Logs.
  - Fiecare instanță nouă (cold start) face propriul `AssumeRole` și primește chei noi.
  - Cheile primite de Lambda au `expiration` la **12 ore**. `max_session_duration` al rolului (1 oră) limitează doar cine cere chei prin API sau consolă (tabelul din ghidul IAM, *Using IAM roles*), nu serviciul Lambda.

### Chei de acces și AWS CLI

- O cheie de acces = **Access key ID** + **Secret access key**. Cine o are poate face tot ce face userul respectiv.
- Nu o pui niciodată în cod, în chat sau pe GitHub. Nu crea niciodată chei pentru root.
- `aws configure` le salvează în `~/.aws/credentials`, de unde le citesc automat AWS CLI și Terraform, indiferent din ce folder rulezi.
- `aws sts get-caller-identity` arată cu ce identitate rulezi. Primul lucru de verificat când ceva nu merge.
- Forma oricărei comenzi: `aws <serviciu> <acțiune> --opțiuni`. Acțiunile `get-*`, `list-*` și `describe-*` doar citesc.
- `--query '...'` (JMESPath) filtrează răspunsul și păstrează doar câmpul cerut, de exemplu `--query 'Role.AssumeRolePolicyDocument'`. `--output text|json|table` schimbă formatul.

---

## Git și GitHub

- `.gitignore` se pune **înainte** de primul commit, ca state-ul și secretele să nu poată ajunge pe GitHub.
- `git init -b main` creează repo-ul local cu branch-ul principal numit `main`.
- `gh auth login` conectează GitHub CLI la contul tău.
- `gh repo create <nume> --public --source=. --push` creează repo-ul pe GitHub din folderul curent și urcă commit-urile.
- Codul, comentariile și mesajele de commit le scriem în engleză, pentru că se văd pe GitHub.
- Un commit e deja un punct de salvare: poți reveni oricând la el. Branch-ul nu e o copie de siguranță, ci un loc unde lucrezi separat de `main`.
- Fluxul folosit în echipe: branch nou → commit-uri → push → **pull request** (PR) → review → merge în `main`. În etapa 8, CI-ul va rula `terraform plan` automat pe fiecare PR.
- Comenzi: `git switch -c <branch>` (creează și trece pe branch), `git push -u origin <branch>`, `gh pr create --fill`, `gh pr merge --squash --delete-branch`, apoi `git switch main` și `git pull`.
- `git add <fișiere>` pune modificările în **staging** („astea intră în următorul commit”). `git commit -m "..."` salvează tot ce e în staging ca un punct în istorie, **doar local**. Pe GitHub ajunge abia la `git push`.
- **Branch-urile nu izolează infrastructura.** State-ul și resursele din AWS sunt aceleași, indiferent pe ce branch ești. Un `apply` dat de pe un branch modifică resursele reale.

---

## Node.js, npm și TypeScript (aplicația din `app/`)

- **Node.js** rulează JavaScript în afara browserului. Lambda folosește runtime-ul `nodejs24.x` (suport până în aprilie 2028), aceeași versiune ca pe laptop.
- **npm** instalează pachete (biblioteci) din registry-ul npm.

| npm | echivalent Terraform | rol |
|---|---|---|
| `package.json` | `versions.tf` | ce pachete și ce interval de versiuni cere proiectul |
| `package-lock.json` | `.terraform.lock.hcl` | versiunile exacte instalate. **Se pune în Git.** |
| `node_modules/` | `.terraform/` | pachetele descărcate, refăcute de `npm install`. **NU se pune în Git.** |

- `package-lock.json` e creat de **primul** `npm install` și actualizat de fiecare `npm install` următor. Pentru fiecare pachet ține `version`, `resolved` (de unde s-a descărcat) și `integrity` (hash `sha512`, ca hash-urile din `.terraform.lock.hcl`).
- Lock-ul conține și pachetele **indirecte** (dependențele dependențelor). La noi: 5 directe, 80 în total. Conține și variantele esbuild pentru toate sistemele (Windows, Linux, Mac), dar se instalează doar cea potrivită (`@esbuild/win32-x64`).
- `npm ci` instalează **exact** ce scrie în lock, fără să-l modifice. Se folosește în CI (etapa 8).
- `dependencies` ajung în codul care rulează în Lambda (SDK-ul AWS). `devDependencies` sunt doar unelte de dezvoltare (TypeScript, esbuild, tipuri).
- `^3.1171.0` = orice 3.x de la 3.1171.0 în sus, fără 4.0. E ca `~> 6.0` din Terraform.
- **TypeScript** = JavaScript cu tipuri, iar `tsc --noEmit` verifică tipurile fără să genereze fișiere. **esbuild** împachetează codul și toate pachetele folosite într-un singur fișier (`dist/index.js`), adică ce urcă în Lambda.
- `npm run <script>` rulează o comandă din secțiunea `scripts` a `package.json`. `npx <unealtă>` rulează o unealtă instalată în proiect.
- TypeScript de bază, cum apare în `handler.ts`:
  - `const` = valoare care nu se mai schimbă.
  - `async`/`await` = „așteaptă răspunsul” (de la DynamoDB) fără să blocheze.
  - `try { … } catch (err) { … }` = „încearcă; dacă apare o eroare, sari în catch”.
  - `throw` = aruncă o eroare mai departe.
  - `for (let i = 1; i <= 3; i++)` = repetă de 3 ori. `continue` = sari direct la următoarea repetare.
  - `instanceof` (cu `o` mic) = „e eroarea de tipul X?”.
  - `` `text ${valoare}` `` = interpolare, ca în Terraform.
  - `const { url } = obiect` = **destructurare**: ia câmpul `url` din obiect într-o variabilă cu același nume. E același lucru cu `const url = obiect.url`.
  - `string | undefined` = „text SAU lipsă” (tip uniune).
  - `Promise<T>` = „îți dau un T, dar mai târziu”. Orice funcție `async` întoarce un `Promise`.
  - `err instanceof X` întreabă: „eroarea prinsă e de tipul X?”. `continue` în `catch` sare la următoarea repetare a buclei `for`.
- npm-ul nou nu mai rulează automat scripturile de instalare ale pachetelor (`npm warn install-scripts`). E o protecție împotriva pachetelor compromise. esbuild merge și fără.

## Windows și unelte

- `winget install <pachet>` instalează programe din terminal.
- **PATH** e lista de foldere în care terminalul caută programe. Un terminal o citește doar când pornește, deci după o instalare trebuie redeschis.
- În Git Bash, `D:\Projects` se scrie `/d/Projects`.
- Extensia **HashiCorp Terraform** din VS Code dă culori, autocompletare și erori direct în editor.
- **Auto-import în VS Code:** când scrii un nume care încă nu există (de exemplu `json`), VS Code poate adăuga singur un `import` greșit sus în fișier (`import { json } from "node:stream/consumers"`). Verifică importurile după ce scrii cod. Când apare lista de sugestii, `Esc` o închide fără să accepte nimic. Auto-importurile se pot opri din Settings, căutând „auto imports”.
- `Shift+Alt+F` (Format Document) aranjează indentarea codului TypeScript.
- Dacă lași o ghilimea deschisă, Bash așteaptă continuarea comenzii (`>`). `Ctrl+C` anulează.
- **Git Bash strică argumentele care încep cu `/`**: crede că sunt căi Linux și le transformă în `C:/Program Files/Git/...`. Exemplu: `/aws/lambda/...` dă eroarea `failed to satisfy constraint`. Soluția: `MSYS_NO_PATHCONV=1` în fața comenzii (`MSYS_NO_PATHCONV=1 aws logs tail /aws/lambda/...`). În PowerShell nu apare problema.
- În **PowerShell 5.1**, JSON-ul trimis la `aws` pierde ghilimelele. Le scrii ca `\"` în interiorul `'...'`, de exemplu `'{\"code\":{\"S\":\"test1\"}}'`. În Git Bash merge JSON-ul normal.

## Diagrame de arhitectură

- `docs/serverless-url-shortener.drawio`: diagrama oficială a etapei 5, cu iconițe AWS, făcută cu pluginul **deploy-on-aws** (skill-ul `aws-architecture-diagram`) din fișierele `.tf`.
- Un fișier `.drawio` e **XML**: text cu forme (`mxCell`), poziții și săgeți (`source` → `target`). Se poate citi și versiona în Git ca orice cod.
- Cum îl deschid:
  - în browser, pe **app.diagrams.net** → File → Open from → Device;
  - în VS Code, cu extensia **Draw.io Integration**;
  - pentru README: din draw.io, **File → Export as → SVG/PNG**, apoi pun imaginea în `docs/`.
- Pluginuri instalate pentru diagrame: **deploy-on-aws** (de la AWS, cu draw.io și iconițele oficiale) și **Deezle Tech Diagrams** (Mermaid din Terraform, activ dintr-o sesiune nouă).
- Whiteboard făcut cu metoda Deezle (privat, pe claude.ai): [URL shortener stage 5](https://claude.ai/artifact/XtnjZTYbBGi8AvGUohLSXx).
- **Regula Deezle: ce devine nod în desen.** Un desen arată doar **serviciile** pe care un om le-ar arăta cu degetul (API Gateway, Lambda, DynamoDB). Restul se **pliază** în serviciul pe care îl configurează:
  - rute, integrare, stage → în API Gateway;
  - rol IAM, politică, log group → în Lambda;
  - `aws_lambda_permission` (leagă două resurse) → devine **săgeata** dintre ele;
  - `archive_file` e un ajutor local, deci nu apare.
  - Săgeata merge în direcția în care circulă **cererea**, nu în direcția referinței din cod.
