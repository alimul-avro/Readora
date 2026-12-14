# Security Policy

## Signing & Credentials Hygiene

- Android release signing configuration (`android/key.properties`) and keystore files (`*.jks`, `*.keystore`) are excluded via `.gitignore` and must never be committed to source control or bundled into release archives.
- Use `android/key.properties.example` as a template for local signing setup.

## Safe PDF Handling

- Original PDFs are never overwritten without SHA-256 source-fingerprint verification, output PDF structural/outline readback verification, and (on Windows) a timestamped backup in `Readora Backups` with automatic rollback on failure.
- Encrypted and digitally signed PDFs are refused for outline mutation so cryptographic signatures are never invalidated.
- Android uses scoped Storage Access Framework (SAF) URI grants rather than broad external storage permissions.
