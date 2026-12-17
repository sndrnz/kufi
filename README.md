<p align="center">
  <img src="assets/Kufi.png" width="192" height="192" alt="">
</p>

# Kufi

A tiny macOS menu bar app for asking your colleagues to grab a coffee. Messages in a chat are easy to ignore; a popup in the middle of the screen isn't.

- Click ☕ in the menu bar and click **Ask** next to one of your coffee buddies. The panel shows a live "waiting" state per person with a countdown and your recent coffee activity.
- On their Mac, a popup appears **in the center of the screen**, above everything (full-screen apps and all Spaces included), with a sound and a little shake. It doesn't steal keyboard focus, so nobody accidentally answers while typing.
- They answer **Let's go**, **In 5 min** or **Not now**, and the answer pops up on your screen. If several people ask you at once, their popups come one after the other.
- **In 5 min** starts a countdown on both Macs (time left next to the menu bar icon, details in the panel). When it ends, you both get a "time for coffee" popup. Either of you can **Call Off** the coffee before then.
- If nobody answers, the popup nags (sound + shake) every minute and gives up after 10 minutes. You get a "didn't see it" note, they get a missed-coffee counter in the menu bar.
- **Snooze** (30 min / 1 h / 2 h / rest of today) for meetings and screen sharing. Requests are answered automatically with "do not disturb".
- **Quiet hours** snooze on a schedule, e.g. outside 8:00–17:00 and on weekends. They're off until you turn them on under **Settings → General**. The panel shows until when it's quiet; **Resume** lets requests through until the next quiet hours start.
- **Ask without the mouse:** record a global shortcut under **Settings → General** and pick who to ask from any app (see [Shortcut](#shortcut)).
- **Make it yours** under **Settings → Appearance**: accent color, menu bar icon, countdown style, and where popups appear (also on which screen), how they shake and what they sound like.

Built with SwiftUI (`MenuBarExtra`, `Settings`, `@Observable`) and the macOS 26 design, including Liquid Glass popups.

## Install

Requires macOS 26 (Tahoe) or later. Install with [Homebrew](https://brew.sh):

```bash
brew trust sndrnz/tap   # Homebrew 7+ only loads casks from taps you've trusted
brew install sndrnz/tap/kufi
open -a Kufi
```

Update with `brew upgrade kufi` (or a plain `brew upgrade`). Homebrew quits Kufi before replacing it, so open it again afterwards: the menu bar panel then points you to **Settings → What's New**. When a new version is out, the menu bar panel says so: **Update** runs Homebrew for you (it downloads the update, quits Kufi, installs it and reopens Kufi; the output goes to `~/Library/Logs/Kufi/update.log`), and **Copy Command** copies `brew upgrade kufi` for Terminal. To look for a new version yourself, click **Check Now** under **Settings → About → Updates**. To remove it, run `brew uninstall kufi`, or `brew uninstall --zap kufi` to delete its settings too.

> [!NOTE]
> **Kufi isn't notarized by Apple.** It's only ad-hoc signed, so Gatekeeper would normally refuse to open it ("Apple could not verify…"). To avoid that, the cask removes the quarantine flag from `/Applications/Kufi.app` after installing (`xattr -dr com.apple.quarantine`). That skips Apple's malware check for this app, so you're trusting this repo and its [release workflow](.github/workflows/release.yml), which builds every release from the tagged source on GitHub Actions. If you'd rather not, build it yourself (see below).

### Build from source

Requires Xcode 26 or later (or at least its command line tools: `xcode-select --install`).

```bash
./scripts/build-app.sh --release --install   # builds, copies to /Applications and launches
```

This replaces a Kufi installed with Homebrew, so use one or the other. Without `--install` it only builds `build/Kufi.app` and `build/Kufi.zip`. If you send that zip to someone, macOS will refuse to open it at first. After unzipping and moving it to `/Applications`, either try to open it once and click **Open Anyway** in **System Settings → Privacy & Security**, or run `xattr -dr com.apple.quarantine /Applications/Kufi.app`.

## Coffee buddies

On first launch Kufi opens its settings on the **Coffee Buddies** tab. Later, open them from the menu bar panel, or by opening Kufi again while it's running (Finder, Spotlight, Raycast…).

1. Everyone has their own **Kufi link**. Click **Copy** and send yours to a colleague (via Mattermost, ironically), or ask for theirs.
2. Paste their link under **Add a coffee buddy** and click **Add**. That's it: they're on your list right away, and their Kufi adds you too ("Sandro added you"). If their Mac is offline, it happens as soon as it's back.
3. Turn on **Launch at login** under **General**, and click **Show** next to "Test popup" under **Appearance** to see what a request looks like.

The **Coffee Buddies** tab lists everyone, with your last coffee together. **History** shows everything that happened with that person, by day (also from the menu bar panel: right-click a buddy and choose **Show History…**). The history stays across restarts. The panel's **Recent** list shows the latest five events; change how many (or hide it) under **General → Menu bar**. **Remove** takes you off each other's lists; you can add each other again any time.

Upgrading from the version with a single shared channel keeps your pairing: the old channel becomes your first coffee buddy. Once you both run the new version and one of you adds the other by link, the old channel is replaced.

## Shortcut

Click **Record Shortcut** under **Settings → General** and press the keys you want, e.g. ⌃⌥K. The shortcut works in every app and opens a chooser with all your coffee buddies:

- **↩** asks the selected one. That's the one you asked last, or pick another with **↑** and **↓**.
- **1**–**9** asks that buddy right away.
- **esc**, the shortcut again or a click elsewhere closes it.

Buddies you're already waiting for, or having coffee with in a few minutes, can't be asked again. There's no shortcut until you record one, and it needs no special permissions.

To ask one person directly from Raycast, Alfred, Shortcuts or similar, use `open kufi://coffee?to=Alex`. `open kufi://coffee` opens the chooser, or asks right away if you have only one coffee buddy.

## How it works

Kufi uses [ntfy](https://ntfy.sh), a simple open-source pub/sub service over HTTP, so there's no server to run.

- Every Kufi has a key pair (Curve25519). Your Kufi link is your **home topic**, `kufi-<public key>`, plus your name as a hint.
- Pasting someone's link sends an `add` message (with your public key) to their home topic. Both Kufis then combine their own private key with the other's public key and arrive at the same **private topic for the two of you** (X25519 + HKDF). Someone who only knows the links can't work it out.
- Each Mac keeps one streaming connection per server open for its home topic and all buddy topics (`https://ntfy.sh/<topic1>,<topic2>/json`) and reconnects after sleep or network changes. Messages sent while a Mac was offline are delivered when it reconnects (requests older than 10 minutes are ignored).
- Asking and answering is a `POST` to the buddy topic with a small JSON body:

  ```json
  {"app":"kufi","version":1,"kind":"request","requestID":"…","senderID":"…","senderName":"Alex"}
  ```

  `kind` is `request`, `reply` (with an `answer`) or `cancel`. There's no message for the "In 5 min" countdown: each Kufi sets it to 5 minutes after the reply, and a `cancel` with the same `requestID` calls the coffee off. `add` goes to someone's home topic, `hello` tells a buddy your name (after adding or renaming yourself) and `bye` says you removed them.

**Privacy:** Anyone who has your Kufi link can add themselves as your coffee buddy (you'll see them in the list and can remove them), but they can't read your conversations with others. Messages on ntfy.sh aren't encrypted, and Kufi only sends names and coffee requests. If you want more, run your own ntfy server (a single binary or Docker container) and point your link at it with `defaults write dev.sndrnz.Kufi server https://ntfy.example.com`; plain `http://` works for servers on the local network. Buddies on other servers work too.

Besides ntfy, Kufi only talks to GitHub, to tell you about updates: when it starts and about once a day after that, it fetches the latest release (`GET https://api.github.com/repos/sndrnz/kufi/releases/latest`, without cookies and with the generic User-Agent `Kufi`). GitHub sees your IP address, nothing else. Turn it off under **Settings → About → Updates**, and it's only fetched when you click **Check Now** there. Builds between releases never check.

## Development

```bash
swift build          # debug build
swift test           # unit tests (message format, ntfy parsing, links, keys, buddies, quiet hours, shortcut)
open Package.swift   # work in Xcode, with SwiftUI previews for the popups

# "Kufi Dev.app" (bundle id dev.sndrnz.Kufi.dev, URL kufi-dev://coffee) with its own settings,
# channel and blueprint icon, to run next to the installed Kufi. --install copies it to /Applications.
# Add --release for the real Kufi.app and Kufi.zip (see "Build from source").
./scripts/build-app.sh --install

# To try things out without bothering anyone, add the dummy buddies in Kufi Dev under
# Settings → Coffee Buddies → Testing. They answer by themselves, and nothing goes online.

# Render the popups, the menu bar panel and the settings window to PNGs (light + dark).
# Glass/materials can't be rendered offscreen, so cards are drawn solid.
KUFI_SNAPSHOT_DIR=/tmp/kufi-shots swift run Kufi

# End-to-end: throwaway Kufis add, ask, remove and re-add each other, relaunch, add someone
# offline, go through quiet hours and upgrade from the old shared channel. Uses a local ntfy
# server, since the public one rate-limits (which would also hit your real Kufi on the same IP).
docker run --rm -d --name kufi-ntfy -p 127.0.0.1:8099:80 \
    -e NTFY_VISITOR_REQUEST_LIMIT_BURST=10000 -e NTFY_VISITOR_SUBSCRIPTION_LIMIT=1000 \
    binwiederhier/ntfy serve
KUFI_SELFTEST=1 KUFI_SELFTEST_SERVER=http://127.0.0.1:8099 swift run Kufi
docker stop kufi-ntfy
```

- `Sources/KufiCore`: message format, ntfy event parsing, channels, keys and links, buddies, subscriptions (no UI)
- `Sources/Kufi/KufiApp.swift`: SwiftUI app: menu bar extra and settings window
- `Sources/Kufi/CoffeeModel.swift`: the app logic (buddies, asking, answering, timeouts, "In 5 min" countdowns, snooze and quiet hours)
- `Sources/Kufi/UpdateChecker.swift`: asks GitHub for the latest release; parsing and when to check are in `KufiCore/UpdateCheck.swift`
- `Sources/Kufi/HomebrewUpdater.swift`: the **Update** button, running `brew` (see `KufiCore/Homebrew.swift`)
- `Sources/Kufi/AskChooser.swift`: the chooser's selection and keys; `Sources/Kufi/HotKey.swift` registers the global shortcut with macOS. Their logic is in `KufiCore/AskChoices.swift` and `KufiCore/GlobalShortcut.swift`
- `Sources/Kufi/Customization.swift`: the choices under **Settings → Appearance** (accent colors, icons, popup position, shake, sounds); the countdown formats are in `KufiCore/CountdownFormat.swift`, the choice of screen in `KufiCore/PopupScreen.swift`
- `Sources/KufiCore/QuietHours.swift`: the quiet hours schedule and how it works together with snoozing by hand
- `Sources/Kufi/Views`: SwiftUI views (menu bar panel, popups, settings, theme)
- `Sources/Kufi/FloatingPanel.swift`: the one AppKit piece; SwiftUI can't create a window that floats over full-screen apps without stealing focus, or takes the keyboard without activating Kufi (the chooser)
- `scripts/build-app.sh`: universal (Apple silicon + Intel) `.app` bundle, ad-hoc signed; `Kufi Dev.app` by default, `Kufi.app` and its zip with `--release`
- `packaging/kufi.rb`: Homebrew cask template, rendered by `packaging/render-cask.sh` and published to [sndrnz/homebrew-tap](https://github.com/sndrnz/homebrew-tap) on release. Change the cask here, not in the tap: each release overwrites the tap's copy. Pull requests that touch `packaging/` check it with `brew style`; to check locally:

  ```bash
  packaging/render-cask.sh 0.0.0 "$(printf '0%.0s' {1..64})" > build/kufi.rb && packaging/check-cask.sh build/kufi.rb
  ```
- `CHANGELOG.md`: what's new in each version, for the people using Kufi. Bundled into the app for **Settings → What's New**, and used for the GitHub release notes
- `assets/Kufi.icon`, `assets/KufiDev.icon`: app icons of Kufi and Kufi Dev (Icon Composer); `Kufi.icns`, `KufiDev.icns` and `Kufi.png` are prebuilt exports

### Releasing

Pull requests with changes people would notice add a line under `## Unreleased` in [CHANGELOG.md](CHANGELOG.md). To release, rename that heading to the version (`## 0.2.0`), add a new empty `## Unreleased` above it, merge that, then tag:

```bash
git tag v0.2.0 && git push origin v0.2.0
```

After updating, Kufi points to its notes from the menu bar panel until they're opened or dismissed (fresh installs skip this). The [release workflow](.github/workflows/release.yml) first takes the version's section from `CHANGELOG.md` for the release notes (`./scripts/release-notes.sh 0.2.0` shows them) and stops if there isn't one. Then it runs the tests, builds `Kufi-0.2.0.zip` with that version in `Info.plist`, renders the cask and checks it with `brew style`, then publishes the GitHub release and updates `Casks/kufi.rb` in the tap. If the check fails, nothing is published. Users get it with their next `brew upgrade`. If a later step fails, fix the cause and re-run the workflow: it keeps a zip that's already on the release (and uses its checksum) and skips steps that are already done.

The tap repo needs at least one commit on `main`, and this repo needs a secret `TAP_GITHUB_TOKEN`: a fine-grained token with **Contents: read and write** on `sndrnz/homebrew-tap` only.
