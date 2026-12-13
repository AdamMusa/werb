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
  attr_reader :name, :url, :icon_path, :width, :height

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

  def setting(key) = @settings[key] || ""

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
      "<h2>#{escape(@name)} could not start</h2><p>The Rails server stopped before it could serve a page.</p>"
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

# Makes a folder and those above it.
def make_folder(path)
  built = ""
  first = true
  path.split("/").each do |part|
    if first
      built = part
      first = false
    else
      built = "#{built}/#{part}"
      Dir.mkdir(built) unless File.exist?(built)
    end
  end
end

# Bundled app: start the Ruby that travels with the app on the server that
# travels with it (werb_boot.rb does the rest), on a free local port.
def start_bundled(identity, resources)
  data = data_folder(identity.setting("identifier"))
  make_folder(data)
  port = Desktop.free_port
  log = "#{data}/server.log"
  windows = RUBY_PLATFORM.include?("mingw")
  ruby = "#{resources}/ruby"
  library = identity.setting("ruby.lib").split("|").map { |folder| "#{ruby}/#{folder}" }.join(windows ? ";" : ":")
  environment = { "WERB_ROOT" => resources, "WERB_DATA" => data, "WERB_PORT" => port.to_s, "WERB_SHELL_PID" => Process.pid.to_s,
                  "RUBYLIB" => library, "LD_LIBRARY_PATH" => "#{ruby}/lib" }
  server = 0
  begin
    server = Process.spawn(environment, windows ? "#{ruby}/bin/rubyw.exe" : "#{ruby}/bin/ruby", "#{resources}/werb_boot.rb",
                           chdir: "#{resources}/app", out: File::NULL, err: log)
  rescue StandardError
    File.write(log, "The Ruby inside the app could not be started.\n")
  end
  open_window(identity)
  $server_log_tail = true
  Desktop.stop_with_shell(server, "")
  failure = identity.failure_page.sub("The Rails server", "Its server") + "<p>The full log is at <code>#{escape(log)}</code></p>"
  Desktop.show_when_listening("http://127.0.0.1:#{port}/", port, server, failure, log)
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

if target.nil? && File.exist?(bundled)
  identity = Identity.new(resources, bundled, "Rails")
  if identity.setting("bundle") == "on"
    start_bundled(identity, resources)
  else
    open_window(identity)
    Desktop.show(identity.url)
  end
  Desktop.run
elsif target && (target.start_with?("https://") || target.start_with?("http://"))
  host = target.split("/")[2] || "Rails"
  identity = Identity.new(".", handoff || "config/desktop.conf", host)
  open_window(identity)
  Desktop.show(target)
  Desktop.run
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
      rails = Process.spawn("rubyw", "bin/rails", "server", "-b", "127.0.0.1", "-p", port.to_s, "-P", pid_file, chdir: dir, out: File::NULL, err: log)
    rescue StandardError
      Desktop.alert("Rails", "Ruby was not found on this computer, so the app cannot start. Install Ruby and try again.")
      exit 1
    end
  else
    rails = Process.spawn("bin/rails", "server", "-b", "127.0.0.1", "-p", port.to_s, "-P", pid_file, chdir: dir, out: File::NULL, err: log)
  end
  identity = Identity.new(dir, handoff || File.join(dir, "config/desktop.conf"), titleize(File.basename(File.expand_path(dir))))
  open_window(identity)
  Desktop.stop_with_shell(rails, pid_file)
  Desktop.show_when_listening("http://localhost:#{port}#{start}", port, rails, identity.failure_page, log)
  Desktop.run
end
