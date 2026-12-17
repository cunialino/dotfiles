final: prev: {
  # swayfx-unwrapped 0.6.1 predates libinput 1.32, whose new
  # LIBINPUT_CONFIG_SCROLL_CIRCULAR enum value breaks its -Werror=switch
  # build. Upstream fix: wlrfx/swayfx@6bd7a21 (wlrfx/swayfx#638), not yet
  # picked up by nixpkgs -- see NixOS/nixpkgs#602751. Drop this overlay once
  # nixpkgs carries the patch.
  swayfx-unwrapped = prev.swayfx-unwrapped.overrideAttrs (old: {
    patches = old.patches ++ [ ../patches/swayfx-libinput-circular-scroll.patch ];
  });
}