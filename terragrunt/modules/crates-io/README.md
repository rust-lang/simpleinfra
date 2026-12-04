# `crates-io`

This is the [Terraform] module that defines the infrastructure for [crates.io].

[crates.io] consists of a few different components:

  - A web application hosted on [Heroku](https://heroku.com/) (`crates.io`)
  - Static crates stored in S3 (`static.crates.io`)
  - HTTP index stored in S3 (`index.crates.io`)

These are documented in more detail in the following sections.

## Web Application

```mermaid
flowchart LR
    DNS --> Fastly
    Fastly --> Heroku
```

The user-facing web application for [crates.io] is hosted on Heroku and is not
managed with [Terraform]. The module configures Fastly as the normal CDN path,
including its Next-Gen WAF, and retains CloudFront as an alternative path.

In production, the CloudFront distribution is disabled, and the direct `cloudfront-app.crates.io` hostname is not
published. Set `webapp_cloudfront_enabled` to enable the distribution and
publish its direct hostname, then set `webapp_cloudfront_weight` to a positive
value to route traffic to it.
In staging, CloudFront remains enabled and is available at
`cloudfront-app.staging.crates.io` for direct testing, even if its DNS traffic
weight is zero.

### Fastly API rate limits

docs.rs uses a shared token to identify its registry requests so they can have
a higher rate limit, shared across its instances.

Before applying this module, create a `SecureString` SSM parameter at
`/${env}/crates-io/webapp/docsrs-auth-token` in the
`accounts/legacy/crates-io-{prod,staging}` accounts. Set
its value to the same token stored at `/docs-rs/registry-api-token` in the
docs.rs accounts that use this crates.io environment. These copies are managed
separately until cross-account secret sharing is configured.

### CDN origin authentication

CloudFront and Fastly send `X-Crates-Origin-Auth` on requests to the Heroku
origin over HTTPS, overwriting any client-supplied value. Both read the token
from the SSM `SecureString` `/${env}/crates-io/webapp/origin-auth-token`.

The tokens (one for staging and one for production) were generated with:

```shell
openssl rand -hex 32
```

Heroku has the same token stored in the Config Vars as `CRATES_ORIGIN_AUTH_TOKEN`.

### Post-quantum key exchange to origins

`fastly_backend_pq_kex` sets `ssl_enable_pq_kex` on the backends of the Fastly
VCL services (`crates.io` webapp and `index.crates.io`). It controls whether
Fastly offers post-quantum key exchange on TLS 1.3 connections **to the
origins** (Heroku and S3); it does not affect client-facing TLS. Valid values
are `true`, `false` and `default` (follow the Fastly platform default).

The `static.crates.io` Compute service is not covered, because the Fastly
provider only supports this setting on VCL backends.

## `index.crates.io`

```mermaid
flowchart LR
    DNS --> CloudFront
    CloudFront --> S3
```

From an infrastructure perspective, `index.crates.io` is a simple S3 bucket with
CloudFront in front of it.

## `static.crates.io`

```mermaid
flowchart LR
    DNS --> CloudFront
    DNS --> Fastly

    CloudFront --> S3Primary["S3 (primary)"]
    CloudFront --> S3Fallback["S3 (fallback)"]

    Fastly --> S3Primary["S3 (primary)"]
    Fastly --> S3Fallback["S3 (fallback)"]
```

`static.crates.io` serves the static crates to users. The crates are stored in
two different S3 buckets that are geographically distributed for disaster
resilience. Traffic is routed through one of two CDNs, either CloudFront or
Fastly, using [load-balancing at the DNS level][weighted-routing].

### Fastly

We use Fastly's [Compute@Edge] workers to serve the static crates, which mirror
the functionality of the CloudFront distribution. The logic of these workers is
implemented in the [`compute-static`](./compute-static) crate within the
Terraform module.

When applying changes to the infrastructure, an external data source in
Terraform builds the compute function. This ensures that the latest version gets
deployed.

[crates.io]: https://crates.io/
[compute@edge]: https://www.fastly.com/products/edge-compute
[terraform]: https://terraform.io/
[weighted-routing]: https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/routing-policy-weighted.html
