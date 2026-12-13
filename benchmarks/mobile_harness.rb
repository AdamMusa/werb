#!/usr/bin/env ruby
# Mobile benchmark harness: size, time-to-page-finished and memory of webview
# apps that each show https://alkimist.dev/ in one full-screen web view.
#
#   ruby benchmarks/mobile_harness.rb DIR --ios UDID --android SERIAL
#   ruby benchmarks/mobile_harness.rb DIR --ios UDID --runs 3 --only werb,swift
#   ruby benchmarks/mobile_harness.rb DIR --sizes            sizes only, launches nothing
#   ruby benchmarks/mobile_harness.rb DIR --report           print the tables from results.json
#
# DIR holds the apps (the comparison apps are Swift, Kotlin, Dart, JavaScript
# and Rust, so they live outside this repository) and apps.json, which lists
# them:
#
#   [{ "id": "werb", "label": "werb", "version": "werb 0.1.0",
#      "ios":     { "app": "werb/build/ios-simulator-arm64/Bench Werb.app", "bundle": "dev.werb.bench.werb",
#                   "marker": "first page shown", "env": { "WERB_DEBUG": "1" },
#                   "device_app": "werb/build/ios-arm64/Bench Werb.app" },
#      "android": { "apk": "werb/build/android-arm64/Bench Werb.apk", "package": "dev.werb.bench.werb",
#                   "activity": "android.app.NativeActivity", "marker": "first page shown",
#                   "setprop": { "debug.werb": "1" } } }]
#
# marker: text of the line the app writes when its page has finished loading
# (iOS: on its console; Android: in logcat). Results go to DIR/results.json
# and screenshots to DIR/screenshots/. Only the simulator and emulator named
# are touched, and only these apps are started and stopped on them.

require "json"
require "open3"
require "fileutils"
require "timeout"

SETTLE_SECONDS = 10 # wait after "page finished" before reading memory
LOAD_TIMEOUT = 90   # give up on a run after this many seconds
PAUSE = 2
UNTIMED_WAIT = 8    # for an app with no line to read: how long its page is given to load

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
def capture(*command) = Open3.capture2e(*command).first

def folder_bytes(path)
  Dir.glob(File.join(path, "**", "*"), File::FNM_DOTMATCH).select { File.file?(_1) && !File.symlink?(_1) }.sum { File.lstat(_1).size }
end

def zipped_bytes(app)
  zip = File.join(Dir.tmpdir, "werb-bench-#{Process.pid}.zip")
  system("ditto", "-c", "-k", "--keepParent", app, zip)
  File.size(zip)
ensure
  FileUtils.rm_f(zip)
end

# A screenshot that is one flat colour compresses to almost nothing; a page does not.
def looks_drawn?(png) = File.size?(png).to_i > 60_000

