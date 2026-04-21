config {
  call_module_type = "local"
  force = true
}

plugin "terraform" {
  enabled = true
  version = "0.14.1"
  source  = "github.com/terraform-linters/tflint-ruleset-terraform"
  preset  = "recommended"

  # Rules included by default (when preset = "recommended"):
  # https://github.com/terraform-linters/tflint-ruleset-terraform/blob/main/docs/rules/README.md
}

# Additional rules:
rule "terraform_naming_convention" { enabled = true }
rule "terraform_documented_variables" { enabled = true }
rule "terraform_documented_outputs" { enabled = true }
rule "terraform_standard_module_structure" { enabled = true }

plugin "aws" {
  enabled = true
  version = "0.45.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"

  # Rules included by default:
  # https://github.com/terraform-linters/tflint-ruleset-aws/blob/master/docs/rules/README.md
}

# Additional rules:
rule "aws_iam_policy_attachment_exclusive_attachment" { enabled = true }
rule "aws_iam_policy_document_gov_friendly_arns" { enabled = true }
rule "aws_iam_policy_gov_friendly_arns" { enabled = true }
rule "aws_iam_role_deprecated_policy_attributes" { enabled = true }
rule "aws_iam_role_policy_gov_friendly_arns" { enabled = true }
rule "aws_security_group_inline_rules" { enabled = true }
rule "aws_security_group_rule_deprecated" { enabled = true }
rule "aws_provider_missing_default_tags" {
  enabled = true
  tags = [
    "project",
    "environment",
    "managed-by",
    "repository",
  ]
}
