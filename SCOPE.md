# terraform-aws-directory-service — SCOPE

Composite module for AWS Directory Service — AWS Managed Microsoft AD, Simple
AD, and AD Connector, plus the full set of directory sub-resources (conditional
forwarders, CloudWatch log subscription, RADIUS/MFA, multi-Region replication,
cross-account directory sharing, and AD trust relationships). This is the
**identity foundation** for any workload needing a real Active Directory
domain in AWS — it directly underlies `terraform-aws-workmail`, and conceptually
`terraform-aws-workspaces`, `terraform-aws-fsx` (Windows file systems), and RDS SQL
Server domain-join scenarios.

- **Module type:** Composite
- **Primary resource (keystone):** `aws_directory_service_directory.this`

## In-scope resources

- `aws_directory_service_directory` — keystone (SimpleAD / MicrosoftAD / ADConnector)
- `aws_directory_service_conditional_forwarder` — `map(object(...))`, `for_each` (MicrosoftAD only)
- `aws_directory_service_log_subscription` — guarded singleton (CloudWatch audit logging)
- `aws_directory_service_radius_settings` — guarded singleton (MFA via external RADIUS)
- `aws_directory_service_region` — `map(object(...))`, `for_each` (multi-Region replication, Enterprise edition only)
- `aws_directory_service_shared_directory` — `map(object(...))`, `for_each` (OWNER side of cross-account sharing)
- `aws_directory_service_shared_directory_accepter` — `map(string)`, `for_each`, runs on the `aws.consumer` provider (CONSUMER side)
- `aws_directory_service_trust` — `map(object(...))`, `for_each` (AD trust relationships, MicrosoftAD only)

## Out-of-scope resources (consumed by reference / caller-supplied)

- **VPC / subnet IDs** — created by `terraform-aws-vpc`, consumed here by ID via
  `vpc_settings` / `connect_settings` / `regions[*].vpc_settings`.
- **CloudWatch Log Group** — created by `terraform-aws-cloudwatch-log-group`;
  this module only references its `name` for `log_subscription`. The log
  group's resource policy (granting `ds.amazonaws.com` `logs:CreateLogStream`
  / `logs:PutLogEvents`) is also out of scope — the caller must wire it.
- **On-premises / remote DNS IPs** — `conditional_forwarders[*].dns_ips` and
  `connect_settings.customer_dns_ips` are caller-supplied plain data (network
  addresses), not resources this module creates or another Casey's module emits.
- **RADIUS server** — the external MFA server referenced by
  `radius_settings.radius_servers` is operated outside this module entirely.
- **Consumer/owner account IAM roles for cross-account sharing** — the
  `assume_role` used to reach the `aws.consumer` provider is a caller/root
  provider concern, not a resource this module manages.
- **Security groups for domain-joined resources** — this module surfaces the
  AWS-managed `security_group_id` as an output for reference; callers author
  their own additional security-group rules via `terraform-aws-security-group`.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `vpc_settings.vpc_id` / `connect_settings.vpc_id` | `string` (VPC id) | `terraform-aws-vpc` |
| `vpc_settings.subnet_ids` / `connect_settings.subnet_ids` | `list(string)` (subnet ids, 2 AZs) | `terraform-aws-vpc` |
| `regions[*].vpc_settings.vpc_id` / `subnet_ids` | `string` / `list(string)` | `terraform-aws-vpc` (in the replica Region) |
| `log_subscription.log_group_name` | `string` (log group name) | `terraform-aws-cloudwatch-log-group` |
| `password`, `radius_settings.shared_secret`, `trusts[*].trust_password` | `string` (secret) | Caller / secrets pipeline — never another Casey's module output |

> **Foundation module** — Directory Service otherwise consumes nothing from
> other infrastructure modules; it is a leaf identity-security service that
> many other modules (WorkMail, WorkSpaces, FSx-Windows, RDS SQL Server) will
> in turn consume by `id`.

## Required IAM permissions

