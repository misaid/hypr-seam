# hypr-seam

![hypr-seam corner geometry spec, shown next to its own source note](assets/demo.png)
A Hyprland plugin that adds a seam effect to tiled windows, flattening the corners where windows meet so your layout feels like one continuous shape instead of a bunch of rounded boxes.

Also supports per-corner and per-app rounding for more control over your setup.


## Demo


https://github.com/user-attachments/assets/b4e92a3d-2223-406b-b80d-d5382d2eec14

## Requirements

- Hyprland, built and tested against the 0.57.x internal ABI (0.57.0 and 0.57.2). The plugin
  hooks an internal, version-unstable function (`createFunctionHook`, also
  used by plugins like `hy3`), so a Hyprland update that changes that
  function's signature needs a matching plugin update.
- `decoration:rounding = 0` set globally. This plugin fully replaces
  native corner rendering; leaving it on conflicts with the plugin's own
  rounding.

## Installation

### Via hyprpm

The repo ships an `hyprpm.toml` manifest, so it can be added directly:

```sh
hyprpm add https://github.com/misaid/hypr-seam
hyprpm enable hypr-seam
```

`hyprpm` builds the plugin using the manifest's build script (`make all`,
then the resulting `build/libhypr-seam.so` is copied to `hypr-seam.so`).

`hyprpm enable` only loads it for the current session. To load it on every
Hyprland start, add this to your config:

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("hyprpm reload -n")
end)
```

(`-n` suppresses the "unstable plugin" notification on every launch.) One
`hyprpm reload -n` line covers every plugin enabled through hyprpm.

### NixOS (flake)

Add the flake as an input that follows your nixpkgs, so the plugin is built
against the same Hyprland you run (Hyprland rejects a plugin built against a
different commit):

```nix
inputs.hypr-seam = {
  url = "github:misaid/hypr-seam";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

Then import the module and enable it:

```nix
{ inputs, ... }: {
  imports = [ inputs.hypr-seam.nixosModules.default ];
  programs.hypr-seam.enable = true;
}
```

This builds the plugin against `programs.hyprland.package`, puts it on the
system path, and starts a user service that runs `hyprctl plugin load` and
`hyprctl reload` when the graphical session starts. Set
`programs.hypr-seam.autoLoad = false` to load it yourself. After a rebuild
that changes the plugin, log out and back in: a loaded plugin can't be
swapped in place.

The package alone is `inputs.hypr-seam.packages.<system>.default`, and
`inputs.hypr-seam.overlays.default` adds `pkgs.hyprlandPlugins.hypr-seam`.
Build it with `nix build github:misaid/hypr-seam`; this only works while
nixpkgs' Hyprland is a version the plugin supports (see Requirements).

### Manual build

The repo also includes a plain `Makefile` that wraps a `meson`/`ninja`
build, for building outside `hyprpm`:

```sh
git clone https://github.com/misaid/hypr-seam
cd hypr-seam
make all
```

This produces `build/libhypr-seam.so`. Load it for the running Hyprland
session with:

```sh
hyprctl plugin load "$(pwd)/build/libhypr-seam.so"
```

or load it on every start the same way, from an
`hl.on("hyprland.start", ...)` block:

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("hyprctl plugin load /path/to/build/libhypr-seam.so")
end)
```

## Configuration

### Example

Hyprland's Lua config DSL, covering the common options:

```lua
hl.config({
    plugin = {
        seam = {
            enabled = true,
            rounding = 12,
            seam_radius = 2,
            animate = true,
            animation_speed = 300,
            round_borders = true,
            round_shadows = true,
            -- needed for GPU-accelerated apps (Firefox-based browsers, etc.)
            -- whose content draws into a subsurface
            force_round_risky_surfaces = true,
        },
    },
})

hl.plugin.seam.rule({ class = "^(kitty)$", rounding = { 4, 4, 22, 22 } })
hl.plugin.seam.rule("seam 0, class:^(foot)$")
```

A fuller version of this file, with every option set to its default and
commented, lives at [`examples/seam.lua`](examples/seam.lua).

### Global options

All values live under the `plugin:seam:` prefix.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `plugin:seam:rounding` | int | `22` | Uniform base radius used for any corner without its own `rounding_*` override. |
| `plugin:seam:rounding_topleft` | int | = `rounding` | Base top-left corner radius. |
| `plugin:seam:rounding_topright` | int | = `rounding` | Base top-right corner radius. |
| `plugin:seam:rounding_bottomleft` | int | = `rounding` | Base bottom-left corner radius. |
| `plugin:seam:rounding_bottomright` | int | = `rounding` | Base bottom-right corner radius. |
| `plugin:seam:rounding_power` | float | `2.0` | Squircle exponent for the corner curve, matching Hyprland's native default look. |
| `plugin:seam:enabled` | bool | `false` | Global master switch for the seam effect. |
| `plugin:seam:seam_radius` | int | `2` | Radius a corner collapses to once it's flagged as touching a neighboring tiled window. |
| `plugin:seam:tolerance` | int (px) | `-1` | Max gap between two window edges still counted as touching. `-1` (default) derives it from `general:gaps_in`; set a number to override. |
| `plugin:seam:animate` | bool | `true` | Eases a corner's radius between its base and seam values instead of snapping. |
| `plugin:seam:animation_speed` | float (ms) | `300` | Duration of that easing transition. |
| `plugin:seam:animation_curve` | string | `"default"` | Name of a bezier curve already registered via `hl.curve(...)`. |
| `plugin:seam:force_round_risky_surfaces` | bool | `false` | Also round a window's subsurfaces where they reach the window's own corners. Turn this on if Firefox-based browsers (Firefox, Zen, ...) keep square corners. See below. |
| `plugin:seam:round_borders` | bool | `false` | Round the native border to match the window's live corner radii, seam flattening included. Needs `general:border_size > 0`. |
| `plugin:seam:round_shadows` | bool | `false` | Round the native drop shadow to match the window's live corner radii, seam flattening included. Needs `decoration:shadow:enabled = true`. |

Base corner radii resolve per window: the last matching `rounding` rule
(per-app or per-workspace), or else the four global `rounding_*` values.
The seam flag resolves the same way, via the last matching `seam` rule or
else `plugin:seam:enabled`. Floating windows always skip seam resolution
and render with base rounding only.

### Per-app rules (`hl.plugin.seam.rule`)

Hyprland's plugin API has no hook into `windowrulev2`, so `hypr-seam`
parses its own rules via `hl.plugin.seam.rule(...)`, using the same
`class:`/`title:` match syntax. It takes either a rule string:

```
rounding <tl> <tr> <bl> <br>, <match>
seam <0|1>, <match>
```

where `<match>` is one of `class:<regex>`, `title:<regex>` or
`workspace:<id or name>` (see [Per-workspace rules](#per-workspace-rules)).

or an equivalent table. Examples:

```lua
hl.plugin.seam.rule("rounding 4 4 22 22, class:^(kitty)$")      -- sharp top corners, rounded bottom
hl.plugin.seam.rule("rounding 0 0 0 0, class:^(discord)$")      -- fully square, regardless of global rounding
hl.plugin.seam.rule("rounding 16 16 16 16, class:^(obsidian)$") -- its own uniform radius, independent of the global one
hl.plugin.seam.rule("seam 1, class:^(mpv)$")                    -- always flattens, even if plugin:seam:enabled = false
hl.plugin.seam.rule("seam 0, class:^(foot)$")                   -- opt out even if plugin:seam:enabled = true
hl.plugin.seam.rule("seam 0, title:^Picture-in-Picture$")       -- match by title instead of class

