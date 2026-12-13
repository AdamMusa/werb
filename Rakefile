require "rake/testtask"
require "fileutils"

Rake::TestTask.new(:test) do |t|
  t.libs << "lib" << "test"
  t.pattern = "test/*_test.rb"
  t.warning = false
end

task default: :test

# The shell is Ruby (shell/*.rb) compiled to a native program by Spinel
# (https://github.com/matz/spinel). Point SPINEL at its `spinel` command.
SPINEL = ENV["SPINEL"] || "vendor/spinel/spinel"
WINDOWS = RUBY_PLATFORM.match?(/mingw|mswin/)

desc "Build the shell for this system into build/"
task :shell do
  FileUtils.mkdir_p("build")
  output = WINDOWS ? "build/werb.exe" : "build/werb"
  sh SPINEL, "shell/shell.rb", "-O", "z", "--gc=none", "-o", output
  sh "strip", output
  puts "#{output}: #{File.size(output)} bytes"
end

namespace :shell do
  desc "Build the Windows shell from macOS or Linux (needs mingw-w64 and a Spinel built for it)"
  task :windows do
    spinel  = ENV["SPINEL_MINGW"] || "vendor/spinel-mingw/bin/spinel"
    runtime = ENV["SPINEL_MINGW_RUNTIME"] || "vendor/spinel-mingw-lto/lib"
    out = "build/windows-x86_64"
    FileUtils.mkdir_p(out)
    sh spinel, "shell/shell.rb", "-O", "z", "--gc=none", "--cc=x86_64-w64-mingw32-gcc", "-c", "--force", "-o", "#{out}/shell_gen.c"
    sh "x86_64-w64-mingw32-gcc", *%w[-Os -flto -Wno-lto-type-mismatch -ffunction-sections -fno-jump-tables -ffp-contract=off],
       "-I#{runtime}", "-I#{runtime}/regexp", "-I#{runtime}/win32",
       *%w[-D_FILE_OFFSET_BITS=64 -DWIN32_LEAN_AND_MEAN -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00 -mcmodel=small
           -D_UCRT -D__MSVCRT_VERSION__=0xE00 -DSP_INT_OVERFLOW_MODE_RAISE],
       "#{out}/shell_gen.c", "#{runtime}/libspinel_rt_nogc.a", "-static", "-L#{runtime}/win32",
       *%w[-lm -lole32 -loleaut32 -lcrypt32 -luser32 -lws2_32 -lbcrypt -lwinpthread -lucrt
           -Wl,--stack,8388608 -Wl,--gc-sections -mwindows -s],
       "-o", "#{out}/werb.exe"
    puts "#{out}/werb.exe: #{File.size("#{out}/werb.exe")} bytes"
  end
end

desc "Open a page with a shell and check that it appears: rake smoke[path/to/werb]"
task :smoke, [:shell] do |_, args|
  require "open3"
  shell = args[:shell] || (WINDOWS ? "build/werb.exe" : "build/werb")
  env = { "WERB_DEBUG" => "1", "WERB_QUIT_AFTER" => "25" }
  log = WINDOWS ? "smoke.log" : nil
  # A Windows GUI program has no console, so its trace is collected from a file.
  output, = WINDOWS ? Open3.capture2e(env, "cmd", "/c", "#{shell.tr("/", "\\")} https://example.com 2> #{log}") : Open3.capture2e(env, shell, "https://example.com")
  output += File.read(log) if log && File.exist?(log)
  puts output
  abort "The shell did not show a page." unless output.include?("first page shown")
end
