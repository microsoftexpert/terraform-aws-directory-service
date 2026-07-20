# 🟧 AWS **Directory Service** Terraform Module

> **AWS Managed Microsoft AD, Simple AD, and AD Connector — with conditional forwarders, CloudWatch audit logging, RADIUS/MFA, multi-Region replication, cross-account directory sharing, and AD trust relationships, all from one composite module.** Built for the AWS provider **v6.x**.

![Terraform >= 1.12](https://img.shields.io/badge/Terraform-%3E%3D%201.12-7B42BC)
![aws 6.x](https://img.shields.io/badge/aws-6.x-FF9900)
![module v1.0.0](https://img.shields.io/badge/module-v1.0.0-1F6FEB)
![type=composite](https://img.shields.io/badge/type-composite-8957E5)
![resources=8](https://img.shields.io/badge/resources-8-2E7D32)

---

## 🧩 Overview

- 🔐 Creates an **AWS Managed Microsoft AD**, **Simple AD**, or **AD Connector** directory (`aws_directory_service_directory` keystone)
- 🌲 Manages **conditional DNS forwarders** to on-premises or other remote domains
- 📝 Wires a **CloudWatch Logs subscription** for AD security-event audit visibility (recommended, opt-in)
- 📱 Configures **RADIUS-based MFA** against an external RADIUS server
- 🌎 Adds **multi-Region replication** for Enterprise-edition Managed Microsoft AD
- 🤝 Manages **cross-account directory sharing** — both the OWNER side and, via a second provider context, the CONSUMER accepter side
- 🔗 Manages **AD trust relationships** (one-way or two-way, forest or external)
- 🏷️ Full `tags` → `tags_all` support on every taggable child resource

> 💡 **Why it matters:** every domain-joined regulated workload — WorkMail, WorkSpaces, FSx for Windows, RDS SQL Server — needs a real Active Directory behind it; this module is the identity foundation that makes those integrations possible without hand-rolling AD infrastructure per project.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits in the family

```mermaid
flowchart LR
 VPC["terraform-aws-vpc"] --> DS["terraform-aws-directory-service"]
 CWLG["terraform-aws-cloudwatch-log-group"] -.->|log_subscription| DS
 SG["terraform-aws-security-group"] -.->|reference security_group_id output| DS
 DS --> WM["terraform-aws-workmail"]
 DS --> WS["terraform-aws-workspaces (conceptual)"]
 DS --> FSX["terraform-aws-fsx (Windows, conceptual)"]
 DS --> RDS["terraform-aws-rds (SQL Server domain-join, conceptual)"]

 style DS fill:#FF9900,color:#fff
```

---

## 🧬 What this module builds

```mermaid
flowchart TB
 DIR["aws_directory_service_directory.this (keystone)"]

 DIR --> CF["aws_directory_service_conditional_forwarder.this (for_each)"]
 DIR --> LOG["aws_directory_service_log_subscription.this (guarded singleton)"]
 DIR --> RADIUS["aws_directory_service_radius_settings.this (guarded singleton)"]
 DIR --> REGION["aws_directory_service_region.this (for_each)"]
 DIR --> SHARE["aws_directory_service_shared_directory.this (for_each, owner side)"]
 SHARE -.->|shared_directory_id| ACCEPT["aws_directory_service_shared_directory_accepter.this (for_each, aws.consumer provider)"]
 DIR --> TRUST["aws_directory_service_trust.this (for_each)"]

 style DIR fill:#FF9900,color:#fff
```

---

## ✅ Provider / Versions

- Terraform `>= 1.12.0`
- `hashicorp/aws` `>= 6.0, < 7.0`

---

## 🔑 Required IAM Permissions

| Action | Required for | Notes |
|---|---|---|
| `ds:CreateDirectory`, `ds:CreateMicrosoftAD`, `ds:ConnectDirectory` | Directory creation | Action depends on `type` |
| `ds:DescribeDirectories`, `ds:DescribeDomainControllers` | Read-back / drift detection | — |
| `ds:DeleteDirectory` | Destroy | — |
| `ds:UpdateDirectorySetup`, `ds:UpdateNumberOfDomainControllers`, `ds:EnableSso`, `ds:DisableSso` | In-place updates | — |
| `ds:CreateConditionalForwarder`, `ds:UpdateConditionalForwarder`, `ds:DeleteConditionalForwarder`, `ds:DescribeConditionalForwarders` | Conditional forwarders | MicrosoftAD only |
| `ds:CreateLogSubscription`, `ds:DeleteLogSubscription`, `ds:ListLogSubscriptions` | CloudWatch log subscription | Target log group also needs a resource policy granting `ds.amazonaws.com` `logs:CreateLogStream`/`logs:PutLogEvents` |
| `ds:EnableRadius`, `ds:DisableRadius`, `ds:UpdateRadius` | RADIUS/MFA settings | — |
| `ds:AddRegion`, `ds:RemoveRegion`, `ds:DescribeRegions` | Multi-Region replication | Enterprise edition only |
| `ds:ShareDirectory`, `ds:UnshareDirectory`, `ds:DescribeSharedDirectories` | Directory sharing (owner side) | — |
| `ds:AcceptSharedDirectory`, `ds:RejectSharedDirectory`, `ds:DescribeSharedDirectories` | Directory sharing (consumer side) | Needed in the `aws.consumer` account |
| `ds:CreateTrust`, `ds:DeleteTrust`, `ds:DescribeTrusts`, `ds:UpdateTrust`, `ds:VerifyTrust` | Trust relationships | — |
| `ds:TagResource`, `ds:UntagResource`, `ds:ListTagsForResource` | Tagging | — |
| `iam:CreateServiceLinkedRole` | First-time Directory Service use in an account | See AWS Prerequisites |

> ⚠️ **Most `ds:*` actions require `"Resource": "*"`** — AWS Directory Service has limited resource-level IAM permission support. This is also why `aws_directory_service_directory` exports no `arn` attribute (see Architecture Notes) — verify per-action ARN support before attempting to scope narrower than `*`.

---

## 📋 AWS Prerequisites

- **Two subnets in two different Availability Zones** are mandatory for `vpc_settings`, `connect_settings`, and every `regions[*].vpc_settings` entry.
- **Multi-Region replication (`regions`)** requires **Enterprise edition** Managed Microsoft AD — rejected against Standard-edition, SimpleAD, or ADConnector.
- **Directory sharing** and **trusts** are supported for Managed Microsoft AD only.
- **Trusts** must be configured on **both sides** of the relationship to reach `Verified` state.
- **RADIUS/MFA** requires an externally operated RADIUS server reachable on `radius_port` from the directory's VPC.
- **Quotas:** default 3-10 Managed Microsoft AD directories per Region/account (soft, raisable); 4 conditional-forwarder DNS IPs; 4 conditional-forwarder IPs per trust.

---

## 📁 Module Structure

```
terraform-aws-directory-service/
├── providers.tf
├── variables.tf
├── main.tf
├── outputs.tf
├── README.md
└── SCOPE.md
```

---

## ⚙️ Quick Start

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws } # no cross-account sharing in this call

  name     = "corp.example.com"
  password = var.ad_admin_password # from a secrets pipeline, never a literal

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids # exactly 2, in 2 different AZs
  }

  log_subscription = {
    log_group_name = module.ad_log_group.name # terraform-aws-cloudwatch-log-group
  }

  tags = {
    Environment = "prod"
  }
}
```

---

## 🔌 Cross-Module Contract

**Consumes**

| Input | Type | Source module |
|---|---|---|
| `vpc_settings.vpc_id` / `connect_settings.vpc_id` | `string` (VPC id) | `terraform-aws-vpc` |
| `vpc_settings.subnet_ids` / `connect_settings.subnet_ids` | `list(string)` (2 subnets, 2 AZs) | `terraform-aws-vpc` |
| `regions[*].vpc_settings.vpc_id` / `subnet_ids` | `string` / `list(string)` | `terraform-aws-vpc` (replica Region) |
| `log_subscription.log_group_name` | `string` | `terraform-aws-cloudwatch-log-group` |
| `password`, `radius_settings.shared_secret`, `trusts[*].trust_password` | `string` (secret) | Caller / secrets pipeline |

**Emits**

| Output | Description | Consumed by |
|---|---|---|
| `id` | Directory identifier (`d-xxxxxxxxxx`) — **no `arn`; see Architecture Notes** | `terraform-aws-workmail`, `terraform-aws-workspaces`, `terraform-aws-fsx`, RDS SQL Server domain-join |
| `access_url` | `http://<alias>.awsapps.com` | WorkSpaces/WorkDocs/WorkMail client access |
| `dns_ip_addresses` | Directory DNS server IPs | VPC DHCP option sets |
| `security_group_id` | AWS-managed SG id | `terraform-aws-security-group` (reference-only) |
| `shared_directory_ids` | Map of owner-side `shared_directory_id` | Consumer account's own module call |
| `trust_states` | Map of `trust_state` per trust | Operational monitoring |
| `tags_all` | Merged tags | Governance/audit |

---

## 📚 Example Library

<details><summary><strong>1 · Minimal Managed Microsoft AD</strong></summary>

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }
}
```
</details>

<details><summary><strong>2 · Simple AD (dev/test, lower cost)</strong></summary>

```hcl
module "directory_dev" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "dev.example.com"
  password = var.ad_admin_password
  type     = "SimpleAD"
  size     = "Small"

  vpc_settings = {
    vpc_id     = module.vpc_dev.id
    subnet_ids = module.vpc_dev.private_subnet_ids
  }
}
```
</details>

<details><summary><strong>3 · AD Connector proxying an on-premises domain</strong></summary>

```hcl
module "connector" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "onprem.example.com"
  password = var.ad_connector_password
  type     = "ADConnector"
  size     = "Small"

  connect_settings = {
    vpc_id            = module.vpc.id
    subnet_ids        = module.vpc.private_subnet_ids
    customer_username = "svc-adconnector"
    customer_dns_ips  = ["10.10.0.10", "10.10.0.11"]
  }
}
```
</details>

<details><summary><strong>4 · Conditional forwarder to an on-premises domain</strong></summary>

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  conditional_forwarders = {
    onprem = {
      remote_domain_name = "onprem.example.com"
      dns_ips            = ["10.10.0.10", "10.10.0.11"]
    }
  }
}
```
</details>