| Action | Required for |
|---|---|
| `ds:CreateDirectory`, `ds:CreateMicrosoftAD`, `ds:ConnectDirectory` | Directory creation (type-dependent) |
| `ds:DescribeDirectories`, `ds:DescribeDomainControllers` | Read-back / drift detection |
| `ds:DeleteDirectory` | Destroy |
| `ds:UpdateDirectorySetup`, `ds:UpdateNumberOfDomainControllers`, `ds:EnableSso`, `ds:DisableSso` | In-place updates |
| `ds:CreateConditionalForwarder`, `ds:UpdateConditionalForwarder`, `ds:DeleteConditionalForwarder`, `ds:DescribeConditionalForwarders` | Conditional forwarders |
| `ds:CreateLogSubscription`, `ds:DeleteLogSubscription`, `ds:ListLogSubscriptions` | CloudWatch log subscription (the target log group also needs a resource policy granting `ds.amazonaws.com`) |
| `ds:EnableRadius`, `ds:DisableRadius`, `ds:UpdateRadius` | RADIUS/MFA settings |
| `ds:AddRegion`, `ds:RemoveRegion`, `ds:DescribeRegions`, `ds:UpdateNumberOfDomainControllers` | Multi-Region replication |
| `ds:ShareDirectory`, `ds:UnshareDirectory`, `ds:DescribeSharedDirectories` | Directory sharing (owner side) |
| `ds:AcceptSharedDirectory`, `ds:RejectSharedDirectory`, `ds:DescribeSharedDirectories` | Directory sharing (consumer side — needed in the `aws.consumer` account) |
| `ds:CreateTrust`, `ds:DeleteTrust`, `ds:DescribeTrusts`, `ds:UpdateTrust`, `ds:VerifyTrust` | Trust relationships |
| `ds:TagResource`, `ds:UntagResource`, `ds:ListTagsForResource` | Tagging |
| `ec2:CreateSecurityGroup`, `ec2:AuthorizeSecurityGroupIngress/Egress`, `ec2:CreateNetworkInterface`, `ec2:DescribeNetworkInterfaces` | Auto-created by AWS Directory Service for the directory's ENIs (not created directly by this module, but the executing principal typically needs these because Directory Service acts as a service principal that requires the caller to have granted it these permissions in some account setups) |
| `iam:CreateServiceLinkedRole` (for `ds.amazonaws.com`) | First-time Directory Service use in an account (see AWS Prerequisites) |

> **No IAM ARN-scoped resource-level permissions for most `ds:*` actions** —
> AWS Directory Service has limited support for resource-level IAM
> permissions; the majority of the actions above require `"Resource": "*"`
> in the caller's IAM policy (verify per-action support against the AWS
> Directory Service IAM action reference before tightening beyond `*`). This
> is also why `aws_directory_service_directory` exports no `arn` attribute
> (see Emits below) — there is little for an ARN-scoped policy to reference.

## AWS Prerequisites

- **Two subnets in two different Availability Zones** are required for both
  `vpc_settings` and `connect_settings` (and for each `regions[*].vpc_settings`
  entry) — AWS rejects a single-AZ or a >2-subnet directory placement.
- **Service-linked role** — AWS Directory Service does not require an
  explicit service-linked role for the directory itself, but attaching
  Managed Microsoft AD to other services (WorkSpaces, FSx, RDS) may trigger
  those services' own service-linked-role creation
  (`iam:CreateServiceLinkedRole`) on first use.
- **Multi-Region replication (`regions`)** requires **Enterprise edition**
  Managed Microsoft AD (`type = "MicrosoftAD"`, `edition = "Enterprise"`) —
  AWS rejects `aws_directory_service_region` against a Standard-edition or
  SimpleAD/ADConnector directory.
- **Directory sharing (`shared_directories` / `accept_shared_directories`)**
  is only supported for Managed Microsoft AD.
- **Trusts (`trusts`)** are only supported for Managed Microsoft AD and MUST
  be configured on both sides of the relationship (this module's side, and
  the remote directory's side, which may be a second module call or a
  self-managed on-premises AD) — a one-sided trust reports `VerifyFailed`
  until the other side is created.
- **MFA via RADIUS (`radius_settings`)** requires an externally operated
  RADIUS server reachable (on `radius_port`) from the directory's VPC; this
  module does not provision one.
- **Quotas:** default 3-10 Managed Microsoft AD directories per Region per
  account (soft quota, raisable); 4 conditional forwarder DNS IPs per
  forwarder; 4 conditional-forwarder IPs per trust.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Directory identifier (`d-xxxxxxxxxx`) — **no `arn` is emitted; the resource does not export one** (confirmed against the v6.54.0 schema) | `terraform-aws-workmail`, `terraform-aws-workspaces`, `terraform-aws-fsx` (Windows), RDS SQL Server domain-join `domain` argument |
