locals {
  docs_rs_username = "docsrs"
  docs_rs_db_name  = "docsrs"
}

resource "random_password" "db" {
  length  = 64
  special = false
}

resource "aws_db_subnet_group" "db" {
  name       = "docs-rs-db"
  subnet_ids = var.private_subnet_ids
}

resource "aws_security_group" "db" {
  vpc_id      = var.cluster_config.vpc_id
  name        = "docs-rs-db"
  description = "Access to the docs.rs database"

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    description     = "Connections from web, watcher, bastion, and builder"
    security_groups = [aws_security_group.web.id, aws_security_group.watcher.id, var.bastion_security_group_id, aws_security_group.builder.id]
  }
}

resource "aws_db_parameter_group" "db" {
  name   = "docs-rs-postgres18"
  family = "postgres18"

  # Needed for blue/green major version upgrades. Static, so changes need a reboot.
  parameter {
    name         = "rds.logical_replication"
    value        = "1"
    apply_method = "pending-reboot"
  }

  dynamic "parameter" {
    for_each = var.db_parameters
    content {
      name  = parameter.key
      value = parameter.value
    }
  }
}

resource "aws_db_instance" "db" {
  identifier = "docs-rs"

  engine         = "postgres"
  engine_version = "18"

  instance_class       = var.db_instance_class
  parameter_group_name = aws_db_parameter_group.db.name
  # General Purpose SSD storage. RDS default.
  storage_type         = "gp3"
  db_subnet_group_name = aws_db_subnet_group.db.name
  # The allocated storage in GiB.
  allocated_storage = var.db_storage.allocated
  # Storage autoscaling.
  max_allocated_storage = var.db_storage.max_allocated

  # Allow connections from aws resources in the same VPC, such as ECS, EC2 and bastion.
  publicly_accessible    = false
  vpc_security_group_ids = [aws_security_group.db.id]

  db_name  = local.docs_rs_db_name
  username = local.docs_rs_username
  password = random_password.db.result

  # Retain backups for 30 days
  backup_retention_period = 30
  # Daily time range (in UTC) during which automated backups are created
  backup_window = "05:00-06:00"

  # Prevent deleting the DB
  deletion_protection = true
  # Don't delete automated backups when deleting the DB,
  # to allow restoring to a point in time after deletion if needed.
  delete_automated_backups = false

  # Disable automatic updates like `18.2 -> 19.0`.
  allow_major_version_upgrade = false
  # Enable automatic updates like `18.2 -> 18.3`.
  auto_minor_version_upgrade = true

  # Set the maintainance window to a time where we expect low traffic and the
  # Infrastructure team and Docs-rs team are available to intervene if something goes wrong.
  # The DB is unavailable during this time only if the system changes that require downtime
  # (such as a change in DB instance class) are being applied.
  # The DB is unavailable only for the minimum amount of time required to make the necessary changes.
  maintenance_window = "Mon:09:00-Mon:10:00" # UTC

  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]
  performance_insights_enabled    = true

  lifecycle {
    ignore_changes = [
      engine_version,
    ]
  }
}
