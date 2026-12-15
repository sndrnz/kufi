<img src="assets/Kufi.png" width="96" height="96" alt="">

# kufi

A tiny macOS menu bar app for asking your colleagues to grab a coffee. Messages in a chat are easy to ignore; a popup in the middle of the screen isn't.

- Click ☕ in the menu bar and pick who to ask. The panel shows a live "waiting" state per person with a countdown, your recent coffee activity and the connection status.
- On their Mac, a popup appears **in the center of the screen**, above everything (full-screen apps and all Spaces included), with a sound and a little shake. It doesn't steal keyboard focus, so nobody accidentally answers while typing.
- They answer **Let's go**, **In 5 min** or **Not now**, and the answer pops up on your screen. If several people ask you at once, their popups come one after the other.
- If nobody answers, the popup nags (sound + shake) every minute and gives up after 10 minutes. You get a "didn't see it" note, they get a missed-coffee counter in the menu bar.
- **Snooze** (30 min / 1 h / 2 h / rest of today) for meetings and screen sharing. Requests are answered automatically with "do not disturb".

Built with SwiftUI (`MenuBarExtra`, `Settings`, `@Observable`) and the macOS 26 design, including Liquid Glass popups.

## Install

Requires macOS 26 (Tahoe) or later. Install with [Homebrew](https://brew.sh):

```bash
brew install sndrnz/tap/kufi
open -a Kufi
```

Update with `brew upgrade kufi` (or a plain `brew upgrade`). Homebrew quits Kufi before replacing it, so open it again afterwards. To remove it, run `brew uninstall kufi`, or `brew uninstall --zap kufi` to delete its settings too.

> [!NOTE]
> **Kufi isn't notarized by Apple.** It's only ad-hoc signed, so Gatekeeper would normally refuse to open it ("Apple could not verify…"). To avoid that, the cask removes the quarantine flag from `/Applications/Kufi.app` after installing (`xattr -dr com.apple.quarantine`). That skips Apple's malware check for this app, so you're trusting this repo and its [release workflow](.github/workflows/release.yml), which builds every release from the tagged source on GitHub Actions. If you'd rather not, build it yourself (see below).

### Build from source

Requires Xcode 26 or later (or at least its command line tools: `xcode-select --install`).

```bash
./scripts/build-app.sh --release --install   # builds, copies to /Applications and launches
```

This replaces a Kufi installed with Homebrew, so use one or the other. Without `--install` it only builds `build/Kufi.app` and `build/Kufi.zip`. If you send that zip to someone, macOS will refuse to open it at first. After unzipping and moving it to `/Applications`, either try to open it once and click **Open Anyway** in **System Settings → Privacy & Security**, or run `xattr -dr com.apple.quarantine /Applications/Kufi.app`.

## Contacts

On first launch Kufi opens its settings on the **Contacts** tab. Each contact gets their own private link, so a request only pops up for the person you ask.

1. Click **Create Link** under **Add a contact**. Kufi copies the link; send it to your colleague (via Mattermost, ironically). They show up as **New invite** until they join.
2. They paste it under **Join with a link** and click **Join**. Both Kufis exchange names and the contact turns **connected**.
3. Under **General**, click **Show** next to "Test popup" to see what it looks like, and turn on **Launch at login**.

The **Contacts** tab lists everyone you're connected with, since when and your last coffee together. **Remove…** (in the ••• menu) tells the other side and stops listening on that link.

Upgrading from the version with a single shared channel keeps your pairing: the old channel becomes your first contact.

## Hotkey

`open kufi://coffee?to=Alex` asks Alex for coffee, so you can bind it to a global shortcut with Raycast, Alfred, Shortcuts or similar. With only one contact, `open kufi://coffee` is enough.

## How it works

Kufi uses [ntfy](https://ntfy.sh), a simple open-source pub/sub service over HTTP, so there's no server to run.

- Every contact has its own topic. Each Mac keeps one streaming connection per server open for all of its contacts' topics (`https://ntfy.sh/<topic1>,<topic2>/json`) and reconnects after sleep or network changes. Messages sent while a Mac was offline are delivered when it reconnects (requests older than 10 minutes are ignored).
- Asking and answering is a `POST` to `https://ntfy.sh/<topic>` with a small JSON body:

  ```json
  {"app":"kufi","version":1,"kind":"request","requestID":"…","senderID":"…","senderName":"Alex"}
  ```

  `kind` is `request`, `reply` (with an `answer`) or `cancel`. `hello` introduces you on a contact's topic (after joining or renaming yourself) and `bye` says you removed them.

**Privacy:** On the public ntfy.sh server, the random topic name in a contact's link is the only protection, so anyone who has the link can read and send messages on it. Kufi only sends names and coffee requests. If you want more, run your own ntfy server (a single binary or Docker container) and paste e.g. `https://ntfy.example.com/kufi-…` as the link to join; plain `http://` works for servers on the local network.

You can also test from the terminal:

```bash
curl -d '{"app":"kufi","version":1,"kind":"request","requestID":"test-1","senderID":"curl","senderName":"Terminal"}' https://ntfy.sh/<your-topic>
```

## Development

```bash
swift build          # debug build
swift test           # unit tests (message format, ntfy parsing, links, contacts)
open Package.swift   # work in Xcode, with SwiftUI previews for the popups

# "Kufi Dev.app" (bundle id dev.sndrnz.Kufi.dev, URL kufi-dev://coffee) with its own settings
# and channel, to run next to the installed Kufi. --install copies it to /Applications.
# Add --release for the real Kufi.app and Kufi.zip (see "Build from source").
./scripts/build-app.sh --install

# Render the popups, the menu bar panel and the settings window to PNGs (light + dark).
# Glass/materials can't be rendered offscreen, so cards are drawn solid.
KUFI_SNAPSHOT_DIR=/tmp/kufi-shots swift run Kufi
```

- `Sources/KufiCore`: message format, ntfy event parsing, channels, contacts and subscriptions (no UI)
- `Sources/Kufi/KufiApp.swift`: SwiftUI app: menu bar extra and settings window
- `Sources/Kufi/CoffeeModel.swift`: the app logic (contacts, asking, answering, timeouts, snooze)
- `Sources/Kufi/Views`: SwiftUI views (menu bar panel, popups, settings, theme)
- `Sources/Kufi/FloatingPanel.swift`: the one AppKit piece; SwiftUI can't create a window that floats over full-screen apps without stealing focus
- `scripts/build-app.sh`: universal (Apple silicon + Intel) `.app` bundle, ad-hoc signed; `Kufi Dev.app` by default, `Kufi.app` and its zip with `--release`
- `packaging/kufi.rb`: Homebrew cask template, rendered by `packaging/render-cask.sh` and published to [sndrnz/homebrew-tap](https://github.com/sndrnz/homebrew-tap) on release. Change the cask here, not in the tap: each release overwrites the tap's copy. Pull requests that touch `packaging/` check it with `brew style`; to check locally:

  ```bash
  packaging/render-cask.sh 0.0.0 "$(printf '0%.0s' {1..64})" > build/kufi.rb && packaging/check-cask.sh build/kufi.rb
  ```
- `assets/Kufi.icon`: app icon (Icon Composer); `Kufi.icns`/`Kufi.png` are prebuilt exports

### Releasing

```bash
git tag v0.2.0 && git push origin v0.2.0
```

The [release workflow](.github/workflows/release.yml) runs the tests, builds `Kufi-0.2.0.zip` with that version in `Info.plist`, renders the cask and checks it with `brew style`, then publishes the GitHub release and updates `Casks/kufi.rb` in the tap. If the check fails, nothing is published. Users get it with their next `brew upgrade`.

It needs a repository secret `TAP_GITHUB_TOKEN`: a fine-grained token with **Contents: read and write** on `sndrnz/homebrew-tap` only.
