{ config, lib, pkgs, ... }:

let
  cfg = config.modules.gui.dictation;

  # Vulkan (GPU) + FFmpeg support: whisper-cli can read any audio file directly and
  # run on the GPU, which makes a big model usable in real time.
  whisper = pkgs.whisper-cpp.override {
    vulkanSupport = true;
    withFFmpegSupport = true;
  };

  # Script to toggle recording and transcribe
  dictationScript = pkgs.writeShellScriptBin "whisper-dictate" ''
    #!/usr/bin/env bash
    set -uo pipefail

    RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/tmp}"
    PID_FILE="$RUNTIME_DIR/whisper-dictation.pid"
    WAV_FILE="$RUNTIME_DIR/whisper-dictation.wav"

    # Overridable through the environment:
    #   WHISPER_MODEL   (default: large-v3-turbo q5_0, best accuracy/speed ratio)
    #   WHISPER_LANG    (default: fr) fallback language when detection is unsure
    #   WHISPER_AUTO_LANG (default: 1) detect the spoken language, 0 = force
    #                    WHISPER_LANG (never blindly "auto": on short clips
    #                    whisper happily switches to English and rewords all)
    #   WHISPER_LANG_THRESHOLD (default: 0.85) minimum detection confidence
    #   WHISPER_LANGS   (default: "fr en de es it") languages we accept
    #   WHISPER_PROMPT  (default: empty, initial prompt for technical vocabulary)
    #   WHISPER_SOURCE  (default: empty = PipeWire default source)
    #   WHISPER_THREADS (default: nproc)
    #   WHISPER_NO_GPU=1 (default: off, disables GPU inference)
    MODEL_DIR="''${WHISPER_MODEL_DIR:-$HOME/.cache/whisper-models}"
    MODEL_NAME="''${WHISPER_MODEL:-ggml-large-v3-turbo-q5_0.bin}"
    MODEL_PATH="$MODEL_DIR/$MODEL_NAME"
    LANG_CODE="''${WHISPER_LANG:-fr}"
    AUTO_LANG="''${WHISPER_AUTO_LANG:-1}"
    LANG_THRESHOLD="''${WHISPER_LANG_THRESHOLD:-0.85}"
    LANGS="''${WHISPER_LANGS:-fr en de es it}"
    THREADS="''${WHISPER_THREADS:-$(nproc)}"
    SOURCE="''${WHISPER_SOURCE:-}"

    # Vulkan device selection. whisper takes the first enumerated GPU, which on
    # a hybrid system is the integrated one: ~15x slower than the discrete card
    # for the same model (measured: 7.0s vs 0.43s). MESA_VK_DEVICE_SELECT with a
    # trailing "!" forces the discrete GPU; when it is not present (e.g. handed
    # to a VM) Vulkan exposes nothing and whisper falls back to the CPU.
    VK_SELECT="${cfg.vkDevice}"
    if [ -n "$VK_SELECT" ]; then
      export MESA_VK_DEVICE_SELECT="$VK_SELECT!"
    fi

    export PATH=${lib.makeBinPath [
      pkgs.pipewire
      whisper
      pkgs.wtype
      pkgs.libnotify
      pkgs.coreutils
      pkgs.curl
      pkgs.gnused
      pkgs.gnugrep
      pkgs.gawk
    ]}:$PATH

    notify() {
      notify-send -a Dictation "Dictation" "$1" -t "''${2:-2000}" >/dev/null 2>&1 || true
    }

    fetch_model() {
      [ -f "$MODEL_PATH" ] && return 0
      notify "Downloading $MODEL_NAME..." 3000
      mkdir -p "$MODEL_DIR"
      if ! curl -L --fail --silent --show-error -o "$MODEL_PATH.part" \
          "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$MODEL_NAME"; then
        rm -f "$MODEL_PATH.part"
        notify "Model download failed" 4000
        return 1
      fi
      mv "$MODEL_PATH.part" "$MODEL_PATH"
    }

    # Ask whisper to guess the spoken language. Returns "<code> <probability>".
    # Cheap: encoder pass only, exits right after detection.
    detect_language() {
      whisper-cli -m "$MODEL_PATH" -f "$1" -dl 2>&1 \
        | sed -n 's/.*auto-detected language: \([a-z][a-z]*\) (p = \([0-9.]*\)).*/\1 \2/p' \
        | tail -n 1
    }

    # Language to decode in: only trust the detection above the confidence
    # threshold and only for languages we actually speak, otherwise fall back
    # to WHISPER_LANG. A wrong language makes whisper reword or translate the
    # sentence instead of transcribing it.
    resolve_language() {
      local file="$1" detected prob lang
      lang="$LANG_CODE"
      if [ "$AUTO_LANG" = "1" ] && [ "$LANG_CODE" != "auto" ]; then
        read -r detected prob <<<"$(detect_language "$file")"
        if [ -n "''${detected:-}" ] && [ -n "''${prob:-}" ]; then
          case " $LANGS " in
            *" $detected "*) ;;
            *) detected="" ;;
          esac
        fi
        if [ -n "''${detected:-}" ] && awk -v p="$prob" -v t="$LANG_THRESHOLD" \
            'BEGIN { exit !(p >= t) }'; then
          lang="$detected"
        fi
      fi
      printf '%s' "$lang"
    }

    transcribe() {
      local file="$1"
      local args lang
      fetch_model || return 1
      lang="$(resolve_language "$file")"

      # -l  detected language, WHISPER_LANG as fallback
      # -nt no timestamps, -np no extra prints
      # -bs/-bo beam search, -et entropy threshold (kills hallucinated segments)
      # -sns suppress non-speech tokens
      args=(-m "$MODEL_PATH" -f "$file" -l "$lang" -t "$THREADS"
            -nt -np -bs 5 -bo 5 -et 2.6 -sns)
      [ "''${WHISPER_NO_GPU:-0}" = "1" ] && args+=(-ng)
      [ -n "''${WHISPER_PROMPT:-}" ] && args+=(--prompt "$WHISPER_PROMPT")

      whisper-cli "''${args[@]}" 2>/dev/null \
        | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
        | grep -v -e '^$' \
        | grep -vEx '\[([A-Za-z_]*[Mm]usique|[A-Za-z_]+)\]' \
        | grep -vEx '\([^)]*\)' \
        | grep -v -F -e 'Sous-titres réalisés par la communauté' \
                      -e 'Sous-titres par la communauté' \
        | paste -sd ' ' - \
        | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
    }

    # Transcribe an existing file: whisper-dictate --file audio.wav
    if [ "''${1:-}" = "--file" ] || [ "''${1:-}" = "-f" ]; then
      if [ -z "''${2:-}" ]; then
        echo "usage: whisper-dictate [--file AUDIO]" >&2
        exit 2
      fi
      transcribe "$2" && echo
      exit $?
    fi

    if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
      # Stop recording and transcribe
      REC_PID="$(cat "$PID_FILE")"
      rm -f "$PID_FILE"
      kill -INT "$REC_PID" 2>/dev/null

      # pw-record only writes the final WAV header chunk when it exits cleanly:
      # without this wait the last words of the sentence are silently lost.
      for _ in $(seq 1 100); do
        kill -0 "$REC_PID" 2>/dev/null || break
        sleep 0.05
      done
      wait "$REC_PID" 2>/dev/null || true

      if [ ! -s "$WAV_FILE" ]; then
        notify "No recording." 2000
        exit 1
      fi

      notify "Transcribing..." 5000
      TEXT="$(transcribe "$WAV_FILE")" || {
        notify "Transcription failed" 4000
        exit 1
      }

      if [ -n "$TEXT" ]; then
        # Small delay to ensure focus
        sleep 0.1
        wtype "$TEXT "
        notify "Done." 1000
      else
        notify "No speech detected." 1500
      fi
    else
      # Start recording, natively at whisper's 16 kHz mono format (no resampling)
      rm -f "$WAV_FILE" "$PID_FILE"
      if [ -n "$SOURCE" ]; then
        pw-record --target "$SOURCE" --rate 16000 --channels 1 --format s16 "$WAV_FILE" &
      else
        pw-record --rate 16000 --channels 1 --format s16 "$WAV_FILE" &
      fi
      echo $! >"$PID_FILE"
      notify "Recording... Press again to stop." 2000
    fi
  '';
in
{
  options.modules.gui.dictation = {
    enable = lib.mkEnableOption "Whisper dictation script";

    vkDevice = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "1002:7550";
      description = ''
        PCI vendor:device ID of the GPU used for Vulkan inference. Empty means
        "first enumerated device", which is the integrated GPU on a hybrid
        machine and roughly 15x slower than the discrete card. When that GPU is
        not available (handed to a VM for instance), whisper falls back to the
        CPU instead of failing.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ dictationScript ];
  };
}
