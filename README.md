<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><img src="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@v1.3.0/brand/PaperDeck.svg" width="96" alt="PaperDeck"></p>
<h1 align="center">PaperDeck</h1>
<p align="center">
  <strong>Your submissions at a glance.</strong><br>
  Refresh once to see conference scores, rebuttal deadlines and journal updates.
</p>
<p align="center">
  <img src="https://img.shields.io/badge/Conference-OpenReview-007ec6" alt="Conference OpenReview" height="20">
  <img src="https://img.shields.io/badge/Preview-CMT-5360ab" alt="Microsoft CMT (preview)" height="20">
  <img src="https://img.shields.io/badge/Journal-IEEE-0969a8" alt="Journal IEEE" height="20">
  <img src="https://img.shields.io/badge/Journal-Elsevier-e46b21" alt="Journal Elsevier" height="20">
  <img src="https://img.shields.io/badge/Beta-Springer%20Nature-00867e" alt="Beta Springer Nature" height="20">
  <img src="https://img.shields.io/badge/Beta-Taylor%20%26%20Francis-2a6f97" alt="Beta Taylor &amp; Francis" height="20">
  <img src="https://img.shields.io/badge/Beta-Wiley-7654a7" alt="Beta Wiley" height="20">
  <img src="https://img.shields.io/badge/Beta-Frontiers-258559" alt="Beta Frontiers" height="20">
  <img src="https://img.shields.io/badge/Beta-BMJ-1564ad" alt="Beta BMJ" height="20">
  <img src="https://img.shields.io/badge/Beta-ScholarOne-5664b9" alt="Beta ScholarOne" height="20">
  <br>
  <img src="https://img.shields.io/github/v/release/elianafang/PaperDeck?label=Release&amp;color=007ec6" alt="Release" height="20">
  <img src="https://img.shields.io/badge/macOS-15%2B-1680ba" alt="macOS 15+" height="20">
  <img src="https://img.shields.io/badge/Windows-10%20%C2%B7%2011%20x64-0078d4" alt="Windows 10 · 11 x64" height="20">
  <img src="https://img.shields.io/badge/Android-8%2B-43a047" alt="Android 8+" height="20">
  <img src="https://img.shields.io/badge/Linux-Preview-545b6d" alt="Linux preview" height="20">
  <img src="https://img.shields.io/badge/License-MIT-67a71b" alt="License MIT" height="20">
</p>
<p align="center">
  <a href="https://paperdeck.pilab.work/en/"><img src="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@main/docs/actions/download-en.svg" alt="Download" height="40"></a>
  <a href="https://paperdeck.pilab.work/poster/?lang=en"><img src="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@main/docs/actions/promo-en.svg" alt="Promo video" height="40"></a>
  <a href="https://paperdeck.pilab.work/feedback/"><img src="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@main/docs/actions/feedback-en.svg" alt="Feedback" height="40"></a>
</p>

<p align="center">
  <a href="https://paperdeck.pilab.work/poster/?lang=en">
    <picture>
      <source type="image/webp" srcset="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@1ab762d4ec379b69f5ad3a1afe1ff9cf3263fafc/docs/paperdeck-wide-en.webp">
      <img src="https://cdn.jsdelivr.net/gh/elianafang/PaperDeck@e0dfa683fce1bdc9ed65d8bc16649537681edebe/docs/paperdeck-wide-en.gif" width="1024" alt="PaperDeck tracks six platforms on macOS. Switch accounts, filter by author role, check review scores and see an acceptance alert in Notification Center.">
    </picture>
  </a>
</p>

<p align="center"><em>Click the preview to watch the full PaperDeck demo.</em></p>

## 📦 Download and install

**1.3.0** opens the right account from sign-in prompts on Windows, Android and Linux. On Mac, PaperDeck can retry temporary service and network errors in the background.

| System | Download | Installation |
| --- | --- | --- |
| macOS 15+ | [Universal ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/PaperDeck-1.3.0-mac.zip) | Unzip, drag PaperDeck into Applications and open it. Supports Apple silicon and Intel. |
| Windows 10 / 11 | [x64 ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/PaperDeck-1.3.0-windows-x64.zip) | Extract the entire folder and run `PaperDeck.exe`. Keep the other files alongside it. Requires .NET Framework 4.8 and WebView2. |
| Android 8+ | [APK](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/PaperDeck-1.3.0-android.apk) | Open the APK and follow the prompts. Requires Android System WebView. |
| Linux (preview) | [DEB](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/PaperDeck-1.3.0-linux-all.deb) · [tar.gz](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/PaperDeck-1.3.0-linux-all.tar.gz) | Tested on Debian 13 ARM64. See [dependencies and setup](clients/linux/README.md). |

