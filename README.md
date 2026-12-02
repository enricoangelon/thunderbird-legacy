<img src="assets/icon.svg" width="64" height="64" alt="">

# thunderbird-legacy

Current Thunderbird ESR for **macOS 10.13 High Sierra** (Intel Macs).

Mozilla stopped supporting macOS 10.12–10.14 after Thunderbird 115. This repository
builds the current Thunderbird ESR from Mozilla's own source, plus a small series of
compatibility patches. It holds no copy of Thunderbird's source: only the pin of
the upstream release (`upstream.env`), the patches (`patches/`) and the scripts
that combine them.

> **Unofficial.** This build is not made, signed or supported by MZLA Technologies
> or Mozilla. Please report problems here, not to Thunderbird. Because the
> Thunderbird name and logo are trademarks, the app uses Mozilla's unbranded
> artwork.

## Status

| | |
|---|---|
| Thunderbird | 153.8.0esr (`THUNDERBIRD_153_8_0esr_RELEASE`) |
| Gecko compatibility patches | from [Momiji](https://github.com/aobaharuki2005/firefox) `v153.8.0esr-mj` |
| Builds on | GitHub Actions, `macos-15` (Apple Silicon), cross-compiled to x86_64 |
| Tested on a real 10.13 Mac | **not yet** — please report results in an issue |

Each release is checked so that every program file is x86_64, declares macOS 10.13
or older as its minimum, and does not hard-link anything 10.13 lacks
(`scripts/verify-macho.sh`). That shows the app *can load* on High Sierra, not
that every feature works there.

## Install

1. Download the `.dmg` (or `.zip`) from [Releases](../../releases) and check it
   against `SHA256SUMS`.
2. Drag the app to Applications.
3. The app is not signed by Apple: the first time, right-click it and choose
   **Open**, then **Open** again.

Thunderbird opens your existing profile and upgrades it. After that, Thunderbird
115 can no longer open the profile, so back up `~/Library/Thunderbird` first.
There is no automatic update: watch this repository's releases.

## How it stays current

```
 upstream.env ──► fetch-source.sh ──► apply-patches.sh ──► mach build ──► verify-macho.sh ──► release
 (pinned tags)    Gecko + comm        patches/gecko,       mozconfig       every Mach-O
                  at exact commits    patches/comm                         loads on 10.13
```

- **The upstream base is never edited by hand.** `upstream.env` pins the
  Thunderbird release tag and the exact Gecko commit that release uses (read from
  its `.gecko_rev.yml`).
- **Our changes are only patches.** The Gecko side comes from Momiji, a Firefox
  fork maintained for old macOS: `scripts/import-momiji.sh` regenerates it from
  Momiji's tag for the same Gecko release. Thunderbird-specific fixes are small,
  separate patches numbered `0100` and up.
- **Every day** the [*Follow upstream*](.github/workflows/update.yml) workflow
  looks for a new Thunderbird ESR release. If there is one, it moves the pin,
  regenerates the Momiji patches when Momiji has a matching tag, and applies the
  whole series:
  - *it applies:* it opens a pull request and builds it. Only a build that
    passes merges the pull request and publishes a release.
  - *it does not apply, or does not build:* it opens an issue labelled
    `upstream-update-failed`, and `main` stays on the last release that built.

No patch series can be guaranteed to apply to future upstream code. What this
setup guarantees is that **a break never reaches `main` or a release**: you learn
about it from an issue, while the last good build stays available.

## Repository layout

| Path | What it is |
|---|---|
| `upstream.env` | Pinned Thunderbird tag/commit, Gecko commit, Momiji tag |
| `patches/gecko/0001-momiji-legacy-macos.patch` | Generated from Momiji. Do not edit. |
| `patches/gecko/01xx-*.patch` | Our Gecko changes |
| `patches/comm/0001-momiji-vendored-rust.patch` | Generated: Momiji's Rust crate changes, mirrored into Thunderbird's own vendored crates |
| `patches/comm/01xx-*.patch` | Our Thunderbird changes |
| `mozconfig` | Build configuration (target 10.13, x86_64) |
| `scripts/` | `fetch-source`, `apply-patches`, `import-momiji`, `update-upstream`, `macos-sdk`, `verify-macho` |

`apply-patches.sh` also refreshes `comm/rust/checksums.json`. Thunderbird's build
checks that file against Gecko's `Cargo.lock`, which the Momiji patch changes. A
patch to that file would conflict with every upstream update, so the script
recomputes it instead.

## Building yourself

On a Mac with Xcode (Apple Silicon or Intel), about 40 GB free and a few hours:

```sh
scripts/fetch-source.sh            # Gecko into ./src, Thunderbird into ./src/comm
scripts/apply-patches.sh
cd src
rustup toolchain install 1.90.0 --target x86_64-apple-darwin && rustup default 1.90.0
./mach --no-interactive bootstrap --application-choice "Firefox for Desktop"
export MACOS_SDK_PATH="$(../scripts/macos-sdk.sh .)"   # downloads the pinned SDK if Xcode's is too old
MOZCONFIG=$PWD/../mozconfig ./mach build && MOZCONFIG=$PWD/../mozconfig ./mach package
../scripts/verify-macho.sh obj-thunderbird/dist/*/*.app   # or mount the .dmg in obj-thunderbird/dist
```

## Fixing a patch

When the updater reports a conflict:

```sh
scripts/update-upstream.sh          # move upstream.env to the new release
scripts/fetch-source.sh
scripts/import-momiji.sh            # only if Momiji has a tag for the new release
scripts/apply-patches.sh            # names the patch that fails
```

For one of our `01xx` patches: apply it with `git apply --3way` inside `src` (or
`src/comm`), resolve the conflict, and write it back with
`git diff --cached > ../patches/<side>/01xx-name.patch` (keep the description at
the top). If the Momiji patch fails, wait for Momiji's tag for that release, or fix
it in a new `01xx` patch: never edit `0001` by hand. Open a pull request; CI builds
it.

## Credits and licence

The Gecko compatibility work is by the [Momiji](https://github.com/aobaharuki2005/firefox)
project (and Firefox Dynasty before it). Thunderbird and Gecko are by MZLA
Technologies, Mozilla and their contributors. The patches change MPL-2.0 files and
are under the [Mozilla Public License 2.0](LICENSE), like the rest of this
repository.
