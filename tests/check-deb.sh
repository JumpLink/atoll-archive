#!/bin/sh
# The archive as apt sees it: apt, on a root of its own, reads OUT/deb (or the published URL) with the keyring
# OUT/atoll-archive-keyring.gpg, verifies InRelease, and finds every package of debs.list for arm64 and amd64.
#
# check-deb.sh OUT [URI]    URI defaults to file://OUT/deb
# ATOLL_FPR=<fingerprint>   also require that key (the published archive must be signed by the real one)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
out=$(cd "${1:?usage: check-deb.sh OUT [URI]}" && pwd)
uri=${2:-file://$out/deb}
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
echo "Atoll's apt archive at $uri"

if [ -n "${ATOLL_FPR:-}" ]; then
	export GNUPGHOME="$t/gnupg"
	mkdir -m 700 "$GNUPGHOME"
	gpg --batch --with-colons --show-keys "$out/atoll-archive-keyring.gpg" | grep -q "^fpr:*$ATOLL_FPR:" &&
		ok "the keyring is $ATOLL_FPR" || fail "the keyring is not $ATOLL_FPR"
fi

for arch in arm64 amd64; do
	a=$t/$arch
	mkdir -p "$a/etc/apt/sources.list.d" "$a/var/lib/apt/lists/partial" "$a/var/cache/apt/archives/partial"
	: > "$a/status"
	cat > "$a/etc/apt/sources.list.d/atoll.sources" <<-EOF
		Types: deb
		URIs: $uri
		Suites: atoll
		Components: main
		Signed-By: $out/atoll-archive-keyring.gpg
	EOF
	o="-o Dir=$a -o Dir::State::status=$a/status -o Dir::Etc::sourcelist=/dev/null
		-o Dir::Etc::sourceparts=$a/etc/apt/sources.list.d -o Debug::NoLocking=1 -o APT::Sandbox::User=root -o APT::Architecture=$arch
		-o APT::Architectures=$arch"
	# shellcheck disable=SC2086
	if apt-get -q $o update > "$t/apt.log" 2>&1 && ! grep -qE '^(W|E):' "$t/apt.log"; then
		ok "$arch: apt verifies InRelease and reads the index"
	else
		fail "$arch: apt update:"
		cat "$t/apt.log"
		continue
	fi
	grep -vE '^\s*(#|$)' "$here/debs.list" | while read -r _ url; do
		deb=$(basename "$url")
		pkg=${deb%%_*}
		parch=${deb##*_}
		parch=${parch%.deb}
		[ "$parch" = all ] || [ "$parch" = "$arch" ] || continue
		# shellcheck disable=SC2086
		apt-cache $o show "$pkg" > /dev/null 2>&1 && echo "  ok: $arch: $pkg" || echo "  FAIL: $arch: no $pkg"
	done > "$t/pkgs"
	cat "$t/pkgs"
	FAILS=$((FAILS + $(grep -c FAIL "$t/pkgs" || true)))
done

[ $FAILS = 0 ] || { echo "$FAILS failed"; exit 1; }
echo "all passed"
