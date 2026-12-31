# Channels: how a theme reaches a machine

Simurvan has three update channels (simurlabs/os, `docs/CHANNELS.md`):
**Edge** (every change on the OS's `main`), **Release candidate** (the
OS's newest `release/X.Y` branch) and **Stable** (exactly the files
Release candidate served, released). This repository adds no channel of
its own and publishes nothing to machines. Its themes reach a machine as
the `simurvan-themes` package, which the OS's own publisher builds from
this repository at the commit the OS pins and signs into those same three
channels, the way it already takes the recipes repository (ADR 0387, 0388
in simurlabs/os). One repository, one key, one channel model.

## What a version is here

| Ref in this repository | Package version | GitHub | Reaches machines when the OS pins it on |
|---|---|---|---|
| a commit on `main` | `X.Y.ZrcN.rM.g<commit>`, or `0.0.0.rM.g<commit>` before the first tag | the package as a 14-day artifact of the Package run (try it by hand) | `main`: **Edge** |
| tag `vX.Y.Z-rc.N` | `X.Y.ZrcN` | a release marked *pre-release* | `release/X.Y`: **Release candidate** |
| tag `vX.Y.Z` | `X.Y.Z` | a release marked *latest* | `release/X.Y`, then the OS's release: **Stable** |

pacman orders them `1.0.0rc1 < 1.0.0rc1.r3.g… < 1.0.0rc2 < 1.0.0 < 1.0.0.r1.g…`,
so a machine never steps back when it moves to a newer pin. A tag that is
neither shape fails the Package workflow.

The themes' version follows the OS release it is for: themes `v0.2.0-rc.1`
ship in OS `0.2.0-rc.1`, themes `v0.2.0` in OS `0.2.0`.

## So who gets new themes when

1. A theme is merged here. Nothing changes on any machine.
2. When the OS's `main` moves its pin to that commit (a pull request in
   simurlabs/os), **Edge** gets it with the next green build of `main`.
3. When an RC is announced, the themes are tagged `vX.Y.Z-rc.N` and the
   OS's `release/X.Y` pins that tag. Only machines that switched to
   **Release candidate** (`simurvan channel set rc`, or Settings → Updates
   → Channel) and update get them.
4. When the release is made, the themes are tagged `vX.Y.Z` (on the commit
   the last candidate served when nothing changed), `release/X.Y` pins it,
   Release candidate serves it, and the OS's release puts exactly those
   files on **Stable**: everyone gets them with their next update.

A machine never installs from this repository's GitHub releases; they are
for reading and trying. Every file a machine installs is signed by the OS's
repository key.

## Cutting a release candidate

```sh
git switch main && git pull
git tag -s v0.2.0-rc.1 -m "v0.2.0-rc.1"      # on the commit to ship
git push origin v0.2.0-rc.1
```

The Package workflow builds `simurvan-themes-0.2.0rc1-1-any.pkg.tar.zst`
and makes the pre-release `v0.2.0-rc.1`. Then, in simurlabs/os, a pull
request into `release/0.2` moves the pin in
`packaging/simurvan-themes/PKGBUILD` to the tag (ADR 0400 there):

```sh
git rev-list -n1 v0.2.0-rc.1      # _commit=<this full commit>
                                  # pkgver=0.2.0rc1
```

The OS's build refuses, on a release branch, any pin that is not a tag of
its line, and once the branch's version is final, any but the release tag.

Merging it is what puts the themes on Release candidate. A fix is a new
candidate: commit, tag `v0.2.0-rc.2`, move the pin.

## Cutting the release

```sh
git tag -s v0.2.0 -m "v0.2.0" v0.2.0-rc.2    # the commit the last candidate served
git push origin v0.2.0
```

The Package workflow makes the release `v0.2.0` (latest). In simurlabs/os,
`release/0.2` pins it (`pkgver=0.2.0`; the same commit, so the same
files under the version `0.2.0`), Release candidate serves it, and the OS's release copies
Release candidate to Stable.

## Taking a tag back

A pushed tag that was wrong is not moved: tag the fix as the next
candidate. A GitHub release can be deleted; what the OS already signed
into a channel stays, as every published file does.
