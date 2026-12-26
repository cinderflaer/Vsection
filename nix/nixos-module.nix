self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.venesection;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  options.programs.venesection = {
    enable = lib.mkEnableOption "Venesection reproducible rootless Linux FHS workspace runner";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.default";
      description = "The Venesection package to install into `environment.systemPackages`.";
    };

    autoPrune = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether to install system-wide systemd user units (`venesection-cache-prune.service`
          and `venesection-cache-prune.timer`) that periodically run `venesection cache prune`
          for user sessions.
        '';
      };

      interval = lib.mkOption {
        type = lib.types.str;
        default = "daily";
        description = "Systemd OnCalendar schedule for cache pruning (e.g. \"hourly\", \"daily\", \"weekly\").";
      };

      randomizedDelaySec = lib.mkOption {
        type = lib.types.str;
        default = "15m";
        description = "Randomized delay added to each scheduled prune run.";
      };

      persistent = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether missed prune runs trigger immediately after boot/login.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      environment.systemPackages = [ cfg.package ];
    }

    (lib.mkIf cfg.autoPrune.enable {
      systemd.user.services.venesection-cache-prune = {
        description = "Prune expired Venesection caches and build GC roots";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${cfg.package}/bin/venesection cache prune";
        };
      };

      systemd.user.timers.venesection-cache-prune = {
        description = "Periodic Venesection cache prune timer";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = cfg.autoPrune.interval;
          RandomizedDelaySec = cfg.autoPrune.randomizedDelaySec;
          Persistent = cfg.autoPrune.persistent;
        };
      };
    })
  ]);
}
