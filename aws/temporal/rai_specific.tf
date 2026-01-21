
terraform {
  #bucket for the terraform state file
  backend "s3" {
    bucket = "s3-c4a-terraform-remote-state"
    region = "us-east-1"
  }

}

/*
resource "aws_s3_bucket" "s3_bucket_filestorage" {
  bucket = var.filestorage_bucket_name
  tags = {
    Environment = var.environment
  }
}
*/

