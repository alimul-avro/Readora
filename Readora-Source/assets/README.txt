Readora currently bundles no image, font or document assets. The UI uses
Material icons and theme colours, and PDFs are opened from the user's own
storage. If you add assets later:

1. Put the files in this directory.
2. Register the folder (or each file) under `flutter: assets:` in pubspec.yaml.
3. Run `flutter pub get` so they are included in Windows and Android builds.

Do not place user PDFs or private test documents in this folder.
