terraform {
 required_version = ">= 1.12.0"

 required_providers {
 aws = {
 source = "hashicorp/aws"
 version = ">= 6.0, < 7.0"

 # Two provider configurations are wired into this module:
 #
 # * aws — the OWNER side. Owns the aws_directory_service_directory
 # keystone plus every child (conditional forwarders, log
 # subscription, RADIUS/MFA, multi-Region replication,
 # trusts, and the OWNER half of directory sharing,
 # aws_directory_service_shared_directory).
 #
 # * aws.consumer — the CONSUMER side of cross-account directory sharing.
 # Owns aws_directory_service_shared_directory_accepter,
 # which MUST run in the target/consumer account (the
 # account the directory was shared TO), never the owner
 # account. For a directory that is never shared
 # cross-account, point both slots at the same provider:
 # providers = { aws = aws, aws.consumer = aws }
 #
 # Following the Region model this module declares NO `region` variable —
 # both accounts' Regions come from the two provider configurations the
 # caller passes. The `regions` variable (multi-Region replication) does NOT
 # need a second provider — aws_directory_service_region is created against
 # the single `aws` provider and only takes a `region_name` argument to
 # target the replica Region (AWS Directory Service resolves it natively).
 configuration_aliases = [aws, aws.consumer]
 }
 }
}

###############################################################################
# Provider wiring (read before use)
#
# This module never declares a `provider "aws" {}` block and never handles
# credentials. Credentials, default_tags, region and any assume_role all live in
# the CALLER's provider configurations, which are passed into the `aws` and
# `aws.consumer` slots above.
#
# * No cross-account sharing (the common case):
# module "directory" {
# source = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
# providers = { aws = aws, aws.consumer = aws } # both sides, one provider
# name = "corp.example.com"
# password = var.ad_admin_password
# vpc_settings = {
# vpc_id = module.vpc.id
# subnet_ids = module.vpc.private_subnet_ids
# }
# }
#
# * Cross-account directory sharing — configure a second provider alias in the
# ROOT module pointed at the consumer account and pass it as aws.consumer:
# provider "aws" { region = "us-east-1" } # owner
# provider "aws" {
# alias = "consumer"
# region = "us-east-1"
# assume_role { role_arn = "arn:aws:iam::<consumer-acct>:role/ds-accept" }
# }
# module "directory" {
# source = "git::https://github.com/microsoftexpert/tf_mod_aws_directory_service?ref=v1.0.0"
# providers = { aws = aws, aws.consumer = aws.consumer }
# name = "corp.example.com"
# password = var.ad_admin_password
# vpc_settings = {
# vpc_id = module.vpc.id
# subnet_ids = module.vpc.private_subnet_ids
# }
# shared_directories = {
# consumer_a = { target_account_id = "111122223333" }
# }
# accept_shared_directories = {
# consumer_a = module.directory.shared_directory_ids["consumer_a"]
# }
# }
###############################################################################
