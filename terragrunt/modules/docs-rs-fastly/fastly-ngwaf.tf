# Next-Gen WAF workspace
resource "fastly_ngwaf_workspace" "webapp" {
  name        = "${var.domain}-waf"
  description = "Next-Gen WAF workspace for ${var.domain}"

  # switch to blocking mode when rules are updated
  mode = "block"

  default_blocking_response_code  = 406
  auto_enable_new_virtual_patches = false

  # Configure when the WAF should flag an IP address as potentially malicious based on cumulative attack signals over different time windows.
  #
  # Fastly's Next-Gen WAF analyzes each request and assigns attack signals when it detects suspicious patterns
  # (SQL injection attempts, XSS, path traversal, etc.). These signals accumulate per IP address over time.
  attack_signal_thresholds {
    # If an IP accumulates 100+ attack signals within 1 minute, it's flagged as an attacker
    one_minute = 100
    # If an IP accumulates 500+ attack signals within 10 minutes, it's flagged
    ten_minutes = 500
    # If an IP accumulates 1000+ attack signals within 1 hour, it's flagged
    one_hour = 1000
    # If true, a single attack signal immediately blocks the IP.
    # We set it to false, to allow for legitimate edge cases
    immediate = false
  }
}

# Rules

resource "fastly_ngwaf_workspace_rule" "block_reliable_signals" {
  workspace_id    = fastly_ngwaf_workspace.webapp.id
  type            = "request"
  description     = "block known reliable signals"
  enabled         = true
  request_logging = "sampled"
  group_operator  = "any"

  multival_condition {
    field          = "signal"
    operator       = "exists"
    group_operator = "any"

    # Attack signals reliable enough to block on directly, without waiting for
    # the workspace's attack thresholds.
    dynamic "condition" {
      for_each = ["XSS", "BACKDOOR", "CMDEXE", "TRAVERSAL", "SQLI", "NULLBYTE", "PRIVATEFILE", "NOTUTF8", "USERAGENT"]
      content {
        field    = "signal_id"
        operator = "equals"
        value    = condition.value
      }
    }
  }

  action {
    type = "block"
  }
}

resource "fastly_ngwaf_workspace_rule" "exclude_privatefile_source_browser" {
  workspace_id   = fastly_ngwaf_workspace.webapp.id
  type           = "signal"
  description    = "exclude \"private file\" signal for source browser"
  enabled        = true
  group_operator = "all"

  condition {
    field    = "path"
    operator = "like"
    value    = "/crate/*/*/source/*"
  }

  action {
    type   = "exclude_signal"
    signal = "PRIVATEFILE"
  }
}

resource "fastly_ngwaf_workspace_rule" "block_verified_bots_release_search" {
  workspace_id    = fastly_ngwaf_workspace.webapp.id
  type            = "request"
  description     = "block /releases/search for verified crawlers"
  enabled         = true
  request_logging = "sampled"
  group_operator  = "all"

  multival_condition {
    field          = "signal"
    operator       = "exists"
    group_operator = "any"

    condition {
      field    = "signal_id"
      operator = "equals"
      value    = "VERIFIED-BOT"
    }
  }

  condition {
    field    = "path"
    operator = "equals"
    value    = "/releases/search"
  }

  action {
    type = "block"
  }
}

# Counts the requests for the rate limit rule below.
resource "fastly_ngwaf_workspace_signal" "rate_limit" {
  workspace_id = fastly_ngwaf_workspace.webapp.id
  name         = "rate-limit"
  description  = "webapp per-IP rate limiting"
}

resource "fastly_ngwaf_workspace_rule" "rate_limit" {
  workspace_id   = fastly_ngwaf_workspace.webapp.id
  type           = "rate_limit"
  description    = "global rate limit  per ip, excluding paths that are cached most of the time"
  enabled        = true
  group_operator = "all"

  # Paths that are cached most of the time don't count against the global rate limit.
  # Order matches the imported rule.
  dynamic "condition" {
    for_each = [
      { operator = "not_like", value = "/-/rustdoc.static/*" },
      { operator = "not_like", value = "/-/static/*" },
      { operator = "does_not_equal", value = "/-/partial/abnormalities/" },
      { operator = "contains", value = "/" },
      { operator = "does_not_equal", value = "/-/partial/alerts/" },
      { operator = "not_like", value = "/-/partial/crate-warnings/*" },
      { operator = "does_not_equal", value = "/llms.txt" },
    ]
    content {
      field    = "path"
      operator = condition.value.operator
      value    = condition.value.value
    }
  }

  rate_limit {
    signal    = fastly_ngwaf_workspace_signal.rate_limit.reference_id
    threshold = 600
    interval  = 60
    duration  = 300

    client_identifiers {
      type = "ip"
    }
  }

  action {
    type          = "block_signal"
    signal        = fastly_ngwaf_workspace_signal.rate_limit.reference_id
    response_code = 429
  }
}

# Counts the requests for the rate limit rule below.
resource "fastly_ngwaf_workspace_signal" "rate_limit_all_pages" {
  workspace_id = fastly_ngwaf_workspace.webapp.id
  name         = "rate-limit-all-pages"
  description  = ""
}

resource "fastly_ngwaf_workspace_rule" "rate_limit_all_pages" {
  workspace_id   = fastly_ngwaf_workspace.webapp.id
  type           = "rate_limit"
  description    = "for \"suspected bad bots\", have a rate limit on all pages, perhaps different conditions"
  enabled        = true
  group_operator = "all"

  multival_condition {
    field          = "signal"
    operator       = "exists"
    group_operator = "all"

    condition {
      field    = "signal_id"
      operator = "equals"
      value    = "SUSPECTED-BAD-BOT"
    }
  }

  rate_limit {
    signal    = fastly_ngwaf_workspace_signal.rate_limit_all_pages.reference_id
    threshold = 500
    interval  = 60
    duration  = 300

    client_identifiers {
      type = "ip"
    }
  }

  action {
    type          = "block_signal"
    signal        = fastly_ngwaf_workspace_signal.rate_limit_all_pages.reference_id
    response_code = 429
  }
}

# Counts the requests for the rate limit rule below.
resource "fastly_ngwaf_workspace_signal" "rate_limit_cratesio" {
  workspace_id = fastly_ngwaf_workspace.webapp.id
  name         = "rate-limit-cratesio"
  description  = ""
}

resource "fastly_ngwaf_workspace_rule" "rate_limit_cratesio" {
  workspace_id   = fastly_ngwaf_workspace.webapp.id
  type           = "rate_limit"
  description    = "endpoints that directly proxy to crates.io should get the crates.io rate limit, which is lower than docs.rs"
  enabled        = true
  group_operator = "all"

  condition {
    field    = "path"
    operator = "equals"
    value    = "/releases/search"
  }

  rate_limit {
    signal    = fastly_ngwaf_workspace_signal.rate_limit_cratesio.reference_id
    threshold = 600
    interval  = 600
    duration  = 300

    client_identifiers {
      type = "ip"
    }
  }

  action {
    type   = "block_signal"
    signal = fastly_ngwaf_workspace_signal.rate_limit_cratesio.reference_id
  }
}

# Virtual patches, all blocking immediately.
resource "fastly_ngwaf_virtual_patches" "patches" {
  for_each = toset([
    "CVE-2021-44228", # log4shell
    "CVE-2025-55182",
    "CVE-2025-55183",
    "CVE-2025-55184",
    "CVE-2026-42945",
  ])

  workspace_id     = fastly_ngwaf_workspace.webapp.id
  virtual_patch_id = each.key
  action           = "block"
  enabled          = true
}
