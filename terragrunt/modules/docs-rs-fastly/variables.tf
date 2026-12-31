variable "domain" {
  type        = string
  description = "Domain served by Fastly. Must be the apex of the `zone_id` zone."
}

variable "zone_id" {
  type        = string
  description = "Route 53 zone for `domain`; gets the apex A/AAAA and TLS validation records."
}

variable "origin" {
  type = object({
    domain  = string
    use_ssl = bool
  })
  description = "Origin backend; also sent as the Host header."
}

variable "datadog_env" {
  type        = string
  description = "Datadog `env` tag for logs emitted by the WASM service."
}

variable "datadog_api_key_parameter" {
  type        = string
  description = "SSM parameter holding the Datadog API key used by the Fastly log endpoints."
}

variable "store_name_prefix" {
  type        = string
  description = "Prefix for the Fastly config and secret store names, which are unique per Fastly account."
}

variable "first_byte_timeout_s" {
  type        = number
  description = "Seconds Fastly waits for the origin's first byte; must exceed the web server's request timeout, or slow requests get a Fastly 503 instead of the app's response."
}

variable "shield_pop" {
  type        = string
  default     = null
  nullable    = true
  description = "Fastly shield POP code; null disables origin shielding."
}

variable "crate_subdomains" {
  type        = bool
  default     = false
  nullable    = false
  description = "Also serve `*.<domain>` (Fastly domain, TLS and DNS), for crate subdomains. Pair with `apex_domain` in the `docs-rs` module."
}

variable "block_crawlers" {
  type        = bool
  default     = false
  nullable    = false
  description = "Block search engines, AI crawlers and suspected bad bots, for instances that shouldn't be indexed. Needs Fastly Bot Management."
}

variable "hsts_max_age" {
  type        = number
  default     = 31557600
  description = "Strict-Transport-Security max-age in seconds."
}

variable "challenge_max_age" {
  type        = number
  default     = 86400
  description = "How long a solved browser challenge is valid, in seconds."

  validation {
    condition     = var.challenge_max_age >= 60 && floor(var.challenge_max_age) == var.challenge_max_age
    error_message = "Must be a whole number of at least 60 seconds, browsers drop the cookie right away with 0."
  }
}

# 16 bits take a fraction of a second on a desktop. With 20, slow phones already
# need about half a minute, and much higher values lock everybody out.
variable "challenge_difficulty" {
  type        = number
  default     = 16
  description = "Leading zero bits a solution of the browser challenge needs. Each additional bit doubles the work for the client."

  validation {
    condition     = var.challenge_difficulty >= 1 && var.challenge_difficulty <= 20 && floor(var.challenge_difficulty) == var.challenge_difficulty
    error_message = "Must be a whole number from 1 to 20, a higher difficulty locks out slow devices."
  }
}
