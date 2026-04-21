output "vpc_id" {
  value = data.aws_vpc.vpc.id
}

output "vpc_cidr" {
  value = data.aws_vpc.vpc.cidr_block
}

output "subnet_ids" {
  value = var.use_public_subnets ? data.aws_subnets.public.ids : data.aws_subnets.private.ids
}

output "subnets_are_public" {
  value = var.use_public_subnets
}

output "security_group_id" {
  value = data.aws_security_group.security_group.id
}
