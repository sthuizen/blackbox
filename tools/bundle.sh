#!/usr/bin/env bash
# Package only tracked runtime files and the binary verified in this job.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^    version: "\(.*\)"/\1/p' package.blood)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-rc\.[0-9]+)?$ ]]
./blackbox --help | grep -F "Blackbox $version  |"
grep -Fq "\"version\": \"$version\"" plugin/sthuizen.blackbox/manifest.json
name=blackbox-$version-linux-x86_64
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p dist "$tmp/$name"
git archive HEAD LICENSE README.md docs plugin systemd tools/{install-linux.sh,install-omarchy.sh,blackbox-stability} |
    tar -xf - -C "$tmp/$name"
install -m755 blackbox "$tmp/$name/"
tar --sort=name --mtime="@$(git log -1 --format=%ct)" --owner=0 --group=0 --numeric-owner \
    -C "$tmp" -cf - "$name" | gzip -n > "dist/$name.tar.gz"
mkdir "$tmp/check"
tar -xzf "dist/$name.tar.gz" -C "$tmp/check"
(
    cd "$tmp/check/$name"
    export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/config" XDG_STATE_HOME="$tmp/state"
    mkdir -p "$HOME/bin"
    printf '%s\n' '#!/bin/sh' 'test "$*" = "--user daemon-reload"' > "$HOME/bin/systemctl"
    chmod +x "$HOME/bin/systemctl"
    export PATH="$HOME/bin:$PATH"
    ./blackbox --record --count 1 --interval 100
    tools/install-linux.sh
    tools/install-linux.sh
    cmp blackbox "$HOME/.local/bin/blackbox"
    "$HOME/.local/bin/blackbox" --timeline 60 | grep -q minute
    test -f "$XDG_CONFIG_HOME/systemd/user/blackbox.service"
    test -x tools/install-omarchy.sh
    test -f plugin/sthuizen.blackbox/Viewer.qml
)
cd dist
printf '%s\n' "$version" > VERSION
hash=$(sha256sum "$name.tar.gz" | cut -d' ' -f1)
sed -e "s/@VERSION@/$version/g" -e "s/@ARCHVER@/${version/-rc./rc}/g" \
    -e "s/@SHA256@/$hash/g" ../packaging/arch/PKGBUILD.in > PKGBUILD
sha256sum "$name.tar.gz" PKGBUILD > SHA256SUMS
sha256sum -c SHA256SUMS
