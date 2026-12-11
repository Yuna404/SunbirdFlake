{ pkgs }:
let
  scripts = ../scripts;
  common = pkgs.writeText "sunbird-common.sh" (builtins.readFile "${scripts}/common.sh");
  shell =
    name: script:
    pkgs.writeShellScript name ''
      # shellcheck disable=SC1091
      source ${common}
      ${builtins.readFile "${scripts}/${script}"}
    '';
  launch = shell "sunbird-launch" "launch.sh";
  doctor = shell "sunbird-doctor-fhs" "doctor.sh";
  maps = shell "sunbird-doctor-maps" "maps.sh";
  fhs = import ./fhs.nix { inherit pkgs launch doctor; };
  item = pkgs.makeDesktopItem {
    name = "tools.sunbird.PhoenixNix";
    desktopName = "Discord Phoenix (Sunbird)";
    comment = "Discord Phoenix with Sunbird in a NixOS FHS environment";
    exec = "${fhs}/bin/sunbird-phoenix %U";
    icon = "tools.sunbird.PhoenixNix";
    startupWMClass = "com.discord.libdiscord";
    mimeTypes = [ "x-scheme-handler/discord" ];
    terminal = false;
    categories = [
      "Network"
      "InstantMessaging"
    ];
  };
  desktop = pkgs.runCommand "sunbird-phoenix-icon" { } ''
    install -Dm644 ${../desktop/icon.svg} "$out/share/icons/hicolor/scalable/apps/tools.sunbird.PhoenixNix.svg"
  '';
  default = pkgs.symlinkJoin {
    name = "sunbird-phoenix";
    paths = [
      fhs
      item
      desktop
    ];
    meta = {
      mainProgram = "sunbird-phoenix";
      description = "Launch Discord Phoenix with the existing Sunbird loader";
      license = pkgs.lib.licenses.eupl12;
    };
  };
  manageTools = pkgs.lib.makeBinPath (
    with pkgs;
    [
      coreutils
      curl
      jq
      gawk
      gnugrep
      gzip
      brotli
      gnutar
      util-linux
    ]
  );
  manage = pkgs.writeShellScriptBin "sunbird-manage" ''
    export PATH=${manageTools}:$PATH
    export CURL_CA_BUNDLE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    SUNBIRD_DESKTOP_PACKAGE=${default}
    source ${common}
    ${builtins.readFile "${scripts}/manage.sh"}
  '';
  command =
    mode: description:
    pkgs.writeShellApplication {
      name = "sunbird-${mode}";
      meta = { inherit description; };
      text = ''exec ${manage}/bin/sunbird-manage ${mode} "$@"'';
    };
  update = command "update" "Update or roll back the compatible Phoenix and Sunbird pair";
  channelCommand =
    name: channel:
    pkgs.writeShellApplication {
      name = "sunbird-${name}";
      meta.description = "Select the ${channel} Phoenix and Sunbird pair";
      text = ''
        if [[ $# != 0 ]]; then
          printf 'Usage: sunbird-${name} (quit Discord Phoenix first)\n' >&2
          if [[ $# == 1 && $1 == --help ]]; then exit 0; fi
          exit 2
        fi
        exec ${pkgs.lib.getExe update} --channel ${channel}
      '';
    };
in
{
  inherit default fhs update;
  install = command "install" "Adopt or install Phoenix, and register the user desktop entry";
  rollback = command "rollback" "Select the previous locally retained pair";
  beta = channelCommand "beta" "prerelease";
  stable = channelCommand "stable" "stable";
  memory = pkgs.writeShellApplication {
    name = "sunbird-memory";
    meta.description = "Report PSS, USS, huge pages and mappings for Phoenix and its helpers";
    text = ''exec ${pkgs.python3}/bin/python3 -I ${scripts}/memory.py "$@"'';
  };
  doctor = pkgs.writeShellApplication {
    name = "sunbird-doctor";
    meta.description = "Check Phoenix, graphics, PipeWire, GStreamer and tray prerequisites";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
    ];
    text = ''
      status=0
      ${fhs}/bin/sunbird-phoenix --fhs-doctor "$@" || status=$?
      ${maps}
      exit "$status"
    '';
  };
  test =
    pkgs.runCommand "sunbird-check"
      {
        nativeBuildInputs = with pkgs; [
          shellcheck
          desktop-file-utils
          util-linux
          python3
          jq
          brotli
        ];
      }
      ''
        cd ${scripts}
        for script in *.sh; do
          bash -n "$script"
        done
        shellcheck -x --external-sources *.sh
        desktop-file-validate ${item}/share/applications/tools.sunbird.PhoenixNix.desktop
        bash test.sh ${manage}/bin/sunbird-manage
        bash test-update.sh
        python3 -B test-memory.py
        touch "$out"
      '';
}
