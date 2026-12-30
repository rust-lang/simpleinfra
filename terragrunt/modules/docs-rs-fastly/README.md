# `docs-rs-fastly`

Fastly Compute service with Next-Gen WAF in front of a docs.rs origin.

Used by `accounts/docs-rs-staging/docs-rs-fastly` for
`docs-rs-staging.rust-lang.net`, with the staging ALB
(`ecs.docs-rs-staging.rust-lang.net`, HTTPS) as origin.

Production `docs.rs` uses `accounts/docs-rs-prod/docs-rs-fastly`, with no `zone_id`:
the `docs.rs` zone is in the legacy account, so its TLS subscription and DNS
records stay in `terraform/docs-rs/fastly.tf`. Its origin is still the
legacy EC2 host.

The production resources were created by `terraform/docs-rs` and the NGWAF
rules in the Signal Sciences UI. The unit adopts them with `import` blocks, and
`terraform/docs-rs/fastly-removed.tf` drops them from the legacy state. Apply
the unit first, then `terraform/docs-rs`, then delete both one-off files.

With `zone_id` set, `domain` must be the apex of that Route 53 zone; Fastly's
anycast IPs are published there as `A`/`AAAA` records, for the apex and, with
`crate_subdomains`, for `*.<domain>` (crate subdomains, see `apex_domain` in the
`docs-rs` module).

## WASM service

The Compute package lives in [`compute/`](compute). `terraform plan` builds it
with `fastly compute build`, so planning requires the [Fastly CLI] and the Rust
toolchain from `compute/rust-toolchain.toml`. Run the tests with
`just lint run-unit-tests` in `compute/`.

Runtime settings come from the config store (`docs_rs_config` resource link):
`shield_pop`, `hsts_max_age`, `datadog_env`, `ngwaf_corp`, `ngwaf_workspace`.

## Before the first apply

- `FASTLY_API_KEY` must be exported, as for the other Fastly modules.
- The SSM parameter named by `datadog_api_key_parameter` must exist.
- After the first apply, set the `origin-auth` secret in the new secret store
  (Fastly UI) to a random value. Edge and shield POPs use it to recognize each
  other. The origin does not verify it yet.
- Add the new service ID to `terraform/team-members-fastly/users.tf` to grant
  docs.rs team members access.

[Fastly CLI]: https://www.fastly.com/documentation/reference/tools/cli/
