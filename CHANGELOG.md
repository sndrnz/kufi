# Changelog

What's new in each version of Kufi, written for the people using it. The app shows these
notes under **Settings → What's New**, and each release uses its section as the GitHub
release notes.

With every change people would notice, add a line under "Unreleased". Before tagging a
release, rename "Unreleased" to the version (e.g. `## 0.2.0`) and start a new, empty
"Unreleased" above it. The release fails if the tagged version has no section here.

Only list items (`- `) are shown; indented lines continue the item above. Inline
Markdown such as **bold** and [links](https://github.com/sndrnz/kufi) works.

## Unreleased

- **Make Kufi yours.** The new **Appearance** tab in the settings lets you pick an accent color, the menu bar icon and how the countdown looks.
- **A color for each coffee buddy.** Click the palette next to someone under **Coffee Buddies** to tell them apart at a glance. Their requests pop up in their color too; to keep popups in the accent color, turn off **Popups in buddy colors** under **Appearance**.
- **Popups your way.** Choose where they appear, how wildly they shake and which sound they play, or turn shake and sound off. **Test popup** moved there too, so you can try it right away.
- **Quiet hours.** Kufi can snooze by itself outside the hours and days you choose, e.g. in the evening and on weekends. Turn it on under **General → Quiet hours**. The menu bar panel shows until when it's quiet, and **Resume** lets coffee requests through until the next quiet hours start.
- **Popups on the screen you want.** With several displays, popups open on the one with the pointer, or always on your main display if you choose that under **Appearance → Popup**.
- The menu bar panel notices right away when a snooze ends, even while it's open.
- The countdown in the menu bar shows the last minute in seconds. Prefer minutes only, or minutes and seconds all the way? Change it under **Appearance → Menu bar icon**.
- Popups fade instead of shaking and zooming when **Reduce Motion** is turned on in the macOS accessibility settings.
- **What's New** in the settings scrolls when there's a lot to read, instead of making the window very tall.
- Opening Kufi again while it's already running, e.g. from Finder, Spotlight or Raycast, opens its settings.

## 0.3.0

- **In 5 min means 5 min.** When someone answers **In 5 min**, both of you see the countdown in the menu bar (minutes left next to the icon, details in the panel), and after five minutes a popup tells you both it's time for coffee. Either of you can **Call Off** the coffee, and the countdown stops on both Macs. The countdown only runs if you both have this version.
- **Check for updates yourself.** Click **Check Now** under **About → Updates**, even with the automatic check turned off.

## 0.2.0

- **History per coffee buddy.** Right-click a buddy in the menu bar panel and choose **Show History…**, or click **History** in the settings. Your coffee activity now stays across restarts.
- Choose how many events the panel shows under **Recent**, or hide the list, under **General → Menu bar**.
- **What's New** in the settings shows what changed after an update.
- Kufi's own controls use coffee brown instead of the system accent color.
- **Update hints.** The menu bar panel tells you when a new version is out, with its notes under **What's New**. Click **Update** to install it with Homebrew right away. Turn the check off under **About → Updates**.

## 0.1.1

- The app icon adapts to dark mode and tinted icons.

## 0.1.0

- First release: ask your coffee buddies for coffee from the menu bar, and they get a popup in the middle of their screen.
- Add coffee buddies by swapping your personal Kufi links.
- Install and update with Homebrew: `brew install sndrnz/tap/kufi`.