<details><summary><strong>5 · CloudWatch audit logging (recommended for every regulated directory)</strong></summary>

```hcl
module "ad_log_group" {
  source            = "git::https://github.com/microsoftexpert/tf_mod_aws_cloudwatch_log_group?ref=v1.0.0"
  name              = "/aws/directoryservice/corp-example"
  retention_in_days = 365
}

module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  log_subscription = {
    log_group_name = module.ad_log_group.name
  }
}
```
</details>

<details><summary><strong>6 · MFA via external RADIUS server</strong></summary>

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  radius_settings = {
    display_label  = "corp-radius"
    radius_port    = 1812
    radius_servers = ["10.0.1.5"]
    shared_secret  = var.radius_shared_secret
  }
}
```
</details>

<details><summary><strong>7 · Multi-Region replication (Enterprise edition)</strong></summary>

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password
  edition  = "Enterprise"

  vpc_settings = {
    vpc_id     = module.vpc_primary.id
    subnet_ids = module.vpc_primary.private_subnet_ids
  }

  regions = {
    us_east_2 = {
      region_name = "us-east-2"
      vpc_settings = {
        vpc_id     = module.vpc_us_east_2.id
        subnet_ids = module.vpc_us_east_2.private_subnet_ids
      }
    }
  }
}
```
</details>

