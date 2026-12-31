# Contributing a theme

Thank you. A theme here ships to every Simurvan machine, so the bar is the
OS's own: always readable, data only, and small enough to update quickly.

## What a pull request needs

- **One folder per theme**, `themes/<name>/`, lowercase letters, digits and
  `-`. `name` in `theme.toml` is the same. Only `theme.toml`,
  `wallpapers/*.jpg|png` and `backgrounds/intros|loops/*.mp4`; no links,
  no executable files, nothing else (notes, previews and sources stay out).
- **Readable.** `simurvan theme check` passes. Its notices are worth
  fixing; only what it refuses blocks the merge.
- **Pictures**: sRGB, JPEG or PNG, large enough for a 4K screen, each under
  30 MB, named `<n>-<scene>.jpg` in the order the switcher shows them.
- **Films** (optional): H.264, BT.709, no sound, each under 30 MB; the
  intro and loop share the picture's scene name, start on its exact frame
  and join without a gap.
- **Your own work, or work you may give under GPL-3.0.** Say where every
  picture and film came from in the pull request.
- **No other operating system is named** anywhere in the repository (the
  check fails on one).
- Commits follow [Conventional Commits](https://www.conventionalcommits.org):
  `feat(nord): …`, `fix(gruvbox): …`.

## Changing an existing theme

A colour change says which pairs it fixes or moves and by how much. A new
picture or film replaces the old file under a new name rather than
rewriting history.

## Releases

Maintainers tag releases; a merge alone reaches no machine. See
[CHANNELS.md](CHANNELS.md).
