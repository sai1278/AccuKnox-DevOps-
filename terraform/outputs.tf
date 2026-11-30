output "aws_account_id" {
  description = "AWS Account ID where resources are planned/provisioned."
  value       = data.aws_caller_identity.current.account_id
}

output "vpc_id" {
  description = "VPC ID created for the Wisecow EKS environment."
  value       = aws_vpc.main.id
}

output "ecr_repository_url" {
  description = "Amazon ECR repository URL for pushing Wisecow Docker images."
  value       = var.create_ecr ? aws_ecr_repository.wisecow[0].repository_url : ""
}

output "eks_cluster_name" {
  description = "Amazon EKS cluster name."
  value       = aws_eks_cluster.main.name
}

output "eks_cluster_endpoint" {
  description = "Amazon EKS Kubernetes API server endpoint."
  value       = aws_eks_cluster.main.endpoint
}

output "alb_controller_role_arn" {
  description = "IAM role ARN to bind to the aws-load-balancer-controller Kubernetes ServiceAccount."
  value       = aws_iam_role.alb_controller.arn
}

output "github_actions_role_arn" {
  description = "IAM role ARN to configure as GitHub Actions secret/variable AWS_ROLE_ARN."
  value       = var.github_repository != "" ? aws_iam_role.github_actions_deploy[0].arn : "Set github_repository variable to generate GitHub OIDC role"
}

output "configure_kubectl_command" {
  description = "Command to configure local kubectl access after EKS cluster creation."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main.name}"
}
