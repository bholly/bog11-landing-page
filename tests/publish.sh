#!/usr/bin/env bash
# Local integration test. The remote is a temporary bare repository, HTTP is stubbed.
set -euo pipefail
root=$PWD
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir bin state
export PATH="$work/bin:$PATH" GITHUB_REPOSITORY=example/site
export GIT_CONFIG_GLOBAL="$work/gitconfig"
git init -q --bare -b main origin
git config --global url."file://$work/origin".insteadOf https://github.com/example/site.git
git config --global user.email "fixture@example.org"
git config --global user.name "Test runner"
git clone -q origin source

# Keep the publish code in a single place and exercise first and subsequent pushes.
sed -n '/^          set -euo pipefail/,$ { s/^          //; p; }' "$root/.github/workflows/landing.yml" > publish
sed -e "s|^state=.*|state=$work/state|" -e "s|^repo=.*|repo=file://$work/origin|" \
    -e 's/sleep 2/sleep 0/' "$root/deploy/landing.sh" > receiver
printf '#!/bin/sh\nexit 0\n' > bin/gh
cat > bin/curl <<'SH'
#!/usr/bin/env bash
set -eu
case ${!#} in
  */revision.txt*) cat www/html/revision.txt ;;
  */santa/*) if [[ -f simulate-failure ]]; then echo 'wrong content'; else cat www/html/santa/index.html; fi ;;
  *) cat www/html/index.html ;;
esac
SH
chmod +x bin/*
build() {
  git -C source commit -q --allow-empty -m "$1"
  git -C source push -q origin HEAD:main
  export GITHUB_SHA=$(git -C source rev-parse HEAD)
  mkdir -p "$1/santa"
  cp "$root/public/santa/index.html" "$1/santa/index.html"
  echo '<app-root></app-root>' > "$1/index.html"
  echo "$GITHUB_SHA" > "$1/revision.txt"
  (cd "$1"; bash "$work/publish")
}
build first
bash receiver prepare
test "$(cat state/www/html/revision.txt)" = "$GITHUB_SHA"
build second
bash receiver sync
good=$GITHUB_SHA
test "$(cat state/www/html/revision.txt)" = "$good"
bash receiver sync
build broken
touch state/simulate-failure
if bash receiver sync; then echo 'Rollback expected' >&2; exit 1; fi
test -s state/rejected
test "$(cat state/www/html/revision.txt)" = "$good"
rm state/simulate-failure
bash receiver sync
test "$(cat state/www/html/revision.txt)" = "$good"
build fixed
bash receiver sync
test "$(cat state/www/html/revision.txt)" = "$GITHUB_SHA"
test ! -f state/rejected
echo 'Initial install, update, no-op, rollback, quarantine and recovery passed.'
