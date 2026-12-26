output "ec2_instance_id" {
  value       = aws_instance.host.id
  description = "SSM-managed EC2 Instance ID (target for ForceGuard & sleep/wakeup)"
}

output "ec2_private_ip" {
  value       = aws_instance.host.private_ip
  description = "EC2 private IP inside VPC"
}

output "ec2_public_ip" {
  value       = aws_instance.host.public_ip
  description = "EC2 auto-assigned public IPv4 (released when stopped)"
}
