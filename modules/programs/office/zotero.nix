# modules/programs/office/zotero.nix
#
# Configures the Zotero reference manager, Better BibTeX extension provisioning,
# and optional default PDF reader associations across Linux and macOS.
{
  config,
  lib,
  pkgs,
  inputs,
  isDarwin,
  isStable ? false,
  ...
}:

let
  cfg = config.myFeatures.programs.office.zotero;
  loCfg = config.myFeatures.programs.office.libreoffice or { enable = false; };
  installLoPlugin = cfg.gui && cfg.libreofficeIntegration && (loCfg.enable or false);

  inherit (pkgs) zotero;

  # Derive Better BibTeX plugin (.xpi) for Zotero citekey generation & auto-export
  betterBibtexXpi = pkgs.fetchurl {
    url = "https://github.com/retorquere/zotero-better-bibtex/releases/download/v9.0.63/zotero-better-bibtex-9.0.63.xpi";
    hash = "sha256-Ok0IDslBU6jCS/gnVonF+UbZnjFLauD6tQYNaXD1Y4g=";
  };
in
{
  options.myFeatures.programs.office.zotero = {
    enable = lib.mkEnableOption "Zotero desktop reference manager & PDF assistant";
    gui = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to install the Zotero GUI client application.";
    };
    defaultPdf = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Set Zotero as the default application for opening PDF files.";
    };
    betterBibtex = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable Better BibTeX plugin support for static citekey generation and auto-export.";
    };
    connector = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable browser Zotero Connector extension for one-click web source & DOI capture.";
    };
    libreofficeIntegration = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Automatically install Zotero's bundled LibreOffice plugin (.oxt) when LibreOffice is enabled.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.optionalAttrs (!isDarwin) {
        environment.systemPackages = lib.optional cfg.gui zotero;

        # Zotero 10 on Linux depends on firefox-esr-140-bin-unwrapped, which reached EOL
        # on 2026-10-13. Permit it while Zotero GUI is enabled so evaluation succeeds.
        nixpkgs.config.permittedInsecurePackages = lib.optional cfg.gui "firefox-esr-140-bin-unwrapped-140.17.0esr";

        preservation.preserveAt."${config.myFeatures.core.system.preservation.persistentPath}" =
          lib.mkIf config.myFeatures.core.system.preservation.enable
            {
              users = lib.genAttrs config.myFeatures.core.system.users.usernames (_name: {
                directories = [
                  ".zotero"
                  "Zotero"
                  ".config/zotero"
                ];
              });
            };
      })
      (lib.optionalAttrs isDarwin {
        homebrew.casks = lib.optional cfg.gui "zotero";
      })
      {
        home-manager.sharedModules = [
          ({ config, ... }: {
            home.file = lib.mkMerge [
              (lib.mkIf (cfg.gui && cfg.betterBibtex) {
                "Downloads/zotero-better-bibtex.xpi".source = betterBibtexXpi;
              })
            ];

            home.activation.linkZoteroPlugins = lib.mkIf (cfg.gui && cfg.betterBibtex) (
              config.lib.dag.entryAfter [ "writeBoundary" ] ''
                ${
                  if isDarwin then
                    ''
                      zpath="$HOME/Library/Application Support/Zotero/Profiles"
                    ''
                  else
                    ''
                      zpath="$HOME/.zotero/zotero"
                    ''
                }
                if [ -d "$zpath" ]; then
                  for profile in "$zpath"/*/; do
                    if [ -d "$profile" ]; then
                      mkdir -p "$profile/extensions"
                      if [ -L "$profile/extensions/better-bibtex@iris-advies.com.xpi" ]; then
                        rm -f "$profile/extensions/better-bibtex@iris-advies.com.xpi"
                      fi
                      cp -f "${betterBibtexXpi}" "$profile/extensions/better-bibtex@iris-advies.com.xpi"
                      chmod 644 "$profile/extensions/better-bibtex@iris-advies.com.xpi"
                      touch "$profile/user.js"
                      if ! grep -q "extensions.autoDisableScopes" "$profile/user.js"; then
                        printf '\nuser_pref("extensions.autoDisableScopes", 0);\nuser_pref("extensions.enabledScopes", 15);\nuser_pref("xpinstall.signatures.required", false);\nuser_pref("extensions.experiments.enabled", true);\n' >> "$profile/user.js"
                      fi
                    fi
                  done
                fi
              ''
            );

            home.activation.installZoteroLibreOfficePlugin = lib.mkIf installLoPlugin (
              config.lib.dag.entryAfter [ "writeBoundary" ] ''
                if [ -z "''${DRY_RUN:-}" ]; then
                  ${
                    if isDarwin then
                      ''
                        unopkg=""
                        if [ -x "/Applications/LibreOffice.app/Contents/MacOS/unopkg" ]; then
                          unopkg="/Applications/LibreOffice.app/Contents/MacOS/unopkg"
                        elif [ -x "/Applications/Nix Apps/LibreOffice.app/Contents/MacOS/unopkg" ]; then
                          unopkg="/Applications/Nix Apps/LibreOffice.app/Contents/MacOS/unopkg"
                        fi
                        oxt="/Applications/Zotero.app/Contents/Resources/integration/libreoffice/Zotero_LibreOffice_Integration.oxt"
                        lo_running() { /usr/bin/pgrep -x soffice >/dev/null 2>&1; }
                      ''
                    else
                      ''
                        unopkg="${
                          if (loCfg.variant or "fresh") == "fresh" then pkgs.libreoffice-fresh else pkgs.libreoffice-still
                        }/bin/unopkg"
                        oxt="$(find -L "${zotero}" -name 'Zotero_LibreOffice_Integration.oxt' -print -quit 2>/dev/null || true)"
                        lo_running() { ${pkgs.procps}/bin/pgrep -x soffice.bin >/dev/null 2>&1; }
                      ''
                  }
                  if [ -x "$unopkg" ] && [ -f "$oxt" ]; then
                    if lo_running; then
                      echo "LibreOffice is running; skipping Zotero LibreOffice plugin install until LibreOffice is closed." >&2
                    else
                      oxt_version="$(${pkgs.unzip}/bin/unzip -p "$oxt" description.xml 2>/dev/null | sed -n 's/.*<version value="\([^"]*\)".*/\1/p' | head -n1)"
                      installed_info="$("$unopkg" list 2>/dev/null || true)"
                      if [ -z "$oxt_version" ] || ! printf '%s\n' "$installed_info" | grep -A3 -F "Identifier: org.Zotero.integration.openoffice" | grep -q "Version: $oxt_version"; then
                        echo "Installing Zotero LibreOffice Integration ($oxt_version)..." >&2
                        "$unopkg" add --force "$oxt" || echo "Warning: Failed to install Zotero LibreOffice plugin via unopkg." >&2
                      fi
                    fi
                  fi
                fi
              ''
            );

            xdg.mimeApps = lib.mkIf (!isDarwin && cfg.gui && cfg.defaultPdf) {
              enable = true;
              defaultApplications = {
                "application/pdf" = [ "zotero.desktop" ];
                "application/x-pdf" = [ "zotero.desktop" ];
              };
            };
          })
        ];
      }
    ]
  );
}
