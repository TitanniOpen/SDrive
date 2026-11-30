# Third-party components

SDrive source code is GPL-3.0-only. Dependencies retain their own licenses.

| Component | Version | Primary license | Source |
| --- | --- | --- | --- |
| Go | 1.26.11 | BSD-3-Clause | https://go.dev/LICENSE |
| Wails and JS runtime | 3.1.0 | MIT | https://github.com/wailsapp/wails |
| React / React DOM | See package-lock.json | MIT | https://github.com/facebook/react |
| TypeScript | See package-lock.json | Apache-2.0 | https://github.com/microsoft/TypeScript |
| rclone | 1.76.0, rebuilt with Go 1.26.11 | MIT | https://github.com/rclone/rclone/tree/v1.76.0 |
| WinFsp, downloaded automatically | 2.2.26323 | GPLv3 with FOSS exception | https://github.com/winfsp/winfsp/blob/v2.2/License.txt |
| WebView2, downloaded automatically | Evergreen x64, payload pinned in manifest | Microsoft terms, proprietary component | https://developer.microsoft.com/microsoft-edge/webview2/ |
| NSIS, build tool | 3.13 | NSIS / zlib licenses | https://nsis.sourceforge.io/License |

Packaging generates `bin/licenses/` with license/notice texts for Go modules present in the executables and production npm dependencies. `modules.json` records versions, checksums and source URLs. Exact rclone sources are provided in `rclone-source.zip`.

The online package downloads the official WinFsp MSI and WebView2 installer when needed. It includes the full WinFsp license in `licenses/WinFsp-LICENSE.txt`. WebView2 remains a separate component, subject to [Microsoft terms](https://www.microsoft.com/legal/terms-of-use) and [Microsoft privacy policy](https://privacy.microsoft.com/privacystatement), with its own updates. SDrive's GPL license does not apply to WebView2.

`licenses/prerequisites.json` records official addresses and SHA-256 values for both components. Packaging requires valid Authenticode signatures from their publishers. The installer rechecks SHA-256, signature and publisher before executing each component.

The rclone source archive contains the unmodified upstream module. The build applies the overlays in `scripts/engine-overlay`. On Windows it uses `-tags cmount`, `CGO_ENABLED=0` and `-trimpath`, and sets `fs.Version` to `v1.76.0`. The upstream module checksum is `h1:Gabl7KmhxyOXyMtFNA/s6wZ3LZ/2x0NP7xZLNEW3Guo=`.

The Windows build extracts the [MSYS2 NSIS 3.13-2 package](https://packages.msys2.org/package/mingw-w64-x86_64-nsis) without a system installation. SHA-256: `92e4d39fff5acad5c314babc696d85cd94475831a84371bafff59f285a7a9aff`.