> **Verify your download before installing.** Apple has not notarized the Mac beta. The Windows executables lack Authenticode signatures. Check the source and compare the file against [SHA256SUMS](https://github.com/elianafang/PaperDeck/releases/download/v1.3.0/SHA256SUMS). See the [installation walkthrough](https://paperdeck.pilab.work/en/#install) for platform-specific steps.

**PaperDeck for iOS and the WeChat Mini Program are still in development.** Former web app users can [recover a local backup](https://paperdeck.pilab.work/app/) in their original browser profile.

## 🚀 Quick start

1. **Enter your publishing name.** On Mac, click the menu bar cat and open Preferences (首选项). On Windows and Android, choose **··· → Settings and backup** (设置与备份). Separate name variants with commas, e.g. `Lin Chen, Chen Lin`.
2. **Connect the platforms you use.** On Mac, click the four-square **Submission Platforms** icon (投稿平台). On Windows and Android, open **···**.
3. **Click ↻ to refresh.** Expand a conference or journal to see its papers. Each platform reports its own refresh result and timestamp.

| Platform | How to connect | What you can track |
| --- | --- | --- |
| OpenReview | Sign in with your author account. | Supported conferences and cycles, submission IDs, review scores and decisions. |
| Microsoft CMT (preview) | Sign in and read submissions from My Conferences. Add more accounts in settings. | View papers and statuses from each conference’s Author Console. |
| IEEE | Sign in with your IEEE account. | Track My Manuscripts in IEEE Publishing Portal. If a background refresh requires verification, open the portal to complete it. |
| Elsevier | Enter the manuscript number, including any revision suffix, and the corresponding author’s last and first names. Look up legacy UUID entries once by number. | With automatic rechecks enabled, Mac and Windows check active papers while running. Android catches up when you return to the app. Complete any verification on the official page. |
| Taylor & Francis and Wiley (experimental) | Save your platform credentials or authorize ORCID on the official site. | Mac tries to read the author dashboard on return. On Windows and Android, select **Read submissions**. Keep your ORCID password on the ORCID site. |
| Springer Nature (experimental) | Sign in to access **Your research → Submitted**. | Titles, journals, status and any IDs and dates visible to the submitting or corresponding author. Tested with simulated papers only. |
| Frontiers (preview) | Sign in with one or more Frontiers accounts. | Track papers, journals and review stages from My Submissions. |
| BMJ (preview) | Enter a manuscript ID in Where Is My Paper? or authorize ORCID on the official site. | Look up one article or view your authorized submission history. |
| ScholarOne (preview) | Select a journal and sign in on its official site. | View status, revisions, review rounds, reviewer counts and dates when available. |

## ❓ FAQ

<details>
<summary><strong>What should I do if a refresh fails?</strong></summary>

On Windows, Android and Linux, click the sign-in or verification prompt at the bottom. If another account is refreshing, the site opens when that read finishes. You can cancel the wait. Sign in or complete verification, return to the author list and choose **读取投稿** to import submissions. Closing the window keeps the reminder.

On Mac, expand refresh details to see the error and next retry time. With hourly background refresh enabled, PaperDeck retries temporary service and network errors up to three times, waiting at least 1, 3 and 10 minutes respectively. These retries stop for sign-in, verification or rate limits.

</details>

<details>
<summary><strong>How do I remove old submissions in bulk?</strong></summary>

On Mac, choose **清理无效稿件** in the menu bar or click the trash icon beside the history count. On Windows, Android and Linux, use History or Settings. The dashboard action covers the current list. The menu or Settings action covers all accounts on this device.

Crossed-out entries, including rejected papers, withdrawals and earlier submissions, start selected. Uncheck any you want to keep. Temporarily removed entries can return when you sync, look them up or import them again. Confirm permanent removal to skip them on this device in the future. Neither action withdraws a paper from a conference or journal.

</details>

<details>
<summary><strong>How do I connect a ScholarOne journal?</strong></summary>

Choose ScholarOne and select The BMJ, BMJ Open, BMJ Case Reports, Heart, Thorax or Gut. For other journals, enter the journal’s home page on `mc.manuscriptcentral.com` without session parameters.

Sign in to each journal, open **Author → Submitted Manuscripts** and choose **Read submissions**. Import one page at a time. Refresh reuses an active session. Sign in again if it expires. Previously imported papers stay on the dashboard when a page omits them.

Revisions such as R1 and R2 count as one paper within a journal. Review rounds are read separately. A dash means no count was provided. An explicit zero stays zero. Tested with simulated author pages. Journal layouts may vary.

</details>

<details>
<summary><strong>How do I add accounts and resize text?</strong></summary>

In Mac preferences, open the account menu next to a platform. On Windows or Android, find the platform in Settings. Add accounts for OpenReview, CMT, Frontiers, IEEE, Springer Nature, Taylor & Francis or Wiley, then view all submissions together or filter by account.

Choose a text size from 80% to 150% in Preferences on Mac or Settings on Windows and Android. The default is 100%.

</details>

<details>
<summary><strong>How do I get submission alerts?</strong></summary>

Enable alerts in Preferences and allow macOS notifications. After the initial import, successful refreshes can alert you to new submissions and changes in status or scores. PaperDeck compares submitted reviews on OpenReview and invited, accepted and completed counts on Elsevier when available in both snapshots. Changes are grouped by paper and titles stay private.

On Windows and Android, turn on alerts in the Elsevier settings and allow system notifications. After the first import, you can receive alerts for new papers and changes in status or available review counts.

</details>

<details>
<summary><strong>Do I need to sign in every time?</strong></summary>

PaperDeck reuses your session first. When it expires, PaperDeck can try signing in again. Complete any CAPTCHA or additional verification on the official site.

- **Mac** — In Preferences, open **查看或修改账号**, enable Keychain Auto Sign-In (钥匙串自动登录) and Refresh at Launch (启动刷新) for the relevant accounts, then save. PaperDeck can then try signing in while your Mac is unlocked. Keychain Auto Sign-In defaults to on for new users. Existing settings are preserved. If **恢复自动登录** (Restore Auto Sign-In) appears after upgrading, click it, enter your PaperDeck app password once, then choose **恢复并刷新** (Restore and Refresh).
- **Windows and Android** — Open **··· → 自动登录与刷新** and save the relevant platform account.

</details>

<details>
<summary><strong>Why did my conferences refresh while my journal data stayed the same?</strong></summary>

Check the last update time and any messages from the platform. If requests are rate-limited, wait until the indicated retry time. Elsevier rechecks use a saved result page. Resume verification if interrupted, or repeat the lookup if the page has expired. PaperDeck can only show reviews and decisions the platform has made available to you.

</details>

<details>
<summary><strong>Does a resubmission count twice?</strong></summary>

If a conference rejects your paper and you submit it to a journal, PaperDeck crosses out the conference entry and counts the journal submission. Rejected and withdrawn submissions remain in your history and do not count toward the total.

For pending or accepted papers with the same title, PaperDeck uses the most recent date when all dates are available. An acceptance takes priority if dates tie or are missing. A major title change can prevent a match.

To correct a match, right-click the paper on Mac or open **同题投稿** in settings on Windows or Android. You can count only this submission, count papers separately or restore automatic matching.

</details>

<details>
<summary><strong>How often does PaperDeck refresh submissions and check for software updates?</strong></summary>

- **Submissions** — Mac refreshes hourly by default and catches up once after sleep or screen lock. Windows and Android default to hourly on new installs. You can choose 15, 30, 60 or 120 minutes, or refresh manually. Android refreshes in the foreground and catches up when you return.
- **Software** — All three clients check at launch and every 12 hours. Manage automatic installation in Preferences on Mac or in settings on Windows and Android. Android may ask you to confirm installation.

</details>

<details>
<summary><strong>How does PaperDeck protect my account and privacy?</strong></summary>

Sign-in requests go to the relevant submission platform. Mac encrypts saved credentials with your PaperDeck app password. Windows uses DPAPI and Android uses Android Keystore.

On Mac, account names are also stored in a local file readable only by your user account. You can check names without unlocking. Passwords stay masked. Click the eye to reveal a password or click the mask to edit it. Enter your app password (at least four characters) when prompted. Closing Preferences locks the controls again.

With Keychain Auto Sign-In enabled, the Mac keychain protects a separate sign-in key. Your app password stays out of the keychain. Keep manuscript backups private.

</details>

<details>
<summary><strong>How do I switch devices? Does my backup include passwords?</strong></summary>

On Mac, click the menu bar cat and choose **导出跨端投稿备份**. On Windows or Android, open **设置与备份**, paste the JSON and select **合并导入**. Back up the destination first. Records with matching IDs may be overwritten.

Mac exports exclude passwords and tracking links but include titles, authors, scores and decisions. Transfer the file privately and reconnect your accounts on the new device. Each device stores its own records. Encrypted sync is still an offline experiment with fictional data.

</details>

<details>
<summary><strong>Can I use PaperDeck on iOS or WeChat?</strong></summary>

The native iPhone and iPad app, Safari extension and Home Screen widget have a simulator build. They are not yet on the App Store. The WeChat Mini Program currently works with imported local backups. It can preview changes, merge selected papers, filter submissions and mark corresponding authors. It cannot sign in to submission platforms.

</details>

<details>
<summary><strong>How can I suggest a feature or report a bug or security issue?</strong></summary>

- **Feature requests** — Choose **Feedback** at the top of this page. For a new platform, include its name and the statuses you want to track. Web3Forms receives and forwards the form.
- **Bugs** — Open a [GitHub issue](https://github.com/elianafang/PaperDeck/issues) with your OS and PaperDeck versions, steps to reproduce and actual results. Use fictional examples.
- **Security** — Follow the [private reporting instructions](SECURITY.md). Never post passwords, verification codes, cookies, tracking links, backups or unpublished manuscripts.

</details>

---

License MIT
