#!/bin/bash

set -euo pipefail


# Mitigation for copy fail (CVE-2026-31431)
# https://nvd.nist.gov/vuln/detail/cve-2026-31431
# Disable the algif_aead kernel module
echo "install algif_aead /bin/false" | sudo tee /etc/modprobe.d/disable-algif.conf
sudo rmmod algif_aead 2>/dev/null || true

# Mitigation for dirty-frag (CVE-2026-43284 and CVE-2026-43500)
# https://github.com/V4bel/dirtyfrag/blob/master/README.md#mitigation
# https://ubuntu.com/blog/dirty-frag-linux-vulnerability-fixes-available
sudo tee /etc/modprobe.d/dirtyfrag.conf > /dev/null <<'EOF'
install esp4 /bin/false
install esp6 /bin/false
install rxrpc /bin/false
EOF
sudo rmmod esp4 esp6 rxrpc 2>/dev/null || true

# Mitigation for dirty-wrap (CVE-2026-145930)
# https://agus.red/DirtyWrap
# https://ubuntu.com/security/CVE-2026-145930
#
# Unlike the mitigations above, abort if the module is loaded and can't be
# removed: agents run untrusted code, so don't start one on a vulnerable host.
echo "install tls /bin/false" | sudo tee /etc/modprobe.d/dirtywrap.conf
if [ -d /sys/module/tls ]; then
    sudo modprobe -r bonding tls
fi

sudo sysctl -w vm.drop_caches=3 || true

mkdir -p /opt
cd /opt
sudo apt update
sudo apt install -y vim jq docker.io unzip

# Install aws cli per instructions (https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

sudo systemctl unmask docker.service
sudo systemctl start docker.service

aws sts assume-role-with-web-identity \
    --role-arn ${role} \
    --role-session-name $(hostname) \
    --duration-seconds 900 \
    --web-identity-token $(curl \
        -H "Metadata-Flavor: Google" \
        'http://metadata/computeMetadata/v1/instance/service-accounts/default/identity?audience=aws') \
> credentials

export AWS_ACCESS_KEY_ID="$(jq -r .Credentials.AccessKeyId credentials)"
export AWS_SECRET_ACCESS_KEY="$(jq -r .Credentials.SecretAccessKey credentials)"
export AWS_SESSION_TOKEN="$(jq -r .Credentials.SessionToken credentials)"

rm credentials # Remove the raw file on disk, no need for that to exist

AGENT_TOKEN=$(aws --region us-west-1 \
    --output text --query Parameter.Value \
    ssm get-parameter \
    --name /prod/ansible/crater-gcp-2/crater-token \
    --with-decryption)

aws ecr get-login-password --region us-west-1 | docker login --username AWS --password-stdin ${docker_url}

docker pull ${docker_url}

mkdir -p /var/lib/crater-agent-workspace

# Mount the local SSD as the Crater workspace
sudo mkfs.ext4 -F /dev/disk/by-id/google-local-nvme-ssd-0
sudo mount /dev/disk/by-id/google-local-nvme-ssd-0 /var/lib/crater-agent-workspace
sudo chmod a+rwx /var/lib/crater-agent-workspace

curl http://metadata.google.internal/computeMetadata/v1/instance/attributes/update-script \
    -o /opt/update.sh \
    -H "Metadata-Flavor: Google"

chmod +x /opt/update.sh

# Run update task every 5 minutes
sudo systemd-run --unit crater-agent-update --on-calendar='*:0/5' /opt/update.sh

systemd-run \
    --unit crater-agent \
    docker run --init --rm --name crater-agent \
        -v /var/lib/crater-agent-workspace:/workspace \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -e RUST_LOG=crater=trace,rustwide=info \
        -p 4343:4343 \
        ${docker_url} \
        agent https://crater.rust-lang.org \
        $AGENT_TOKEN \
        --threads 8
