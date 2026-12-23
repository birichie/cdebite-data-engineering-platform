#!/usr/bin/env bash
set -euo pipefail
exec 9>/run/cdebite-deploy.lock
flock -n 9
image=$1
registry="${image%%/*}"
DOCKER_CONFIG=$(mktemp -d)
export DOCKER_CONFIG
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
aws ecr get-login-password --region eu-north-1 |
  docker login --username AWS --password-stdin "$registry"
docker pull "$image"
docker logout "$registry"

mkdir -p /opt/cdebite/releases
release=$(mktemp -d /opt/cdebite/releases/${image##*:}.XXXXXX)
chmod 755 "$release"
container=$(docker create "$image")
trap 'docker rm "$container" >/dev/null; rm -rf "$DOCKER_CONFIG"' EXIT
docker cp "$container:/opt/release/." "$release/"
bash "$release/scripts/deploy-ec2.sh" "$image"

# Keep this release and the previous successful deployment.
cd /opt/cdebite/releases
previous=$(readlink current || true)
ln -sfn "$release" current
for dir in /opt/cdebite/releases/sha-*.*; do
    [[ -d "$dir" && ! -L "$dir" ]] || continue
    [[ "$dir" == "$release" || "$dir" == "$previous" ]] && continue
    [[ "$dir" =~ /sha-[0-9a-f]{40}\.[a-zA-Z0-9]{6}$ ]] || continue
    rm -rf -- "$dir"
done