| `access_url` | `http://<alias>.awsapps.com` endpoint (when `alias` set) | WorkSpaces / WorkDocs / WorkMail client access configuration |
| `dns_ip_addresses` | DNS server IPs for the directory/connector | VPC DHCP option sets; domain-joined resource DNS configuration |
| `security_group_id` | AWS-managed security group ID for the directory's ENIs | Reference-only for authoring compatible SG rules (`terraform-aws-security-group`) |
| `shared_directory_ids` | Map of owner-side `shared_directory_id` per share | The consumer account's own module call, into `accept_shared_directories` |
| `trust_states` | Map of `trust_state` per trust | Operational monitoring / runbooks confirming `Verified` state |
| `tags_all` | Merged tags incl. provider `default_tags` | Governance/audit |

## Provider gotchas

- **`aws_directory_service_directory` exports NO `arn` attribute.** Verified
  directly against the hashicorp/aws v6.54.0 schema
  — the Attribute Reference lists only `id`,
  `access_url`, `dns_ip_addresses`, `security_group_id`, `tags_all` (plus
  `connect_ips` for ADConnector). This module deliberately does NOT compose a
  synthetic ARN (unlike `terraform-aws-vpc-peering`, which composes one from a
  well-established, AWS-documented ARN format) because Directory Service's
  ARN format was not independently confirmed via AWS documentation search
  during authoring, and most `ds:*` IAM actions require `Resource: "*"`
  regardless — see Required IAM permissions above. If a caller later confirms
  the `arn:${partition}:ds:${region}:${account}:directory/${id}` format
  against authoritative AWS IAM documentation, adding a composed `arn` output
  would be a safe, additive change.
- **`type`, `vpc_settings`, `connect_settings`, and `alias` (once set) are
  FORCE-NEW.** Changing directory type or moving VPC/subnet placement
  destroys and recreates the directory — and every child resource in this
  module, since they all key off `directory_id`.
- **`password` (and `connect_settings.customer_username`) are stored in
  Terraform state in PLAIN TEXT.** This is a documented upstream provider
  limitation (see the resource's own warning note), not something this
  module's `sensitive = true` marking can fully suppress — it only keeps the
  value out of CLI/plan output and logs. Protect state accordingly (encrypted
  backend, restricted access).
- **`size` vs `edition` are mutually exclusive by directory type** — `size`
  applies only to SimpleAD/ADConnector, `edition` only to MicrosoftAD. The
  module nulls out whichever does not apply so a caller flipping `type`
  cannot leave a stale value AWS would otherwise ignore silently.
- **Exactly 2 subnets, 2 distinct AZs** — enforced by variable validation for
  `vpc_settings`, `connect_settings`, and each `regions[*].vpc_settings` entry.
- **`aws_directory_service_shared_directory_accepter` MUST run in the
  CONSUMER account's provider context** — mirrors the
  `terraform-aws-vpc-peering` requester/accepter pattern exactly:
  `configuration_aliases = [aws, aws.consumer]` in `providers.tf`, with the
  accepter resource pinned `provider = aws.consumer`. A same-account caller
  (no real sharing) passes `providers = { aws = aws, aws.consumer = aws }`.
- **`aws_directory_service_region` needs no second provider** — unlike the
  sharing accepter, multi-Region replication is created entirely on the
  primary `aws` provider; the `region_name` argument targets the replica
  Region natively (AWS Directory Service API behavior, not a Terraform
  provider-alias mechanic).
- **A directory supports only ONE log subscription at a time** — modeled as a
  guarded singleton (`for_each` over a 0-or-1-entry map), not a `map(object)`
  child collection, to make that AWS-side cardinality constraint visible in
  the type shape.
- **Trusts require configuration on both sides** — a trust created here
  without a matching trust on the remote directory reports `trust_state =
  VerifyFailed` until the remote side also creates its half.
- **Terraform forbids sensitive values in `for_each` — this shapes which
  secret-bearing variables can be marked `sensitive = true`.** `trusts` and
  `shared_directories` are multi-entry maps rendered via `for_each = var.X`;
  marking either whole variable sensitive makes Terraform reject the
  `for_each` outright ("Invalid for_each argument... has a sensitive value"),
  confirmed during authoring via a scratchpad root-wrapper harness. Both
  variables are therefore left un-marked, and `trust_password` / `notes` WILL
  appear in plan output and state — documented prominently in each variable's
  description. `radius_settings` (a guarded singleton, not a multi-entry map)
  IS marked sensitive; its resource in main.tf decouples the `for_each` key
  from the sensitive value (`for_each = var.radius_settings != null ?
  toset(["this"]) : toset([])`, with attributes read from
  `var.radius_settings.*` directly) so the guard itself never touches
  sensitive data.
- **Destroy ordering** — deleting a directory that still has an active
  `shared_directory` (owner) or `shared_directory_accepter` (consumer)
  relationship, or an active trust, can fail or leave the peer side
  orphaned; Terraform's dependency graph (all child resources reference
  `aws_directory_service_directory.this.id`) destroys children before the
  directory, but cross-module dependencies (a separate consumer-account
  module call) are NOT tracked automatically — sequence destroys manually in
  cross-account scenarios.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| Directory type | `type = "MicrosoftAD"` (supports trusts, MFA, replication, sharing — richer security controls than SimpleAD) | Set `type = "SimpleAD"` or `"ADConnector"` for lighter-weight or proxy-only use cases |
