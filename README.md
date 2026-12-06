<div align="center">

<a href="https://ratlabs.tech"><img src="https://raw.githubusercontent.com/labrat-0/omarchy-omafade/main/.github/ratlabs-banner.svg?v=202612050800" alt="RatLabs · OmaFade" width="100%"></a>

![qml](https://img.shields.io/badge/qml-quickshell-24283b?style=for-the-badge&labelColor=1a1b26&color=24283b&logo=qt&logoColor=7aa2f7)
![hyprland](https://img.shields.io/badge/hyprland-0.55+-24283b?style=for-the-badge&labelColor=1a1b26&color=24283b)
![license](https://img.shields.io/badge/license-MIT-24283b?style=for-the-badge&labelColor=1a1b26&color=24283b)
[![ratlabs](https://img.shields.io/badge/ratlabs-lab-24283b?style=for-the-badge&labelColor=1a1b26&color=24283b)](https://ratlabs.tech)

</div>

# OmaFade

Set the focused window's transparency from the Omarchy bar, without ever losing a video to it.

![OmaFade](preview.png)

Hyprland 0.55 and later store transparency as a per-window property (`opacity` plus `opacity_override`), which is what Super+Backspace toggles all the way to opaque. OmaFade sets the level instead, keeps video windows solid whatever you do, and can switch every border off in one click.

## Install

```bash
omarchy plugin add https://github.com/labrat-0/omarchy-omafade.git --enable
```

The lens appears in the center of the bar. To move it, use the bar editor or `omarchy bar`.

## Gestures

- The bar shows only the lens, in the center beside the clock.
- Scroll on the lens to step the focused window. Scroll up is more solid.
- Click the lens for the number, the slider, presets, and apply-to-all.
- Right-click resets the focused window to fully solid.
- Middle-click the percent to force it opaque, the same idea as Super+Backspace, and keep the level underneath.
- The Borderless switch in the popup hides the focused window's border. "All windows" sets only the level, never the border; Reset and "Reset all" bring borders back. To hide every border, use "Borderless everywhere".
- "Borderless everywhere" drops Hyprland's border width to zero, so every window on every workspace loses its border, including ones opened later. It survives shell restarts and theme changes; switching it off reloads the Hyprland config to bring the theme's borders back.
- The open popup follows focus: click into another window and it acts on that one.

100% clears the override, so the window goes back to the theme. The slider stops at the configured minimum (15% by default) so a window cannot vanish.

## Videos stay solid

Video windows never go transparent. A window counts as video when Hyprland reports its content type as video, when it is a player (mpv, VLC, Celluloid, Haruna, Totem, Showtime, Kodi, Stremio, FreeTube, Jellyfin, Plex, and a few more), a Picture-in-Picture window, or YouTube, X, Discord, Netflix, Twitch, Prime Video, Disney+, Hulu, Vimeo, Crunchyroll, Plex, or Jellyfin, whether as a browser tab, a PWA, or a desktop app (Discord, Vesktop, WebCord, Legcord, Equibop). Those stay solid the whole time they are open, not only while something plays.

Other sites are not detected on purpose. The browser's "video playing" signal fires for muted autoplay feeds and background loops too, so it cannot tell a film from a banner.

The slider, scroll, presets, and "All windows" leave those windows solid. A guard re-checks every few seconds and on every window or title change, so Super+Backspace or a theme rule cannot make one see-through. When a browser tab leaves one of those sites, the window gets back the level it had. The guard saves what it locked in `~/.local/state/omafade/guard.json` (through a small helper, `bin/omafade-state`, that refuses symlinks and files it does not own), so a shell restart cannot leave a window stuck solid. The match lists are at the top of `Service.qml`.

## Commands

```bash
omarchy-shell io.github.labrat-0.omafade status
omarchy-shell io.github.labrat-0.omafade set 80
omarchy-shell io.github.labrat-0.omafade nudge -1
omarchy-shell io.github.labrat-0.omafade force
omarchy-shell io.github.labrat-0.omafade borderless
omarchy-shell io.github.labrat-0.omafade borderlessall
omarchy-shell io.github.labrat-0.omafade reset
omarchy-shell io.github.labrat-0.omafade all 80
omarchy-shell io.github.labrat-0.omafade clear
```

`all` paints every open window. `clear` puts them all back to solid.

## Looks best with Dot Matrice

The popup sits on a soft dot grid that brightens and parts under your pointer. On its own it uses your theme's foreground color. With the [Dot Matrice](https://github.com/labrat-0/omarchy-dot-matrice-theme) theme and its [live wallpaper](https://github.com/labrat-0/omarchy-dot-matrice), the popup picks up the same dot color as your desktop.

## Remove

```bash
omarchy plugin remove io.github.labrat-0.omafade
```

Removing it leaves every window as it was. Run `omarchy-shell io.github.labrat-0.omafade clear` first if you want all windows solid again, and switch off "Borderless everywhere" if it is on. The only file OmaFade writes is `~/.local/state/omafade/guard.json`; delete that folder too if you like.

## Shader

The popup's dot backdrop is `shaders/aurora.frag`, compiled to `shaders/aurora.frag.qsb` with Qt's
`qsb` 6.12.1. How it is built, how to verify it (`tools/check-shader.sh`), and its origin and
license are in [`shaders/BUILD.md`](shaders/BUILD.md).

## Requirements

Omarchy 4.x on Hyprland 0.55 or later. The state helper uses the system `python3` (standard library only), which Omarchy ships.

## License

MIT

---

<div align="center">

<a href="https://github.com/labrat-0"><img src="https://raw.githubusercontent.com/labrat-0/omarchy-omafade/main/.github/ratlabs-footer.svg?v=202612050800" alt="Loss is nothing else but change, and change is Nature's delight. Marcus Aurelius" width="100%"></a>

<sub>Built by <a href="https://github.com/labrat-0">Mick Donahue</a> at <a href="https://ratlabs.tech">RatLabs</a> · <a href="https://mickdonahue.io">write-ups</a></sub>

</div>
