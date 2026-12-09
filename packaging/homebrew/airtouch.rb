# Homebrew cask for AirTouch.
# Copy this file to `Casks/airtouch.rb` in a tap repository named `homebrew-tap`
# (https://github.com/anilatasever/homebrew-tap), then users install with:
#   brew install --cask anilatasever/tap/airtouch
cask "airtouch" do
  version "2.0.2"
  sha256 "3ad20592c44f53db5388dbf3a3c5d852a32de59ec282ac9a6fcb6d369eddf12e"

  url "https://github.com/anilatasever/AirTouch/releases/download/v#{version}/AirTouch-v#{version}-macOS-universal.zip"
  name "AirTouch"
  desc "Offline multitouch gesture engine and window manager"
  homepage "https://anilatasever.github.io/AirTouch/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

  app "AirTouch.app"

  # AirTouch is an ad-hoc signed open-source beta until Developer ID notarization is funded.
  # Removing the quarantine flag matches the manual `xattr` step documented in the README.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/AirTouch.app"]
  end

  zap trash: [
    "~/Library/Application Support/AirTouch",
    "~/Library/Preferences/io.github.anilatasever.airtouch.plist",
    "~/Library/Preferences/com.local.airtouch.plist",
  ]

  caveats <<~EOS
    AirTouch is an unsigned open-source beta. Homebrew removed the quarantine
    flag so it can launch; you can review the source at
      https://github.com/anilatasever/AirTouch

    Grant Accessibility permission on first launch:
      System Settings → Privacy & Security → Accessibility
  EOS
end