<details><summary><strong>8 · Cross-account directory sharing — owner side (phase 1 apply)</strong></summary>

A platform team with `assume_role` access into BOTH the owner and consumer
accounts can manage the full share/accept lifecycle from a single module
call — but the HANDSHAKE `shared_directory_id` does not exist until AFTER
the owner-side share is created, so this is inherently a **two-phase apply**,
not a module limitation. Phase 1 creates the directory and the owner-side
share only:

```hcl
provider "aws" { region = "us-east-1" } # owner account
provider "aws" {
  alias  = "consumer"
  region = "us-east-1"
  assume_role { role_arn = "arn:aws:iam::111122223333:role/ds-accept" } # consumer account
}

module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws.consumer }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  shared_directories = {
    subsidiary_a = { target_account_id = "111122223333" }
  }
  # accept_shared_directories intentionally omitted in phase 1 — the id below
  # does not exist yet.
}

output "shared_directory_id_for_subsidiary_a" {
  value = module.directory.shared_directory_ids["subsidiary_a"]
}
```
</details>

<details><summary><strong>9 · Cross-account directory sharing — accept in the same call (phase 2 apply)</strong></summary>

After phase 1 applies and `shared_directory_id_for_subsidiary_a` is known,
add `accept_shared_directories` (referencing that id, either as a literal
copied from state/output or via a `-target`-free second `apply` once
Terraform can resolve it) and re-apply the SAME module call — this renders
the `aws.consumer`-side accepter without creating a second directory:

