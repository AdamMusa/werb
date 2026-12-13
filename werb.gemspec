require_relative "lib/werb/version"

Gem::Specification.new do |spec|
  spec.name        = "werb"
  spec.version     = Werb::VERSION
  spec.summary     = "Ship your web app as a native app. A cross-platform webview runtime in pure Ruby — half a megabyte, no Electron, no Rust."
  spec.description = "Werb turns any web app (Rails, Sinatra, Hanami, Django, Laravel and more) into a native desktop app for macOS, " \
                     "Windows and Linux. Its half-megabyte runtime is Ruby compiled ahead of time by Spinel and renders " \
                     "with the web view built into each operating system. Packages as .dmg, Windows Setup, .deb and more."
  spec.authors     = ["werb contributors"]
  spec.license     = "MIT"
  spec.homepage    = "https://github.com/AdamMusa/werb"
  spec.required_ruby_version = ">= 3.1"
  spec.files       = Dir["lib/**/*.rb", "exe/*", "shells/**/*", "shell/*.rb", "README.md", "LICENSE"]
  spec.bindir      = "exe"
  spec.executables = ["werb"]
end