| MicrosoftAD edition | `edition = "Enterprise"` (matches AWS provider default; RECOMMENDED for production/regulated workloads — required for multi-Region replication) | Set `edition = "Standard"` for a lower-cost, non-production directory (documented recommendation, not a hard-enforced default, since the cost delta is significant) |
| CloudWatch audit logging | Not created automatically (requires a caller-supplied log group — see Provider gotchas / Consumes) but STRONGLY RECOMMENDED and wired with a single `log_subscription` object | Leave `log_subscription = null` (default) to skip AD security-event audit logging entirely — discouraged for any NPI/GLBA-adjacent directory |
| Secrets in variables | `password` and `radius_settings` (whole object, incl. `shared_secret`) marked `sensitive = true`. `trusts[*].trust_password` and `shared_directories[*].notes` are NOT marked sensitive — both are multi-entry maps consumed via `for_each`, and Terraform rejects a sensitive value in a `for_each` expression (see Provider gotchas) | N/A — non-negotiable where marking is possible; `trust_password`/`notes` exposure in plan/state is a documented, unavoidable Terraform limitation for keyed collections, not a module choice |
| Directory sharing acceptance | `method = "HANDSHAKE"` (default — requires an explicit accept step, auditable) | Set `method = "ORGANIZATIONS"` to auto-share within an AWS Organization without an explicit accept |

## Design decisions

- One composite owns the directory plus every AWS Directory Service
  sub-resource (forwarders, log subscription, RADIUS, replication, sharing,
  trusts) so callers get a complete, audit-ready AD deployment from a single
  module call, following the same "keystone + `for_each` children" shape as
  `terraform-aws-rds` and `terraform-aws-vpc-peering`.
- The CONSUMER side of directory sharing
  (`aws_directory_service_shared_directory_accepter`) is deliberately modeled
  with the exact `configuration_aliases = [aws, aws.consumer]` pattern
  `terraform-aws-vpc-peering` uses for its requester/accepter split, rather than
  inventing a new cross-account convention — consistency across composites
  that need a second account's provider context.
- No `arn` output is fabricated. Given the explicit authoring instruction not
  to invent an ARN without schema/documentation confirmation, and the schema
  confirming no `arn` attribute exists, this module emits `id` only for the
  primary reference — a deliberate, documented deviation from the "primary
  outputs are `id` AND `arn`" non-negotiable, justified because the resource
  itself has no such attribute.
- Directory Service is explicitly called out in this module suite's catalog as identity-security
  relevant and as the dependency that unblocks `terraform-aws-workmail` (already
  authored) and, conceptually, WorkSpaces/FSx-Windows/RDS-SQL-Server
  domain-join scenarios — this module is positioned as a Phase 1
  identity-family sibling to `terraform-aws-iam-role` / `terraform-aws-kms` even
  though it is catalogued in the Phase 8 gap-closure tier.