hl.plugin.seam.rule({ class = "^(kitty)$", rounding = { 4, 4, 22, 22 } })
hl.plugin.seam.rule({ title = "^Picture-in-Picture$", seam = false })
```

`rounding` rules and `seam` rules are independent: an app can have one
rounding rule and one seam rule for the same `class:`/`title:` match, and
both apply. Later rules win on conflict, same as `windowrulev2`.

A malformed rule, in either form, shows up as a config error with a
file/line reference, the same way Hyprland reports its own config
mistakes.

### Per-workspace rules

A rule can also match on the workspace a window is on, with `workspace`.
It takes a workspace ID, a workspace name, or a list of them, and combines
with `class` and `title`: a rule applies only where every matcher it names
matches.

```lua
-- seam on workspaces 1, 2 and 3 only
hl.plugin.seam.rule({ workspace = { 1, 2, 3 }, seam = true })

-- square corners on workspace 4 only
hl.plugin.seam.rule({ workspace = 4, rounding = 0 })

-- two rules on one workspace: mail windows on workspace 5 get diagonal
-- "folded" corners, but compose windows there get a plain radius, because
-- that rule comes later
hl.plugin.seam.rule({ workspace = 5, rounding = { 22, 4, 4, 22 } })
hl.plugin.seam.rule({ workspace = 5, title = "^Write:", rounding = 12 })

-- named and special workspaces
hl.plugin.seam.rule({ workspace = { "web", "special:scratch" }, seam = true })

-- string form takes a single selector
hl.plugin.seam.rule("rounding 0 0 0 0, workspace:2")
```

A number, or a string of digits such as `"2"`, is a workspace ID. Any other
string is a workspace name, optionally written with Hyprland's `name:`
prefix, and surrounding spaces are ignored. A name matches either the
workspace's address or the label it was renamed to, so a workspace 2
renamed to "web" matches both `2` and `"web"`. Named and special workspaces
have no ID, so match them by name (`web`, `special:<name>`).

The string form takes exactly one matcher: `"seam 1, workspace:2, class:x"`
is an error. Use the table form to combine matchers or list workspaces.

An app rule and a workspace rule resolve by order, like any two rules: the
one written later wins. With the rules below, Firefox on workspace 2 is
rounded to 12, because its rule comes last. Swap the two lines and it is
square.

```lua
hl.plugin.seam.rule({ workspace = 2, rounding = 0 })
hl.plugin.seam.rule({ class = "^(firefox)$", rounding = 12 })
```

Rules follow the window: moving it to another workspace, or renaming the
workspace, re-resolves them. A window sent to a workspace that isn't on
screen picks up that workspace's rules when the workspace is shown, so it
may animate to its new corners as you switch to it.

## Scope and limitations

- hypr-seam only rounds a window's main surface by default, not its
  subsurfaces. GPU-accelerated apps like Firefox-based browsers (Firefox,
  Zen, and others) draw into a subsurface that covers the main surface
  exactly, so the rounding is there but hidden and the window looks
  square. Set `plugin:seam:force_round_risky_surfaces = true` to also
  round subsurfaces where they reach a window's corners; a subsurface
  that doesn't reach a corner, like an embedded video, is never touched.
  This is off by default since it changes how other apps draw their
  subsurfaces, and it has only been tested against Firefox. During a
  resize animation the subsurface can briefly lag the window box, showing
  square corners for a few frames.
- Border and shadow rounding (`plugin:seam:round_borders`,
  `plugin:seam:round_shadows`) are off by default. They use the same
  per-corner re-render technique as window content, applied to Hyprland's
  own border and shadow passes. Until enabled, a window's border and
  shadow stay native (square, if `decoration:rounding = 0`). With
  `round_shadows` on the cutout follows the live radius except when
  `decoration:shadow:sharp` is set or the window is untracked, where the
  shadow stays native.
