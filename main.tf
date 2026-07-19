###############################################################################
# Local derivations
#
# - vpc_settings/connect_settings are mutually exclusive and driven by `type`
# (enforced again here, defensively, in addition to variable validation).
# - size/edition are each only meaningful for one family of directory types;
# the other is nulled out so a caller flipping `type` doesn't leave a stale
# value that AWS silently ignores.
###############################################################################

locals {
 is_ad_connector = var.type == "ADConnector"
 is_microsoft_ad = var.type == "MicrosoftAD"

 # var.radius_settings is marked sensitive, and Terraform taints the RESULT of
 # any expression that reads a sensitive value — including a `!= null`
 # comparison used only to test presence. nonsensitive() explicitly
 # declassifies just that boolean (whether the object was supplied at all),
 # never the secret payload inside it, so the guarded resource's for_each
 # below can key off it without Terraform rejecting it as a sensitive
 # for_each argument.
 radius_settings_enabled = nonsensitive(var.radius_settings != null)
}

###############################################################################
# Directory (keystone)
#
# FORCE-NEW: type, vpc_settings, connect_settings, alias (once set), and
# character/edition combinations that are invalid for the chosen type. The
# password and customer username are stored in Terraform state in PLAIN TEXT —
# a documented aws_directory_service_directory limitation (not a module
# choice); protect state accordingly.
###############################################################################

resource "aws_directory_service_directory" "this" {
 name = var.name
 password = var.password
 type = var.type
 size = local.is_microsoft_ad ? null: var.size
 edition = local.is_microsoft_ad ? var.edition: null
 short_name = var.short_name
 description = var.description
 alias = var.alias
 enable_sso = var.enable_sso

 desired_number_of_domain_controllers = local.is_microsoft_ad ? var.desired_number_of_domain_controllers: null
 enable_directory_data_access = var.enable_directory_data_access

 dynamic "vpc_settings" {
 for_each = !local.is_ad_connector ? [var.vpc_settings]: []
 content {
 vpc_id = vpc_settings.value.vpc_id
 subnet_ids = vpc_settings.value.subnet_ids
 }
 }

 dynamic "connect_settings" {
 for_each = local.is_ad_connector ? [var.connect_settings]: []
 content {
 customer_username = connect_settings.value.customer_username
 customer_dns_ips = connect_settings.value.customer_dns_ips
 subnet_ids = connect_settings.value.subnet_ids
 vpc_id = connect_settings.value.vpc_id
 }
 }

 tags = var.tags

 dynamic "timeouts" {
 for_each = (var.timeouts.create != null || var.timeouts.update != null || var.timeouts.delete != null) ? [var.timeouts]: []
 content {
 create = timeouts.value.create
 update = timeouts.value.update
 delete = timeouts.value.delete
 }
 }
}

###############################################################################
# Conditional forwarders (child collection — Managed Microsoft AD only)
###############################################################################

resource "aws_directory_service_conditional_forwarder" "this" {
 for_each = var.conditional_forwarders

 directory_id = aws_directory_service_directory.this.id
 remote_domain_name = each.value.remote_domain_name
 dns_ips = each.value.dns_ips
}

###############################################################################
# CloudWatch log subscription (guarded singleton — see SCOPE.md for why this
# is opt-in rather than a hard default)
###############################################################################

resource "aws_directory_service_log_subscription" "this" {
 for_each = var.log_subscription != null ? { this = var.log_subscription }: {}

 directory_id = aws_directory_service_directory.this.id
 log_group_name = each.value.log_group_name
}

###############################################################################
# RADIUS / MFA settings (guarded singleton)
#
# for_each is keyed off a literal toset(["this"]), NOT off var.radius_settings
# itself — Terraform forbids a sensitive value (var.radius_settings is marked
# sensitive) from reaching a for_each expression. Attribute values below read
# var.radius_settings.* directly, which is fine: sensitivity only blocks
# for_each/count keys, not ordinary argument assignments.
###############################################################################

resource "aws_directory_service_radius_settings" "this" {
 for_each = local.radius_settings_enabled ? toset(["this"]): toset([])

 directory_id = aws_directory_service_directory.this.id
 authentication_protocol = var.radius_settings.authentication_protocol
 display_label = var.radius_settings.display_label
 radius_port = var.radius_settings.radius_port
 radius_retries = var.radius_settings.radius_retries
 radius_servers = var.radius_settings.radius_servers
 radius_timeout = var.radius_settings.radius_timeout
 shared_secret = var.radius_settings.shared_secret
 use_same_username = var.radius_settings.use_same_username
}

###############################################################################
# Multi-Region replication (child collection — Enterprise-edition MicrosoftAD
# only; runs on the single `aws` provider, region_name targets the replica)
###############################################################################

resource "aws_directory_service_region" "this" {
 for_each = var.regions

 directory_id = aws_directory_service_directory.this.id
 region_name = each.value.region_name
 desired_number_of_domain_controllers = each.value.desired_number_of_domain_controllers

 vpc_settings {
 vpc_id = try(each.value.vpc_settings.vpc_id, null)
 subnet_ids = each.value.vpc_settings.subnet_ids
 }

 tags = merge(var.tags, each.value.tags)
}

###############################################################################
# Directory sharing — OWNER side (child collection; `aws` provider)
###############################################################################

resource "aws_directory_service_shared_directory" "this" {
 for_each = var.shared_directories

 directory_id = aws_directory_service_directory.this.id
 method = each.value.method
 notes = each.value.notes

 target {
 id = each.value.target_account_id
 type = each.value.target_type
 }
}

###############################################################################
# Directory sharing — CONSUMER side (child collection; MUST run on the
# aws.consumer provider — the target/consumer account, never the owner)
###############################################################################

resource "aws_directory_service_shared_directory_accepter" "this" {
 provider = aws.consumer
 for_each = var.accept_shared_directories

 shared_directory_id = each.value
}

###############################################################################
# Trust relationships (child collection — Managed Microsoft AD only)
###############################################################################

resource "aws_directory_service_trust" "this" {
 for_each = var.trusts

 directory_id = aws_directory_service_directory.this.id
 remote_domain_name = each.value.remote_domain_name
 trust_direction = each.value.trust_direction
 trust_password = each.value.trust_password
 trust_type = each.value.trust_type
 conditional_forwarder_ip_addrs = each.value.conditional_forwarder_ip_addrs
 selective_auth = each.value.selective_auth
 delete_associated_conditional_forwarder = each.value.delete_associated_conditional_forwarder
}
