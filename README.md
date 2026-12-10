# atoll-archive

Atoll's apt archive (and later its Flatpak remote), published on GitHub Pages at
<https://atoll-os.github.io/atoll-archive/>.

| Path | What |
|---|---|
| `/deb` | apt archive, suite `atoll`, component `main`, arm64 and amd64, signed `InRelease` |
| `/atoll-archive-keyring.gpg` | the signing key (ed25519, `C4AB 74CB 3D5F 2A7D BA7D  1140 70F7 7380 A110 F811`) |

On an Atoll system the package `atoll-archive-keyring` (from [atoll-os/atoll](https://github.com/atoll-os/atoll))
installs the key and the apt source. By hand:

```sh
sudo curl -fsSLo /usr/share/keyrings/atoll-archive-keyring.gpg https://atoll-os.github.io/atoll-archive/atoll-archive-keyring.gpg
printf 'Types: deb\nURIs: https://atoll-os.github.io/atoll-archive/deb\nSuites: atoll\nComponents: main\nSigned-By: /usr/share/keyrings/atoll-archive-keyring.gpg\n' |
  sudo tee /etc/apt/sources.list.d/atoll.sources
```

## How it works

- `debs.list` names every package: its SHA-256 and the release asset of a **tagged release** of its source repo.
  A new version is a PR that changes the line.
- `build-deb.sh OUT` downloads each file, refuses a hash mismatch, and builds the archive from scratch with
  reprepro. Nothing carries over between runs, so the archive is exactly `debs.list`.
- `tests/check-deb.sh OUT [URI]` runs apt on a root of its own: it verifies `InRelease` with the keyring and finds
  every package for both architectures.
- `.github/workflows/publish.yml`: a pull request builds and checks with a throwaway key; `main` signs with the
  secret `ATOLL_ARCHIVE_KEY`, deploys to Pages, and checks the published archive.

The private key is not in this repository. GitHub never returns a secret, so the secret is not a backup of it.

Run locally:

```sh
podman run --rm -v $PWD:/src:Z -w /src docker.io/library/debian:sid sh -c \
  'apt-get update -qq && apt-get install -y -qq reprepro gpg gpg-agent curl ca-certificates apt &&
   sh build-deb.sh /tmp/site && sh tests/check-deb.sh /tmp/site'
```
