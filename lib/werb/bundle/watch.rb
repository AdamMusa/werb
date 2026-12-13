# Loaded into every Ruby process of a bundled app (as werb_watch, through
# RUBYOPT). The server must not outlive the window: when the process that
# shows the window is gone, however it ended, this process ends too.
require "rbconfig"

shell = ENV["WERB_SHELL_PID"].to_i
if shell > 0
  Thread.new do
    loop do
      sleep 1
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
end
