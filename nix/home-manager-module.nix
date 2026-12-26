self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.venesection;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
  envVars =
    lib.optional (cfg.environment.stateDir != null) "VENESECTION_STATE_DIR=${cfg.environment.stateDir}"
    ++ lib.optional (cfg.environment.cacheDir != null) "VENESECTION_CACHE_DIR=${cfg.environment.cacheDir}";
in
{
  options.programs.venesection = {
    enable = lib.mkEnableOption "Venesection reproducible rootless Linux FHS workspace runner";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "self.packages.\${pkgs.stdenv.hostPlatform.system}.default";
      description = "The Venesection package to install.";
    };

    defaultConfig = lib.mkOption {
      type = lib.types.nullOr lib.types.lines;
      default = null;
      description = ''
        Optional TOML configuration written to
        `''${config.xdg.configHome}/venesection/default.conf`.
      '';
    };

    autoPrune = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable a systemd user timer that periodically runs `venesection cache prune`.";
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

    environment = {
      stateDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional override exported as `VENESECTION_STATE_DIR`.";
      };

      cacheDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional override exported as `VENESECTION_CACHE_DIR`.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      home.packages = [ cfg.package ];

      home.sessionVariables =
        lib.optionalAttrs (cfg.environment.stateDir != null) {
          VENESECTION_STATE_DIR = cfg.environment.stateDir;
        }
        // lib.optionalAttrs (cfg.environment.cacheDir != null) {
          VENESECTION_CACHE_DIR = cfg.environment.cacheDir;
        };
    }

    (lib.mkIf (cfg.defaultConfig != null) {
      xdg.configFile."venesection/default.conf".text = cfg.defaultConfig;
    })

    (lib.mkIf (cfg.autoPrune.enable && pkgs.stdenv.hostPlatform.isLinux) {
      systemd.user.services.venesection-cache-prune = {
        Unit = {
          Description = "Prune expired Venesection caches and build GC roots";
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${cfg.package}/bin/venesection cache prune";
        } // lib.optionalAttrs (envVars != [ ]) {
          Environment = envVars;
        };
      };

      systemd.user.timers.venesection-cache-prune = {
        Unit = {
          Description = "Periodic Venesection cache prune timer";
        };
        Timer = {
          OnCalendar = cfg.autoPrune.interval;
          RandomizedDelaySec = cfg.autoPrune.randomizedDelaySec;
          Persistent = cfg.autoPrune.persistent;
        };
        Install = {
          WantedBy = [ "timers.target" ];
        };
      };
    })
  ]);
}
