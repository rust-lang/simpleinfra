# docs.rs EC2 builders

Builders run as Docker containers managed by systemd on dedicated Ubuntu 24.04
amd64 EC2 hosts. For each builder group, Terraform creates an Auto Scaling group
(ASG), a Launch Template, and gzip-compressed first-boot user data. Builders do not use ECS or Ansible.
Web, watcher, admin, and release workloads continue using ECS/Fargate.

## Configuration and scaling

`builder_groups` defines groups of identical hosts. `count` sets the minimum, maximum,
and desired capacity of the group's ASG; the other fields set the instance type, EBS
settings, and build limits. All hosts
use the first shared subnet and receive public IPs for outbound internet access.
The security group has no inbound rules, including SSH. No interactive host-access
method or automatic workload scaling policy is configured.

Hosts keep their AMI-provided hostnames and have instance identities rather than
stable numbered names or DNS records. The launcher sets `DOCSRS_BUILD_SERVER_NAME`,
shown on `/about/builds`, to the instance ID and the group, for example
`i-0123456789abcdef0-highmem`. Outputs expose
`builder_autoscaling_group_names`, `builder_launch_template_ids`,
`builder_launch_template_versions` (maps by group), and `builder_repository_url`.

The ASGs are named `docs-rs-builders-<group>`, for example `docs-rs-builders-highmem`.

`max_build_memory` is passed to the builder as `DOCSRS_BUILD_MAX_MEMORY`. A builder
should only pick up crates whose memory limit (the default, or the per-crate exception)
is not above it, so high-memory builds wait for the `highmem` group. This needs support in
the docs.rs builder; versions without it ignore the setting. Crates above the limit of
every running group stay in the queue.

The ASG replaces hosts that fail EC2 health checks. A launch lifecycle hook keeps
new hosts in `Pending:Wait` until bootstrap sees the builder container running
for two checks ten seconds apart. This confirms startup, not a successful crate
build. A failed bootstrap abandons the launch; the hook also times out after
30 minutes if bootstrap cannot report a result. Systemd retries container failures
once the host is running; EC2 health checks do not detect every application failure.

The account configurations currently request:

| Account | Group | Hosts | Instance type | Build CPU limit | Max build memory | Root EBS |
| --- | --- | --- | --- | --- | --- | --- |
| Staging | `small` | 2 | `c8i.xlarge` (4 vCPU, 8 GiB) | 3 | `4GiB` | 64 GiB gp3, 3,000 IOPS, 125 MiB/s |
| Staging | `highmem` | 1 | `c8i.2xlarge` (8 vCPU, 16 GiB) | 6 | `12GiB` | 64 GiB gp3, 3,000 IOPS, 125 MiB/s |
| Production | `small` | 0 | `c8i.2xlarge` (8 vCPU, 16 GiB) | 6 | `12GiB` | 64 GiB gp3, 8,000 IOPS, 1,000 MiB/s |
| Production | `highmem` | 0 | `c8i.4xlarge` (16 vCPU, 32 GiB) | 12 | `24GiB` | 64 GiB gp3, 8,000 IOPS, 1,000 MiB/s |

`build_default_memory_limit` (`4GiB` in staging, `6GiB` in production) is shared by all
groups, so a crate has the same limit everywhere. Per-crate memory exceptions can exceed it. Changing
`count` changes the capacity of a group; it is not driven by queue length.

## First boot and secrets

