# ==============================================================================
# main.tf - provider and lookups for the shared file system
# ==============================================================================

provider "aws" {
  region = "us-east-1"
}

data "aws_vpc" "ad_vpc" {
  filter {
    name   = "tag:Name"
    values = ["openclaw-eks-vpc"]
  }
}

# One mount target per availability zone the cluster's nodes can run in.
data "aws_subnet" "vm_subnet_1" {
  vpc_id = data.aws_vpc.ad_vpc.id
  tags   = { Name = "vm-subnet-1" }
}

data "aws_subnet" "ad_subnet" {
  vpc_id = data.aws_vpc.ad_vpc.id
  tags   = { Name = "ad-subnet" }
}
