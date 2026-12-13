# Loaded into every Ruby process of a bundled app (as werb_watch, through
# RUBYOPT), from Ruby's library folder inside the app.
require "rbconfig"

# This Ruby was built to live somewhere else, on the developer's computer, and
# still looks there after its own folders. Inside an app it loads from the app
# alone, so that it behaves the same on every computer.
root = File.expand_path("../../../..", __dir__).downcase
$LOAD_PATH.select! { |folder| File.expand_path(folder).downcase.start_with?(root) }

# The server must not outlive the window: when the process that shows the
# window is gone, however it ended, this process ends too.
Thread.new do
  loop do
    sleep 1
    shell = ENV["WERB_SHELL_PID"].to_i
    next unless shell > 0

    begin
      Process.kill(0, shell)
    rescue Errno::EPERM
      next # it is there, and not ours to signal
    rescue SystemCallError, ArgumentError
      begin
        Process.kill("TERM", Process.pid) unless RbConfig::CONFIG["host_os"].match?(/mswin|mingw/)
        sleep 5
      ensure
        exit!(0)
      end
    end
  end
end
