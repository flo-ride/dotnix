# Like GNU `make`, but `just` rustier.
# https://just.systems/
# run `just` from this directory to see available commands

# Default command when 'just' is run without arguments
default:
  @just --list

# Update nix flake
[group('Main')]
update:
  nix flake update

# Lint nix files
[group('dev')]
lint:
  nix fmt

# Check nix flake
[group('dev')]
check:
  nix flake check

# Manually enter dev shell
[group('dev')]
dev:
  nix develop

# Activate the configuration
[group('Main')]
run:
  nix run

# Create a game VM from the frozen game-base template (overlay + isolated NAT)
[group('VM')]
vm-new name:
  sh configurations/nixos/ares/vm/vm-new.sh {{name}}

# Configure a running game VM (no sleep, Sunshine web UI usable)
[group('VM')]
vm-prepare name:
  sh configurations/nixos/ares/vm/vm-prepare.sh {{name}}
