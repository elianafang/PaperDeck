<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><a href="https://paperdeck.pilab.work/en/"><img src="brand/PaperDeck.svg" width="96" alt="PaperDeck"></a></p>
<h1 align="center">PaperDeck</h1>
<p align="center">
  <strong>Your submissions at a glance.</strong><br>
  Track review scores, journal status and upcoming rebuttal deadlines in one place.
</p>
<p align="center"><b>OpenReview</b> &nbsp; · &nbsp; <b>IEEE Research Exchange</b> &nbsp; · &nbsp; <b>Elsevier</b> &nbsp; · &nbsp; <b>Springer Nature</b></p>
<p align="center">
  <a href="https://github.com/elianafang/PaperDeck/releases/latest"><strong>Download</strong></a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/en/">Try the demo</a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/poster/?lang=en">▶ Watch the 38-second tour</a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/feedback/">Feedback</a>
</p>

| A quick look on your Mac | Filter by venue and author role |
| :---: | :---: |
| <a href="https://paperdeck.pilab.work/poster/?lang=en"><img src="docs/desktop-en.gif" width="410" alt="Four windows slide aside to show the compact submission widget, then return"></a> | <a href="https://paperdeck.pilab.work/en/"><img src="docs/overview-en.png" width="410" alt="Demo dashboard grouping nine pending and three accepted papers by source"></a> |

<p align="center"><a href="#download">Download</a> · <a href="#quick-start">Quick start</a> · <a href="#read-the-dashboard">Dashboard</a> · <a href="#resubmissions">Resubmissions</a> · <a href="#faq">FAQ</a> · <a href="#contributing">Contributing</a></p>

