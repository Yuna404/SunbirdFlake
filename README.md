# SunbirdFlake

Independent community packaging for [Sunbird](https://github.com/sunbird-tools/sunbird)
and Discord Phoenix on **x86-64 NixOS**. Sunbird and Discord do not maintain this
project. It provides an FHS runtime and tools to install, update and roll back
a Phoenix/Sunbird pair. It ships no client, loader, plugins or themes.
The packaging follows the `main` branch on a rolling basis.

## Install

Quit Phoenix first. Run as your desktop user, not as root:

```sh
nix run github:Yuna404/SunbirdFlake#install
nix run github:Yuna404/SunbirdFlake
```

The installer uses Sunbird's recommended build for the selected channel.
It can also adopt an existing installation made by the official Linux installer
without downloading it again. Use `-- --channel stable` or
`-- --channel prerelease` to select an upstream pair explicitly.
The installer adds a menu entry without changing your default `discord://`
handler. To remove that user entry and its Nix GC root without deleting local
builds or your data, run:

```sh
nix run github:Yuna404/SunbirdFlake#install -- --remove-desktop
```

### NixOS module

Add the same flake ref to your system flake:

```nix
inputs.sunbird-flake.url = "github:Yuna404/SunbirdFlake";
inputs.sunbird-flake.inputs.nixpkgs.follows = "nixpkgs";
```

Add `inputs.sunbird-flake.nixosModules.default` to your system modules and set:

```nix
programs.sunbird-phoenix.enable = true;
# Optional: prefer this package for discord:// links at the system level.
# programs.sunbird-phoenix.handleDiscordLinks = true;
```

The module installs the wrapper and commands, not Phoenix itself. After
rebuilding, run `sunbird-install` as your desktop user. The system module
and user installer use the same desktop entry ID.

## Update and roll back

Quit Phoenix before changing the pair. Use these commands with the module,
or replace each `sunbird-` command with `nix run github:Yuna404/SunbirdFlake#<name>`:

| Command | Action |
| --- | --- |
| `sunbird-update` | Update to the recommended pair on the current channel. |
| `sunbird-stable` | Switch to stable. |
| `sunbird-beta` | Switch to Sunbird prerelease. |
| `sunbird-rollback` | Select the previous local pair, without downloading. |

Updates verify downloaded Phoenix builds against Sunbird's published size and SHA-256, and check
the loader's ELF architecture and published CRC-32. CRC-32 detects corruption;
it is not a signature. An update prepares both artifacts before switching the
active pair. A rollback does not revert account data, plugins, themes or other
settings. Managed builds remain under `$XDG_STATE_HOME/sunbird-flake` (default
`~/.local/state/sunbird-flake`) and can use disk space. An adopted official
install is not a retained snapshot: its own installer can replace it.

Use the community commands for Phoenix and loader updates. For managed pairs,
quit and relaunch with `sunbird-phoenix` rather than relying on Sunbird's
in-app relaunch. Plugin and theme files stay in the regular Sunbird profile.
The wrapper synchronizes its catalog channel at launch.

To pick up new packaging from `main`, run
`nix run --refresh github:Yuna404/SunbirdFlake#install` to refresh the user
menu entry. With the module, run `nix flake update sunbird-flake` in your
system flake checkout and rebuild. If you also use the user menu entry, rerun
`sunbird-install` after rebuilding.

## Compatibility and troubleshooting

- **Graphics:** the FHS runtime uses the host drivers. Only NVIDIA-only hosts
  with a proprietary ICD are narrowed to NVIDIA. AMD, Intel, and hybrid
  machines keep normal Vulkan discovery. Explicit Vulkan overrides are honored.
  Use `SUNBIRD_VULKAN=generic sunbird-phoenix` to compare or bypass filtering.
- **Media and tray:** `sunbird-doctor` checks display, PipeWire, the ScreenCast
  portal, GStreamer and tray prerequisites. If the picker is empty, check that
  the desktop session routes ScreenCast to a backend that offers screen or
  window sources. This flake does not change host portals or graphics settings.
- **Memory:** `sunbird-memory` reports RSS, PSS and USS for local processes.
  Add `--json --after 0 30 60` for sampled output. NVIDIA PSS is host RAM, not
  VRAM. Vulkan filtering avoids loading unnecessary ICDs on NVIDIA-only hosts;
  no system-wide THP or allocator setting is changed. Review diagnostics
  before sharing.

The Nix runtime and tools are locked by `flake.lock`; live packages come from
upstream at install and update time. The FHS runtime is not a sandbox and
does not add or modify Discord account, access, or feature checks.

Validated on x86-64 NixOS with NVIDIA/Wayland: GTK/Ayatana, Vulkan selection,
PipeWire/portal discovery, synthetic H.264, H.265 and AV1 decode. Offline
fixtures cover channel selection, install/update integrity and rollback.
AMD/Intel and hybrid selection are fixture-tested, not verified on hardware.
X11, login, live calling/sharing and DMA-BUF/zero-copy are not validated.
ARM64 and non-NixOS platforms are outside the current support scope.

## License

[EUPL-1.2](LICENSE). See [NOTICE](NOTICE) for upstream attribution.
Discord and Sunbird artifacts remain subject to their own terms.
