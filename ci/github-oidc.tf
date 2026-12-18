# Lets GitHub Actions sign in to AWS with short-lived credentials, without
# access keys stored in GitHub. This stack is never destroyed.

# The subjects the GitHub token must carry. They use the owner and repository
# IDs, not only the names, so a renamed or re-created repository with the same
# name does not match.
# - main: a push to the main branch.
# - pr: a pull request into this repository. The value has no branch name,
#   and a pull request from a fork would carry the same value. Forks are kept
#   out by GitHub, which gives fork runs no secrets and a read-only token.
locals {
  github_sub_main = "repo:zgf6wfh2vf-max@347903874/aws@1456709992:ref:refs/heads/main"
  github_sub_pr   = "repo:zgf6wfh2vf-max@347903874/aws@1456709992:pull_request"
}

# Tells AWS to trust tokens signed by GitHub Actions. No thumbprint is set,
# because AWS checks GitHub's certificate against its own trusted CAs.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# The role the workflows sign in as. Both conditions must match:
# - aud: the token was issued for AWS STS, not for another service.
# - sub: the token came from this repository, from main or a pull request.
#   A list means any one value can match.
# Without the sub condition, any GitHub repository could use this role.
resource "aws_iam_role" "github_actions" {
  name = "learning-github-actions"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = [local.github_sub_main, local.github_sub_pr]
          }
        }
      }
    ]
  })
}

# Read-only, which is enough for tofu plan. CI cannot change anything.
resource "aws_iam_role_policy_attachment" "github_actions_readonly" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# The one write permission: create and delete the infra state lock file.
# tofu plan takes the lock, so an apply cannot change the state mid-plan.
resource "aws_iam_role_policy" "github_actions_state_lock" {
  name = "tofu-state-lock"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:DeleteObject"]
        Resource = "arn:aws:s3:::richspokes-tofu-state-k7q2/infra/terraform.tfstate.tflock"
      }
    ]
  })
}
