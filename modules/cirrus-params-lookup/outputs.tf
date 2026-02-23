output "cirrus_params" {
  description = "Cirrus deployment parameters from SSM Parameter Store. Keys match SSM parameter names (uppercase)."
  value = {
    for name in local.parameter_names :
    name => data.aws_ssm_parameter.cirrus[name].insecure_value
  }
}
