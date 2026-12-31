# `docs-rs-fastly`

Fastly Compute service with Next-Gen WAF in front of a docs.rs origin.

Used by `accounts/docs-rs-staging/docs-rs-fastly` for
`docs-rs-staging.rust-lang.net`, with the staging ALB
(`ecs.docs-rs-staging.rust-lang.net`, HTTPS) as origin.

Production `docs.rs` is still managed by [`terraform/docs-rs`](../../../terraform/docs-rs),
which duplicates this Terraform configuration but builds the same `compute/`
package. Keep both in sync. Resource addresses match, so the production state
can later be moved here 1:1 (`terraform state mv` with `-state`/`-state-out`).

`domain` must be the apex of the Route 53 zone `zone_id`; Fastly's anycast IPs
are published there as `A`/`AAAA` records, for the apex and, with
`crate_subdomains`, for `*.<domain>` (crate subdomains, see `apex_domain` in the
`docs-rs` module).

## WASM service

The Compute package lives in [`compute/`](compute). `terraform plan` builds it
with `fastly compute build`, so planning requires the [Fastly CLI] and the Rust
toolchain from `compute/rust-toolchain.toml`. Run the tests with
`just lint run-unit-tests` in `compute/`.

Runtime settings come from the config store (`docs_rs_config` resource link):
`shield_pop`, `hsts_max_age`, `datadog_env`, `ngwaf_corp`, `ngwaf_workspace`,
`challenge_status`, `challenge_max_age`, `challenge_difficulty`.

## Browser challenge

We use this against crawlers that spread their requests over many IPs. When an
NgWaf rule blocks a request with status `490` (`local.challenge_status`), we
send a page with a small JavaScript puzzle instead of the block. The browser
solves it, stores the solution in a cookie and reloads.
[`challenge/mod.rs`](compute/src/challenge/mod.rs) explains the algorithm.

A solution works for one client IP, for `challenge_max_age` seconds, and
browsers store it per hostname. Assets and API clients that match the rule get a
plain `429` until the challenge is solved.

The challenge is only configured in this module, not in `terraform/docs-rs`.

### Adding a rule

Any request rule with `block` can trigger the challenge. Rate limit rules with
`block_signal` should work too, but we haven't tried one yet.

```terraform
resource "fastly_ngwaf_workspace_rule" "challenge_example_bot" {
  workspace_id   = fastly_ngwaf_workspace.webapp.id
  type           = "request"
  description    = "Browser challenge for user agents used by crawlers"
  enabled        = true
  group_operator = "all"

  condition {
    field    = "user_agent"
    operator = "contains"
    value    = "ExampleBot"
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
```

Always exclude the list `challenge_excluded_paths`. Pages on crate subdomains
load styles, scripts and menus from the main domain, but the cookie only works
on the host where you solved the challenge. Without the exclusion, those
requests stay blocked and the page looks broken.

The rule no longer limits clients that solved the challenge. To cap them too,
add a rate limit rule with a higher threshold and status `429`.

In the access log, `challenge` tells you what happened to a matching request:
`challenged` (got the page), `denied` (got a plain `429`) or `solved` (let
through).

### The secret

We sign the puzzles with the `challenge-key` secret. Without it, the challenge
is off: matching requests always get a plain `429`, and we log a warning for
each of them.

A secret shorter than 32 bytes turns it off too, and so does a missing or
invalid `challenge_max_age` or `challenge_difficulty` in the config store. Then
we log a warning for every client request, not only for matching ones.

To create or rotate the secret:

```sh
openssl rand -hex 32 | fastly secret-store-entry create \
  --store-id=<id> --name=challenge-key --recreate-allow --stdin
```

After a rotation, everybody has to solve the challenge again.

### Testing on staging

We have no automated test for the JavaScript in
[`challenge.html`](compute/templates/challenge.html), so please try it on
staging after you change it. A `challenge` query parameter triggers it on all
pages, see `test_browser_challenge` in [`fastly-ngwaf.tf`](fastly-ngwaf.tf).

1. Open <https://docs-rs-staging.rust-lang.net/about/builds?challenge=true> in a
   new private window, in Firefox and Chrome. You should briefly see "Checking
   your browser", then the real page on the same URL. The network tab shows a
   `429`, then a `200`.
2. Block cookies for the site and try again in another private window. You
   should get an error message, and the page shouldn't reload.

To see the challenge again, open a new private window or delete the
`__Host-docs-rs-challenge` cookie.

With `curl`, you should get a `429` both times, first with the challenge page,
then with `Too many requests, browser challenge required`:

```sh
curl -i -H 'Accept: text/html' 'https://docs-rs-staging.rust-lang.net/?challenge=true'
curl -i 'https://docs-rs-staging.rust-lang.net/?challenge=true'
```

### Why it works this way

- We built our own because Fastly's client challenges don't support Compute
  services. [Anubis](https://github.com/TecharoHQ/anubis) is comparable and also
  has a proof-of-work challenge, but it runs as a separate proxy.
- A status code is enough to trigger it, because any rule can set one. We can't
  use the signal of a rate limit rule: Fastly adds it to every request the rule
  counts, even below the limit.
- We don't store anything on the server. The cookie contains the expiry, the
  solution, and an HMAC over client IP and expiry. So each IP has to solve its
  own challenge, which is what hurts crawlers with many IPs.
- The puzzle is easy on purpose: 16 bits take a fraction of a second on a
  desktop. We mostly want to filter clients that don't run JavaScript. A native
  solver is so fast that a harder puzzle would mainly annoy people with slow
  phones. You can go up to 20 bits with `challenge_difficulty`, but then most
  people have to solve it again.
- We hash with WebCrypto, in batches. It's async, so the page stays responsive,
  and a desktop gets 350,000 to 500,000 hashes per second in Chromium and
  Firefox. Web workers or WebAssembly would mean more code and a looser CSP, to
  save a fraction of a second.
- The page gives up after three solutions within five minutes. Clients whose IP
  keeps changing would otherwise reload forever.
- Without JavaScript you stay blocked while a rule matches. We have no fallback
  for that.

Crawlers with a real browser can solve this. If the access log shows many of
them as `solved`, I'd first shorten `challenge_max_age`, block their networks or
add a `429` rate limit, before making the puzzle harder.

## Blocking crawlers

With `block_crawlers`, search engines, AI crawlers and suspected bad bots get a
`403` for everything except `/robots.txt`. It's meant for instances that
shouldn't be indexed, so don't enable it for the real docs.rs. The rule uses the
signals of Fastly Bot Management, which we don't enable in Terraform.

On staging, `disallow_search_engines` in `accounts/docs-rs-staging/web.hcl`
controls this rule and the `robots.txt` of the web server.

## Before the first apply

- `FASTLY_API_KEY` must be exported, as for the other Fastly modules.
- The SSM parameter named by `datadog_api_key_parameter` must exist.
- After the first apply, set the `origin-auth` secret in the new secret store
  (Fastly UI) to a random value. Edge and shield POPs use it to recognize each
  other. The origin does not verify it yet.
- Set the `challenge-key` secret, see [above](#the-secret).
- Add the new service ID to `terraform/team-members-fastly/users.tf` to grant
  docs.rs team members access.

[Fastly CLI]: https://www.fastly.com/documentation/reference/tools/cli/
