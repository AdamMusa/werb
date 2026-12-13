# The desktop shell, in Ruby. Compiled ahead of time to a native program by
# Spinel. The window and web view come from desktop_macos.rb, desktop_linux.rb
# or desktop_windows.rb, which are Ruby too.
#
#   shell https://app.example.com    hosted: show an app that runs on a server
#   shell path/to/app [start-path]   embedded: run the Rails app on this computer
#   shell                            packaged: read desktop.conf beside the program
#
# A packaged app is hosted (desktop.conf names an address) or bundled
# (`bundle=on`: the web app, its Ruby and its gems sit beside the program,
# and the shell starts that server on this computer).
#
# Settings arrive as `key=value` lines (desktop.conf), written by the gem from
# the developer's config/werb.rb:
#
#   name=Alkimist
#   url=https://app.example.com
#   icon=icon.png
#   window.width=1200
#   splash.background=#0b1020

if RUBY_PLATFORM.include?("darwin")
  require_relative "desktop_macos"
elsif RUBY_PLATFORM.include?("mingw")
  require_relative "desktop_windows"
  require_relative "setup_windows"
else
  require_relative "desktop_linux"
end
require_relative "desktop_core"

def escape(text)
  text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub("\"", "&quot;")
end

def titleize(folder)
  words = folder.tr("-_", "  ").split(" ").map { |word| word[0].upcase + word[1..] }
  words.empty? ? "Rails" : words.join(" ")
end

# Reads `key=value` lines into a Hash; missing file means no settings.
def read_settings(path)
  settings = {}
  return settings unless File.exist?(path)

  File.read(path).each_line do |line|
    at = line.index("=")
    settings[line[0, at]] = line[(at + 1)..].chomp if at && !line.start_with?("#")
  end
  settings
end

# Name, icon, splash and window size: from desktop.conf when there is one,
# otherwise from the app folder itself.
class Identity
  attr_reader :name, :url, :icon_path, :width, :height, :settings

  def initialize(base, config_file, default_name)
    @settings = read_settings(config_file)
    @name = @settings["name"] || default_name
    @url = @settings["url"] || ""
    @icon_path = ""
    candidates = ["public/icon.png", "public/apple-touch-icon.png", "icon.png"]
    candidates = [@settings["icon"]] if @settings["icon"]
    candidates.each do |candidate|
      path = File.join(base, candidate)
      @icon_path = path if @icon_path.empty? && File.exist?(path)
    end
    @width = (@settings["window.width"] || "1100").to_i
    @height = (@settings["window.height"] || "760").to_i
    @base = base
  end

  def splash_page
    # `splash=off`: an empty page, so the app is requested without waiting.
    return "<!doctype html><meta charset=utf-8><title>#{escape(@name)}</title>" if @settings["splash"] == "off"

    custom = @settings["splash.html"]
    return File.read(File.join(@base, custom)) if custom && File.exist?(File.join(@base, custom))

    colors = "body{background:#fff;color:#111}@media(prefers-color-scheme:dark){body{background:#101114;color:#f2f2f2}}"
    background = @settings["splash.background"]
    color = @settings["splash.color"]
    colors = "body{background:#{background || "#fff"};color:#{color || "#111"}}" if background || color
    icon = ""
    icon = "<img src=\"data:image/png;base64,#{Desktop.file_base64(@icon_path)}\" alt=\"\">" unless @icon_path.empty?
    "<!doctype html><meta charset=utf-8><title>#{escape(@name)}</title><style>" \
      "html,body{height:100%;margin:0}" \
      "body{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:22px;font:500 15px system-ui,sans-serif}" \
      "#{colors}" \
      "img{width:96px;height:96px;border-radius:22px}" \
      ".bar{width:132px;height:3px;border-radius:3px;background:rgba(127,127,127,.25);overflow:hidden}" \
      ".bar:after{content:'';display:block;width:40%;height:100%;border-radius:3px;background:currentColor;animation:slide 1.1s ease-in-out infinite}" \
      "@keyframes slide{from{transform:translateX(-100%)}to{transform:translateX(250%)}}" \
      "</style>#{icon}<div>#{escape(@settings["splash.text"] || @name)}</div><div class=bar></div>"
  end

  def failure_page
    "<!doctype html><meta charset=utf-8><title>#{escape(@name)}</title>" \
      "<body style=\"font:14px system-ui,sans-serif;margin:48px;max-width:760px;background:#fff;color:#111\">" \
      "<h2>#{escape(@name)} could not start</h2><p>Its server stopped before it could serve a page.</p>"
  end
end

# Where a bundled app keeps what it writes: the app's own folder is read-only.
def data_folder(identifier)
  return "#{(ENV["LOCALAPPDATA"] || ".").tr("\\", "/")}/#{identifier}" if RUBY_PLATFORM.include?("mingw")

  home = ENV["HOME"] || "."
  return "#{home}/Library/Application Support/#{identifier}" if RUBY_PLATFORM.include?("darwin")

  base = ENV["XDG_DATA_HOME"] || ""
  base = "#{home}/.local/share" if base.empty?
  "#{base}/#{identifier}"
