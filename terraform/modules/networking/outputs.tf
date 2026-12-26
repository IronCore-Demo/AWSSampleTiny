output "vpc_id" {
  value       = aws_vpc.main.id
  description = "VPC ID (target for ForceGuard discovery)"
}

output "vpc_cidr" {
  value       = aws_vpc.main.cidr_block
  description = "VPC CIDR block"
}

output "public_subnet_id" {
  value       = aws_subnet.public.id
  description = "Public subnet ID"
}

output "internet_gateway_id" {
  value       = aws_internet_gateway.gw.id
  description = "Internet Gateway ID"
}
