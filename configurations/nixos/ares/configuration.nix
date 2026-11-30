{
  pkgs,
  lib,
  flake,
  ...
}: let
  unstablePkgs = flake.inputs.nixos-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # The 26.05 channel ships llama.cpp b9190 (May 2026), which does not know the
  # looped "inkling2_loop" architecture (llama.cpp >= 1.1.0). Built for this GPU
  # only to keep the extra ROCm compile short.
  llamaCppRocm = unstablePkgs.llama-cpp.override {
    rocmSupport = true;
    rocmGpuTargets = ["gfx1201"];
  };
in {
  imports = [./hardware-configuration.nix];

  modules.gui.wayland.niri.enable = true;
  modules.gui.wayland.hyprland.enable = false;
  modules.gui.xserver.enable = false;

  # Decrypt the user secrets (SSH public keys, tokens) at boot with the host key.
  modules.security.userSecrets.enable = true;

  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.grub.enable = true;
  boot.loader.grub.efiSupport = true;
  boot.loader.grub.useOSProber = true;
  boot.loader.grub.device = "nodev";

  # nixpkgs.hostPlatform = "x86_64-linux";

  networking.hostName = "ares";

  # TODO: Maybe move this
  networking.networkmanager.enable = true;
  networking.nameservers = ["8.8.8.8" "1.1.1.1"];

  # TODO: Maybe move this
  console.keyMap = "uk";

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = "25.11";

  # Node metrics for Prometheus (scraped from the Oracle Alloy over Tailscale)
  services.prometheus.exporters.node = {
    enable = true;
    port = 9101;
    listenAddress = "0.0.0.0";
    enabledCollectors = ["systemd"];
  };
  networking.firewall.interfaces."tailscale0".allowedTCPPorts = [9101];

  # Ship the journal to Loki (unprivileged: DynamicUser + systemd-journal only).
  # Resolve the public ingress through Tailscale to stay within its allowlist.
  modules.services.alloy = {
    enable = true;
    lokiIngressIp = "10.40.2.1";
  };

  services.xserver.videoDrivers = ["amdgpu"];
  services.ollama = {
    package = lib.mkForce pkgs.ollama-rocm;
    rocmOverrideGfx = "12.0.1";
    environmentVariables = {
      OLLAMA_CONTEXT_LENGTH = "32000";

      # Hide the iGPU (gfx1036) so Ollama only sees the 9070 XT
      HIP_VISIBLE_DEVICES = "0";
      ROCR_VISIBLE_DEVICES = "0";

      # Additional safety override
      HSA_OVERRIDE_GFX_VERSION = "12.0.1";
    };
  };

  modules.services.ai = {
    enable = true;
    backend = "llama-swap";
    auth.enable = true;
  };

  # Speech-to-text for Open WebUI (voice button on ai.floride.dev): the k3s
  # cluster delegates transcription here instead of running whisper on a
  # throttled CPU. Exposed on the tailnet only.
  modules.services.whisper-server = {
    enable = true;
    expose.enable = true;
  };

  modules.services.llama-swap = {
    enable = true;
    backend = "rocm";
    # Newer than the channel's llama-cpp, needed for the Inkling 2 Mini
    # architecture (see llamaCppRocm above). Benefits the other models too.
    package = llamaCppRocm;
    models = {
      "qwen3.6-27b" = {
        repo = "unsloth/Qwen3.6-27B-GGUF";
        file = "Qwen3.6-27B-Q4_K_M.gguf";
        mmproj = "mmproj-F16.gguf";
        contextSize = 8192;
        gpuLayers = 33;
        extraArgs = [];
      };
      "qwen3.6-27b-fast" = {
        repo = "unsloth/Qwen3.6-27B-GGUF";
        file = "Qwen3.6-27B-Q3_K_M.gguf";
        mmproj = "mmproj-F16.gguf";
        contextSize = 32768; # 32K context restored
        gpuLayers = 999;
        # KV Cache Quantization to fit 32K in VRAM (Flash attention is already auto-enabled)
        extraArgs = ["-ctk" "q8_0" "-ctv" "q8_0"];
      };
      "gemma4" = {
        repo = "unsloth/gemma-4-12b-it-GGUF";
        file = "gemma-4-12b-it-Q4_K_M.gguf";
        contextSize = 32768;
        extraArgs = [];
      };
      "phi-4" = {
        repo = "unsloth/phi-4-GGUF";
        file = "phi-4-Q5_K_M.gguf";
        contextSize = 16384;
        ttl = 300;
      };
      "gemma4-12b-hq" = {
        repo = "unsloth/gemma-4-12b-it-GGUF";
        file = "gemma-4-12b-it-Q6_K.gguf";
        contextSize = 32768;
        ttl = 300;
      };
      "qwen2.5-vl-7b" = {
        repo = "unsloth/Qwen2.5-VL-7B-Instruct-GGUF";
        file = "Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf";
        mmproj = "mmproj-F16.gguf";
        contextSize = 16384;
        gpuLayers = 999;
        ttl = 300;
      };
      "qwen3.6-35b-a3b" = {
        repo = "unsloth/Qwen3.6-35B-A3B-GGUF";
        file = "Qwen3.6-35B-A3B-UD-Q4_K_M.gguf";
        mmproj = "mmproj-F16.gguf";
        contextSize = 32768;
        gpuLayers = 999;
        extraArgs = [
          "--n-cpu-moe"
          "16"
          "-ctk"
          "q8_0"
          "-ctv"
          "q8_0"
        ];
        ttl = 300;
      };
      "qwen3.6-35b-a3b-fast" = {
        repo = "unsloth/Qwen3.6-35B-A3B-GGUF";
        file = "Qwen3.6-35B-A3B-UD-Q3_K_M.gguf";
        mmproj = "mmproj-F16.gguf";
        contextSize = 32768;
        gpuLayers = 999;
        extraArgs = [
          "--n-cpu-moe"
          "8"
          "-ctk"
          "q8_0"
          "-ctv"
          "q8_0"
        ];
        ttl = 300;
      };
      # Inkling 2 Mini (Thinking Machines Lab, 20 Nov 2026, Apache 2.0): looped
      # MoE, 26.4B total but 3.4B active (5.4B once the 3 loop passes are
      # counted). 12.7 GB quant, fits fully in the 16 GB card.
      "inkling2-mini" = {
        repo = "unsloth/Inkling-2-Mini-GGUF";
        # Unsloth's Mainline_Support folder holds the tensor layout upstream
        # llama.cpp can load (files at the repo root use Unsloth's own layout).
        file = "Mainline_Support/Inkling-2-Mini-UD-Q3_K_XL.gguf_file";
        mmproj = {
          repo = "ggml-org/Inkling-2-Mini-GGUF";
          file = "mmproj-Inkling-2-Mini-Q8_0.gguf";
        };
        contextSize = 16384;
        gpuLayers = 999;
        extraArgs = ["-ctk" "q8_0" "-ctv" "q8_0"];
        ttl = 300;
      };
      # Same model at 4-bit (16.4 GB > 16 GB of VRAM): the experts of the first
      # 8 layers stay in RAM. Those layers sit outside the loop, so they are
      # only visited once per token.
      "inkling2-mini-hq" = {
        repo = "ggml-org/Inkling-2-Mini-GGUF";
        file = "Inkling-2-Mini-IQ4_NL.gguf";
        mmproj = "mmproj-Inkling-2-Mini-Q8_0.gguf";
        contextSize = 16384;
        gpuLayers = 999;
        extraArgs = [
          "--n-cpu-moe"
          "8"
          "-ctk"
          "q8_0"
          "-ctv"
          "q8_0"
        ];
        ttl = 300;
      };
    };
  };

  systemd.services.llama-swap.environment = {
    HIP_VISIBLE_DEVICES = "0";
    ROCR_VISIBLE_DEVICES = "0";
    HSA_OVERRIDE_GFX_VERSION = "12.0.1";
  };

  services.printing = {
    enable = true;
    drivers = [pkgs.ptouch-driver];
  };
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  boot.kernelModules = ["uinput"];
  hardware.logitech.wireless.enable = true;
  hardware.logitech.wireless.enableGraphical = false;

  services.logiops = {
    enable = true;
    config = {
      devices = [
        {
          name = "MX Keys S";
          buttons = [
            {
              cid = (fromTOML "hex = 0x0103").hex; # Fn+F5 : Dictée
              divert = true;
              action = {
                type = "Keypress";
                keys = ["KEY_VOICECOMMAND"];
              };
            }
            {
              cid = (fromTOML "hex = 0x0108").hex; # Fn+F6 : Emojis
              divert = true;
              action = {
                type = "Keypress";
                keys = ["KEY_EMOJI_PICKER"];
              };
            }
            {
              cid = (fromTOML "hex = 0x011C").hex; # Fn+F7 : Coupure micro
              divert = true;
              action = {
                type = "Keypress";
                keys = ["KEY_MICMUTE"];
              };
            }
            {
              cid = (fromTOML "hex = 0x010A").hex; # Fn+F8 : Capture d'écran (PrintScreen)
              divert = true;
              action = {
                type = "Keypress";
                keys = ["KEY_PRINT"];
              };
            }
            {
              cid = (fromTOML "hex = 0x006F").hex; # Cadenas pavé num : Verrouillage
              divert = true;
              action = {
                type = "Keypress";
                keys = ["KEY_SCREENSAVER"];
              };
            }
          ];
        }
      ];
    };
  };

  services.lact.enable = true;
  environment.systemPackages = with pkgs; [
    kicad
    (pkgs.callPackage ../../../packages/kicad-mcp.nix {})
    unstablePkgs.freecad-wayland
    blender
    (pkgs.callPackage ../../../packages/blender-mcp.nix {})
    dbeaver-bin
    bambu-studio
    insomnia
    obs-studio
    easyeffects
    vlc
    ollama-rocm
    ethtool
    amdgpu_top
    ptouch-print
    qpwgraph
    llmfit
    gimp-with-plugins
    ldtk
    krita
    libresprite
  ];

  users.users.floride.openssh.authorizedKeys.keys = lib.mkForce [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAxkm2wAvxsGvqb+F6dGyVta8Il+6FxWOC2n0TYkghvy" # Ares OpenSSH
  ];
}
