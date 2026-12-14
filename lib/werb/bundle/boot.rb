# Starts the server of a bundled app. This file travels inside the app as
# werb_boot.rb and is run by the Ruby that travels with it, never by the
# developer's. The runtime (shell/shell.rb) starts it without RubyGems, with
# werb_watch loaded, as:
#
#   ruby werb_boot.rb DATA PORT SHELL
#
#   DATA    the user's own folder for this app: database, log, secret
#   PORT    the free local port the window will ask for
#   SHELL   the process showing the window, which the server must not outlive
#
# It makes the data folder, sets a production environment, runs the setup
# command when the installed version has changed, and then becomes the server.
require "rbconfig"
require "fileutils"
require "shellwords"
require "securerandom"

root = __dir__ # desktop.conf, app/ and ruby/ are beside this file
data, port, shell = ARGV
abort "usage: ruby werb_boot.rb DATA PORT SHELL" unless port
ENV["WERB_SHELL_PID"] = shell.to_s
# Everything the server prints goes to a log in the data folder; each start begins it anew.
FileUtils.mkdir_p(data)
log = File.open(File.join(data, "server.log"), "w") # opened this way, Windows lets others read it meanwhile
$stderr.reopen(log)
$stdout.reopen(log)
$stdout.sync = $stderr.sync = true

settings = {}
File.foreach(File.join(root, "desktop.conf"), chomp: true) do |line|
  key, value = line.split("=", 2)
  settings[key] = value if value && !line.start_with?("#")
end
app = File.join(root, "app")
windows = RbConfig::CONFIG["host_os"].match?(/mswin|mingw/)
bin = File.join(root, "ruby", "bin")
# rubyw is Ruby without a console window.
ruby = File.join(bin, windows ? "rubyw.exe" : "ruby")
version = settings["version"].to_s
puts "werb: #{settings["name"]} #{version} on port #{port}, data in #{data}"

%w[tmp tmp/pids tmp/cache].each { |folder| Dir.mkdir(File.join(data, folder)) unless File.directory?(File.join(data, folder)) }
secret = File.join(data, "secret_key_base")
unless File.size?(secret)
  File.write(secret, SecureRandom.hex(64), perm: 0o600)
end
pid_file = File.join(data, "tmp/pids/server.pid")
File.delete(pid_file) if File.exist?(pid_file)

gems = File.join(app, "vendor/bundle", RUBY_ENGINE, RbConfig::CONFIG["ruby_version"])
# Nothing of the Ruby setup of whoever starts the app may leak in.
ENV.keys.each { |key| ENV.delete(key) if key.start_with?("BUNDLE_", "BUNDLER_", "GEM_") || key == "RUBYOPT" }
ENV.update(
  "RAILS_ENV" => "production", "RACK_ENV" => "production", "APP_ENV" => "production", "HANAMI_ENV" => "production",
  "RAILS_SERVE_STATIC_FILES" => "1", "RAILS_LOG_TO_STDOUT" => "1",
  "SECRET_KEY_BASE" => File.read(secret).strip,
  "PORT" => port, "BINDING" => "127.0.0.1", "PIDFILE" => pid_file,
  "BOOTSNAP_CACHE_DIR" => File.join(data, "tmp/cache"),
  "BUNDLE_GEMFILE" => File.join(app, "Gemfile"), "BUNDLE_PATH" => File.join(app, "vendor/bundle"),
  "BUNDLE_WITHOUT" => settings["bundle.without"].to_s, "BUNDLE_FROZEN" => "true",
  "BUNDLE_VERSION" => "system", "BUNDLE_APP_CONFIG" => File.join(data, "tmp/bundle"),
  # for a script run without Bundler ("ruby setup.rb"): the app's gems are the only gems there are
  "GEM_HOME" => gems, "GEM_PATH" => gems,
  # werb_watch.rb sits in the bundled Ruby's library: every Ruby process of
  # the app stops when the window's process is gone.
  "RUBYOPT" => "-rwerb_watch",
  # the commands of the app's gems (rackup, puma, rake), then Ruby's own
  "PATH" => [File.join(gems, "bin"), bin, ENV["PATH"]].compact.join(File::PATH_SEPARATOR),
  "WERB_ROOT" => root, "WERB_DATA" => data, "WERB_PORT" => port, "WERB_VERSION" => version
)

# What the app's kind needs besides (desktop.conf: env.NAME=value), with the
# data folder filled in: as it is, or as an address has it (sqlite://…) where
# a space is written %20.
settings.each do |key, value|
  next unless key.start_with?("env.")

  folder = value.include?("://") ? data.gsub(/[^A-Za-z0-9\/._~:-]/) { |character| character.bytes.map { |byte| format("%%%02X", byte) }.join } : data
  ENV[key.delete_prefix("env.")] = value.gsub("%{data}", folder)
end

# The command as the bundled Ruby runs it. There is no `bundle` or `ruby`
# command on the user's computer, a script's first line may name a Ruby that
# only the developer has, and on Windows a gem's command is a .bat file that
# would open a console window. So each form is turned into "this Ruby, that file":
#
#   bundle exec rackup -p 4000   →  ruby -rbundler/setup -S rackup -p 4000
#   bin/rails server             →  ruby bin/rails server
#   ruby setup.rb                →  ruby setup.rb
command = lambda do |line|
  words = Shellwords.split(line.gsub("%{port}", port))
  bundled = %w[bundle bundler].include?(words[0]) && words[1] == "exec" ? ["-rbundler/setup"] : []
  words.shift(2) unless bundled.empty?
  first = words.shift.to_s
  script = File.join(app, first)
  if first == "ruby" then [ruby, *bundled, *words]
  elsif File.file?(script) && (first.end_with?(".rb") || File.open(script, &:gets).to_s.match?(/\A#!.*ruby/)) then [ruby, *bundled, script, *words]
  elsif !bundled.empty? then [ruby, *bundled, "-S", first, *words]
  elsif File.file?(File.join(bin, first)) then [ruby, File.join(bin, first), *words]
  else [first, *words]
  end
end

Dir.chdir(app)
stamp = File.join(data, "version")
previous = File.exist?(stamp) ? File.read(stamp).strip : ""
if previous != version
  setup = settings["setup"].to_s
  unless setup.empty?
    puts "werb: setting up #{version}#{" (was #{previous})" unless previous.empty?}: #{setup}"
    ENV["WERB_PREVIOUS_VERSION"] = previous
    unless system(*command.call(setup))
      abort "werb: the setup command failed, so the app was not started: #{setup}"
    end
    ENV.delete("WERB_PREVIOUS_VERSION")
  end
  File.write(stamp, version)
end

server = command.call(settings["server"].to_s)
puts "werb: starting #{server.join(" ")}"
exec(*server)