Terraform manages `/docs-rs/database-url`. The existing SecureString parameter
`/docs-rs/github-access-token` must exist in each account and contain a valid GitHub
token; it is shared with the registry watcher. The SecureString
`/docs-rs/registry-api-token`, shared with the Fargate tasks, must exist too; see
[the setup instructions](README.md#shared-registry-api-token). Sentry reporting also requires
the account-local SecureString `/docs-rs/sentry-dsn`. The host Datadog Agent
requires `/docs-rs/datadog-api-key`, shared with the Fargate tasks. Terraform reads
parameter metadata without requesting decryption.

Cloud-init installs Ubuntu packages and writes the configuration, scripts, and
systemd units. Docker configuration and executable files are written after package
installation. The bootstrap script installs the AWS CLI and host Datadog Agent
first, so later setup failures can be shipped to Datadog. It then installs
checksum-pinned gVisor, restarts Docker, and runs a sandbox smoke test with
networking disabled. The
smoke-test image is pulled over the host network. Finally it enables and starts
`builder.service` and waits for the controller container before completing the
launch hook.

There is no ECS agent, Ubuntu Pro activation, custom kernel mitigation setup,
or unattended-upgrade configuration. OS maintenance depends
on the selected AMI and host replacement. Daily AMI builds and automatic periodic
host recycling are not configured.

Terraform renders non-secret configuration, the selected image, and SSM parameter
names into `/etc/docs-rs/host.json`. `builder.service` runs
`/usr/local/sbin/docs-rs-builder`. On every service start the launcher:

1. Fetches the database URL, GitHub token, registry API token, and Sentry DSN from
   SSM with the instance role.
2. Writes non-secret settings and secret values to a root-only
   `/run/docs-rs/builder.env`, rejecting empty or multiline secret values.
3. Authenticates to ECR and pulls the configured image. ECR credentials are stored
   under the root-only `/run/docs-rs/docker` directory.
4. Runs one container named `docs-rs-builder`, using that environment file and
   the host Docker socket, workspace and read-only cgroup mounts, and host PID
   and cgroup namespaces.

The systemd runtime directory is removed after the service stops. Secrets are
not embedded in user data, command arguments, or Terraform state by this launcher.
Container environment values remain accessible to administrators with Docker
access. Application secret rotations take effect on controller restart or host
replacement. The Datadog API key is fetched separately during bootstrap.

The instance role grants SSM access to only the database, GitHub token, registry API token, Sentry,
and Datadog parameters, ECR pull, S3 access to the docs.rs bucket, and completion
of its ASG's launch hook. No cross-account role assumption is needed.

## Runtime and isolation

The trusted builder uses host networking so AWS SDKs can obtain the instance
profile credentials through IMDSv2 with a response hop limit of 1. It starts
sibling crate-build containers through the host Docker socket, using gVisor
(`runsc`) and networking disabled. Do not expose the Docker socket or enable host
networking for those untrusted build containers.

The controller also uses the host PID and cgroup namespaces and a read-only
`/sys/fs/cgroup` bind mount. Rustwide resolves sandbox host PIDs from Docker,
reads `/proc/<pid>/cgroup`, and reads host cgroup peak-memory and OOM counters.
This is needed for gVisor sandboxes, which do not expose those counters internally.
These settings apply only to the trusted controller, not the crate-build sandboxes.

`build_cpu_limit` and `build_default_memory_limit` apply to crate-build sandboxes; memory
accepts strings such as `6GiB`. The controller container uses Docker defaults,
with no explicit CPU or memory limits. Docker socket access gives the trusted
controller control of the host's containers; dedicate the hosts to builders.

Application stdout/stderr reaches the service journal through the attached
`docker run` process, and the Datadog Agent collects it from there. Docker uses
the host's bounded `local` logging driver. No builder logs are sent to CloudWatch.
Launcher setup output, including ECR login and image-pull failures, goes to both
the service journal and EC2 console, available through **Get system log**.
Bootstrap output also reaches the journal under `docs-rs-builder-bootstrap`,
the EC2 console, and the existing cloud-init output destination. Container
output uses the service journal and Datadog without being copied to the console.

gVisor writes info/warning runtime records as JSONL and Go panic reports as
separate text files under `/var/log/runsc`. Filenames contain the invocation
timestamp, sandbox/container ID, and runtime command (`boot`, `exec`, etc.).
The long-lived `boot` log spans multiple documentation commands in one sandbox.
Debug verbosity and syscall tracing are not enabled. These host files are
separate from Docker's `local` logs and are not mounted into crate sandboxes.

`docs-rs-gvisor-log-cleanup.timer` runs hourly and removes matching files
unmodified for more than 3 hours. The longest production builds take about 90
minutes, so live sandbox logs are kept; Datadog retains the history. The cleanup is not an
acknowledgement of ingestion, so an Agent outage longer than retention can lose
local logs. It does not prune Docker containers, images, or build artifacts.

## Datadog

Each EC2 host runs a native Agent 7 systemd service, installed using Datadog's
Linux installer. The installer uses the latest Agent 7 package. Bootstrap fetches
the API key from SSM into `/etc/datadog-agent/datadog.yaml`, readable only by root
and the Agent group. The key is not passed to the installer environment or command
arguments, or to the builder container. Rotate the key by replacing hosts or
rerunning bootstrap; restarting only the Agent does not fetch a new key.

The configuration uses `datadoghq.com`, `service:docs-rs-builder`, and the same
environment as the Fargate tasks (`staging` or `prod`). Global tags also
apply `service:docs-rs-builder` to host metrics. The Agent collects:

- Default host metrics, including CPU, memory, disk space, disk I/O, and file handles.
- Docker metrics for the long-lived `docs-rs-builder` controller; transient crate
  sandboxes are excluded from container metrics.
- Application and launcher logs from `builder.service` in journald.
- Bootstrap logs with journal identifier `docs-rs-builder-bootstrap`, tagged with
  `service:docs-rs-builder-bootstrap`. Initial collection includes existing journal
  entries; subsequent Agent restarts resume from the saved cursor.
- gVisor JSONL and multiline panic files, tagged with `service:docs-rs-builder`,
  `source:gvisor`, `runtime:runsc`, and `log_kind:runtime` or `log_kind:panic`.
  File collection automatically supplies `filename` and `dirname` tags.
- Application OTLP metrics on `127.0.0.1:4317`. The controller uses host networking
  and exports to `http://localhost:4317`; no inbound security-group rule is added.

The Agent user belongs to `docker` and `systemd-journal`. Docker access enables
container discovery; log collection uses journald and explicit gVisor file sources,
not automatic Docker log collection. The root-owned gVisor log directory is
traversable by the Agent, and runtime-created files are readable at mode `0644`.
The Agent can tail up to 2,000 files and prioritizes modification time when
wildcard matches exceed that limit. This keeps newly written panic files eligible
even when their filename timestamp is old; the limit does not guarantee every
file will be collected. Check the Logs Agent's file counts for starvation.
Agent installation failures are visible in the EC2 console and
bootstrap journal even if Datadog cannot start. The ASG launch is abandoned if Agent installation or
startup fails; successful local startup does not prove Datadog intake connectivity.
No nginx, local PostgreSQL integration, or separate OTLP Collector is installed.

In Datadog Logs Explorer, use `service:docs-rs-builder env:staging` for controller
and launcher logs, or `service:docs-rs-builder-bootstrap env:staging` for bootstrap
logs. Use `env:prod` for the production builders. Hosts are identified by
their EC2 instance IDs; group metrics by `host` to compare builders.

For sandbox diagnostics, search `service:docs-rs-builder source:gvisor env:staging` (or
`env:prod`). Add `log_kind:panic` for panic reports or
`filename:*CONTAINER_ID*` to correlate a panic with runtime logs. Panic records
do not directly identify the crate; mount paths in matching Gofer logs can
provide its name and version.

Host memory uses `system.mem.*` metrics; controller-container memory uses
`container.memory.*`. Host memory includes the controller, crate-build sandboxes,
the Agent, and the OS. Controller-container memory excludes its sibling sandboxes.
Individual sandbox container metrics and per-process checks are not configured.

## Deployment and replacement

Publish the docs.rs `build-server` image to the `docs-rs-build-server` ECR
repository. Prefer a commit SHA tag or digest in `builder_image_version`; the
initial default is `latest`. The repository must exist before publishing. On an
initial apply, hosts may wait or fail and retry until the first image is available.
Terraform does not wait for the initial fleet's bootstrap
(`wait_for_capacity_timeout = "0"`), so verify its state explicitly.

Terraform owns the Launch Template configuration and its selected image version.
To deploy a pinned image, update `builder_image_version` in the environment's
Terragrunt inputs and apply the docs.rs unit. Terraform creates a new numeric
Launch Template version, points the ASG to it, and starts an instance refresh.
Changes to embedded startup or launcher scripts, systemd units, Docker settings,
environment configuration, instance type, or EBS settings also create a new
template version and trigger a refresh on apply. The AMI lookup selects the newest
matching Canonical Ubuntu image during Terraform runs; a newly selected AMI also
triggers replacement. User data is marked sensitive to hide its contents in plans.
The refresh continues asynchronously after apply. Keep the version in
infrastructure configuration so later applies do not revert an out-of-band
image change.

Refresh preferences are `MinHealthyPercentage=0` and `MaxHealthyPercentage=100`:
old capacity is terminated before replacement capacity is launched, and the
whole fleet may temporarily stop. Builds interrupted by termination are retried
by the next builder, according to the application's queue recovery behavior.

To recycle hosts on the current template, for example after publishing `latest`,
CI or an operator can run this for each group (staging example):

```sh
aws autoscaling start-instance-refresh \
  --profile docs-rs-staging --region us-east-1 \
  --auto-scaling-group-name docs-rs-builders-small \
  --preferences '{"MinHealthyPercentage":0,"MaxHealthyPercentage":100,"InstanceWarmup":120,"SkipMatching":false}'

aws autoscaling describe-instance-refreshes \
  --profile docs-rs-staging --region us-east-1 \
  --auto-scaling-group-name docs-rs-builders-small
```

The GitHub deployment role can start and inspect refreshes and publish builder
images. The docs.rs staging workflow publishes SHA and `latest` image tags, then
starts a refresh of the configured ASGs after release commands and the watcher
rollout succeed. It does not wait for the refresh to finish. `SkipMatching=false` ensures hosts are replaced
even when the template still references the same `latest` tag. A successful CI step
confirms only that AWS accepted the refresh.

The deployment role cannot edit Launch Templates. Selecting a different pinned
image requires the infrastructure apply above. No builder ECS deploy step is needed.

Replacing hosts discards their local data. The initial setup uses one root EBS
filesystem, defaulting to 64 GiB, for Ubuntu, Docker, and builds. There is no
loopback filesystem, separate data volume, or local NVMe storage. Monitor free
space and increase the group's `volume_size` when needed.

Host directories are bind-mounted at identical paths inside the controller:

- `/opt/docs-rs/prefix`: builder state.
- `/opt/docs-rs/workspace`: Rustwide toolchains, caches, sources, and builds.

These survive container restart and ordinary reboot, but not instance termination.
There is no scheduled Docker pruning; replacing instances discards accumulated
containers, images, and caches. Automatic periodic recycling is not configured.

## Shutdown behavior

Every termination (scale-in, instance refresh, manual terminate) and every
`systemctl stop builder.service` stops the build server the same way:

1. EC2 shuts down the OS, and systemd stops `builder.service`.
2. `ExecStop` runs `docker stop --time 120`: the build server gets SIGTERM and
   has 120 seconds to shut down gracefully before Docker sends SIGKILL.
   `TimeoutStopSec=150` leaves room for that.
3. systemd stops units in reverse start order. `builder.service` is ordered
   after Docker, the network, and the Datadog Agent, so these keep running
   while the build server drains. Shutdown logs and metrics still reach Datadog.

EC2 waits for the OS to shut down for "a few minutes" before forcing a hard
shutdown. AWS documents no exact limit and it is not configurable, so keep the
stop timeout well below that. Draining for longer would need an ASG termination
lifecycle hook to hold the instance in `Terminating:Wait`.

Typical build durations, from `docsrs.builder.build_time{env:prod}` in Datadog
over the 30 days before 2026-12-01:

| p50 | p90 | p95 | p99  | max    |
|-----|-----|-----|------|--------|
| 10s | 40s | 60s | 150s | ~90min |

The 120s window lies between p95 and p99, so most builds running at SIGTERM
can finish in time. Builds still running after 120s are killed and retried by
the next builder.

## Troubleshooting and staging verification

For bootstrap and launcher setup output, use **EC2 → Instances → Actions → Monitor
and troubleshoot → Get system log**, or retrieve it without host access:

```sh
aws ec2 get-console-output \
  --profile docs-rs-staging --region us-east-1 \
  --instance-id i-REPLACE_ME --latest --query Output --output text
```

If Datadog has no builder logs, check console output for package, SSM, ECR login,
image-pull, and Agent installation errors first. Confirm `docs-rs-build-server:latest`
(or the configured pinned version) has been published. An instance in
`Pending:Wait` has not completed the bootstrap readiness check. Launcher setup
output goes to both the console and journal; after Docker starts, application
output goes to the journal and Datadog. Application secrets are
fetched again on every controller restart; a changed token also requires
restarting the watcher to reload its copy.

Inspect the ASG and refresh status, confirm launch hooks complete, and run a crate
build with artifacts uploaded to S3. Terminate a host during a build and verify
its replacement retries the unfinished job. Confirm sandbox networking is disabled,
instance-role credentials and SSM reads work, and application logs reach
Datadog. Confirm host/container metrics and application OTLP
metrics appear in Datadog.

With an administrative session available, these host-local commands are useful:

```sh
sudo cloud-init status --long
sudo tail -n 100 /var/log/cloud-init-output.log
sudo systemctl status docker.service builder.service
sudo journalctl -u builder.service -n 100
sudo journalctl -t docs-rs-builder-bootstrap -n 100
sudo datadog-agent status
sudo datadog-agent configcheck
sudo ls -lt /var/log/runsc
sudo systemctl list-timers docs-rs-gvisor-log-cleanup.timer
sudo journalctl -u docs-rs-gvisor-log-cleanup.service -n 20
sudo docker ps
df -h /
```

This initial version provides no SSH or alternative interactive access; the
host-local commands above require a separately arranged administrative session.
Verify a complete build, instance refresh, and queue recovery in staging before
production rollout.
