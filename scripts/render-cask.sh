#!/bin/bash
# Print the Homebrew cask for hahaicanfly/homebrew-sshot (Casks/sshot.rb).
# Usage: scripts/render-cask.sh <version> <dmg-sha256> [--notarized] > Casks/sshot.rb
# Used by .github/workflows/release.yml; run it by hand to update the tap manually.
# Install: brew tap hahaicanfly/sshot && brew install --cask sshot
set -euo pipefail

if [ $# -lt 2 ] || [ $# -gt 3 ]; then
    echo "usage: $0 <version> <dmg-sha256> [--notarized]" >&2
    exit 1
fi
VERSION="$1"
SHA256="$2"
NOTARIZED="0"
if [ $# -eq 3 ]; then
    if [ "$3" = "--notarized" ]; then
        NOTARIZED="1"
    else
        echo "error: unknown option \"$3\"" >&2
        exit 1
    fi
fi

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "error: version \"$VERSION\" is not X.Y.Z" >&2
    exit 1
fi
if ! [[ "$SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "error: sha256 \"$SHA256\" is not 64 lowercase hex digits" >&2
    exit 1
fi

cat <<CASK
cask "sshot" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/hahaicanfly/S-Shot/releases/download/v#{version}/S-Shot-#{version}.dmg"
  name "S-Shot"
  desc "Menu bar screenshot, annotation and screen recording tool"
  homepage "https://github.com/hahaicanfly/S-Shot"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "S-Shot.app"

  uninstall quit: "com.sshot.app"

  zap trash: [
    "~/Library/Preferences/com.sshot.app.plist",
    "~/Library/Saved Application State/com.sshot.app.savedState",
  ]
CASK

if [ "$NOTARIZED" = "1" ]; then
cat <<'CASK'

  caveats <<~EOS
    S-Shot requires Screen Recording permission on first use:
      System Settings > Privacy & Security > Screen Recording
  EOS
end
CASK
else
cat <<'CASK'

  caveats <<~EOS
    S-Shot is self-signed and not notarized by Apple, so macOS blocks the first launch.
    Open S-Shot once, then go to System Settings > Privacy & Security and click "Open Anyway",
    or run:
      xattr -dr com.apple.quarantine /Applications/S-Shot.app

    S-Shot also needs Screen Recording permission on first use:
      System Settings > Privacy & Security > Screen Recording
  EOS
end
CASK
fi