```hcl
module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws.consumer }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  shared_directories = {
    subsidiary_a = { target_account_id = "111122223333" }
  }

  accept_shared_directories = {
    subsidiary_a = "d-9267633ece" # captured from phase 1's shared_directory_ids output
  }
}
```

> ℹ️ If the consumer account is owned by a **different team with its own,
> entirely separate Terraform state**, that team cannot reuse this composite
> module for the accept step alone (the keystone `aws_directory_service_directory`
> is unconditional — every call creates a full directory). In that split-ownership
> case, the consumer team manages `aws_directory_service_shared_directory_accepter`
> directly as a standalone resource in their own configuration instead.
</details>

<details><summary><strong>10 · Two-way AD trust with a remote Managed Microsoft AD</strong></summary>

```hcl
module "directory_one" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "one.example.com"
  password = var.ad_admin_password_one

  vpc_settings = {
    vpc_id     = module.vpc_one.id
    subnet_ids = module.vpc_one.private_subnet_ids
  }

  trusts = {
    two = {
      remote_domain_name             = "two.example.com"
      trust_direction                = "Two-Way"
      trust_password                 = var.trust_password
      conditional_forwarder_ip_addrs = module.directory_two.dns_ip_addresses
    }
  }
}

module "directory_two" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "two.example.com"
  password = var.ad_admin_password_two

  vpc_settings = {
    vpc_id     = module.vpc_two.id
    subnet_ids = module.vpc_two.private_subnet_ids
  }

  trusts = {
    one = {
      remote_domain_name             = "one.example.com"
      trust_direction                = "Two-Way"
      trust_password                 = var.trust_password
      conditional_forwarder_ip_addrs = module.directory_one.dns_ip_addresses
    }
  }
}
```
</details>

<details><summary><strong>11 · Tags — merge with provider default_tags</strong></summary>

```hcl
# Root provider:
# provider "aws" {
# default_tags { tags = { CostCenter = "IT-Shared", ManagedBy = "Terraform" } }
# }

module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  tags = {
    Environment = "prod"
    Owner       = "identity-team"
    # A key collision with default_tags (e.g. ManagedBy) would resolve to
    # THIS map's value — resource tags win, visible in the tags_all output.
  }
}
```
</details>

<details><summary><strong>12 · Secure-by-default opt-out — Standard edition for non-production</strong></summary>

```hcl
module "directory_nonprod" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "nonprod.example.com"
  password = var.ad_admin_password
  edition  = "Standard" # opt-out of the Enterprise recommendation — lower cost,
  # no multi-Region replication support

  vpc_settings = {
    vpc_id     = module.vpc_nonprod.id
    subnet_ids = module.vpc_nonprod.private_subnet_ids
  }
}
```
</details>

<details><summary><strong>13 · for_each pattern — one directory per business unit</strong></summary>

