# Homebrew cask template. On release, render-cask.sh fills in @VERSION@ and @SHA256@
# and the workflow publishes the result as Casks/kufi.rb in https://github.com/sndrnz/homebrew-tap.
# Make cask changes here, not in the tap: the next release overwrites the tap's copy.
cask "kufi" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/sndrnz/kufi/releases/download/v#{version}/Kufi-#{version}.zip"
  name "Kufi"
  desc "Menu bar app for asking a colleague to grab a coffee"
  homepage "https://github.com/sndrnz/kufi"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :tahoe

  app "Kufi.app"

  # Kufi is only ad-hoc signed, not notarized by Apple, so Gatekeeper would refuse
  # to open the downloaded app. Remove the quarantine flag Homebrew sets on it.
  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "{{appdir}}/Kufi.app"],
        writable_paths: ["Kufi.app"],
        writable_base:  :appdir
  end

  uninstall quit: "dev.sndrnz.Kufi"

  zap trash: "~/Library/Preferences/dev.sndrnz.Kufi.plist"
end
