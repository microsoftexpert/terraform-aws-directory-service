###############################################################################
# Identity
###############################################################################

variable "name" {
 description = <<EOT
Fully qualified name for the directory, such as "corp.example.com". REQUIRED.
FORCE-NEW — changing it destroys and recreates the directory (and every child
resource in this module, since they all key off directory_id).
EOT
 type = string
}

###############################################################################
# Credentials (secret — sensitive)
###############################################################################

variable "password" {
 description = <<EOT
Password for the directory administrator (MicrosoftAD/SimpleAD) or connector
user (ADConnector). REQUIRED. Marked sensitive so it never appears in plan
output or logs — but note the provider itself stores this in Terraform state
in PLAIN TEXT (a documented aws_directory_service_directory limitation, not a
module choice). Protect state with encryption-at-rest and restricted access;
never commit a literal value, always source from a secrets pipeline.
EOT
 type = string
 sensitive = true
}

###############################################################################
# Directory type / edition / size (mostly FORCE-NEW)
###############################################################################

variable "type" {
 description = <<EOT
Directory type. FORCE-NEW. One of:
 - "MicrosoftAD": AWS Managed Microsoft AD (default here — the recommended
 type for regulated workloads: supports trusts, RADIUS/MFA,
 multi-Region replication, and directory sharing).
 - "SimpleAD": a lightweight Samba-based directory (no trusts, no MFA,
 no multi-Region replication, no directory sharing).
 - "ADConnector": a proxy to an existing on-premises/self-managed AD — this
 module creates no directory controllers, only a connector.
Drives which of vpc_settings / connect_settings is required below.
EOT
 type = string
 default = "MicrosoftAD"

 validation {
 condition = contains(["MicrosoftAD", "SimpleAD", "ADConnector"], var.type)
 error_message = "type must be one of: MicrosoftAD, SimpleAD, ADConnector."
 }
}

variable "edition" {
 description = <<EOT
MicrosoftAD edition — only applicable when type = "MicrosoftAD" (ignored
otherwise). One of "Standard" or "Enterprise". Defaults to "Enterprise"
(matches the AWS provider default). RECOMMENDATION: use "Enterprise" for
any production/regulated workload — it is required for multi-Region
replication (aws_directory_service_region) and generally recommended for
workloads needing MFA/RADIUS and directory sharing at scale. "Standard" is a
lower-cost tier suitable for dev/test only; this is a recommendation, not a
hard-enforced default, because the cost difference is significant and some
non-production directories genuinely do not need Enterprise features.
EOT
 type = string
 default = "Enterprise"

 validation {
 condition = var.edition == null || contains(["Standard", "Enterprise"], var.edition)
 error_message = "edition must be Standard or Enterprise (or null)."
 }
}

variable "size" {
 description = <<EOT
Size of the directory/connector — only applicable when type = "SimpleAD" or
"ADConnector" (ignored for MicrosoftAD, which uses `edition` instead). One of
"Small" or "Large". Defaults to "Large" (matches the AWS provider default).
EOT
 type = string
 default = "Large"

 validation {
 condition = contains(["Small", "Large"], var.size)
 error_message = "size must be Small or Large."
 }
}

###############################################################################
# Optional identity / access attributes
###############################################################################

variable "short_name" {
 description = <<EOT
Short (NetBIOS) name of the directory, such as "CORP". Null (default) lets AWS
derive one from `name`.
EOT
 type = string
 default = null
}

variable "description" {
 description = "A textual description for the directory. Null (default) sets none."
 type = string
 default = null
}

