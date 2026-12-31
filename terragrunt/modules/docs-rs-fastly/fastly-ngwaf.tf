locals {
  # Rules that block with this response code trigger the browser challenge in the
  # Compute package. Not an assigned HTTP status, and never sent to clients.
  challenge_status = 490
}

# Next-Gen WAF workspace
resource "fastly_ngwaf_workspace" "webapp" {
  name        = "${var.domain}-waf"
  description = "Next-Gen WAF workspace for ${var.domain}"

  # switch to blocking mode when rules are updated
  mode = "block"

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

# Paths that rules with `local.challenge_status` have to exclude, on the apex and on
# crate subdomains. `*` also matches `/`.
# A list, because rules can only have 10 conditions.
resource "fastly_ngwaf_workspace_list" "challenge_excluded_paths" {
  workspace_id = fastly_ngwaf_workspace.webapp.id
  name         = "challenge-excluded-paths"
  description  = "Paths without browser challenge"
  type         = "wildcard"

  entries = [
    # Static files, partials, sitemaps, health check. Pages on crate subdomains load
    # some of these and the menus from the apex, without the cookie of the solved
    # challenge, so they would stay blocked.
    "/-/*",
    "/crate/*/menus/*",

    # for crawlers and browsers, outside of pages
    "/robots.txt",
    "/sitemap.xml",
    "/favicon.ico",
    "/opensearch.xml",

    # embedded by other websites, where browsers don't send the cookie either
    "/*/badge.svg",
    "/crate/*/status.json",

    # for tools, which can't solve the challenge
    "/releases/feed",
    "/crate/*/download",
    "/crate/*/rebuild",
    # rustdoc JSON, also matches source files & directories starting with `json`
    "/crate/*/json*",
  ]
}

# Enforces what `disallow_search_engines` in the `docs-rs` module only asks for.
resource "fastly_ngwaf_workspace_rule" "block_crawlers" {
  count = var.block_crawlers ? 1 : 0

  workspace_id    = fastly_ngwaf_workspace.webapp.id
  type            = "request"
  description     = "Block crawlers"
  enabled         = true
  request_logging = "sampled"
  group_operator  = "all"

  multival_condition {
    field          = "signal"
    operator       = "exists"
    group_operator = "any"

    # Not `SUSPECTED-BOT`, it could match `curl` and our own tools.
    dynamic "condition" {
      for_each = [
        "VERIFIED-BOT.SEARCH-ENGINE-CRAWLER",
        "VERIFIED-BOT.AI-CRAWLER",
        "SUSPECTED-BOT.AI-CRAWLER",
        "SUSPECTED-BAD-BOT",
      ]
      content {
        field    = "signal_id"
        operator = "equals"
        value    = condition.value
      }
    }
  }

  # crawlers should always be able to read our rules
  condition {
    field    = "path"
    operator = "does_not_equal"
    value    = "/robots.txt"
  }

  action {
    type          = "block"
    response_code = 403
  }
}

# To test the browser challenge: matches URLs with a `challenge` query parameter,
# with any value.
resource "fastly_ngwaf_workspace_rule" "test_browser_challenge" {
  workspace_id    = fastly_ngwaf_workspace.webapp.id
  type            = "request"
  description     = "Browser challenge for requests with a `challenge` query parameter"
  enabled         = true
  request_logging = "sampled"
  group_operator  = "all"

  multival_condition {
    field          = "query_parameter"
    operator       = "exists"
    group_operator = "all"

    condition {
      field    = "name"
      operator = "equals"
      value    = "challenge"
    }
  }

  condition {
    field    = "path"
    operator = "not_in_list"
    # workspace lists are referenced with the prefix `site.`
    value = "site.${fastly_ngwaf_workspace_list.challenge_excluded_paths.name}"
  }

  action {
    type          = "block"
    response_code = local.challenge_status
  }
}
