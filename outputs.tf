output "public_ip" {
  description = "Elastic IP address assigned to the EC2 deployment instance"
  value       = aws_eip.deploy.public_ip
}

output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.deploy.id
}

output "ssh_command" {
  description = "SSH command to connect to the deployment instance"
  value       = "ssh -i ~/.ssh/${var.key_name}.pem ubuntu@${aws_eip.deploy.public_ip}"
}

output "portal_url" {
  description = "HTTP portal URL via Nginx reverse proxy"
  value       = "http://${aws_eip.deploy.public_ip}"
}

output "s3_bucket_name" {
  description = "Private S3 bucket storing the deployment bundle"
  value       = aws_s3_bucket.bundle.id
}
