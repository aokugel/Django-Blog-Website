# Infrastructure for the blog's single-node Kubernetes cluster. What runs inside the cluster is
# defined in ../k8s and applied by Flux, not here.

terraform {
  required_version = ">= 1.10" # for S3-native state locking

  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }

  # Created once by hand; see README. Backend blocks can't use variables.
  backend "s3" {
    bucket       = "overprovisioned-tfstate"
    key          = "terraform.tfstate"
    region       = "us-east-2"
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  default = "us-east-2"
}

variable "domain" {
  default = "anthonykugel.com"
}

variable "ssh_public_key" {
  description = "Path to the public key allowed to SSH into the node"
  default     = "~/.ssh/id_ed25519.pub"
}

variable "backup_bucket" {
  description = "Must match destinationPath in ../k8s/blog/database.yaml"
  default     = "overprovisioned-backups"
}

variable "old_ip" {
  description = "Elastic IP of the EC2 box being replaced. Delete once it is decommissioned."
}

variable "live" {
  description = "Point the domain at the cluster. false sends it back to the old EC2 box (rollback)."
  default     = true
}
