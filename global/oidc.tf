# GitHub as an OpenID Connect (OIDC) identity provider: this account trusts tokens signed by GitHub Actions.
# One per account for this URL. No thumbprint: for GitHub, AWS checks the certificate with its own trusted CAs.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com" # who issues the tokens (the "iss" claim)
  client_id_list = ["sts.amazonaws.com"]                         # audience: tokens meant for AWS STS
}
