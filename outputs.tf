###############################################################################
# Primary output (id — NO arn)
#
# aws_directory_service_directory does NOT export an arn attribute in the
# hashicorp/aws v6.54.0 schema (confirmed via the live provider schema
# — Attribute Reference lists only id, access_url,
# dns_ip_addresses, security_group_id, tags_all, plus connect_ips for
# ADConnector). Rather than fabricate an ARN string, this module intentionally
# emits `id` only. This also matches AWS IAM behavior for Directory Service:
# most ds:* actions do not support resource-level permissions at all and
# require "Resource": "*" in IAM policy (see README § Required IAM
# Permissions), so there is little cross-resource-reference value a composed
# ARN would add. Consumers needing to reference the directory (WorkSpaces,
# WorkMail, FSx for Windows, RDS SQL Server domain join) all take the
# directory `id`, not an ARN.
###############################################################################

output "id" {
 description = "The directory identifier (d-xxxxxxxxxx). Consumed by terraform-aws-workmail, terraform-aws-workspaces, terraform-aws-fsx (Windows), and RDS SQL Server domain-join configurations."
 value = aws_directory_service_directory.this.id
}

###############################################################################
# Connection / identity attributes
###############################################################################

output "access_url" {
 description = "Access URL for the directory (http://<alias>.awsapps.com). Present only when `alias` is set; null otherwise."
 value = aws_directory_service_directory.this.access_url
}

output "dns_ip_addresses" {
 description = "IP addresses of the DNS servers for the directory or connector. Wire into DHCP option sets / VPC DNS resolution for domain-joined resources."
 value = aws_directory_service_directory.this.dns_ip_addresses
}

output "security_group_id" {
 description = "ID of the security group AWS creates and manages for the directory's ENIs. Reference (do not modify) when authoring additional security-group rules for domain-joined resources."
 value = aws_directory_service_directory.this.security_group_id
}

output "alias" {
 description = "The directory's alias, or null when none is set."
 value = aws_directory_service_directory.this.alias
}

output "type" {
 description = "The directory type (SimpleAD, MicrosoftAD, or ADConnector)."
 value = aws_directory_service_directory.this.type
}

output "edition" {
 description = "The MicrosoftAD edition in use (Standard or Enterprise), or null when type is not MicrosoftAD."
 value = local.is_microsoft_ad ? aws_directory_service_directory.this.edition: null
}

output "connect_ips" {
 description = "IP addresses of the AD Connector servers. Populated only when type is ADConnector; null otherwise."
 value = try(aws_directory_service_directory.this.connect_settings[0].connect_ips, null)
}

###############################################################################
# Conditional forwarders
###############################################################################

output "conditional_forwarders" {
 description = "Map (keyed as configured) of remote_domain_name for each managed conditional forwarder."
 value = { for k, v in aws_directory_service_conditional_forwarder.this: k => v.remote_domain_name }
}

###############################################################################
# CloudWatch log subscription
###############################################################################

output "log_subscription_enabled" {
 description = "Whether a CloudWatch Logs subscription is managed for this directory (true when var.log_subscription is set)."
 value = length(aws_directory_service_log_subscription.this) > 0
}

###############################################################################
# RADIUS / MFA
###############################################################################

output "radius_settings_enabled" {
 description = "Whether RADIUS/MFA settings are managed for this directory (true when var.radius_settings is set)."
 value = length(aws_directory_service_radius_settings.this) > 0
}

###############################################################################
# Multi-Region replication
###############################################################################

output "replicated_regions" {
 description = "Map (keyed as configured) of region_name for each managed multi-Region replica."
 value = { for k, v in aws_directory_service_region.this: k => v.region_name }
}

###############################################################################
# Directory sharing
###############################################################################

output "shared_directory_ids" {
 description = "Map (keyed as configured) of the shared_directory_id for each OWNER-side share — the value the consumer account must pass into its own module call's accept_shared_directories to accept the share."
 value = { for k, v in aws_directory_service_shared_directory.this: k => v.shared_directory_id }
}

output "shared_directory_accepter_ids" {
 description = "Map (keyed as configured) of the accepted shared directory id on the CONSUMER side (aws.consumer provider). Equal to the corresponding key's value in var.accept_shared_directories."
 value = { for k, v in aws_directory_service_shared_directory_accepter.this: k => v.id }
}

output "shared_directory_owner_account_ids" {
 description = "Map (keyed as configured) of the OWNER account id for each accepted share, as reported on the CONSUMER side."
 value = { for k, v in aws_directory_service_shared_directory_accepter.this: k => v.owner_account_id }
}

###############################################################################
# Trust relationships
###############################################################################

output "trust_ids" {
 description = "Map (keyed as configured) of the trust relationship id for each managed trust."
 value = { for k, v in aws_directory_service_trust.this: k => v.id }
}

output "trust_states" {
 description = "Map (keyed as configured) of the current trust_state for each managed trust (e.g. Created, Verified, VerifyFailed). A trust configured on only one side reports VerifyFailed until the remote side is also configured."
 value = { for k, v in aws_directory_service_trust.this: k => v.trust_state }
}

###############################################################################
# Tags
###############################################################################

output "tags_all" {
 description = "All tags on the directory, including those inherited from provider default_tags (resource tags win on key conflict)."
 value = aws_directory_service_directory.this.tags_all
}
