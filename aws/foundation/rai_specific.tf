terraform {
  # Bucket for the terraform state file
  # The bucket and key are configured dynamically via backend-config in the pipeline
  backend "s3" {
    bucket = "s3-c4a-terraform-remote-state"
    region = "us-east-1"
  }
}
