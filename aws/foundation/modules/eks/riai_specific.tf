# EKS Access Entry for Admin Role
resource "aws_eks_access_entry" "admin_role" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Admin"
  type          = "STANDARD"
 
  depends_on = [aws_eks_cluster.main]
}
 
resource "aws_eks_access_policy_association" "admin_role_eks_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Admin"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.admin_role]
}
 
resource "aws_eks_access_policy_association" "admin_role_cluster_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Admin"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.admin_role]
}

# EKS Access Entry for Developer Role
resource "aws_eks_access_entry" "developer_role" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Developer"
  type          = "STANDARD"
 
  depends_on = [aws_eks_cluster.main]
}
 
resource "aws_eks_access_policy_association" "developer_role_eks_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Developer"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.developer_role]
}
 
resource "aws_eks_access_policy_association" "developer_role_cluster_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Developer"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.developer_role]
}

# EKS Access Entry for GitHub Actions Deploy Role
resource "aws_eks_access_entry" "github_actions_deploy_role" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-deploy"
  type          = "STANDARD"
 
  depends_on = [aws_eks_cluster.main]
}
 
resource "aws_eks_access_policy_association" "github_actions_deploy_role_eks_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-deploy"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.github_actions_deploy_role]
}
 
resource "aws_eks_access_policy_association" "github_actions_deploy_role_cluster_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-deploy"
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
 
  access_scope {
    type = "cluster"
  }
 
  depends_on = [aws_eks_access_entry.github_actions_deploy_role]
}
