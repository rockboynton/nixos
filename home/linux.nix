{ pkgs, lib, config, inputs, ... }:

let
  nixosConfigDir = "${config.home.homeDirectory}/sources/nixos";
  localPackages = import ../pkgs { inherit pkgs; };
  mkOutOfStoreSymlink = config.lib.file.mkOutOfStoreSymlink;
  setDesktopIdle = pkgs.writeShellScript "set-desktop-idle" ''
    exec ${pkgs.systemd}/bin/busctl --system call org.freedesktop.login1 \
      /org/freedesktop/login1/session/auto org.freedesktop.login1.Session SetIdleHint b "$1"
  '';
  suspendWhenIdle = pkgs.writeShellScript "suspend-when-idle" ''
    state=$(${pkgs.systemd}/bin/systemctl show nixos-upgrade.service --property=ActiveState --value) || exit 1
    case "$state" in
      inactive|failed) exec ${pkgs.systemd}/bin/systemctl suspend ;;
    esac
  '';
in
{
  imports = [
    ./common.nix
    inputs.codex-desktop-linux.homeManagerModules.default
  ];

  programs.codexDesktopLinux.enable = true;

  systemd.user.services = {
    swayidle = {
      Unit = {
        Description = "Idle manager for Niri";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };

      Service = {
        ExecStartPre = "-${setDesktopIdle} false";
        ExecStopPost = "-${setDesktopIdle} false";
        ExecStart = lib.concatStringsSep " " [
          "${lib.getExe pkgs.swayidle} -d"
          "timeout 240 'notify-send --app-name \"Idle Warning\" \"System will lock soon due to inactivity.\"'"
          "timeout 300 'noctalia msg session lock'"
          # Keep the idle hint across a timer wake until the desktop sees activity.
          "timeout 300 '${setDesktopIdle} true'"
          "resume '${setDesktopIdle} false'"
          "timeout 600 'niri msg action power-off-monitors'"
          "resume 'niri msg action power-on-monitors'"
          "timeout 900 '${suspendWhenIdle}'"
          "before-sleep 'noctalia msg session lock'"
        ];
        Restart = "on-failure";
      };

      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
    };
  };

  gtk = {
    enable = true;
    gtk4.theme = config.gtk.theme;
    iconTheme = {
      name = "Adwaita";
      package = pkgs.adwaita-icon-theme;
    };
  };

  home = {
    sessionVariables = {
      NIXOS_OZONE_WL = "1";
      QT_QPA_PLATFORM = "wayland;xcb";
      QT_QPA_PLATFORMTHEME = "gtk3";
    };

    pointerCursor = {
      enable = true;
      name = "Bibata-Modern-Classic";
      package = pkgs.bibata-cursors;
      size = 24;
      x11.enable = true;
      gtk.enable = true;
    };

    file.".config/ghostty/platform".source = mkOutOfStoreSymlink "${nixosConfigDir}/ghostty/linux";

    file.".config/niri/" = {
      source = mkOutOfStoreSymlink "${nixosConfigDir}/niri/";
      recursive = true;
    };

    file.".config/noctalia/" = {
      source = mkOutOfStoreSymlink "${nixosConfigDir}/noctalia/";
      recursive = true;
    };

    packages = with pkgs;
      [
        adwaita-icon-theme
        caprine
        codex
        discord
        element-desktop
        gimp
        google-chrome
        gtk3
        inputs.modeling-app.packages.${pkgs.stdenv.hostPlatform.system}.kcl-language-server
        inputs.zoo-cli.packages.${pkgs.stdenv.hostPlatform.system}.zoo
        localPackages.zoo-design-studio
        nautilus
        nerd-fonts.fira-code
        noctalia
        nwg-look
        pulseaudio
        qmk
        qmk-udev-rules
        spotify
        swayidle
        thunderbird
        usbutils
        wezterm
        wl-clipboard
        wtype
        xwayland-satellite
        zoom-us
      ];
  };

  fonts.fontconfig = {
    enable = true;
    defaultFonts.monospace = [ "FiraCode Nerd Font" ];
  };

  services.udiskie.enable = true;

  programs = {
    # ghostty's nixpkgs package is Linux-only, so this whole module lives
    # here rather than in common.nix (macOS gets Ghostty via Homebrew cask).
    ghostty = {
      enable = true;
      enableFishIntegration = true;
      installBatSyntax = true;
      systemd.enable = true;
    };

    fish.shellAbbrs = {
      start = "sudo systemctl start";
      startu = "systemctl start --user";
      stop = "sudo systemctl stop";
      stopu = "systemctl stop --user";
      restart = "sudo systemctl restart";
      restartu = "systemctl restart --user";
    };
  };
}
