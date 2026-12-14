# The desktop shell, in Ruby. Compiled ahead of time to a native program by
# Spinel. The window and web view come from desktop_macos.rb, desktop_linux.rb
# or desktop_windows.rb, which are Ruby too.
#
#   shell https://app.example.com    hosted: show an app that runs on a server
#   shell path/to/app [start-path]   embedded: run the Rails app on this computer
#   shell                            packaged: read desktop.conf beside the program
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
require_relative "identity"

def open_window(identity)
  Desktop.open(identity.name, identity.width, identity.height, identity.min_width, identity.min_height,
               identity.icon_path, identity.splash_page)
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
  open_window(identity)
  Desktop.show(identity.url)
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
