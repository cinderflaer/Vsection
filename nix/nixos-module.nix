self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.vsection;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  options.programs.vsection = {
    enable = lib.mkEnableOption "Vsection reproducible rootless Linux FHS workspace runner";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.default";
      description = "The Vsection package to install into `environment.systemPackages`.";
    };

    autoPrune = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether to install system-wide systemd user units (`vsection-cache-prune.service`
          and `vsection-cache-prune.timer`) that periodically run `vsection cache prune`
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
      systemd.user.services.vsection-cache-prune = {
        description = "Prune expired Vsection caches and build GC roots";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${cfg.package}/bin/vsection cache prune";
        };
      };

      systemd.user.timers.vsection-cache-prune = {
        description = "Periodic Vsection cache prune timer";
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
