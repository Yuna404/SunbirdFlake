{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.sunbird-phoenix;
  system = pkgs.stdenv.hostPlatform.system;
  packages = self.packages.${system} or (throw "SunbirdFlake does not support ${system}");
  discordScheme = "x-scheme-handler/discord";
in
{
  options.programs.sunbird-phoenix = {
    enable = lib.mkEnableOption "the community Sunbird Phoenix runtime and desktop entry";
    handleDiscordLinks = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Prefer SunbirdFlake for discord:// links. Explicit user associations take precedence.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with packages; [
      default
      install
      update
      rollback
      beta
      stable
      doctor
      memory
    ];
    xdg.mime.defaultApplications = lib.mkIf cfg.handleDiscordLinks {
      ${discordScheme} = lib.mkDefault [ "tools.sunbird.PhoenixNix.desktop" ];
    };
  };
}
