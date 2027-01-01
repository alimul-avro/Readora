# Security Policy

## Signing & Credentials Hygiene

- Android release signing configuration (`android/key.properties`) and keystore files (`*.jks`, `*.keystore`) are excluded via `.gitignore` and must never be committed to source control or bundled into release archives.
- Use `android/key.properties.example` as a template for local signing setup.

## Safe PDF Handling

- Saving never rewrites an original PDF: the change is added to its end after checking that the file is the one that was opened (size, time and hash of both ends). The result is read back, and on failure the file is cut back to what it was. Android providers that cannot add to a file get the whole file, verified by SHA-256.
- Encrypted and digitally signed PDFs are refused for outline mutation so cryptographic signatures are never invalidated.
- Android uses scoped Storage Access Framework (SAF) URI grants rather than broad external storage permissions.
