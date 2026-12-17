# Branding and naming

This repository is an independent, unofficial Flutter reimplementation of the
Antigravity agent app's interaction model. It is not produced, endorsed or
supported by Google or any other vendor.

## What that means in practice

- "Antigravity" is used descriptively, to say what the app is modelled on. Do
  not use the name or logo to imply affiliation.
- The icon and desktop entry in `packaging/` are original assets for this
  project. Do not replace them with vendor artwork.
- The bundle name, application id and data directory are this project's own
  (`antigravity_flutter`), so it can coexist with the real app.
- Release notes and the About screen state that this is a clone/remake, not the
  official application.

## Renaming for a distribution

If you fork and ship under a different name, change these in one pass:

1. `pubspec.yaml` `name` (and the Dart package imports if you rename it).
2. `packaging/antigravity.desktop` — `Name`, `Exec`, `Icon`, `StartupWMClass`.
3. `tool/package_linux.sh` — bundle and package names.
4. `packaging/install.sh` — default prefix and the `bin/` symlink.
5. `tool/uninstall.sh` — the paths it removes.
6. `lib/core/models/models.dart` `kAppVersion` stays; the app name string in
   `hub_settings.dart` and the window title in `lib/main.dart`.
7. `docs/privacy.md` data locations, and the support-bundle file prefix.

## Trademark review

Before a public binary release, have counsel review the final name, icon and
store listing. This file is a checklist, not legal advice.
