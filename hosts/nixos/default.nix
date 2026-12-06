{ pkgs, lib, config, inputs, ... }:

let
  flakePath = "/home/rockboynton/sources/nixos";

  nvidiaSleepSession = pkgs.writeShellApplication {
    name = "nvidia-sleep-session";
    runtimeInputs = [ pkgs.coreutils pkgs.systemd ];
    text = ''
      saved_session=/run/nvidia-sleep-desktop-session

      case "$1" in
        save)
          rm -f "$saved_session"
          session=$(loginctl show-seat seat0 --property=ActiveSession --value)
          if [[ -z "$session" || "$(loginctl show-session "$session" --property=Type --value)" != wayland ]]; then
            echo "NVIDIA suspend: no active Wayland session on seat0."
            exit 0
          fi
          vt=$(loginctl show-session "$session" --property=VTNr --value)
          [[ "$vt" =~ ^[1-9][0-9]*$ ]] || exit 0
          printf '%s %s\n' "$session" "$vt" > "$saved_session"
          echo "NVIDIA suspend: saved session $session on tty$vt, foreground $(cat /sys/class/tty/tty0/active)."
          ;;
        restore)
          if [[ ! -f "$saved_session" ]]; then
            echo "NVIDIA resume: no desktop session was saved before sleep."
            exit 0
          fi
          read -r session vt < "$saved_session"
          rm -f "$saved_session"
          foreground=$(cat /sys/class/tty/tty0/active)
          active_session=$(loginctl show-seat seat0 --property=ActiveSession --value)
          echo "NVIDIA resume: expected session $session on tty$vt, found session ''${active_session:-none} on $foreground."
          if [[ "$active_session" == "$session" && "$foreground" == "tty$vt" ]]; then
            exit 0
          fi
          if [[ "$(loginctl show-session "$session" --property=VTNr --value)" != "$vt" ]]; then
            echo "NVIDIA resume: saved session $session no longer owns tty$vt."
            exit 0
          fi
          echo "NVIDIA resume: requesting reactivation of session $session."
          if timeout 5s loginctl activate "$session"; then
            sleep 1
          else
            echo "NVIDIA resume: logind reactivation failed or timed out."
          fi
          active_session=$(loginctl show-seat seat0 --property=ActiveSession --value)
          echo "NVIDIA resume: after reactivation, session ''${active_session:-none} on $(cat /sys/class/tty/tty0/active)."
          ;;
      esac
    '';
  };

  niriPackage = pkgs.niri.overrideAttrs (old: {
    src = inputs.niri-src;
    cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
      src = inputs.niri-src;
      hash = "sha256-tf7VucM7daPMynNs/mRcAAQr2Cx55NOkOUcvtLwmq1w=";
    };
    env = old.env // {
      NIRI_BUILD_COMMIT = inputs.niri-src.rev;
    };
  });
