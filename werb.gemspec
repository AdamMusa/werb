require_relative "lib/werb/version"

Gem::Specification.new do |spec|
  spec.name        = "werb"
  spec.version     = Werb::VERSION
  spec.summary     = "Turn a Rails app into a desktop app. Ruby all the way down: no Electron, no Tauri, no Rust or C."
  spec.description = "Packages your Rails app's address, name and icon with a small native shell " \
                     "(Ruby compiled by Spinel, using the web view built into the operating system) into a desktop app."
  spec.authors     = ["werb contributors"]
  spec.license     = "MIT"
  spec.homepage    = "https://github.com/AdamMusa/werb"
  spec.required_ruby_version = ">= 3.1"
  spec.files       = Dir["lib/**/*.rb", "exe/*", "shells/**/*", "shell/*.rb", "README.md", "LICENSE"]
  spec.bindir      = "exe"
  spec.executables = ["werb"]
end
