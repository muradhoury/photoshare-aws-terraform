terraform {
  backend "s3" {
    key          = "project-3-cicd/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
