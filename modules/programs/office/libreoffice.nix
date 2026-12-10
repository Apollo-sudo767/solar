# modules/programs/office/libreoffice.nix
# ============================================================================
# LibreOffice Productivity Suite
# ============================================================================
# Installs LibreOffice (`fresh` or `still` branch on Linux; Homebrew Cask on
# macOS so upstream `unopkg` and Java support are available instead of the
# sandboxed Mac App Store build), Hunspell dictionaries, Microsoft-compatible
# metric fonts (Liberation, Carlito, Caladea), Java JRE for LibreOffice Base
# and Java extensions (such as Zotero), and optional LanguageTool integration.
# Also sets `SAL_USE_VCLPLUGIN` appropriately (`gtk3` on Niri, `qt5`/`kf6` on KDE).
{
  config,
  lib,
  pkgs,
  isDarwin ? pkgs.stdenv.hostPlatform.isDarwin,
  isTotal ? true,
  ...
}:

let
  cfg = config.myFeatures.programs.office.libreoffice;
  useHomebrew = isDarwin && (config.myFeatures.darwin.system.homebrew.enable or false);
  loPkg =
    if isDarwin then
      pkgs.libreoffice-bin or pkgs.libreoffice
    else if cfg.variant == "fresh" then
      pkgs.libreoffice-fresh
    else
      pkgs.libreoffice-still;
in
{
  options.myFeatures.programs.office.libreoffice = {
    enable = lib.mkEnableOption "LibreOffice - The premiere open-source office productivity suite";

    variant = lib.mkOption {
      type = lib.types.enum [
        "fresh"
        "still"
      ];
      default = "fresh";
      description = "LibreOffice release branch: 'fresh' (latest features) or 'still' (stable enterprise).";
    };

    components = {
      writer = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Writer word processor.";
      };
      calc = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Calc spreadsheet processor.";
      };
      impress = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Impress presentation tool.";
      };
      draw = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Draw vector graphics editor.";
      };
      math = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Math formula editor.";
      };
      base = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "LibreOffice Base database frontend.";
      };
    };

    spellcheck = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable Hunspell spellcheckers and dictionaries (en_US, en_GB).";
    };

    enableOfficeFonts = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install office-compatible fonts (Liberation, Carlito, Caladea, FreeFont).";
    };

    enableJava = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable Java JRE support (required for LibreOffice Base relational database engine).";
    };

    enableLanguageTool = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable LanguageTool grammar checker support.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        myFeatures.programs.office.languagetool.enable = lib.mkIf cfg.enableLanguageTool (
          lib.mkDefault true
        );

        environment.systemPackages =
          lib.optional (!useHomebrew) loPkg
          ++ lib.optionals cfg.spellcheck [
            pkgs.hunspell
            pkgs.hunspellDicts.en_US
            pkgs.hunspellDicts.en_GB-large
          ]
          ++ lib.optionals cfg.enableOfficeFonts [
            pkgs.liberation_ttf
            pkgs.carlito
            pkgs.caladea
            pkgs.freefont_ttf
          ]
          ++ lib.optional (cfg.enableJava || cfg.components.base) pkgs.jdk;

        home-manager.users = lib.genAttrs config.myFeatures.core.system.users.usernames (_name: {
          xdg.mimeApps = lib.mkIf (!isDarwin) {
            enable = true;
            defaultApplications = {
              "application/vnd.oasis.opendocument.text" = lib.mkIf cfg.components.writer [
                "libreoffice-writer.desktop"
              ];
              "application/msword" = lib.mkIf cfg.components.writer [ "libreoffice-writer.desktop" ];
              "application/vnd.openxmlformats-officedocument.wordprocessingml.document" =
                lib.mkIf cfg.components.writer
                  [ "libreoffice-writer.desktop" ];

              "application/vnd.oasis.opendocument.spreadsheet" = lib.mkIf cfg.components.calc [
                "libreoffice-calc.desktop"
              ];
              "application/vnd.ms-excel" = lib.mkIf cfg.components.calc [ "libreoffice-calc.desktop" ];
              "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = lib.mkIf cfg.components.calc [
                "libreoffice-calc.desktop"
              ];

              "application/vnd.oasis.opendocument.presentation" = lib.mkIf cfg.components.impress [
                "libreoffice-impress.desktop"
              ];
              "application/vnd.ms-powerpoint" = lib.mkIf cfg.components.impress [ "libreoffice-impress.desktop" ];
              "application/vnd.openxmlformats-officedocument.presentationml.presentation" =
                lib.mkIf cfg.components.impress
                  [ "libreoffice-impress.desktop" ];

              "application/vnd.oasis.opendocument.graphics" = lib.mkIf cfg.components.draw [
                "libreoffice-draw.desktop"
              ];
              "application/vnd.oasis.opendocument.formula" = lib.mkIf cfg.components.math [
                "libreoffice-math.desktop"
              ];
              "application/vnd.oasis.opendocument.database" = lib.mkIf cfg.components.base [
                "libreoffice-base.desktop"
              ];
            };
          };

          home.sessionVariables = lib.mkIf (!isDarwin) {
            SAL_USE_VCLPLUGIN =
              if config.myFeatures.platforms.desktops.niri.enable or false then "gtk3" else "qt5";
          };
        });

        preservation.preserveAt."${config.myFeatures.core.system.preservation.persistentPath}" =
          lib.mkIf (config.myFeatures.core.system.preservation.enable or false && !isDarwin)
            {
              users = lib.genAttrs config.myFeatures.core.system.users.usernames (_name: {
                directories = [
                  ".config/libreoffice"
                ];
              });
            };
      }
      (lib.optionalAttrs isDarwin {
        homebrew.casks = lib.optionals useHomebrew [ "libreoffice" ];

        system.activationScripts.preActivation.text = lib.mkAfter (
          lib.optionalString useHomebrew ''
            # Replace sandboxed Mac App Store LibreOffice (which omits unopkg and
            # Java support) before Homebrew installs the upstream LibreOffice cask.
            if [ -d "/Applications/LibreOffice.app/Contents/_MASReceipt" ]; then
              echo "Removing Mac App Store LibreOffice.app for Homebrew Cask migration..." >&2
              /usr/bin/pkill -x soffice 2>/dev/null || true
              rm -rf "/Applications/LibreOffice.app"
            fi
          ''
          + lib.optionalString (cfg.enableJava || cfg.components.base) ''
            # Expose the Nix-managed JDK bundle in /Library/Java/JavaVirtualMachines
            # so macOS LibreOffice auto-detects Java for Base and Java extensions.
            jdk_bundle="$(/usr/bin/find "${pkgs.jdk}/Library/Java/JavaVirtualMachines" -maxdepth 1 -name '*.jdk' -print -quit 2>/dev/null || true)"
            if [ -n "$jdk_bundle" ]; then
              mkdir -p /Library/Java/JavaVirtualMachines
              ln -sfn "$jdk_bundle" /Library/Java/JavaVirtualMachines/nix-libreoffice-jdk.jdk
            fi
          ''
        );
      })
    ]
  );
}