end

def open_window(identity)
  Desktop.open(identity.name, identity.width, identity.height, identity.icon_path, identity.splash_page)
end

target = ARGV[0]
resources = File.expand_path("../Resources", File.dirname($0))
resources = File.dirname(File.expand_path($0)) unless File.exist?(File.join(resources, "desktop.conf"))
bundled = File.join(resources, "desktop.conf")
handoff = ENV["WERB_CONFIG"]

if RUBY_PLATFORM.include?("mingw")
  if target == "--uninstall"
    Setup.uninstall(Identity.new(resources, bundled, "App").name, ARGV[1] == "--silent")
    exit 0
  elsif !File.exist?(bundled) && (target.nil? || target == "--silent") && Setup.packed?
    Setup.install(target == "--silent")
    exit 0
  end
end

# What the window shows: an address (a hosted app), or a server started on
# this computer (a bundled app's own, or the Rails app in a folder).
address = ""
failure = ""
log = ""
pid_file = ""
port = 0
server = 0
if target.nil? && File.exist?(bundled)
  identity = Identity.new(resources, bundled, "Rails")
  if (identity.settings["bundle"] || "") == "on"
    # Bundled app: start the Ruby that travels with the app on the server that
    # travels with it, on a free local port. werb_boot.rb does the rest: it
    # makes the data folder and writes the log there.
    data = data_folder(identity.settings["identifier"] || "")
    port = Desktop.free_port
    log = "#{data}/server.log"
    windows = RUBY_PLATFORM.include?("mingw")
    ruby = "#{resources}/ruby"
    program = windows ? "#{ruby}/bin/rubyw.exe" : "#{ruby}/bin/ruby"
    # RubyGems is left out at first, so that nothing a developer's terminal may
    # have set (a Gemfile, a gem folder) is looked at; werb_boot.rb sets its own.
    environment = { "RUBYLIB" => "#{ruby}/#{identity.settings["ruby.lib"] || ""}#{windows ? ";" : ":"}#{ruby}/#{identity.settings["ruby.arch"] || ""}",
                    "LD_LIBRARY_PATH" => "#{ruby}/lib", "RUBYOPT" => "--disable-gems -rwerb_watch" }
    if File.exist?(program)
      server = Process.spawn(environment, program, "#{resources}/werb_boot.rb", data, port.to_s, Process.pid.to_s,
                             chdir: "#{resources}/app", out: File::NULL, err: File::NULL)
    end
    $server_log_tail = true
    address = "http://127.0.0.1:#{port}/"
    failure = identity.failure_page + "<p>The full log is at <code>#{escape(log)}</code></p>"
  else
    address = identity.url
  end
elsif target && (target.start_with?("https://") || target.start_with?("http://"))
  host = target.split("/")[2] || "Rails"
  identity = Identity.new(".", handoff || "config/desktop.conf", host)
  address = target
else
  dir = target || "."
  unless File.exist?(File.join(dir, "bin/rails"))
    STDERR.puts "usage: shell <path-to-rails-app> [start-path]\n       shell <https://your-app.example.com>\n\n#{dir} does not look like a Rails app (no bin/rails)."
    exit 2
  end
  start = ARGV[1] || "/"
  port = Desktop.free_port
  temporary = RUBY_PLATFORM.include?("mingw") ? (ENV["TEMP"] || ".") : "/tmp"
  pid_file = "#{temporary}/werb-#{port}.pid"
  log = "#{temporary}/werb-#{port}.log"
  # Rails starts first and boots while the window comes up.
  if RUBY_PLATFORM.include?("mingw")
    # Windows cannot run bin/rails by itself; rubyw is Ruby without a console window.
    begin
      server = Process.spawn("rubyw", "bin/rails", "server", "-b", "127.0.0.1", "-p", port.to_s, "-P", pid_file, chdir: dir, out: File::NULL, err: log)
    rescue StandardError
      Desktop.alert("Rails", "Ruby was not found on this computer, so the app cannot start. Install Ruby and try again.")
      exit 1
    end
  else
    server = Process.spawn("bin/rails", "server", "-b", "127.0.0.1", "-p", port.to_s, "-P", pid_file, chdir: dir, out: File::NULL, err: log)
  end
  identity = Identity.new(dir, handoff || File.join(dir, "config/desktop.conf"), titleize(File.basename(File.expand_path(dir))))
  address = "http://localhost:#{port}#{start}"
  failure = identity.failure_page
end

open_window(identity)
if port == 0
  Desktop.show(address)
else
  Desktop.stop_with_shell(server, pid_file)
  Desktop.show_when_listening(address, port, server, failure, log)
end
Desktop.run
