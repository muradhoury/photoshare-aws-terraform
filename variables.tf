variable "instance_type" {
  description = "EC2 web server instance type"
  type        = string
  default     = "t3.micro"
}
variable "kms_key_arn" {
  description = "ARN of the KMS key used for S3 encryption"
  type        = string
}