class IOS
  def initialize(udid, shots)
    @udid, @shots = udid, shots
    @launchd = capture("pgrep", "-f", "launchd_sim.*#{udid}").to_i
    abort "Simulator #{udid} is not running." if @launchd.zero?
  end

  def sizes(app, dir)
    result = { app_bytes: folder_bytes(File.join(dir, app["app"])), zip_bytes: zipped_bytes(File.join(dir, app["app"])) }
    if app["device_app"] && File.directory?(File.join(dir, app["device_app"]))
      result[:device_app_bytes] = folder_bytes(File.join(dir, app["device_app"]))
      result[:device_zip_bytes] = zipped_bytes(File.join(dir, app["device_app"]))
    end
    result
  end

  def install(app, dir) = system("xcrun", "simctl", "install", @udid, File.join(dir, app["app"])) || abort("install failed: #{app["app"]}")

  # WebKit's helper processes of this simulator: pid => rss in KB.
  def helpers
    capture("ps", "-axo", "pid=,ppid=,rss=,comm=").lines.filter_map do |line|
      pid, ppid, rss, comm = line.strip.split(/\s+/, 4)
      [pid.to_i, rss.to_i] if ppid.to_i == @launchd && comm.to_s.match?(/com\.apple\.WebKit\.(WebContent|Networking|GPU)/)
    end.to_h
  end

  def footprint_kb(pid)
    text = capture("footprint", "-p", pid.to_s)
    number, unit = text[/phys_footprint:\s*([\d.]+)\s*(KB|MB|GB)/, 1], text[/phys_footprint:\s*[\d.]+\s*(KB|MB|GB)/, 1]
    number ? (number.to_f * { "KB" => 1, "MB" => 1024, "GB" => 1_048_576 }[unit]).round : nil
  end

  def run(app, id, round)
    system("xcrun", "simctl", "terminate", @udid, app["bundle"], out: File::NULL, err: File::NULL)
    sleep PAUSE
    environment = (app["env"] || {}).to_h { |key, value| ["SIMCTL_CHILD_#{key}", value] }
    marker = app["marker"] && Regexp.new(Regexp.escape(app["marker"]))
    pid = nil
    before = helpers.keys # helpers of apps closed a moment ago may still be around
    # "oslog": true — the app's line goes to the system log, not to its console
    # (React Native in release mode): listen there instead, from before the launch.
    system_log = nil
    if app["oslog"]
      system_log = IO.popen(["xcrun", "simctl", "spawn", @udid, "log", "stream", "--level", "info", "--style", "compact",
                             "--predicate", "eventMessage CONTAINS \"#{app["marker"]}\""], err: File::NULL)
      system_log.gets # its heading: the stream is open
    end
    started = now
    input, output, waiter = Open3.popen2e(environment, "xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", @udid, app["bundle"])
    input.close
    if system_log
      pid = output.gets.to_s[/: (\d+)/, 1]&.to_i
      output = system_log
    end
    loaded = nil
    begin
      Timeout.timeout(marker ? LOAD_TIMEOUT : UNTIMED_WAIT) do
        output.each_line do |line|
          pid ||= line[/#{Regexp.escape(app["bundle"])}: (\d+)/, 1]&.to_i
          next unless marker && line.match?(marker)

          loaded = now
          break
        end
      end
    rescue Timeout::Error
      nil
    end
    result = { loaded_ms: loaded && ((loaded - started) * 1000).round }
    # No line to wait for: the time is not measured, and memory is read after a fixed wait.
    result[:untimed] = true unless marker
    if loaded || !marker
      sleep SETTLE_SECONDS
      pid ||= capture("xcrun", "simctl", "spawn", @udid, "launchctl", "list").lines.grep(/#{Regexp.escape(app["bundle"])}/).first.to_s.split.first.to_i
      helper = helpers.reject { |helper_pid, _| before.include?(helper_pid) }
      result.merge!(app_rss_kb: capture("ps", "-o", "rss=", "-p", pid.to_s).to_i, app_footprint_kb: footprint_kb(pid),
                    helpers_rss_kb: helper.values.sum, helpers_footprint_kb: helper.keys.sum { footprint_kb(_1).to_i }, helper_count: helper.size)
    end
    shot = File.join(@shots, "#{id}-ios-#{round}.png")
    system("xcrun", "simctl", "io", @udid, "screenshot", shot, out: File::NULL, err: File::NULL)
    result[:drawn] = looks_drawn?(shot)
    result
  ensure
    system("xcrun", "simctl", "terminate", @udid, app["bundle"], out: File::NULL, err: File::NULL)
    Process.kill("TERM", waiter.pid) rescue nil
    Process.kill("TERM", system_log.pid) rescue nil if system_log
    output&.close rescue nil
  end
end

class Droid
  def initialize(serial, shots)
    @serial, @shots = serial, shots
  end

  def adb(*arguments) = capture("adb", "-s", @serial, *arguments)
  def sizes(app, dir) = { apk_bytes: File.size(File.join(dir, app["apk"])) }

  def install(app, dir)
    adb("install", "-r", File.join(dir, app["apk"])).include?("Success") or abort("install failed: #{app["apk"]}")
    (app["setprop"] || {}).each { |name, value| adb("shell", "setprop", name, value) }
  end

  # "TOTAL PSS:   123456   TOTAL RSS:   234567" of a process, in KB.
  def memory(process)
    text = adb("shell", "dumpsys", "meminfo", process)
    [text[/TOTAL PSS:\s*(\d+)/, 1].to_i, text[/TOTAL RSS:\s*(\d+)/, 1].to_i]
  end

  def renderer_pids = adb("shell", "ps", "-A", "-o", "PID,NAME").lines.filter_map { _1.split.first if _1.include?("sandboxed_process") }

  def run(app, id, round)
    adb("shell", "am", "force-stop", app["package"])
    sleep PAUSE
    adb("logcat", "-c")
    marker = app["marker"] && Regexp.new(Regexp.escape(app["marker"]))
    log = IO.popen(["adb", "-s", @serial, "logcat", "-v", "raw"], err: File::NULL)
    before = renderer_pids
    started = now
    adb("shell", "am", "start", "-n", "#{app["package"]}/#{app["activity"]}")
    loaded = nil
    begin
      Timeout.timeout(LOAD_TIMEOUT) do
        log.each_line do |line|
          next unless line.match?(marker)

          loaded = now
          break
        end
      end
    rescue Timeout::Error
      nil
    end if marker
    result = { loaded_ms: loaded && ((loaded - started) * 1000).round }
    # No line to wait for: the time is not measured, and memory is read after a fixed wait.
    unless marker
      sleep UNTIMED_WAIT
      result[:untimed] = true
    end
    if loaded || !marker
      sleep SETTLE_SECONDS
      pss, rss = memory(app["package"])
      # The web view's page runs in a process of its own, the same for every app.
      renderers = renderer_pids - before
      renderer = renderers.map { memory(_1) }
      result.merge!(app_pss_kb: pss, app_rss_kb: rss, renderer_pss_kb: renderer.sum(&:first), renderer_rss_kb: renderer.sum(&:last), renderer_count: renderers.size)
    end
    shot = File.join(@shots, "#{id}-android-#{round}.png")
    File.binwrite(shot, IO.popen(["adb", "-s", @serial, "exec-out", "screencap", "-p"], &:read))
    result[:drawn] = looks_drawn?(shot)
    result
  ensure
    Process.kill("TERM", log.pid) rescue nil
    log&.close
    adb("shell", "am", "force-stop", app["package"])
  end
end

def median(values) = values.empty? ? nil : values.sort[values.size / 2]
def megabytes(bytes) = bytes ? format("%.2f MB", bytes / 1_000_000.0) : "–"
def mebibytes(kb) = kb ? "#{(kb / 1024.0).round} MB" : "–"

def report(results)
  %w[ios android].each do |system|
    rows = results["apps"].select { _1[system] }
    next if rows.empty?

    puts "", "### #{system == "ios" ? "iOS Simulator" : "Android emulator"}", ""
    if system == "ios"
      puts "| Tool | Version | .app (Simulator) | zipped | .app (iPhone, unsigned) | zipped | Time to page finished: median (min–max) | Memory (RSS) app / WebKit helpers | phys_footprint app / helpers | Page drawn |",
           "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"
    else
      puts "| Tool | Version | .apk | Time to page finished: median (min–max) | Memory (PSS) app / web view renderer | RSS app / renderer | Page drawn |",
           "| --- | --- | ---: | ---: | ---: | ---: | ---: |"
    end
    rows.each do |row|
      data = row[system]
      runs = data["runs"] || []
      times = runs.filter_map { _1["loaded_ms"] }
      time = if runs.empty? then "–"
             elsif runs.all? { _1["untimed"] } then "not measured"
             elsif times.empty? then "did not finish"
             else "#{median(times)} ms (#{times.min}–#{times.max})"
             end
      drawn = runs.empty? ? "–" : "#{runs.count { _1["drawn"] }}/#{runs.size}"
      middle = ->(key) { median(runs.filter_map { _1[key] }) }
      if system == "ios"
        puts "| #{row["label"]} | #{row["version"]} | #{megabytes(data["app_bytes"])} | #{megabytes(data["zip_bytes"])} | #{megabytes(data["device_app_bytes"])} | #{megabytes(data["device_zip_bytes"])} | #{time} | " \
             "#{mebibytes(middle["app_rss_kb"])} / #{mebibytes(middle["helpers_rss_kb"])} | #{mebibytes(middle["app_footprint_kb"])} / #{mebibytes(middle["helpers_footprint_kb"])} | #{drawn} |"
      else
        puts "| #{row["label"]} | #{row["version"]} | #{megabytes(data["apk_bytes"])} | #{time} | #{mebibytes(middle["app_pss_kb"])} / #{mebibytes(middle["renderer_pss_kb"])} | " \
             "#{mebibytes(middle["app_rss_kb"])} / #{mebibytes(middle["renderer_rss_kb"])} | #{drawn} |"
      end
    end
  end
end

dir = File.expand_path(ARGV.shift || abort("usage: mobile_harness.rb DIR [--ios UDID] [--android SERIAL] [--runs N] [--only a,b] [--sizes] [--report]"))
options = { runs: 5 }
until ARGV.empty?
  case ARGV.shift
  when "--ios" then options[:ios] = ARGV.shift
  when "--android" then options[:android] = ARGV.shift
  when "--runs" then options[:runs] = ARGV.shift.to_i
  when "--only" then options[:only] = ARGV.shift.split(",")
  when "--sizes" then options[:sizes] = true
  when "--report" then options[:report] = true
  end
end
results_path = File.join(dir, "results.json")
if options[:report]
  report(JSON.parse(File.read(results_path)))
  exit
end

apps = JSON.parse(File.read(File.join(dir, "apps.json")))
apps = apps.select { options[:only].include?(_1["id"]) } if options[:only]
shots = File.join(dir, "screenshots")
FileUtils.mkdir_p(shots)
require "tmpdir"
systems = { "ios" => options[:ios] && !options[:sizes] ? IOS.new(options[:ios], shots) : nil,
            "android" => options[:android] && !options[:sizes] ? Droid.new(options[:android], shots) : nil }
sizer = { "ios" => IOS.allocate, "android" => Droid.allocate }
results = { "date" => Time.now.strftime("%Y-%m-%d %H:%M"), "runs" => options[:runs], "settle_seconds" => SETTLE_SECONDS,
            "apps" => apps.map { |app| { "id" => app["id"], "label" => app["label"], "version" => app["version"] } } }

apps.each_with_index do |app, index|
  %w[ios android].each do |system|
    next unless app[system]

    results["apps"][index][system] = sizer[system].sizes(app[system], dir).transform_keys(&:to_s).merge("runs" => [])
    systems[system]&.install(app[system], dir)
  end
end

# Round-robin across the apps, to spread the network's variance; round 0 is a warm-up.
unless options[:sizes]
  (0..options[:runs]).each do |round|
    apps.each_with_index do |app, index|
      %w[ios android].each do |system|
        next unless app[system] && systems[system]

        run = systems[system].run(app[system], app["id"], round)
        warn "#{round.zero? ? "warm-up" : "run #{round}"} #{app["id"]} #{system}: #{run.inspect}"
        results["apps"][index][system]["runs"] << run.transform_keys(&:to_s) unless round.zero?
      end
    end
    File.write(results_path, JSON.pretty_generate(results))
  end
end
File.write(results_path, JSON.pretty_generate(results))
report(JSON.parse(File.read(results_path)))
