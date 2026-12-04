terraform {
  # Copy the whole repo: compute-static depends on crates/fastly-access-log.
  source = "${get_repo_root()}//terragrunt/modules/crates-io"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  env = "staging"

  webapp_domain_name = "staging.crates.io"
  static_domain_name = "static.staging.crates.io"
  index_domain_name  = "index.staging.crates.io"

  static_bucket_name = "staging-crates-io"
  index_bucket_name  = "staging-crates-io-index"

  static_ttl = 31536000 // 1 year

  webapp_origin_domain = "staging-crates-io.herokuapp.com"

  iam_prefix = "staging-crates-io"

  strict_security_headers = true

  static_cloudfront_weight = 1
  static_fastly_weight     = 100

  index_cloudfront_weight = 50
  index_fastly_weight     = 50

  webapp_cloudfront_enabled = true
  webapp_cloudfront_weight  = 0
  webapp_fastly_weight      = 100

  fastly_backend_pq_kex = "true"

  cdn_log_event_queue_arn = "arn:aws:sqs:us-west-1:359172468976:cdn-log-event-queue"
}
