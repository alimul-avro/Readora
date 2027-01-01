# Security Policy

## Signing & Credentials Hygiene

- Android release signing configuration (`android/key.properties`) and keystore files (`*.jks`, `*.keystore`) are excluded via `.gitignore` and must never be committed to source control or bundled into release archives.
- Use `android/key.properties.example` as a template for local signing setup.

## Safe PDF Handling

- Saving never rewrites an original PDF: the change is added to its end after checking that the file is the one that was opened (size, time and hash of both ends). The result is read back, and on failure the file is cut back to what it was. Android providers that cannot add to a file get the whole file, verified by SHA-256.
- Digitally signed PDFs are refused for changes so signatures are never invalidated. So are PDFs whose author forbids changes.
- **Set a password** encrypts the whole PDF with AES-256 (PDF 2.0, revision 6). Passwords are kept in memory until Readora closes and are never stored or logged. Changes saved later are encrypted too. Copies made before stay unprotected, and on Android the app's own cached copy is replaced by the protected one.
- Android uses scoped Storage Access Framework (SAF) URI grants rather than broad external storage permissions.

## Books and updates

- Books are read without running anything in them: scripts and styles are skipped, and nothing is loaded from the internet. A web file shows only pictures from its own folder. Links open only after a question, unless that is turned off.
- Each file of an update is checked against the signed list, whether it is downloaded or taken from the installed version.
- A problem report leaves out the names of files and folders and is sent only by the person.

## App lock and passwords

- The app lock stores only a salted PBKDF2 hash of the PIN. It keeps others out of the app. It does not encrypt PDFs, which other programs can still open.
- To protect a PDF itself, give it a password (AES-256). Readora keeps passwords only in memory.
- Pages that were deleted from a PDF stay inside the file, out of sight, until **Make smaller** writes a new one. Share the smaller PDF when the deleted pages are private.
- Cover pictures are kept in the app's cache. PDFs with a password get none.
