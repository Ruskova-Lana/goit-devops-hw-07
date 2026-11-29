terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # ВАЖЛИВО: при першому запуску цей блок треба закоментувати,
  # бо бакет і таблиця ще не існують (див. README.md).
  backend "s3" {
    bucket         = "goit-devops-lesson-7-tfstate"
    key            = "lesson-7/terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "terraform-locks-lesson-7"
    encrypt        = true
  }
}
