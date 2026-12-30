locals {
  docs_rs = {
    "guillaumegomez" = local.users.guillaumegomez
    "syphar"         = local.users.syphar
  }
}

resource "datadog_role" "docs_rs" {
  name = "docs.rs"

  dynamic "permission" {
    for_each = toset([
      data.datadog_permissions.all.permissions.apm_pipelines_write,
      data.datadog_permissions.all.permissions.apm_retention_filter_write,
      data.datadog_permissions.all.permissions.apm_generate_metrics,
      data.datadog_permissions.all.permissions.error_tracking_read,
      data.datadog_permissions.all.permissions.error_tracking_write,
      data.datadog_permissions.all.permissions.logs_read_index_data,
      data.datadog_permissions.all.permissions.logs_read_data,
      data.datadog_permissions.all.permissions.logs_live_tail,
      data.datadog_permissions.all.permissions.logs_write_pipelines,
      data.datadog_permissions.all.permissions.logs_write_processors,
      data.datadog_permissions.all.permissions.logs_generate_metrics,
      data.datadog_permissions.all.permissions.logs_read_archives,
      data.datadog_permissions.all.permissions.dashboards_write,
      data.datadog_permissions.all.permissions.dashboards_public_share,
      data.datadog_permissions.all.permissions.dashboards_embed_share,
      data.datadog_permissions.all.permissions.metric_tags_write,
      data.datadog_permissions.all.permissions.monitors_write,
      data.datadog_permissions.all.permissions.monitors_downtime,
      data.datadog_permissions.all.permissions.notebooks_write,
      data.datadog_permissions.all.permissions.dbm_read,
      data.datadog_permissions.all.permissions.network_path_config_read,
      data.datadog_permissions.all.permissions.sheets_read,
      data.datadog_permissions.all.permissions.sheets_write,
      data.datadog_permissions.all.permissions.embeddable_graphs_share,
      data.datadog_permissions.all.permissions.late_metrics_config_write,
    ])

    content {
      id = permission.value
    }
  }
}

resource "datadog_team" "docs_rs" {
  name        = "docs.rs"
  description = "The team working on docs.rs"
  handle      = "docs-rs"
}

resource "datadog_team_membership" "docs_rs" {
  for_each = local.docs_rs

  team_id = datadog_team.docs_rs.id
  user_id = datadog_user.users[each.key].id
}
