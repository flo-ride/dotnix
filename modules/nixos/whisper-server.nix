{ config, lib, pkgs, ... }:
let
  cfg = config.modules.services.whisper-server;

  # Same GPU-backed build as the dictation script: whisper.cpp only speaks
  # Vulkan on this machine (AMD 9070 XT), and `withFFmpegSupport` wraps the
  # binary with ffmpeg in PATH, which `--convert` needs to accept whatever a
  # browser uploads (WebM/Opus, M4A, MP3) instead of raw 16 kHz WAV.
  whisper = pkgs.whisper-cpp.override {
    vulkanSupport = true;
    withFFmpegSupport = true;
  };

  modelPath = "${cfg.modelDir}/${cfg.modelName}";

  fetchModel = pkgs.writeShellScript "whisper-server-fetch-model" ''
    set -eu
    if [ -s "${modelPath}" ]; then
      exit 0
    fi
    mkdir -p "${cfg.modelDir}"
    echo "Downloading ${cfg.modelName} into ${cfg.modelDir}..."
    ${pkgs.curl}/bin/curl -L --fail --silent --show-error \
      -o "${modelPath}.part" \
      "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/${cfg.modelName}"
    mv "${modelPath}.part" "${modelPath}"
  '';
in {
  options.modules.services.whisper-server = {
    enable = lib.mkEnableOption "whisper.cpp speech-to-text server (OpenAI-compatible)";

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address the whisper.cpp server binds to.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8090;
      description = "Port the whisper.cpp server binds to.";
    };

    modelDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/whisper-server/models";
      description = "Directory holding the ggml model (owned by the service user).";
    };

    modelName = lib.mkOption {
      type = lib.types.str;
      default = "ggml-large-v3-turbo-q5_0.bin";
      description = "ggml model file name, fetched from ggerganov/whisper.cpp on first start.";
    };

    language = lib.mkOption {
      type = lib.types.str;
      default = "fr";
      description = ''
        Spoken language. Forced on purpose: on short clips whisper tends to
        drift to English and reword the sentence instead of transcribing it.
      '';
    };

    threads = lib.mkOption {
      type = lib.types.int;
      default = 8;
      description = "CPU threads used by the server (inference itself runs on the GPU).";
    };

    expose = {
      enable = lib.mkEnableOption "expose the server to the tailnet through nginx";

      port = lib.mkOption {
        type = lib.types.port;
        default = 11436;
        description = "Port nginx listens on (tailnet only).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # Dedicated unprivileged account: whisper-server parses untrusted media with
    # ffmpeg, so it must not run as the desktop user (which owns ~/.ssh, the
    # browser profile, the sops age key...). It has no login shell and no home
    # in /home. /dev/dri/renderD* is 0666, so the GPU is reachable without the
    # `video`/`render` groups.
    users.groups.whisper-server = { };
    users.users.whisper-server = {
      isSystemUser = true;
      group = "whisper-server";
      home = "/var/lib/whisper-server";
    };

    systemd.services.whisper-server = {
      description = "whisper.cpp speech-to-text server (OpenAI-compatible)";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" "tailscaled.service" ];
      wants = [ "network-online.target" ];

      serviceConfig = {
        User = "whisper-server";
        Group = "whisper-server";
        StateDirectory = "whisper-server";
        Environment = [
          "HOME=/var/lib/whisper-server"
          "XDG_CACHE_HOME=/var/lib/whisper-server/.cache"
        ];
        ExecStartPre = fetchModel;
        ExecStart = ''
          ${whisper}/bin/whisper-server \
            --model ${modelPath} \
            --host ${cfg.host} \
            --port ${toString cfg.port} \
            --threads ${toString cfg.threads} \
            --language ${cfg.language} \
            --inference-path /v1/audio/transcriptions \
            --convert \
            --tmp-dir /tmp \
            --no-timestamps
        '';
        Restart = "always";
        RestartSec = 3;

        # Hardening: no root, no write access outside /var/lib/whisper-server
        # and its private /tmp, no /home, no capabilities.
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        RestrictSUIDSGID = true;
        RestrictRealtime = true;
        LockPersonality = true;
        RemoveIPC = true;
        CapabilityBoundingSet = "";
      };
    };

    # whisper-server has no authentication. Two layers keep it off the LAN and
    # off the internet: the firewall only opens the port on tailscale0, and
    # nginx refuses any source outside the trusted networks. Do not put this
    # behind traefik or expose it publicly.
    services.nginx = lib.mkIf cfg.expose.enable {
      enable = true;
      virtualHosts."whisper-api" = {
        listen = [
          {
            addr = "0.0.0.0";
            port = cfg.expose.port;
          }
        ];

        locations."/" = {
          proxyPass = "http://${cfg.host}:${toString cfg.port}";
          extraConfig = ''
            client_max_body_size 64m;
            proxy_read_timeout 300s;
            proxy_send_timeout 300s;

            allow 127.0.0.1;
            allow 100.64.0.0/10;
            allow 10.50.0.0/16;
            deny all;
          '';
        };
      };
    };

    networking.firewall.interfaces."tailscale0".allowedTCPPorts =
      lib.mkIf cfg.expose.enable [ cfg.expose.port ];
  };
}
