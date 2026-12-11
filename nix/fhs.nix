{
  pkgs,
  launch,
  doctor,
}:
let
  trayPython = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);
  entry = pkgs.writeShellScript "sunbird-fhs-entry" ''
    case "''${1:-}" in
      --fhs-shell) shift; exec bash "$@" ;;
      --fhs-doctor) shift; exec ${doctor} "$@" ;;
    esac
    exec ${launch} "$@"
  '';
in
pkgs.buildFHSEnv {
  name = "sunbird-phoenix";
  runScript = entry;
  targetPkgs =
    p:
    (with p; [
      bash
      coreutils
      findutils
      gnugrep
      gnused
      gawk
      curl
      cacert
      brotli
      gnutar
      gzip
      unzip
      glibc
      stdenv.cc.cc.lib
      zlib
      openssl
      dbus
      glib
      gtk3
      pango
      gdk-pixbuf
      nss
      nspr
      cups
      at-spi2-core
      fontconfig
      freetype
      harfbuzz
      expat
      wayland
      libxkbcommon
      libx11
      libxcb
      libxcursor
      libxi
      libxrandr
      libxtst
      libxext
      libxfixes
      libxcomposite
      libxdamage
      libglvnd
      libdrm
      libgbm
      vulkan-loader
      vulkan-tools
      libva
      libvdpau
      pipewire
      libpulseaudio
      alsa-lib
      udev
      libsoup_3
      xdg-utils
      desktop-file-utils
      gobject-introspection
      libayatana-appindicator
      util-linux
      libnotify
      wl-clipboard
    ])
    ++ (with p.gst_all_1; [
      gstreamer
      gst-plugins-base
      gst-plugins-good
      gst-plugins-bad
      gst-plugins-ugly
      gst-libav
    ]);

  profile = ''
    # Avoid inheriting the calling application's library directory.
    export LD_LIBRARY_PATH=/run/opengl-driver/lib:/usr/lib:/usr/lib64
    export LIBGL_DRIVERS_PATH=/run/opengl-driver/lib/dri
    export __EGL_VENDOR_LIBRARY_DIRS=/run/opengl-driver/share/glvnd/egl_vendor.d
    unset GST_PLUGIN_PATH_1_0 GST_PLUGIN_PATH GST_PLUGIN_SYSTEM_PATH
    export GST_PLUGIN_SYSTEM_PATH_1_0=/usr/lib/gstreamer-1.0
    export GST_REGISTRY_1_0="''${XDG_CACHE_HOME:-$HOME/.cache}/sunbird-flake/gstreamer-registry.bin"
    export PATH=${trayPython}/bin:$PATH
    export GI_TYPELIB_PATH=/usr/lib/girepository-1.0:/usr/lib64/girepository-1.0
  '';
}
