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
`shield_pop`, `hsts_max_age`, `datadog_env`, `ngwaf_corp`, `ngwaf_workspace`.

## Before the first apply

- `FASTLY_API_KEY` must be exported, as for the other Fastly modules.
- The SSM parameter named by `datadog_api_key_parameter` must exist.
- After the first apply, set the `origin-auth` secret in the new secret store
  (Fastly UI). Edge and shield POPs use it to recognize each other, and the
  origin only serves requests carrying it. With `require_origin_auth` in the
  `docs-rs` module, take the value from the `/docs-rs/origin-auth` SSM parameter.
- Add the new service ID to `terraform/team-members-fastly/users.tf` to grant
  docs.rs team members access.

[Fastly CLI]: https://www.fastly.com/documentation/reference/tools/cli/
