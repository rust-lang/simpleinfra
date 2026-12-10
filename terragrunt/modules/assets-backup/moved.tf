# These resources used to be declared by a `module "backup"` call in
# `terraform/assets-backup-{prod,staging}`. Now that this module is the root
# module of a Terragrunt unit, their addresses lost the `module.backup.` prefix.
# The blocks can be removed once both environments have been applied.

moved {
  from = module.backup.google_project_service.secretmanager
  to   = google_project_service.secretmanager
}

moved {
  from = module.backup.google_storage_bucket.backup_buckets
  to   = google_storage_bucket.backup_buckets
}

moved {
  from = module.backup.google_storage_transfer_job.backup_transfer
  to   = google_storage_transfer_job.backup_transfer
}

moved {
  from = module.backup.google_storage_bucket_iam_member.backup_buckets_transfer_agent_object_admin
  to   = google_storage_bucket_iam_member.backup_buckets_transfer_agent_object_admin
}

moved {
  from = module.backup.google_storage_bucket_iam_member.backup_buckets_transfer_agent_bucket_reader
  to   = google_storage_bucket_iam_member.backup_buckets_transfer_agent_bucket_reader
}

moved {
  from = module.backup.google_project_iam_member.transfer_service_agent
  to   = google_project_iam_member.transfer_service_agent
}

moved {
  from = module.backup.google_project_iam_member.storage_admin
  to   = google_project_iam_member.storage_admin
}
