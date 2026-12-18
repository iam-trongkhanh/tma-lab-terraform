variable "aws_region" {
  description = "AWS region for deployment resources"
  type        = string
  default     = "us-east-2"
}

variable "instance_name" {
  description = "Name tag for the EC2 deployment instance"
  type        = string
  default     = "tma-lab-deploy"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.large"
}

variable "root_volume_size_gb" {
  description = "Encrypted gp3 root volume size in GiB"
  type        = number
  default     = 40
}

variable "subnet_id" {
  description = "Existing public subnet ID where EC2 will be launched"
  type        = string
}

variable "key_name" {
  description = "Existing EC2 SSH key pair name"
  type        = string
}

variable "allowed_cidr" {
  description = "IPv4 CIDR block permitted for SSH (22) and HTTP (80) access (e.g. 203.0.113.10/32)"
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0)) && !strcontains(var.allowed_cidr, ":")
    error_message = "allowed_cidr must be a valid IPv4 CIDR block such as 203.0.113.10/32."
  }
}

variable "deployment_bucket_name" {
  description = "Optional custom private S3 bucket name for the deployment bundle (auto-generated if empty)"
  type        = string
  default     = ""
}

variable "bucket_force_destroy" {
  description = "Allow Terraform destroy to delete non-empty S3 deployment bundle bucket"
  type        = bool
  default     = true
}

variable "bundle_local_path" {
  description = "Path (relative to infrastructure/terraform) to the packaged deployment tarball"
  type        = string
  default     = "../../dist/tma-lab-bundle.tar.gz"
}

variable "ecr_repository_prefix" {
  description = "ECR repository namespace prefix containing the seven app images"
  type        = string
  default     = "tma-lab"
}

variable "image_tag" {
  description = "ECR image tag to deploy"
  type        = string
  default     = "lab-v1"
}

variable "base_domain" {
  description = "Base domain used in Nginx subdomain routing rules (prepared for Route 53 + HTTPS stage)"
  type        = string
  default     = "tma-lab.local"
}