**Try it before installing.** In the [interactive demo](https://paperdeck.pilab.work/en/), select **First author** and expand **ACL ARR** to compare scores. The demo uses fictional papers and requires no sign-in.

## Download

[**v1.2.20**](https://github.com/elianafang/PaperDeck/releases/tag/v1.2.20) adds Notification Center widgets on macOS. Choose and reorder papers, compare color-coded review scores and see the total at a glance. Windows and Android share the new version number. [All releases](https://github.com/elianafang/PaperDeck/releases).

| System | Package | Installation |
| --- | --- | --- |
| macOS 15+ | [Universal ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-mac.zip) | Unzip, drag PaperDeck into Applications and open it. Supports Apple silicon and Intel. |
| Windows 10 / 11 | [x64 ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-windows-x64.zip) | Extract the whole folder and run `PaperDeck.exe`. Keep its neighboring files in place. Requires .NET Framework 4.8 and WebView2. |
| Android 8+ | [APK](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-android.apk) | Open the APK and follow the installer prompts. Requires Android System WebView. |

> The macOS beta has not been notarized by Apple. The Windows executables lack an Authenticode signature. Check the download source and compare the file with [SHA256SUMS](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/SHA256SUMS) before installing. Choose your platform in the [installation walkthrough](https://paperdeck.pilab.work/en/#install).

**In development · no public install yet**

- [iPhone and iPad](clients/ios) — Native app, Safari extension and Home Screen widget. A simulator build is available from source. App Store distribution is pending. Former web app users can [recover a local backup](https://paperdeck.pilab.work/app/) in the original browser profile.
- [WeChat Mini Program](clients/wechat) — Preview changes in a backup, choose which records to merge, filter papers and mark corresponding authors. It reads local snapshots only and cannot sign in to a submission portal.

## Quick start

1. **Enter your publishing name.** On Mac, click the menu bar cat and open Preferences (首选项). On Windows and Android, use **··· → Settings and backup** (设置与备份). Separate name variants with commas, for example `Lin Chen, Chen Lin`.
2. **Connect the sources you use.** On Mac, select Keychain Auto Sign-In (钥匙串自动登录) and Refresh at Launch (启动刷新) for the accounts you want to use, then save. For manual sign-in, click ↗. On Windows and Android, open ⋯ and choose a platform under automatic sign-in and refresh. You can track journals without connecting a conference account.
3. **Select ↻ to refresh.** Expand a venue to see individual papers. Each source reports its own refresh result. Check its timestamp to see how recent the data is.

| Source | How to connect | What to look for |
| --- | --- | --- |
| OpenReview | Sign in with your author account | Supported venues and cycles, submission IDs, review scores and decisions |
| IEEE Research Exchange | Sign in with your IEEE account | Journal, manuscript ID and editorial status. The reader tries to set publication, submission status and author role to **All** to include coauthored papers. |
| Springer Nature (experimental) | Connect in account settings or sign in via the official site and refresh | Reads titles, journals, status and available IDs and dates from [Your research → Submitted](https://support.springernature.com/en/support/solutions/articles/6000228447) for submitting or corresponding authors. Tested with offline fixtures only. |
| Elsevier | Copy the full **Track your submission** link from the journal email. On Mac, open **Submission Platforms (投稿平台)** using the four-square icon and choose Elsevier. | The status of the manuscript identified by that link. Each manuscript has its own link. |

**On a Mac**, drag the bottom-right corner to resize the widget. Click the top-left control for a translucent overview. With *Click wallpaper to reveal desktop* enabled in macOS, click the wallpaper to check your submissions, then click again to restore your windows.

**Mac widgets** · Use the menu bar cat to show or hide the desktop panel. In Notification Center, choose Edit Widgets and search for PaperDeck. Add **Overview (投稿总览)** for counts or **Details (投稿明细)** for titles, manuscript numbers, scores and statuses. Click either card to search pending and accepted papers. Use **选择稿件** to pick and reorder papers. Medium cards show the first two and large cards show up to five. Right-click a card to remove it. The desktop panel is independent.

## Read the dashboard

[![Expanded ACL ARR and IEEE examples with ratings, a crossed-out submission and journal status](docs/details-en.png)](https://paperdeck.pilab.work/en/)

- **Conference scores.** Compare the mean rating with individual **Overall Assessment** scores for ACL ARR. A meta-review alone does not indicate conference acceptance.
- **Deadlines.** Look under each supported venue for the **Rebuttal** window and **Notification** date. The default is Anywhere on Earth (UTC−12). Choose your system time zone or another region in settings. Dates without a published time zone stay as listed. Confirm deadlines and decisions with the organizer.
- **Journal progress.** Look for a manuscript number and stages such as *With Editor* and *Under Review*. Narrow views keep the manuscript ID visible.
- **Author roles.** Filter by 🔴 first, 🟡 second, 🟢 corresponding or 🟢 last author. Corresponding and last author have separate filters. Roles can overlap, so their counts can add up to more than the paper total. Use **自定义通讯规则** in settings to mark corresponding authorship paper by paper.

## Resubmissions

Suppose a conference declines your paper and you send it to a journal. PaperDeck keeps both entries, crosses out the conference submission and counts only the journal submission as pending.

| Situation | How it counts |
| --- | --- |
| Rejected or withdrawn | Remains in history and contributes nothing to the total |
| Several pending or accepted submissions share a title | The latest day wins when every date is available. An acceptance takes priority if dates tie or are missing. |
| Different papers happen to share a title | You can count them separately |
| The title changed substantially between attempts | Matching may miss the connection. Check the original records. |

**To correct a match**, right-click a paper on Mac. Count only this attempt (只统计这次投稿), count the papers separately (分开统计), or return to automatic matching (恢复自动识别). Windows and Android offer the same choices under **同题投稿** in settings. A new or closed attempt triggers a fresh evaluation of the group.

## FAQ

<details>
<summary><strong>Do I need to sign in every time?</strong></summary>

In Preferences, unlock saved accounts, select Keychain Auto Sign-In and Refresh at Launch for the desired platforms, then save. PaperDeck reuses your session first. If it expires while your Mac is unlocked, PaperDeck tries to sign you in. On Windows and Android, use the ⋯ menu to save an account for automatic sign-in. Complete additional verification on the official site.

On Mac, opening the account list shows account names and masks passwords. Use the eye to reveal a password or click the mask to edit it. Enter your **PaperDeck app password** (at least four characters) to unlock password controls until Preferences closes. Account names are stored separately in a local owner-only file. Passwords remain encrypted. Keychain Auto Sign-In is preselected for new users. Existing settings are preserved. Keychain protects a separate local sign-in key. If a new build loses access, unlock and save your accounts again. Keep your app password safe.

</details>

<details>
<summary><strong>Why are my conference results current but my journal data looks old?</strong></summary>

Read the message for that journal source. If the portal has limited requests, wait until the retry time and refresh again. For Elsevier, check that the original tracking link still opens. PaperDeck can only display information the portal has made available to you.

</details>

<details>
<summary><strong>How often does PaperDeck refresh papers and check for updates?</strong></summary>

On Mac, background refresh runs hourly by default while the app is running and your session is unlocked. It catches up once after sleep. In Preferences, you can change refresh and automatic software updates without an app password. Viewing account names does not require unlocking.

New Windows and Android installations refresh configured sources every hour. Existing intervals are preserved. Choose 15, 30, 60 or 120 minutes, or switch to manual refresh. Android refreshes in the foreground and checks for overdue work when you return.

The three released clients check for software updates at launch and every 12 hours. On Mac, right-click **Check for updates** to manage automatic installation. Windows and Android expose this option in settings. Android may ask you to confirm installation.

</details>

<details>
<summary><strong>How do I move my papers to a new device?</strong></summary>

On Mac, click the menu bar cat and select **导出跨端投稿备份**. On Windows or Android, open **设置与备份**, paste the JSON and select **合并导入**. Back up the destination first. Matching record IDs can be overwritten.

The Mac export excludes passwords and tracking links. It contains manuscript titles, authors, scores and decisions, so transfer it privately. Connect the accounts again on the new device. Each device keeps its own records. [Encrypted sync](clients/sync-lab) is an offline experiment using fictional records.

</details>

## Privacy and feedback

Sign-in requests go to the relevant portal. For saved credentials, macOS uses your app password, Windows uses DPAPI and Android uses Android Keystore. Treat manuscript backups and Elsevier tracking links as private.

- [Suggest a feature](https://paperdeck.pilab.work/feedback/). For a new portal, include its name and the statuses you want to see. Web3Forms receives and forwards feedback.
- [Report a bug](https://github.com/elianafang/PaperDeck/issues). Include your OS, app version, steps to reproduce and what happened. Use fictional papers.
- [Report a security concern](SECURITY.md). Keep passwords, verification codes, cookies, tracking links, backups and unpublished manuscripts out of public reports.

## Contributing

Start with the [build and test guide](docs/BUILD.md). To try a website change, run these commands from the repository root, then open the [local English demo](http://127.0.0.1:8000/en/).

```sh
python3 -B tools/prepare-web.py
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

| Area | Start here |
| --- | --- |
| Clients | [macOS](source) · [Windows](clients/windows) · [Android](clients/android) · [iOS](clients/ios) · [WeChat](clients/wechat) |
| Data and behavior | [Shared views and model](clients/shared) · [Automatic refresh](clients/auto) · [Test fixtures](clients/tests) |
| Website and translations | [Interactive demo](site) · [Locale files](locales) |

Code and documentation use the [MIT License](LICENSE). The PaperDeck name, cat artwork, icons and promotional assets have [separate branding terms](BRANDING.md). Third-party components retain their own licenses.
