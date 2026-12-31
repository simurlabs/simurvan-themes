# Simurvan themes

The themes Simurvan ships with, in one place. Each theme is one folder of
plain data: its colours, its pictures and, if it has them, its films.
Nothing in a theme runs.

| Theme | Kind |
|---|---|
| [catppuccin](themes/catppuccin) | dark |
| [catppuccin-latte](themes/catppuccin-latte) | light |
| [everforest](themes/everforest) | dark |
| [gruvbox](themes/gruvbox) | dark |
| [nord](themes/nord) | dark |
| [rose-pine](themes/rose-pine) | dark |
| [tokyo-night](themes/tokyo-night) | dark |

The palettes follow their original projects (Catppuccin, Everforest,
Gruvbox, Nord, Rosé Pine, Tokyo Night), with lightness lifted where needed
so every word reads at 4.5:1. The pictures and films were made for
Simurvan.

## A theme's folder

```
themes/<name>/
  theme.toml                      colours, terminal, shape, motion
  wallpapers/1-<scene>.jpg        pictures, in the order the switcher shows them
  backgrounds/intros/<scene>.mp4  the film a picture opens with (optional)
  backgrounds/loops/<scene>.mp4   the film that then loops (optional)
```

A film belongs to the picture with the same scene name
(`1-blue-hour-fjord.jpg` plays `blue-hour-fjord.mp4`) and starts on that
picture's exact frame. What every key of `theme.toml` means is the OS's
theme contract, `docs/THEME-SPEC.md` in
[simurlabs/os](https://github.com/simurlabs/os).

The package installs each folder as it is to
`/usr/share/simurvan/themes/<name>/`, every file 0644.

## Adding a theme

Add a folder under `themes/` and open a pull request. That is all. The
Check workflow runs on it:

- `tools/check.py`: only the files above, plain files, none over 30 MB,
  `name` in `theme.toml` is the folder's name; every film is one H.264
  stream in BT.709 with no sound;
- `simurvan theme check`, the OS's own check: contrast of every pair the
  apps draw, and that each film is gapless and starts on its picture.

Run both before you push (ffprobe and a `simurvan` on your PATH):

```sh
python3 tools/check.py themes/<name>
simurvan theme check "$PWD/themes/<name>/theme.toml"
```

More in [CONTRIBUTING.md](CONTRIBUTING.md). How a merged theme reaches
machines (Edge, Release candidate, Stable): [CHANNELS.md](CHANNELS.md).

## Size

Pictures and films are ordinary git files for now (each under 30 MB).
Moving them to Git LFS later is possible without changing a theme's
folder or the package.

## Licence

GPL-3.0, as Simurvan: [LICENSE](LICENSE).