in
{
  assertions = [
    {
      assertion = !lib.versionOlder "26.04" pkgs.niri.version;
      message = ''
        nixpkgs Niri advanced from the last reviewed version (26.04) to ${pkgs.niri.version}.
        Check whether nixpkgs now includes the upstream horizontal-scroll fix from PR #3966.
        Remove the `niri-src` override and NIRI_BUILD_COMMIT if it does; otherwise update the
        reviewed version in this assertion.
      '';
    }
  ];

  imports =
    [
      ./hardware-configuration.nix
      ./logiops.nix
    ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelModules = [
    "i2c-dev"
    "nvidia"
    "nvidia_modeset"
    "nvidia_uvm"
    "nvidia_drm"
  ];

  services.udev.extraRules = ''
    KERNEL=="i2c-[0-9]*", MODE="0666"
  '';

  services.xserver.videoDrivers = [ "nvidia" ];
  boot.kernelParams = [ "nvidia_drm.modeset=1" ];

  networking.hostName = "nixos";

  # Enable networking
  networking.networkmanager.enable = true;

  # Set your time zone.
  time.timeZone = "America/Los_Angeles";

  # Select internationalization properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Enable CUPS to print documents.
  services.printing.enable = true;
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  services.blueman.enable = true;
  hardware.bluetooth.enable = true;

  services.upower.enable = true;

  services.displayManager.noctalia-greeter = {
    enable = true;
    passwordlessSyncUsers = [ "rockboynton" ];
    settings = {
      session.default = "niri";
      user.default = "rockboynton";
      keyboard.layout = "us";
    };
  };

  services.udisks2.enable = true;

  services.keyd = {
    enable = true;
    keyboards.default = {
      # Let libinput apply the MX Master 3's horizontal scroll quirk directly.
      ids = [ "*" "-046d:4082" ];
      settings = rec {
        # The US layout exposes both of these function keys directly to Niri.
        control = {
          left = "f19";
          right = "f24";
        };
        alt = {
          left = "C-left";
          right = "C-right";
          backspace = "C-backspace";
        };
        # Right Alt is also Alt in the host's US keymap.
        altgr = alt;
      };
    };
  };

  xdg.portal = {
    enable = true;
    wlr.enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal
      xdg-desktop-portal-gnome
      xdg-desktop-portal-gtk
    ];
    config.common.default = [ "gnome" "gtk" ];
    configPackages = [ niriPackage ];
  };

  services.dbus.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  hardware.keyboard.qmk.enable = true;
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
  hardware.nvidia = {
    open = false;
    # Preserve VRAM across suspend. The GTX 1070 logged Xid 13 and left the
    # displays blank on resume with this disabled.
    powerManagement.enable = true;
    modesetting.enable = true;
    nvidiaSettings = true;
    nvidiaPersistenced = true;
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
  };
  # Check the terminal handoff around NVIDIA's VRAM save and restore services.
  systemd.services.nvidia-suspend = lib.mkIf config.hardware.nvidia.powerManagement.enable {
    serviceConfig.ExecStartPre = [ "-${lib.getExe nvidiaSleepSession} save" ];
  };
  systemd.services.nvidia-hibernate = lib.mkIf config.hardware.nvidia.powerManagement.enable {
    serviceConfig.ExecStartPre = [ "-${lib.getExe nvidiaSleepSession} save" ];
  };
  systemd.services.nvidia-resume = lib.mkIf config.hardware.nvidia.powerManagement.enable {
    serviceConfig.ExecStartPost = [ "-${lib.getExe nvidiaSleepSession} restore" ];
  };
  security = {
    polkit.enable = true;
    rtkit.enable = true;
    sudo.extraConfig = ''
      Defaults        timestamp_timeout=30
    '';
  };
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  powerManagement.cpuFreqGovernor = "performance";

  users.users.rockboynton = {
    isNormalUser = true;
    description = "Rock Boynton";
    extraGroups = [ "networkmanager" "wheel" "video" "render" ];
    packages = [ ];
    shell = pkgs.fish;
  };

  systemd.packages = [ pkgs.kdePackages.polkit-kde-agent-1 ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    helix
    git
    xclip
  ];

  environment.pathsToLink = [
    "/share/fish"
    "/share/nix-direnv"
  ];

  environment.sessionVariables = {
    WLR_NO_HARDWARE_CURSORS = "1"; # Fixes cursor issues with NVIDIA + Wayland
    LIBVA_DRIVER_NAME = "nvidia"; # For video acceleration
    GBM_BACKEND = "nvidia-drm"; # For Wayland
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
  };

  programs = {
    fish.enable = true;
    niri = {
      enable = true;
      package = niriPackage;
    };
    _1password.enable = true;
    _1password-gui = {
      enable = true;
      polkitPolicyOwners = [ "rockboynton" ];
    };
  };

  system.autoUpgrade = {
    enable = true;
    flake = "path:${flakePath}#nixos";
    upgrade = false; # Update flake inputs explicitly before rebuilding.
    dates = "03:00";
    persistent = true;
    operation = "switch";
    allowReboot = false;
    flags = [ "--print-build-logs" ];
  };

  systemd.timers.nixos-upgrade.timerConfig.WakeSystem = true;

  systemd.services.nixos-upgrade.unitConfig = {
    OnSuccess = "suspend-after-nixos-upgrade.service";
    OnFailure = "suspend-after-nixos-upgrade.service";
  };
  systemd.services.suspend-after-nixos-upgrade = {
    description = "Suspend after a NixOS upgrade attempt";
    serviceConfig.Type = "oneshot";
    script = ''
      # swayidle publishes the desktop's idle state to logind.
      if session=$(${pkgs.systemd}/bin/loginctl show-seat seat0 --property=ActiveSession --value) \
        && [ -n "$session" ] \
        && idle=$(${pkgs.systemd}/bin/loginctl show-session "$session" --property=IdleHint --value) \
        && [ "$idle" = yes ]; then
        exec ${pkgs.systemd}/bin/systemctl suspend
      fi
      echo "Skipping post-upgrade suspend because the active desktop is not idle or its idle state is unknown."
    '';
  };

  # Update the lockfile and local Cargo hashes as the repository owner.
  systemd.services.nixos-upgrade.preStart = ''
    ${pkgs.util-linux}/bin/runuser -u rockboynton -- \
      ${pkgs.python3}/bin/python ${../../scripts/update-flake.py} \
      --nix ${config.nix.package}/bin/nix --flake ${lib.escapeShellArg flakePath}
  '';

  # don't change this
  system.stateVersion = "23.05"; # Did you read the comment?

  # nix.package = pkgs.nixVersions.stable;
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [
      "root"
      "rockboynton"
      "@wheel"
    ];
    substituters = [
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
    ];
    trusted-substituters = [
      "https://hydra.nixos.org/"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "hydra.nixos.org-1:CNHJZBh9K4tP3EKF6FkkgeVYsS3ohTl+oS0Qa8bezVs="
    ];
  };
}
