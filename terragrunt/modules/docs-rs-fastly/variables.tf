variable "domain" {
  type        = string
  description = "Domain served by Fastly. Must be the apex of the `zone_id` zone."
}

variable "zone_id" {
  type        = string
  default     = null
  nullable    = true
  description = "Route 53 zone for `domain`; gets the apex A/AAAA and TLS validation records. Null leaves TLS and DNS out, for a zone managed elsewhere."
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

variable "hsts_max_age" {
  type        = number
  default     = 31557600
  description = "Strict-Transport-Security max-age in seconds."
}
