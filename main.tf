data "aws_caller_identity" "current" {}

data "aws_subnet" "selected" {
  id = var.subnet_id
}

data "aws_ami" "ubuntu_24_04" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  ecr_registry = "${local.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
  bucket_name = (
    var.deployment_bucket_name != ""
    ? var.deployment_bucket_name
    : "tma-lab-deploy-${local.account_id}-${var.aws_region}"
  )
  bundle_s3_key = "tma-lab-bundle.tar.gz"
}

# -----------------------------------------------------------------------------
# Private S3 Bucket for Deployment Bundle
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "bundle" {
  bucket        = local.bucket_name
  force_destroy = var.bucket_force_destroy

  tags = {
    Name    = local.bucket_name
    Project = "tma-lab"
  }
}

resource "aws_s3_bucket_public_access_block" "bundle" {
  bucket = aws_s3_bucket.bundle.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "bundle" {
  bucket = aws_s3_bucket.bundle.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "bundle" {
  bucket = aws_s3_bucket.bundle.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "bundle" {
  bucket = aws_s3_bucket.bundle.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "bundle" {
  bucket = aws_s3_bucket.bundle.id
  key    = local.bundle_s3_key
  source = "${path.module}/${var.bundle_local_path}"
  etag   = filemd5("${path.module}/${var.bundle_local_path}")

  depends_on = [
    aws_s3_bucket_public_access_block.bundle,
    aws_s3_bucket_ownership_controls.bundle,
    aws_s3_bucket_server_side_encryption_configuration.bundle,
  ]
}

# -----------------------------------------------------------------------------
# IAM Role & Scoped Instance Profile (ECR Pull + S3 Bundle Read)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ec2_deploy" {
  name = "${var.instance_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Project = "tma-lab"
  }
}

resource "aws_iam_role_policy" "ec2_deploy" {
  name = "${var.instance_name}-policy"
  role = aws_iam_role.ec2_deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ECRAuthToken"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRPullScoped"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories"
        ]
        Resource = "arn:aws:ecr:${var.aws_region}:${local.account_id}:repository/${var.ecr_repository_prefix}/*"
      },
      {
        Sid    = "S3BundleReadObject"
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.bundle.arn}/*"
      },
      {
        Sid    = "S3BundleListBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.bundle.arn
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_deploy" {
  name = "${var.instance_name}-profile"
  role = aws_iam_role.ec2_deploy.name
}

# -----------------------------------------------------------------------------
# Dedicated Security Group (SSH & HTTP restricted to supplied CIDR)
# -----------------------------------------------------------------------------
resource "aws_security_group" "deploy" {
  name        = "${var.instance_name}-sg"
  description = "Restrict SSH and HTTP access to supplied CIDR; block direct app/DB ports"
  vpc_id      = data.aws_subnet.selected.vpc_id

  ingress {
    description = "SSH from supplied IPv4 CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  ingress {
    description = "HTTP (Nginx) from supplied IPv4 CIDR"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  egress {
    description = "Allow outbound HTTPS/DNS/updates"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.instance_name}-sg"
    Project = "tma-lab"
  }
}

# -----------------------------------------------------------------------------
# EC2 Instance & Elastic IP
# -----------------------------------------------------------------------------
resource "aws_instance" "deploy" {
  ami                         = data.aws_ami.ubuntu_24_04.id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  key_name                    = var.key_name
  vpc_security_group_ids      = [aws_security_group.deploy.id]
  iam_instance_profile        = aws_iam_instance_profile.ec2_deploy.name
  associate_public_ip_address = true

  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size_gb
    encrypted             = true
    delete_on_termination = true
  }

  user_data_base64 = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    aws_region   = var.aws_region
    ecr_registry = local.ecr_registry
    image_tag    = var.image_tag
    s3_bucket    = aws_s3_bucket.bundle.id
    s3_key       = aws_s3_object.bundle.key
    base_domain  = var.base_domain
  }))
  user_data_replace_on_change = true

  depends_on = [
    aws_s3_object.bundle,
    aws_iam_role_policy.ec2_deploy,
  ]

  tags = {
    Name    = var.instance_name
    Project = "tma-lab"
  }
}

resource "aws_eip" "deploy" {
  domain   = "vpc"
  instance = aws_instance.deploy.id

  tags = {
    Name    = "${var.instance_name}-eip"
    Project = "tma-lab"
  }
}