```hcl
locals {
  business_units = {
    finance = { vpc_id = module.vpc_finance.id, subnet_ids = module.vpc_finance.private_subnet_ids }
    hr      = { vpc_id = module.vpc_hr.id, subnet_ids = module.vpc_hr.private_subnet_ids }
  }
}

module "directory" {
  for_each  = local.business_units
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "${each.key}.corp.example.com"
  password = var.ad_admin_password

  vpc_settings = {
    vpc_id     = each.value.vpc_id
    subnet_ids = each.value.subnet_ids
  }

  tags = { BusinessUnit = each.key }
}
```
</details>

<details><summary><strong>14 · Import an existing directory</strong></summary>

```hcl
import {
  to = module.directory.aws_directory_service_directory.this
  id = "d-926724cf57"
}
```
</details>

<details><summary><strong>15 · End-to-end composition — VPC + log group + directory + WorkMail</strong></summary>

```hcl
module "vpc" {
  source          = "git::https://github.com/microsoftexpert/tf_mod_aws_vpc?ref=v1.0.0"
  name            = "corp-identity"
  cidr_block      = "10.20.0.0/16"
  azs             = ["us-east-1a", "us-east-1b"]
  private_subnets = ["10.20.1.0/24", "10.20.2.0/24"]
}

module "ad_log_group" {
  source            = "git::https://github.com/microsoftexpert/tf_mod_aws_cloudwatch_log_group?ref=v1.0.0"
  name              = "/aws/directoryservice/corp-example"
  retention_in_days = 365
}

module "directory" {
  source    = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
  providers = { aws = aws, aws.consumer = aws }

  name     = "corp.example.com"
  password = var.ad_admin_password
  edition  = "Enterprise"

  vpc_settings = {
    vpc_id     = module.vpc.id
    subnet_ids = module.vpc.private_subnet_ids
  }

  log_subscription = {
    log_group_name = module.ad_log_group.name
  }

  tags = {
    Environment = "prod"
    Owner       = "identity-team"
  }
}

module "workmail" {
  source            = "git::https://github.com/microsoftexpert/tf_mod_aws_workmail?ref=v1.0.0"
  organization_name = "corp-mail"
  directory_id      = module.directory.id
}
```
</details>

---

## 📥 Inputs

**Core**
- `name` — fully qualified directory name (required, FORCE-NEW)
- `password` — admin/connector password (required, sensitive)
- `type` — `MicrosoftAD` (default) / `SimpleAD` / `ADConnector` (FORCE-NEW)
- `edition` — MicrosoftAD only, `Enterprise` (default) / `Standard`
- `size` — SimpleAD/ADConnector only, `Large` (default) / `Small`
- `short_name`, `description`, `alias`, `enable_sso`
- `desired_number_of_domain_controllers` — MicrosoftAD only, min 2
- `enable_directory_data_access`

**Networking**
- `vpc_settings` — `{ vpc_id, subnet_ids }`, required for MicrosoftAD/SimpleAD
- `connect_settings` — `{ vpc_id, subnet_ids, customer_username, customer_dns_ips }`, required for ADConnector

**Child collections**
- `conditional_forwarders` — `map(object({ remote_domain_name, dns_ips }))`
- `log_subscription` — `{ log_group_name }`, opt-in
- `radius_settings` — MFA object, sensitive
- `regions` — multi-Region replication map
- `shared_directories` — owner-side sharing map, sensitive-content (not sensitive-marked; see Architecture Notes)
- `accept_shared_directories` — `map(string)` of shared_directory_id to accept (consumer side)
- `trusts` — AD trust map, sensitive-content (not sensitive-marked; see Architecture Notes)

**Tail**
- `tags` — `map(string)`, default `{}`
- `timeouts` — `{ create, update, delete }`

---

## 🧾 Outputs

- `id` — directory identifier (**no `arn`** — see Architecture Notes)
- `access_url`, `dns_ip_addresses`, `security_group_id`, `alias`, `type`, `edition`
- `connect_ips` — ADConnector only, `try(..., null)`
- `conditional_forwarders`, `log_subscription_enabled`, `radius_settings_enabled`
- `replicated_regions`, `shared_directory_ids`, `shared_directory_accepter_ids`, `shared_directory_owner_account_ids`
- `trust_ids`, `trust_states`
- `tags_all`

