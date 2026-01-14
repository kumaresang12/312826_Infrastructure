
terraform {
  # Bucket for the terraform state file
  backend "s3" {
    bucket = "s3-c4a-terraform-remote-state"
    region = "us-east-1"
  }
}
