# Homebrew cask

`airtouch.rb` lets users install AirTouch with one command:

```bash
brew install --cask anilatasever/tap/airtouch
```

## One-time setup (maintainer)

1. Create a **public** GitHub repository named `homebrew-tap` under `anilatasever`.
2. Copy `airtouch.rb` into it as `Casks/airtouch.rb` and push.
3. Test locally: `brew install --cask anilatasever/tap/airtouch`.
4. Add the install command to the README *Installation* section.

## On each release

Update `version` and `sha256` (the value inside the release's `.sha256` asset),
and switch the `url` to the `-universal.zip` once CI publishes universal builds.
