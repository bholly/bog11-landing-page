#!/usr/bin/env bash
# Install once as root. The periodic service only has access to static files.
set -Eeuo pipefail
umask 022
repo=https://github.com/bholly/bog11-landing-page.git
unit=bog11-publish
bin=/usr/local/sbin/$unit
units=/etc/systemd/system
state=/var/lib/$unit
service=bog11-landing-page
override=docker-compose.override.yml
abort() { echo "$*" >&2; exit 1; }

check_live() {
  local revision=$1 base=https://bog11.cloud attempt
  local -a get=(curl -fsS --connect-timeout 3 --max-time 8)
  for attempt in 1 2 3 4; do
    if [[ $("${get[@]}" "$base/revision.txt?v=$revision") == "$revision" ]] &&
       "${get[@]}" "$base/santa/?v=$revision" | cmp -s - "$state/www/html/santa/index.html" &&
       "${get[@]}" "$base/?v=$revision" | grep -F '<app-root' >/dev/null; then
      echo "Live: $revision"
      return 0
    fi
    sleep 2
  done
  return 1
}

receive() {
  (( EUID != 0 )) || abort 'Sync must run as an unprivileged user.'
  cd "$state"
  exec 9>lock
  flock -n 9 || exit 0
  export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 HOME="$state"
  local refs main dist previous next old
  refs=$(git ls-remote --heads "$repo" main site-dist)
  main=$(awk '$2=="refs/heads/main"{print $1}' <<<"$refs")
  dist=$(awk '$2=="refs/heads/site-dist"{print $1}' <<<"$refs")
  [[ $main =~ ^[0-9a-f]{40}$ && $dist =~ ^[0-9a-f]{40}$ ]] ||
    abort 'Waiting for first successful main build (site-dist).'
  mkdir -p www
  previous=$(readlink www/html || true)
  next=release-$dist
  if [[ $previous == "$next" && -s www/html/index.html && -s www/html/santa/index.html ]]; then return 0; fi
  if [[ -n $previous && -f rejected && $(cat rejected) == "$dist" ]]; then
    echo "Blocked failed deployment $dist. Publish a new build to retry."
    return 0
  fi
  local tmp
  tmp=$(mktemp -d "$state/stage.XXXXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  git init --bare -q "$tmp/git"
  local -a src=(git --git-dir="$tmp/git")
  "${src[@]}" fetch -q --depth=1 --no-tags "$repo" refs/heads/site-dist
  [[ $("${src[@]}" rev-parse FETCH_HEAD) == "$dist" ]] || abort 'Build changed while fetching.'
  [[ $("${src[@]}" show "$dist:revision.txt") == "$main" ]] || abort 'Waiting for build of current main.'
  "${src[@]}" ls-tree -r "$dist" > "$tmp/tree"
  if grep -v '^100644 blob ' "$tmp/tree"; then abort 'Unexpected file type.'; fi
  mkdir "$tmp/files"
  "${src[@]}" archive "$dist" | tar -xf - --no-same-owner --no-same-permissions -C "$tmp/files"
  grep -Fq '<app-root' "$tmp/files/index.html" || abort 'Missing Angular root.'
  grep -Fq '<title>Santas Sternennacht' "$tmp/files/santa/index.html" || abort 'Invalid Santa page.'
  if [[ -d www/$next ]]; then
    diff -qr "$tmp/files" "www/$next" >/dev/null || abort "Existing local release is inconsistent."
  else
    mv "$tmp/files" "www/$next"
  fi
  ln -s "$next" "$tmp/current"
  mv -Tf "$tmp/current" www/html
  if [[ $1 == sync ]] && ! check_live "$main"; then
    if [[ $previous =~ ^release-[0-9a-f]{40}$ && -d www/$previous ]]; then
      ln -s "$previous" "$tmp/rollback"
      mv -Tf "$tmp/rollback" www/html
      echo "$dist" > rejected
      echo "Restored $previous" >&2
    fi
    abort 'Live check failed.'
  fi
  rm -f rejected
  for old in www/release-*; do
    [[ $old =~ ^www/release-[0-9a-f]{40}$ && $old != www/"$previous" && $old != www/"$next" ]] || continue
    rm -rf -- "$old"
  done
  rm -rf -- "$tmp"
  trap - EXIT
}

project_dir() {
  local project=$1 path=$2 files=$3
  [[ $project == "$service" ]] || abort "Unexpected project: $project"
  # Hostinger's Docker Manager runs Compose from a disposable directory.
  # Only trust its persistent config at this project's exact deployment path.
  if [[ $path == /tmp/hstgr-*-dckr-mgr ]]; then
    [[ ${files%%,*} == "/docker/$service/docker-compose.yml" ]] || abort "Unexpected Hostinger config: $files"
    path=${files%%,*}
    path=${path%/*}
  fi
  [[ $path == /* && $path != /tmp/* ]] || abort "Invalid project directory: $path"
  [[ $files == "$path/docker-compose.yml" || $files == "$path/docker-compose.yml,$path/$override" ]] ||
    abort "Additional or unexpected Compose files: $files"
  printf '%s\n' "$path"
}

# Locate the actual running project. Never guess its filesystem location.
locate() {
  (( EUID == 0 )) || abort 'Use sudo for setup and removal.'
  local -a containers
  mapfile -t containers < <(docker ps -q --filter "label=com.docker.compose.service=$service")
  (( ${#containers[@]} == 1 )) || abort 'Expected exactly one running landing page container.'
  local id=${containers[0]} path files project
  path=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$id")
  files=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$id")
  project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$id")
  path=$(project_dir "$project" "$path" "$files")
  [[ -d $path ]] || abort "Missing project directory: $path"
  cd "$path"
  echo "Project: $project in $path"
  [[ -f docker-compose.yml && ! -L docker-compose.yml ]] || abort 'Missing or linked Compose file.'
  local digest
  digest=$(sha256sum docker-compose.yml | cut -d' ' -f1)
  # Accept the reviewed file with or without a single final line feed.
  case $digest in
    1319fe0af63ff56fbea342c1e53394be88391f7d1406f7b41c7916204e9b779e|44db24d6479094a9df8307df7b16487d323bcba684a72ab761e10794e4d7e180) ;;
    *) abort "Compose file differs from the reviewed version. SHA256: $digest" ;;
  esac
  [[ $(docker inspect -f '{{.Image}}' "$id") == "$(docker image inspect -f '{{.Id}}' "$service-$service")" ]] ||
    abort 'The local image tag differs from the running container.'
  compose=(docker compose -p "$service" -f docker-compose.yml)
}

overlay() {
  cat <<'YAML'
# Managed by bog11-publish
services:
  bog11-landing-page:
    volumes:
      - /var/lib/bog11-publish/www:/usr/share/nginx:ro
YAML
}

restore() {
  systemctl disable --now "$unit.timer" || true
  systemctl stop "$unit.service" || true
  if [[ -f $override ]] && overlay | cmp -s - "$override"; then
    rm -- "$override"
    "${compose[@]}" up -d --no-build --pull never --no-deps "$service"
  else
    abort 'No managed override found. Check the project manually.'
  fi
}

setup() {
  local source_file
  source_file=$(realpath "$0")
  locate
  for tool in curl git tar flock runuser systemctl diff; do
    command -v "$tool" >/dev/null || abort "Missing command: $tool"
  done
  for f in "$override" docker-compose.override.yaml compose.override.yml compose.override.yaml; do
    [[ ! -e $f && ! -L $f ]] || abort "Existing override: $f"
  done
  docker compose version
  if [[ -e $bin ]]; then
    cmp -s "$source_file" "$bin" || abort "Existing installer at $bin differs."
  else
    if id "$unit" >/dev/null 2>&1 || [[ -e $state || -e $units/$unit.service || -e $units/$unit.timer ]]; then
      abort 'Existing user, state or systemd unit. Inspect before installation.'
    fi
    useradd --system --user-group --home-dir "$state" --no-create-home --shell /usr/sbin/nologin "$unit"
    install -d -o "$unit" -g "$unit" -m 0755 "$state"
    install -m 0755 "$source_file" "$bin"
  fi
  (cd / && runuser -u "$unit" -- "$bin" prepare)
  cat > "$units/$unit.service" <<'UNIT'
[Unit]
Description=Fetch tested bog11 website
After=network-online.target docker.service

[Service]
Type=oneshot
User=bog11-publish
Group=bog11-publish
ExecStart=/usr/local/sbin/bog11-publish sync
TimeoutStartSec=4min
NoNewPrivileges=true
PrivateTmp=true
PrivateDevices=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/bog11-publish
CapabilityBoundingSet=
RestrictSUIDSGID=true
UNIT
  cat > "$units/$unit.timer" <<'UNIT'
[Unit]
Description=Check for a new bog11 build

[Timer]
OnBootSec=90s
OnUnitInactiveSec=2min
AccuracySec=10s

[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload
  overlay > "$override"
  trap 'trap - EXIT; restore; exit 1' EXIT
  "${compose[@]}" -f "$override" config -q
  "${compose[@]}" -f "$override" up -d --no-build --pull never --no-deps "$service"
  local revision
  revision=$(runuser -u "$unit" -- head -c 40 "$state/www/html/revision.txt")
  if [[ ! $revision =~ ^[0-9a-f]{40}$ ]]; then false; fi
  (cd / && runuser -u "$unit" -- "$bin" verify "$revision")
  systemctl enable --now "$unit.timer"
  trap - EXIT
  echo 'Ready: https://bog11.cloud/santa/'
}

[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0
case ${1:-check} in
  prepare|sync) receive "$1" ;;
  verify) check_live "$2" ;;
  check) locate ;;
  install) setup ;;
  rollback) locate; restore ;;
  *) abort 'Expected check, install or rollback.' ;;
esac