variable "alias" {
 description = <<EOT
Alias for the directory (must be unique amongst all aliases in the AWS
partition), used to build the WorkSpaces/access_url endpoint
(http://<alias>.awsapps.com). REQUIRED when enable_sso is true. FORCE-NEW —
once set, changing the alias replaces the directory. Null (default) sets no
alias.
EOT
 type = string
 default = null
}

variable "enable_sso" {
 description = <<EOT
Whether to enable single sign-on for the directory. Requires `alias` to be
set. Default false.
EOT
 type = bool
 default = false

 validation {
 condition = !var.enable_sso || var.alias != null
 error_message = "alias must be set when enable_sso is true."
 }
}

variable "desired_number_of_domain_controllers" {
 description = <<EOT
Number of domain controllers desired in the directory. Only applicable to
"MicrosoftAD" (scaling controllers is not supported for SimpleAD/ADConnector).
Minimum value of 2. Null (default) leaves the AWS default (2) in place.
EOT
 type = number
 default = null

 validation {
 condition = var.desired_number_of_domain_controllers == null || var.desired_number_of_domain_controllers >= 2
 error_message = "desired_number_of_domain_controllers must be >= 2 (or null)."
 }

 validation {
 condition = var.desired_number_of_domain_controllers == null || var.type == "MicrosoftAD"
 error_message = "desired_number_of_domain_controllers is only supported for type = MicrosoftAD."
 }
}

variable "enable_directory_data_access" {
 description = <<EOT
Whether to enable the Directory Service Data API for this directory, allowing
programmatic read/write of directory data (users, groups) without a domain
join. Default false (opt-in — the Data API is an additional access surface
into PII-adjacent directory data).
EOT
 type = bool
 default = false
}

###############################################################################
# Networking — exactly one of vpc_settings / connect_settings, matching `type`
# (both FORCE-NEW: subnets must span 2 distinct AZs)
###############################################################################

variable "vpc_settings" {
 description = <<EOT
VPC placement for the directory controllers. REQUIRED when type is
"MicrosoftAD" or "SimpleAD"; ignored (must be null) for "ADConnector" (use
connect_settings instead). FORCE-NEW.

 - vpc_id: ID of the VPC the directory is placed in. Wire from
 terraform-aws-vpc (id output).
 - subnet_ids: subnet IDs for the directory servers — MUST span exactly 2
 different Availability Zones. Wire from terraform-aws-vpc
 (private subnet ids).
EOT
 type = object({
 vpc_id = string
 subnet_ids = list(string)
 })
 default = null

 validation {
 condition = var.vpc_settings == null || length(var.vpc_settings.subnet_ids) == 2
 error_message = "vpc_settings.subnet_ids must contain exactly 2 subnet ids, in 2 different Availability Zones."
 }

 validation {
 condition = (var.type == "ADConnector") == (var.vpc_settings == null)
 error_message = "Set vpc_settings when type is MicrosoftAD or SimpleAD; leave it null (and set connect_settings instead) when type is ADConnector."
 }
}

variable "connect_settings" {
 description = <<EOT
AD Connector placement and target-directory settings. REQUIRED when type is
"ADConnector"; ignored (must be null) otherwise. FORCE-NEW.

 - vpc_id: ID of the VPC the connector is placed in. Wire from
 terraform-aws-vpc (id output).
 - subnet_ids: subnet IDs for the connector servers — MUST span
 exactly 2 different Availability Zones.
 - customer_username: username in the remote/on-premises directory
 corresponding to `password`.
 - customer_dns_ips: DNS IP addresses of the remote/on-premises domain the
 connector proxies to. Caller-supplied plain data (not
 wired from another module).
EOT
 type = object({
 vpc_id = string
 subnet_ids = list(string)
 customer_username = string
 customer_dns_ips = list(string)
 })
 default = null

 validation {
 condition = var.connect_settings == null || length(var.connect_settings.subnet_ids) == 2
 error_message = "connect_settings.subnet_ids must contain exactly 2 subnet ids, in 2 different Availability Zones."
 }

 validation {
 condition = (var.type == "ADConnector") == (var.connect_settings != null)
 error_message = "Set connect_settings when (and only when) type is ADConnector; use vpc_settings for MicrosoftAD/SimpleAD."
 }
}

###############################################################################
# Conditional forwarders (child collection — MicrosoftAD only)
###############################################################################

variable "conditional_forwarders" {
 description = <<EOT
Map of conditional DNS forwarders keyed by a stable name, each rendered as one
aws_directory_service_conditional_forwarder. Conditional forwarders are only
supported for Managed Microsoft AD (type = MicrosoftAD). DNS IPs are
caller-supplied plain data (on-premises resolver addresses), not wired from
another module.

 - remote_domain_name: fully qualified domain name of the remote domain to
 forward queries for.
 - dns_ips: list of forwarder IP addresses (the remote domain's
 DNS servers).

 conditional_forwarders = {
 onprem = {
 remote_domain_name = "onprem.example.com"
 dns_ips = ["10.10.0.10", "10.10.0.11"]
 }
 }

This resource is not taggable.
EOT
 type = map(object({
 remote_domain_name = string
 dns_ips = list(string)
 }))
 default = {}
}

###############################################################################
# CloudWatch log subscription (secure-by-default recommendation — see SCOPE.md)
###############################################################################

variable "log_subscription" {
 description = <<EOT
CloudWatch Logs subscription for AD security event auditing, rendered as one
aws_directory_service_log_subscription. STRONGLY RECOMMENDED for every
regulated-workload directory (regulated-industry audit trail of AD security log
events), but left OPT-IN (null, default) rather than a hard default because
it requires a CloudWatch Log Group the caller must create/own (this module
does not create one — it is out of scope; wire the name from
terraform-aws-cloudwatch-log-group) AND that log group's resource policy must
already grant ds.amazonaws.com logs:CreateLogStream / logs:PutLogEvents.

 - log_group_name: name of an EXISTING CloudWatch Log Group to publish AD
 security logs to. Wire from terraform-aws-cloudwatch-log-group
 (name output). A directory supports only ONE log
 subscription at a time.
EOT
 type = object({
 log_group_name = string
 })
 default = null
}

###############################################################################
# RADIUS / MFA settings (secret-bearing — sensitive; MicrosoftAD/SimpleAD only)
###############################################################################

variable "radius_settings" {
 description = <<EOT
Multi-factor authentication (MFA) via an external RADIUS server, rendered as
one aws_directory_service_radius_settings. Null (default) leaves MFA
disabled. REQUIRES an externally-operated RADIUS server reachable from the
directory's VPC — this module does not create one. The whole variable is
marked sensitive because shared_secret is a credential. Unlike the
multi-entry trusts/shared_directories maps, this is safe here because the
guarded resource in main.tf keys its for_each off a literal boolean-derived
set (`toset(["this"])`), never off the sensitive value itself, and reads
var.radius_settings.* directly in the resource body — so sensitivity never
touches a for_each expression.

 - authentication_protocol: one of "PAP", "CHAP", "MS-CHAPv1", "MS-CHAPv2".
 Defaults to "PAP".
 - display_label: display label shown for the RADIUS
 configuration. REQUIRED.
 - radius_port: port the RADIUS server listens on. REQUIRED
 (inbound access from AWS Directory Service must
 be allowed on this port).
 - radius_retries: max retry attempts, 0-10. Defaults to 4.
 - radius_servers: FQDNs or IPs of the RADIUS server(s) or load
 balancer. REQUIRED.
 - radius_timeout: seconds to wait for a RADIUS response, 1-50.
 Defaults to 1.
 - shared_secret: the RADIUS shared secret. REQUIRED.
 - use_same_username: not currently used by AWS; defaults to
 false.
EOT
 type = object({
 authentication_protocol = optional(string, "PAP")
 display_label = string
 radius_port = number
 radius_retries = optional(number, 4)
 radius_servers = list(string)
 radius_timeout = optional(number, 1)
 shared_secret = string
 use_same_username = optional(bool, false)
 })
 default = null
 sensitive = true

 validation {
 condition = var.radius_settings == null || contains(["PAP", "CHAP", "MS-CHAPv1", "MS-CHAPv2"], var.radius_settings.authentication_protocol)
 error_message = "radius_settings.authentication_protocol must be one of: PAP, CHAP, MS-CHAPv1, MS-CHAPv2."
 }

 validation {
 condition = var.radius_settings == null || (var.radius_settings.radius_retries >= 0 && var.radius_settings.radius_retries <= 10)
 error_message = "radius_settings.radius_retries must be between 0 and 10."
 }

 validation {
 condition = var.radius_settings == null || (var.radius_settings.radius_timeout >= 1 && var.radius_settings.radius_timeout <= 50)
 error_message = "radius_settings.radius_timeout must be between 1 and 50 seconds."
 }
}

###############################################################################
# Multi-Region replication (child collection — Enterprise-edition MicrosoftAD
# only; no second provider needed, AWS resolves the target Region natively)
###############################################################################

variable "regions" {
 description = <<EOT
Map of additional replicated Regions keyed by a stable name, each rendered as
one aws_directory_service_region. Multi-Region replication requires
Enterprise-edition Managed Microsoft AD (type = MicrosoftAD, edition =
Enterprise). No second provider configuration is required — AWS Directory
Service resolves the target Region natively from region_name.

 - region_name: name of the Region to add domain
 controllers in (e.g. "us-east-2").
 REQUIRED.
 - desired_number_of_domain_controllers: domain controllers in the
 replicated Region, minimum 2.
 Null (default) uses the AWS
 default.
 - vpc_settings.vpc_id: VPC id in the replica Region.
 Wire from a terraform-aws-vpc
 instance created against a
 provider pointed at that Region.
 - vpc_settings.subnet_ids: subnet ids in the replica
 Region (must span 2+ AZs).
 - tags: extra tags merged over the
 module tags for this replica
 (resource-level/per-item tags
 win on key conflict).

 regions = {
 us_east_2 = {
 region_name = "us-east-2"
 vpc_settings = {
 vpc_id = module.vpc_us_east_2.id
 subnet_ids = module.vpc_us_east_2.private_subnet_ids
 }
 }
 }
EOT
 type = map(object({
 region_name = string
 desired_number_of_domain_controllers = optional(number)
 vpc_settings = object({
 vpc_id = optional(string)
 subnet_ids = list(string)
 })
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, v in var.regions: v.desired_number_of_domain_controllers == null || v.desired_number_of_domain_controllers >= 2
 ])
 error_message = "Each regions[*].desired_number_of_domain_controllers must be >= 2 (or null)."
 }
}

###############################################################################
# Directory sharing — OWNER side (child collection; MicrosoftAD only)
###############################################################################

variable "shared_directories" {
 description = <<EOT
Map of cross-account directory shares keyed by a stable name, each rendered as
one aws_directory_service_shared_directory on the OWNER side (the `aws`
provider). Directory sharing is only supported for Managed Microsoft AD.

NOT marked sensitive: this is a multi-entry map keyed by a caller-supplied
stable name and rendered via for_each — Terraform forbids sensitive values (or
values derived from them) in a for_each expression, so a whole-variable
`sensitive = true` here would break every share. `notes` is documented by the
AWS provider itself as sensitive content; it WILL appear in plan output and
Terraform state for this reason. Avoid putting anything secret in `notes` —
it is a human-readable handshake message, not a credential.

 - target_account_id: 12-digit AWS account ID of the directory consumer.
 REQUIRED.
 - target_type: type of identifier in target_account_id. Only valid
 value today is "ACCOUNT" (the default).
 - method: "HANDSHAKE" (default — consumer must explicitly
 accept via accept_shared_directories on the
 aws.consumer provider) or "ORGANIZATIONS" (auto-shared
 to a member account in the same AWS Organization,
 no explicit accept step needed).
 - notes: message to the consumer administrator to help them
 decide whether to accept the share. Not a secret —
 see note above.

 shared_directories = {
 subsidiary_a = { target_account_id = "111122223333" }
 }
EOT
 type = map(object({
 target_account_id = string
 target_type = optional(string, "ACCOUNT")
 method = optional(string, "HANDSHAKE")
 notes = optional(string)
 }))
 default = {}

 validation {
 condition = alltrue([for k, v in var.shared_directories: can(regex("^[0-9]{12}$", v.target_account_id))])
 error_message = "Each shared_directories[*].target_account_id must be a 12-digit AWS account ID."
 }

 validation {
 condition = alltrue([for k, v in var.shared_directories: v.target_type == "ACCOUNT"])
 error_message = "Each shared_directories[*].target_type must be ACCOUNT (the only value AWS currently supports)."
 }

 validation {
 condition = alltrue([for k, v in var.shared_directories: contains(["HANDSHAKE", "ORGANIZATIONS"], v.method)])
 error_message = "Each shared_directories[*].method must be HANDSHAKE or ORGANIZATIONS."
 }
}

###############################################################################
# Directory sharing — CONSUMER side (child collection; runs on aws.consumer)
###############################################################################

variable "accept_shared_directories" {
 description = <<EOT
Map keyed by a stable name -> the shared_directory_id to accept, each rendered
as one aws_directory_service_shared_directory_accepter on the aws.consumer
provider (the CONSUMER account's provider configuration, NOT the owner
account). Because the HANDSHAKE shared_directory_id does not exist until
AFTER shared_directories creates the owner-side share, wiring this from
shared_directory_ids on the SAME module call is inherently a two-phase apply
(apply once with only shared_directories set, then add
accept_shared_directories referencing the captured output and apply again) —
this is an AWS API ordering constraint, not a module limitation. Only
meaningful when method = "HANDSHAKE" on the owner side (an "ORGANIZATIONS"
share does not require explicit acceptance). If the consumer account is
managed by a different team with entirely separate Terraform state, that team
cannot reuse this composite for the accept step alone (the keystone directory
is unconditional) — they manage aws_directory_service_shared_directory_accepter
directly instead.

 accept_shared_directories = {
 subsidiary_a = "d-9267633ece"
 }
EOT
 type = map(string)
 default = {}
}

###############################################################################
# Trust relationships (child collection — MicrosoftAD only; secret-bearing)
###############################################################################

variable "trusts" {
 description = <<EOT
Map of AD trust relationships keyed by a stable name, each rendered as one
aws_directory_service_trust. Trusts are only supported for Managed Microsoft
AD (type = MicrosoftAD) and must be configured on BOTH sides of the
relationship to reach the Verified state.

NOT marked sensitive: this is a multi-entry map keyed by a caller-supplied
stable name and rendered via for_each — Terraform forbids sensitive values (or
values derived from them) in a for_each expression, so a whole-variable
`sensitive = true` here would break every trust. trust_password WILL appear in
plan output and Terraform state as a result — source it from a secrets
pipeline (never a literal in version control) and protect state accordingly.

 - remote_domain_name: fully qualified domain name of
 the remote directory. REQUIRED.
 - trust_direction: one of "One-Way: Outgoing",
 "One-Way: Incoming", "Two-Way".
 REQUIRED.
 - trust_password: password for the trust
 (does not need to match either
 directory's admin password).
 REQUIRED.
 - trust_type: "Forest" (default) or
 "External".
 - conditional_forwarder_ip_addrs: 1-4 IPv4 addresses of the
 remote directory's DNS
 servers. Defaults to [].
 - selective_auth: "Enabled" or "Disabled"
 (default).
 - delete_associated_conditional_forwarder: whether to delete the
 conditional forwarder this
 trust creates when the trust
 is destroyed. Defaults to
 false.

 trusts = {
 onprem = {
 remote_domain_name = "onprem.example.com"
 trust_direction = "Two-Way"
 trust_password = var.onprem_trust_password
 conditional_forwarder_ip_addrs = ["10.10.0.10", "10.10.0.11"]
 }
 }
EOT
 type = map(object({
 remote_domain_name = string
 trust_direction = string
 trust_password = string
 trust_type = optional(string, "Forest")
 conditional_forwarder_ip_addrs = optional(list(string), [])
 selective_auth = optional(string, "Disabled")
 delete_associated_conditional_forwarder = optional(bool, false)
 }))
 default = {}

 validation {
 condition = alltrue([for k, v in var.trusts: contains(["One-Way: Outgoing", "One-Way: Incoming", "Two-Way"], v.trust_direction)])
 error_message = "Each trusts[*].trust_direction must be one of: One-Way: Outgoing, One-Way: Incoming, Two-Way."
 }

 validation {
 condition = alltrue([for k, v in var.trusts: contains(["Forest", "External"], v.trust_type)])
 error_message = "Each trusts[*].trust_type must be Forest or External."
 }

 validation {
 condition = alltrue([for k, v in var.trusts: contains(["Enabled", "Disabled"], v.selective_auth)])
 error_message = "Each trusts[*].selective_auth must be Enabled or Disabled."
 }

 validation {
 condition = alltrue([for k, v in var.trusts: length(v.conditional_forwarder_ip_addrs) <= 4])
 error_message = "Each trusts[*].conditional_forwarder_ip_addrs may contain at most 4 addresses."
 }
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
 description = <<EOT
A map of tags to assign to all taggable resources created by this module (the
directory, each replicated Region, and the accepter side of directory
sharing). These merge with provider-level default_tags; resource tags win on
key conflict. The computed tags_all output reflects the merged set for the
directory itself. Conditional forwarders, log subscriptions, RADIUS settings,
shared-directory (owner side), and trusts are NOT taggable.
EOT
 type = map(string)
 default = {}
}

variable "timeouts" {
 description = <<EOT
Optional Terraform operation timeouts for the directory
(aws_directory_service_directory). Provisioning a Managed Microsoft AD
directory can take 20-45 minutes.

 - create: how long to wait for the directory to become Active (default 60m).
 - update: how long to wait for an update, e.g. edition/size change (default 60m).
 - delete: how long to wait for deletion (default 60m).
EOT
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = {}
}
