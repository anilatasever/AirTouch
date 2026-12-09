# Homebrew cask for AirTouch.
# Copy this file to `Casks/airtouch.rb` in a tap repository named `homebrew-tap`
# (https://github.com/anilatasever/homebrew-tap), then users install with:
#   brew install --cask anilatasever/tap/airtouch
cask "airtouch" do
  version "2.0.1"
  sha256 "f00df779a8cb0597409dfedfc552234b3a62887d785c05d4d7caec29914fa129"

  url "https://github.com/anilatasever/AirTouch/releases/download/v#{version}/AirTouch-v#{version}-macOS-arm64.zip"
  name "AirTouch"
  desc "Offline multitouch gesture engine and window manager"
  homepage "https://anilatasever.github.io/AirTouch/"

  livecheck do
    url :url
    strategy :github_latest
  end

  # v2.0.1 ships an arm64-only build. Once a universal zip is published, change the
  # url to `...-macOS-universal.zip` and remove this line.
  depends_on arch: :arm64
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