No output is marked `sensitive = true` — none of them re-expose `password`, `shared_secret`, `trust_password`, or `notes` (those come from resource attributes computed by the provider/API, not echoed from the input variables).

---

## 🧠 Architecture Notes

- **No `arn` output.** `aws_directory_service_directory` does not export an `arn` attribute in the v6.54.0 schema (confirmed via the live provider schema) — only `id`, `access_url`, `dns_ip_addresses`, `security_group_id`, `tags_all` (+ `connect_ips` for ADConnector). This module deliberately does not fabricate one; most `ds:*` IAM actions require `Resource: "*"` regardless.
- **FORCE-NEW fields:** `type`, `vpc_settings`, `connect_settings`, and `alias` (once set) all replace the directory.
- **Plain-text state warning:** `password` and `connect_settings.customer_username` are stored in Terraform state in plain text — a documented upstream provider limitation, not a module choice. `sensitive = true` keeps them out of CLI/plan output and logs only.
- **`tags` ↔ `tags_all` ↔ `default_tags`:** resource tags win on key conflict; `tags_all` on the directory reflects the merged result. Conditional forwarders, log subscription, RADIUS settings, owner-side sharing, and trusts are not taggable.
- **Cross-account accepter pattern:** `aws_directory_service_shared_directory_accepter` must run on the `aws.consumer` provider (mirrors `terraform-aws-vpc-peering`'s requester/accepter split exactly) — `providers.tf` declares `configuration_aliases = [aws, aws.consumer]`.
- **Multi-Region replication needs no second provider** — `aws_directory_service_region` runs on the single `aws` provider; `region_name` targets the replica Region natively.
- **Sensitive-value / `for_each` interaction:** Terraform forbids sensitive values in `for_each`. `radius_settings` (a guarded singleton) stays `sensitive = true` by decoupling its `for_each` key from the value via `nonsensitive(var.radius_settings != null)`. `trusts` and `shared_directories` are genuine multi-entry maps rendered via `for_each = var.X` — they CANNOT be marked sensitive without breaking every entry, so `trust_password` and `notes` will appear in plan/state; documented explicitly in each variable.
- **Destroy ordering:** active `shared_directory`/`shared_directory_accepter` relationships or trusts can complicate directory deletion; Terraform's own dependency graph destroys this module's children first, but a separate cross-account module call is not tracked automatically.

---

## 🧱 Design Principles

- **`type = "MicrosoftAD"` by default** — the richest-featured directory type (trusts, MFA, replication, sharing). Opt out with `type = "SimpleAD"` or `"ADConnector"` for lighter use cases.
- **`edition = "Enterprise"` recommended for production/regulated workloads** (matches the AWS default) — required for multi-Region replication. Opt out with `edition = "Standard"` for non-production, lower-cost directories.
- **CloudWatch audit logging strongly recommended, left opt-in** (`log_subscription = null` by default) because it requires a caller-owned log group with the right resource policy — this module cannot safely default it on. Leaving it null is a documented, explicit trade-off, not a silent gap.
- **All secrets marked `sensitive = true` wherever Terraform's `for_each` restriction allows it** (`password`, `radius_settings`); where it cannot (`trusts[*].trust_password`, `shared_directories[*].notes`), this is called out explicitly rather than silently left undocumented.
- **Directory sharing defaults to `method = "HANDSHAKE"`** — an explicit, auditable accept step — rather than `"ORGANIZATIONS"` auto-sharing.
- **Exactly 2 subnets / 2 AZs enforced by variable validation**, not left to a late API-side failure.

---

## 🚀 Runbook

```powershell
cd C:\GitHubCode\newawsmodules\terraform-aws-directory-service
terraform init -backend=false
terraform validate
terraform fmt -check
terraform plan # requires valid AWS credentials (profile/SSO/OIDC) + region
terraform apply
terraform output
```

> ⚠️ Pin the module source with `?ref=v1.0.0` (an immutable tag), never a branch.

---

## 🧪 Testing

- `terraform validate` and `terraform fmt -check` pass with `-backend=false` (no credentials needed).
- Because this module declares `configuration_aliases = [aws, aws.consumer]`, standalone `terraform validate` against the bare module directory reports `Provider configuration not present` for the accepter resource — this is expected (the same behavior `terraform-aws-vpc-peering` exhibits) and is not a defect. Validate the module properly by wrapping it in a root configuration that supplies both provider slots (`providers = { aws = aws, aws.consumer = aws }` for a same-account smoke test), exactly as shown in Quick Start.
- A local root-wrapper harness exercising all four directory types (minimal MicrosoftAD, full-feature MicrosoftAD with every child resource, SimpleAD, ADConnector) against a credential-skipping provider (`skip_credentials_validation`, `skip_requesting_account_id`, `skip_metadata_api_check`) passed both `terraform validate` and `terraform plan` (11 resources planned, 0 errors) during authoring.

---

## 💬 Example Output

```
$ terraform apply

module.directory.aws_directory_service_directory.this: Creating...
module.directory.aws_directory_service_directory.this: Still creating... [10m0s elapsed]
module.directory.aws_directory_service_directory.this: Creation complete after 24m12s [id=d-9267633ece]
module.directory.aws_directory_service_log_subscription.this["this"]: Creating...
module.directory.aws_directory_service_log_subscription.this["this"]: Creation complete after 2s

Apply complete! Resources: 2 added, 0 changed, 0 destroyed.

Outputs:

access_url = "http://corp-example.awsapps.com"
dns_ip_addresses = [
 "10.20.1.100",
 "10.20.2.100",
]
id = "d-9267633ece"
security_group_id = "sg-0a1b2c3d4e5f60718"
```

---

## 🔍 Troubleshooting

- **Tag drift from `default_tags` overlap** — if a key exists in both the root provider's `default_tags` and this module's `tags`, the resource-level value wins; check `tags_all` to see the resolved merge before assuming drift.
- **Credential-chain failures** — `terraform plan`/`apply` need a resolvable credential chain (`AWS_PROFILE`, SSO session, or OIDC role) for BOTH the `aws` and `aws.consumer` provider slots when sharing is in play; a same-account caller should pass `providers = { aws = aws, aws.consumer = aws }` explicitly, not rely on an implicit default.
- **`Provider configuration not present` on standalone validate** — expected when validating this module directory in isolation (it declares `configuration_aliases`); wrap it in a root module supplying both provider slots (see Testing).
- **IAM permission denials on `ds:*` actions** — most Directory Service actions require `Resource: "*"` in the caller's IAM policy; a narrowly-scoped policy that assumes ARN-level scoping (the way S3/IAM/KMS work) will fail. See Required IAM Permissions.
- **Destroy hangs or fails with an active share/trust** — unshare (`ds:UnshareDirectory`) or delete the trust from BOTH sides before destroying the directory; a lingering `shared_directory_accepter` in a separate consumer-account module call is not tracked by this module's dependency graph and must be destroyed manually first.
- **`region / us-east-1` note** — Directory Service has no us-east-1 global-resource requirement (unlike CloudFront/WAFv2/ACM); every directory and its replicas are Region-scoped, provider-inherited.
- **Trust stuck at `VerifyFailed`** — expected until BOTH sides of the trust relationship are configured; check `trust_states` on both module calls.

---

## 🔗 Related Docs

- Terraform Registry — `aws_directory_service_directory` resource documentation
- Terraform Registry — `aws_directory_service_conditional_forwarder`, `aws_directory_service_log_subscription`, `aws_directory_service_radius_settings`, `aws_directory_service_region`, `aws_directory_service_shared_directory`, `aws_directory_service_shared_directory_accepter`, `aws_directory_service_trust` resource documentation
- AWS Directory Service — Administration Guide (directory types, MFA, multi-Region replication, directory sharing, trust relationships)
- AWS Directory Service — Actions, resources, and condition keys reference (IAM)

---

> 🧡 *"Infrastructure as Code should be standardized, consistent, and secure."*
