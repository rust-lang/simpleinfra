variable "cluster_name" {
  type        = string
  description = "The name of the cluster"
}

variable "load_balancer_domain" {
  type        = string
  description = "The domain of the load balancer"
}

variable "zone_id" {
  type        = string
  description = "The DNS zone where the load balancer DNS records should live"
}

variable "vpc_id" {
  type        = string
  description = "The ID of the VPC that the cluster lives in"
}

variable "subnet_ids" {
  type        = list(string)
  description = "The IDs of the subnets to attach to the load balancer"
}

variable "idle_timeout_s" {
  type        = number
  default     = 60
  description = "ALB idle timeout in seconds; must exceed the slowest time-to-first-byte of any service on the cluster"
}

variable "restrict_ingress_to_fastly" {
  type        = bool
  default     = false
  description = "Only accept load balancer traffic from Fastly's IP ranges, for clusters that are only reached through Fastly"
}
