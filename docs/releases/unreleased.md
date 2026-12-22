# Unreleased

### Improved

- Completed Spanish, French, German, Italian and Simplified Chinese translations for appearance settings, disconnection notices and local file cache recovery.

### Fixed

- Saving changes in Configuration immediately after customizing the app no longer restores the previous theme or other appearance settings.

### Security and dependency updates

- SDrive and its storage engine now use Go 1.26.12. The update fixes an issue that could expose HTTPS requests to a configured HTTPS proxy.
- Updated rclone to 1.76.1 with fixes for handling remote configuration values and local file paths.

### Installer and build

- Updated the Microsoft WebView2 Evergreen installer used when the runtime is missing. The installer still verifies the download checksum and Microsoft signature before installation.
