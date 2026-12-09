#!/bin/sh
# Atoll's apt archive, built from scratch on every run: each .deb in debs.list is downloaded, checked against its
# pinned SHA-256 and added with reprepro, which signs Release and InRelease with the archive key. Nothing is kept
# between runs, so the published archive is exactly debs.list.
#
# build-deb.sh OUT   the site into OUT: OUT/deb (the archive) and OUT/atoll-archive-keyring.{gpg,asc}
#
# The signing key comes from ATOLL_ARCHIVE_KEY (armored secret key) into a GNUPGHOME of its own. Without it
# (a pull request, a local run) a throwaway key signs, so everything but the signature's key is tested.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
out=${1:?usage: build-deb.sh OUT}
FPR=C4AB74CB3D5F2A7DBA7D114070F77380A110F811

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export GNUPGHOME="$t/gnupg"
mkdir -m 700 "$GNUPGHOME"

conf=$t/conf
mkdir "$conf"
if [ -n "${ATOLL_ARCHIVE_KEY:-}" ]; then
	printf '%s\n' "$ATOLL_ARCHIVE_KEY" | gpg -q --batch --import
	gpg --batch --with-colons --list-secret-keys | grep -q "^fpr:*$FPR:" ||
		{ echo "ATOLL_ARCHIVE_KEY is not the key $FPR"; exit 1; }
	cp "$here/conf/distributions" "$conf/"
else
	echo "no ATOLL_ARCHIVE_KEY: signing with a throwaway key"
	gpg -q --batch --passphrase '' --quick-gen-key 'Atoll archive test key' ed25519 sign 1d
	fpr=$(gpg --batch --with-colons --list-secret-keys | awk -F: '/^fpr:/ { print $10; exit }')
	sed "s/^SignWith: .*/SignWith: $fpr/" "$here/conf/distributions" > "$conf/distributions"
	FPR=$fpr
fi

mkdir -p "$out/deb" "$t/debs"
grep -vE '^\s*(#|$)' "$here/debs.list" | while read -r sum url; do
	f=$t/debs/$(basename "$url")
	curl -fsSL --retry 3 --connect-timeout 20 --max-time 300 -o "$f" "$url"
	echo "$sum  $f" | sha256sum -c --quiet - || { echo "hash mismatch: $url"; exit 1; }
	echo "$f"
done > "$t/files"

reprepro -b "$t" --confdir "$conf" --outdir "$out/deb" --dbdir "$t/db" -V export
while read -r f; do
	reprepro -b "$t" --confdir "$conf" --outdir "$out/deb" --dbdir "$t/db" includedeb atoll "$f"
done < "$t/files"

gpg --batch --export "$FPR" > "$out/atoll-archive-keyring.gpg"
gpg --batch --armor --export "$FPR" > "$out/atoll-archive-keyring.asc"
reprepro -b "$t" --confdir "$conf" --outdir "$out/deb" --dbdir "$t/db" list atoll
