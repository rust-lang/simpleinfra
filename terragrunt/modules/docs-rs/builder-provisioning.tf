locals {
  builder_user_data = { for group in keys(var.builder_groups) : group => "#cloud-config\n${yamlencode({
    package_update = true
    packages       = ["ca-certificates", "curl", "jq", "unzip", "docker.io"]
    write_files = concat([
      {
        path        = "/etc/docs-rs/host.json"
        permissions = "0644"
        content = jsonencode({
          region                    = data.aws_region.builder.region
          group                     = group
          asg_name                  = local.builder_asg_names[group]
          launch_hook               = local.builder_launch_hook
          image                     = local.builder_image
          prefix                    = local.builder_prefix_path
          workspace                 = local.builder_workspace_path
          datadog_api_key_parameter = data.aws_ssm_parameter.datadog.name
          environment               = local.builder_environment[group]
          secrets = {
            DOCSRS_DATABASE_URL       = aws_ssm_parameter.connection_url.name,
            DOCSRS_GITHUB_ACCESSTOKEN = local.github_token_parameter
            DOCSRS_REGISTRY_API_TOKEN = data.aws_ssm_parameter.registry_api_token.name
            SENTRY_DSN                = local.sentry_dsn_parameter
          }
          runsc_version = "20261012.0"
          runsc_sha256  = "7a440a035128a52f489b0bb76f60ac4df9cabe7cdf31dd5fd79a3e80f8a707ca"
        })
      }
      ], local.builder_datadog_files, [for destination, source in {
        "/etc/docker/daemon.json"                                = "builder-docker.json"
        "/usr/local/sbin/docs-rs-builder"                        = "builder-launcher.sh"
        "/usr/local/sbin/docs-rs-builder-bootstrap"              = "builder-startup.sh"
        "/etc/systemd/system/builder.service"                    = "builder.service"
        "/usr/local/sbin/docs-rs-gvisor-log-cleanup"             = "gvisor-log-cleanup.sh"
        "/etc/systemd/system/docs-rs-gvisor-log-cleanup.service" = "gvisor-log-cleanup.service"
        "/etc/systemd/system/docs-rs-gvisor-log-cleanup.timer"   = "gvisor-log-cleanup.timer"
        } : {
        path        = destination
        permissions = startswith(destination, "/usr/local/sbin/") ? "0755" : "0644"
        # Docker must be installed before its custom runtime configuration is written.
        defer   = true
        content = file("${path.module}/templates/${source}")
    }])
    runcmd = [["/usr/local/sbin/docs-rs-builder-bootstrap"]]
  })}" }
}
