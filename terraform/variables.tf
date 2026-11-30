variable "aws_region" {
  description = "AWS region where ECR, VPC, and EKS resources will be created."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project prefix applied to resource names and tags."
  type        = string
  default     = "wisecow"
}

variable "environment" {
  description = "Deployment environment tag (e.g., assessment, dev, prod)."
  type        = string
  default     = "assessment"
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the dedicated Wisecow VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "availability_zones" {
  description = "Two AWS availability zones in us-east-1 for EKS control plane and subnets."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "enable_nat_gateway" {
  description = "When true, creates 1 NAT Gateway and places EKS nodes in private subnets. Set false to place nodes in public subnets and eliminate NAT Gateway charges."
  type        = bool
  default     = true
}

variable "cluster_version" {
  description = "Amazon EKS Kubernetes version (choose a Standard Support version to avoid Extended Support surcharges)."
  type        = string
  default     = "1.31"
}

variable "node_instance_types" {
  description = "EC2 instance types for the EKS managed node group."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  description = "Desired number of worker nodes in the EKS managed node group."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Minimum number of worker nodes in the EKS managed node group."
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum number of worker nodes in the EKS managed node group."
  type        = number
  default     = 3
}

variable "node_disk_size" {
  description = "Root EBS volume size (GiB) per worker node."
  type        = number
  default     = 20
}

variable "create_ecr" {
  description = "Set true to create and manage the Amazon ECR repository in Terraform."
  type        = bool
  default     = true
}

variable "ecr_repository_name" {
  description = "Name of the Amazon ECR repository."
  type        = string
  default     = "wisecow"
}

variable "github_repository" {
  description = "Private GitHub repository in 'owner/repo' format for GitHub Actions OIDC trust (leave empty until repo is created)."
  type        = string
  default     = ""
}

variable "github_branch" {
  description = "Git branch allowed to assume the GitHub Actions OIDC IAM role."
  type        = string
  default     = "main"
}
