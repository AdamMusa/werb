require_relative "lib/werb/version"

Gem::Specification.new do |spec|
  spec.name        = "werb"
  spec.version     = Werb::VERSION
  spec.summary     = "A webview runtime and desktop app framework written in pure Ruby, compiled with Spinel."
  spec.description = "Werb turns a Ruby web app (Rails, Sinatra, any Rack app) into a native desktop app for macOS, " \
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
