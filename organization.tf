# AWS Organizations with service control policies on a Workloads OU. SCPs never
# restrict the management account, so they take effect only on member accounts
# placed in the OU. This lab defines and attaches them; it has no member account.

resource "aws_organizations_organization" "main" {
  count                         = var.enable_organization ? 1 : 0
  feature_set                   = "ALL"
  enabled_policy_types          = ["SERVICE_CONTROL_POLICY"]
  aws_service_access_principals = ["cloudtrail.amazonaws.com", "config.amazonaws.com"]
}

resource "aws_organizations_organizational_unit" "workloads" {
  count     = var.enable_organization ? 1 : 0
  name      = "Workloads"
  parent_id = aws_organizations_organization.main[0].roots[0].id
}

resource "aws_organizations_policy" "guardrails" {
  for_each = var.enable_organization ? toset(["protect-security-services", "deny-leave-organization", "region-allowlist", "deny-root-user"]) : toset([])
  name     = each.key
  type     = "SERVICE_CONTROL_POLICY"
  content  = templatefile("${path.module}/policies/${each.key}.json", { allowed_regions = jsonencode([var.region, "us-east-1"]) })
}

resource "aws_organizations_policy_attachment" "guardrails" {
  for_each  = aws_organizations_policy.guardrails
  policy_id = each.value.id
  target_id = aws_organizations_organizational_unit.workloads[0].id
}
