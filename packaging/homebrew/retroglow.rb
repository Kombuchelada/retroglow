# Retroglow's Homebrew cask, as it stands in github.com/Kombuchelada/homebrew-tap at
# Casks/retroglow.rb. The release workflow fills in the version and the checksum of the
# released zip and opens a pull request on the tap with the result, so change the cask here.
cask "retroglow" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/Kombuchelada/retroglow/releases/download/v#{version}/Retroglow-#{version}.zip"
  name "Retroglow"
  desc "Lighting and DPI control for the Ducky Secret M Retro mouse"
  homepage "https://kombuchelada.github.io/retroglow/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Retroglow.app"

  # The login helper, when "Keep this color after replugging or restarting" is on.
  uninstall launchctl: "io.github.kombuchelada.retroglow.helper",
            quit:      "io.github.kombuchelada.retroglow"

  zap trash: [
    "~/Library/Containers/io.github.kombuchelada.retroglow",
    "~/Library/Containers/io.github.kombuchelada.retroglow.helper",
    "~/Library/Group Containers/2TFBMSU6TP.io.github.kombuchelada.retroglow",
  ]
end
