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
| a commit on `main` whose Check and Package runs passed | `X.Y.ZrcN.rM.g<commit>`, or `0.0.0.rM.g<commit>` before the first tag | the package as a 14-day artifact of the Package run (try it by hand) | `main`, through the bump pull request: **Edge** |
| tag `vX.Y.Z-rc.N` | `X.Y.ZrcN` | a release marked *pre-release* | `release/X.Y`, by hand: **Release candidate** |
| tag `vX.Y.Z` | `X.Y.Z` | a release marked *latest* | `release/X.Y`, then the OS's release: **Stable** |

pacman orders them `1.0.0rc1 < 1.0.0rc1.r3.g… < 1.0.0rc2 < 1.0.0 < 1.0.0.r1.g…`,
so a machine never steps back when it moves to a newer pin. A tag that is
neither shape fails the Package workflow.

The themes' version follows the OS release it is for: themes `v0.2.0-rc.1`
ship in OS `0.2.0-rc.1`, themes `v0.2.0` in OS `0.2.0`.

## So who gets new themes when

1. A theme is merged here. Nothing changes on any machine.
2. Once its Check and Package runs both passed, the Bump OS workflow
   proposes it to the OS (below). When that pull request is merged,
   **Edge** gets it with the next green build of the OS's `main`.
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

## Edge: every green commit, by one pull request

| Channel | What it may carry | Who moves it |
|---|---|---|
| **Edge** (OS `main`) | a commit of `main` whose Check and Package runs both passed | the Bump OS workflow, by pull request |
| **Release candidate** (OS `release/X.Y`) | a tag `vX.Y.Z-rc.N` or `vX.Y.Z` of the line X.Y, never a commit between tags | a maintainer, by pull request |
| **Stable** (the OS's release) | the final tag `vX.Y.Z` only: Release candidate's bytes once `release/X.Y` is final | the OS's release |

When Check or Package finishes on a push to `main`, the Bump OS workflow
(`.github/workflows/bump-os.yml`, `tools/bump-os.sh`) finds the newest
commit of `main` whose Check run and Package run both passed and, if the
OS's `main` does not pin it yet, sets the branch `bot/themes-bump` in
simurlabs/os to one commit on top of its `main` that moves `_commit` and
`pkgver` in `packaging/simurvan-themes/PKGBUILD`, and opens (or updates)
the one pull request from it, titled
`chore(themes): Edge takes simurvan-themes <commit>`. Its body lists the
commits since the current pin and links both green runs. A newer green
commit updates the same pull request; nothing ever proposes an older one.
The OS's own build checks it again: on its `main`,
`packaging/themes-pin.sh` refuses a commit whose Check and Package runs
did not both pass.

In simurlabs/os, its Themes bump auto-merge workflow merges that pull
request by itself once every check of it there has passed, and only when
it moves nothing but the pin. So a green commit here reaches Edge with
nobody pressing anything.

It writes to simurlabs/os as the GitHub App `simurvan-themes-bot` (owned
by simurlabs, installed on simurlabs/os only, contents and pull requests
read and write): its Client ID is the variable `APP_CLIENT_ID` here and
its private key the secret `APP_PRIVATE_KEY`. An App's key does not
expire. The `OS_BUMP_TOKEN` secret (a fine-grained token) is used only
while `APP_CLIENT_ID` is not set. Without either, or before the OS carries
the recipe, it ends with a notice and changes nothing.

It also runs once a day, in case a run of Check or Package was missed, and
by hand from Actions → Bump OS → Run workflow. When it fails, it opens one
issue, "Bump OS is failing" (or comments on the one open), and the next
run that passes closes it. If the App's key is ever lost or leaked: the
App's settings in simurlabs → Generate a private key, set it as
`APP_PRIVATE_KEY` here and in simurlabs/os, then delete the old key.

**Taking a commit back from Edge** is reverting the bad change here, in
simurvan-themes: the revert is a new commit, so once its Check and Package
pass, the bump pull request brings the old themes to simurlabs/os under a
newer version, and every machine gets them with its next update. Reverting
the bump pull request in simurlabs/os instead pins an older version, which
publishing refuses (it never steps a channel back), so nothing would be
published until the pin moved forward again. Release candidate and Stable
are never touched by it.

## Cutting a release candidate

```sh
git switch main && git pull
git tag -s v0.2.0-rc.1 -m "v0.2.0-rc.1"      # on the commit to ship
git push origin v0.2.0-rc.1
```

The Package workflow builds `simurvan-themes-0.2.0rc1-1-any.pkg.tar.zst`
and makes the pre-release `v0.2.0-rc.1`. Then, in simurlabs/os, a pull
request into `release/0.2` moves the pin in
`packaging/simurvan-themes/PKGBUILD` to the tag (ADR 0401 there):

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
