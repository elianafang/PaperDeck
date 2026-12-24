<p align="center">
  <img src="brand/PaperDeck.svg" width="88" alt="PaperDeck cat">
</p>
<h1 align="center">PaperDeck</h1>
<p align="center">Track conference and journal submissions in one place.</p>
<p align="center">
  <a href="https://paperdeck.pilab.work/en/">Interactive demo</a> ·
  <a href="https://github.com/elianafang/PaperDeck/releases">Downloads</a> ·
  <a href="https://paperdeck.pilab.work/poster/?lang=en">Watch the video</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="docs/BUILD.md">Build from source</a>
</p>

<p align="center"><img src="docs/preview.png" width="500" alt="The interactive demo showing sample CVPR, ACL ARR, IEEE and Elsevier submissions"></p>

PaperDeck brings your review scores, author roles, decisions and upcoming deadlines together. Open a venue to check individual papers, or filter the list to see where you're first, second, corresponding or last author.

## Get started

| Platform | Install | Coverage |
| --- | --- | --- |
| macOS 15+ | [Universal ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.14/PaperDeck-1.2.14-mac.zip) | Resizable desktop widget, compact view and portal refresh |
| Windows 10/11 | [x64 ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.14/PaperDeck-1.2.14-windows-x64.zip) | Extract the entire folder. Requires .NET Framework 4.8 and WebView2 |
| Android 8+ | [APK](https://github.com/elianafang/PaperDeck/releases/download/v1.2.14/PaperDeck-1.2.14-android.apk) | Android System WebView and refresh while active |
| iPhone / iPad | [Native project](clients/ios) · in development | App, Safari extension and Home Screen widget. Simulator validation pending |
| WeChat Mini Program | [Source](clients/wechat) · in development | Import a local snapshot to browse, filter and mark submissions |

The macOS beta is not notarized by Apple. The Windows executables do not have an Authenticode signature. Check the [release checksums](https://github.com/elianafang/PaperDeck/releases/download/v1.2.14/SHA256SUMS) before installing.

1. Enter your publishing name. Add spelling variants separated by commas.
2. Connect OpenReview or IEEE on a supported client. Use a tracking link for Elsevier. Complete any verification on the official site.
3. Refresh to see changes. Adjust corresponding-author labels per paper and choose the conference time zone in settings.

## What you can track

- **Conferences.** Show OpenReview ratings, ACL ARR overall assessments, and rebuttal and notification dates for supported cycles. Conference dates default to Anywhere on Earth (UTC−12).
- **Journals.** View IEEE and Elsevier status and manuscript numbers. Narrow layouts hide long journal names.
- **Resubmissions.** Rejected and withdrawn attempts stay in history. When multiple active submissions have the same title, PaperDeck uses the latest submission day if all dates are known. It favors an acceptance when dates are missing or tied. You can choose which submission counts or count distinct papers separately.

The old iOS web app has been retired. Existing users can [recover local backups](https://paperdeck.pilab.work/app/) from the original browser profile. The iOS and WeChat projects have no public install yet. Check official calls and submission portals for deadlines and final decisions.

## Moving between devices

On macOS, open the menu bar cat and export a portable backup. Windows and Android can import the JSON from settings. Backups contain manuscript details and may contain notes. Keep them private. [Encrypted transfer](clients/sync-lab) is an offline experiment with fictional data.

## Privacy and development

PaperDeck keeps its records on each device. Devices do not share a cloud account. The macOS client can encrypt saved credentials with an app password. Windows uses DPAPI and Android uses Android Keystore. Portal sign-ins go to the corresponding provider. Software update checks and voluntary feedback use separate services.

Start with the [build and test guide](docs/BUILD.md). Please use fictional records in [issues](https://github.com/elianafang/PaperDeck/issues) and pull requests. See [SECURITY.md](SECURITY.md) before sharing diagnostics.

## License

Source code and documentation are available under the [MIT License](LICENSE). See [BRANDING.md](BRANDING.md) for the separate treatment of the PaperDeck name, cat artwork and icons. Third-party components retain their own licenses.
