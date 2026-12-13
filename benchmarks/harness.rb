#!/usr/bin/env ruby
# Benchmark harness: size, time-to-page-loaded and memory of each app.
#
#   ruby harness.rb                 all apps, 1 warm-up + 5 measured runs each
#   ruby harness.rb --runs 3        fewer measured runs
#   ruby harness.rb --only wry,werb only some apps
#   ruby harness.rb --sizes         sizes only, launches nothing
#
# Writes results.json beside this file. Launches each app's executable
# directly (Contents/MacOS/...), one at a time, round-robin across the apps.
# Only ever signals pids it started itself (and their descendants).

require "json"
require "open3"
require "shellwords"
require "tmpdir"
require "tmpdir"
require "time"

HERE = __dir__
SETTLE_SECONDS = 10      # wait after "page loaded" before reading memory
LOAD_TIMEOUT = 60        # give up on a run after this many seconds
PAUSE_BETWEEN_RUNS = 2
WEBKIT_HELPER = /com\.apple\.WebKit\.(WebContent|Networking|GPU)/

# marker: the line each tool prints when the page has finished loading.
APPS = [
  { id: "werb", label: "werb", app: "werb/dist/Bench Werb.app", exe: "BenchWerb",
    marker: /first page shown/, env: { "WERB_DEBUG" => "1" } },
  { id: "wry", label: "Rust (wry + tao)", app: "wry/dist/Bench Wry.app", exe: "bench-wry",
    marker: /\[bench-wry\] page finished/ },
  { id: "tauri", label: "Tauri", app: "tauri/target/release/bundle/macos/Bench Tauri.app", exe: "baseline",
    marker: /\[bench-tauri\] page finished/ },
  { id: "electron", label: "Electron", app: "electron/dist/Bench Electron-darwin-arm64/Bench Electron.app", exe: "Bench Electron",
    marker: /\[bench-electron\] page finished/ },
  { id: "flutter", label: "Flutter", app: "flutter/build/macos/Build/Products/Release/Bench Flutter.app", exe: "Bench Flutter",
    marker: /\[bench-flutter\] page finished/ },
  { id: "ruflet", label: "Ruflet", app: "ruflet/build/macos/Bench Ruflet.app", exe: "Bench Ruflet",
    marker: /\[bench-ruflet\] page finished/ },
  { id: "werb_splash", label: "werb (default splash)", app: "werb_splash/dist/Bench Werb Splash.app", exe: "BenchWerbSplash",
    marker: /first page shown/, env: { "WERB_DEBUG" => "1" } }
].freeze

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# pid => { ppid:, rss_kb:, comm: } for every process on the machine.
def process_table
  table = {}
  `ps -axo pid=,ppid=,rss=,comm=`.each_line do |line|
    pid, ppid, rss, comm = line.strip.split(/\s+/, 4)
    table[pid.to_i] = { ppid: ppid.to_i, rss_kb: rss.to_i, comm: comm.to_s }
  end
  table
end

def descendants(table, root)
  found = [root]
  loop do
    more = table.select { |pid, row| found.include?(row[:ppid]) && !found.include?(pid) }.keys
    break if more.empty?
    found.concat(more)
  end
  found - [root]
end

# phys_footprint in bytes for each pid, or nil where `footprint` can't say.
def footprints(pids)
  return {} if pids.empty?
  Dir.mktmpdir do |dir|
    file = File.join(dir, "fp.json")
    system("footprint", "--json", file, *pids.map(&:to_s), out: File::NULL, err: File::NULL)
    return {} unless File.exist?(file)
    data = JSON.parse(File.read(file))
    data.fetch("processes", []).to_h { |process| [process["pid"], process["footprint"]] }
  end
rescue StandardError
  {}
end

def alive?(pid)
  Process.kill(0, pid)
  true
rescue Errno::ESRCH, Errno::EPERM
  false
end

# TERM, then KILL, exactly the pids given (the app and its descendants).
def stop(pids)
  pids.each { |pid| Process.kill("TERM", pid) rescue nil }
  deadline = now + 3
  sleep 0.1 while now < deadline && pids.any? { |pid| alive?(pid) }
  pids.each { |pid| Process.kill("KILL", pid) rescue nil if alive?(pid) }
end

def sizes(app_path)
  files = Dir.glob(File.join(app_path, "**", "*"), File::FNM_DOTMATCH).select { |path| File.file?(path) || File.symlink?(path) }
  bytes = files.sum { |path| File.lstat(path).size }
  du_kb = `du -sk "#{app_path}"`.to_i
  zip_bytes = Dir.mktmpdir do |dir|
    zip = File.join(dir, "app.zip")
    system("ditto", "-c", "-k", "--keepParent", app_path, zip, exception: true)
    File.size(zip)
  end
  { app_bytes: bytes, app_du_kb: du_kb, zip_bytes: zip_bytes, files: files.size }
end

# Captures only the app's own window (screenshots/<id>.png). A window showing
# the page compresses to ~800 KB as PNG; a blank one to ~80 KB.
BLANK_PNG_LIMIT = 300_000
def window_check(app, pid)
  line = `osascript -l JavaScript "#{File.join(HERE, "winid.js")}" #{pid} 2>/dev/null`.force_encoding("UTF-8").scrub.lines.first.to_s
  window_id, size, title = line.strip.split(" ", 3)
  return { window: nil, page_rendered: false } unless window_id
  shots = File.join(HERE, "screenshots")
  Dir.mkdir(shots) unless Dir.exist?(shots)
  png = File.join(shots, "#{app[:id]}.png")
  File.delete(png) if File.exist?(png)
  system("screencapture", "-x", "-o", "-l", window_id, png, out: File::NULL, err: File::NULL)
  bytes = File.exist?(png) ? File.size(png) : 0
  { window: { size: size, title: title }, screenshot_png_bytes: bytes, page_rendered: bytes > BLANK_PNG_LIMIT }
end

def run_once(app)
  exe = File.join(HERE, app[:app], "Contents", "MacOS", app[:exe])
  before = process_table
  started = now
  # Started the way a person starts an app (through `open`), so that it comes to
  # the front: macOS does not draw a web view hidden behind other windows. The
  # app's output goes to a file, which is read as it grows.
  log = File.join(Dir.tmpdir, "bench-#{app[:id]}-#{Process.pid}.log")
  File.write(log, "")
  flags = app.fetch(:env, {}).flat_map { |key, value| ["--env", "#{key}=#{value}"] }
  system("open", "-n", "--stdout", log, "--stderr", log, *flags, File.join(HERE, app[:app]))
  pid = nil
  200.times do
    pid = `pgrep -n -f #{Shellwords.escape(Regexp.escape(exe))}`.to_i
    break if pid > 0
    sleep 0.01
  end
  raise "#{app[:id]} did not start" unless pid && pid > 0
  output = File.open(log)
  result = { pid: pid, started_at: Time.now.utc.iso8601(3) }
  lines = []
  loaded = nil
  begin
    deadline = started + LOAD_TIMEOUT
    until loaded
      break if now > deadline || !alive?(pid)
      line = output.gets
      unless line
        sleep 0.003
        next
      end
      at = now
      lines << line.chomp
      loaded = at if line.match?(app[:marker])
    end
    if loaded
      result[:page_loaded_ms] = ((loaded - started) * 1000).round(1)
      result[:marker_line] = lines.last
      # Keep draining output so the app never blocks on a full pipe.
      drain = Thread.new { nil }
      sleep SETTLE_SECONDS
      table = process_table
      children = descendants(table, pid)
      helpers = table.select { |helper, row| row[:comm].match?(WEBKIT_HELPER) && !before.key?(helper) && !children.include?(helper) }.keys
      prints = footprints([pid] + children + helpers)
      describe = lambda do |one|
        { pid: one, comm: File.basename(table[one][:comm]), rss_kb: table[one][:rss_kb], footprint_bytes: prints[one] }
      end
      result[:alive_at_snapshot] = table.key?(pid)
      result[:app_process] = table.key?(pid) ? describe.(pid) : nil
      result[:child_processes] = children.map(&describe)
      result[:webkit_helpers] = helpers.map(&describe)
      app_kb = table.dig(pid, :rss_kb).to_i
      helper_kb = (children + helpers).sum { |one| table[one][:rss_kb] }
      result[:rss_app_kb] = app_kb
      result[:rss_helpers_kb] = helper_kb
      result[:rss_total_kb] = app_kb + helper_kb
      all = [pid] + children + helpers
      if all.all? { |one| prints[one] }
        result[:footprint_app_bytes] = prints[pid]
        result[:footprint_helpers_bytes] = (children + helpers).sum { |one| prints[one] }
        result[:footprint_total_bytes] = all.sum { |one| prints[one] }
      end
      # After the memory reading (so it cannot affect it): capture the app's own
      # window and check that the page was really drawn, not a blank window.
      result.merge!(window_check(app, pid))
      drain.kill
    else
      result[:error] = alive?(pid) ? "no page-loaded line within #{LOAD_TIMEOUT} s" : "app exited before page-loaded line"
    end
  ensure
    table = process_table
    stop(([pid] + descendants(table, pid)).select { |one| alive?(one) })
    output.close rescue nil
    # WebKit helpers exit by themselves once their app is gone; wait for that.
    helper_pids = (result[:webkit_helpers] || []).map { |helper| helper[:pid] }
    deadline = now + 8
    sleep 0.2 while now < deadline && helper_pids.any? { |one| alive?(one) }
    result[:helpers_left_running] = helper_pids.select { |one| alive?(one) }
  end
  result[:output_tail] = lines.last(12)
  result
end

# ─────────────────────────────────── main ───────────────────────────────────

runs = 5
only = nil
sizes_only = ARGV.delete("--sizes")
runs = ARGV[ARGV.index("--runs") + 1].to_i if ARGV.include?("--runs")
only = ARGV[ARGV.index("--only") + 1].split(",") if ARGV.include?("--only")
out_file = ARGV.include?("--out") ? ARGV[ARGV.index("--out") + 1] : File.join(HERE, "results.json")

apps = APPS.select { |app| only.nil? || only.include?(app[:id]) }
results = {
  date: Time.now.iso8601,
  machine: {
    model: `sysctl -n hw.model`.strip, chip: `sysctl -n machdep.cpu.brand_string`.strip,
    memory_gb: `sysctl -n hw.memsize`.to_i / 1024**3,
    macos: `sw_vers -productVersion`.strip, build: `sw_vers -buildVersion`.strip, arch: `uname -m`.strip
  },
  method: { measured_runs: runs, warmup_runs: 1, settle_seconds: SETTLE_SECONDS, order: "round-robin", url: "https://alkimist.dev/" },
  apps: {}
}

apps.each do |app|
  path = File.join(HERE, app[:app])
  entry = { label: app[:label], app: app[:app], executable: app[:exe], marker: app[:marker].source }
  if File.directory?(path)
    entry.merge!(sizes(path))
  else
    entry[:build_error] = "app bundle not found"
  end
  entry[:warmup] = []
  entry[:runs] = []
  results[:apps][app[:id]] = entry
  warn format("%-12s %10s bytes  zip %10s bytes", app[:id], entry[:app_bytes], entry[:zip_bytes])
end

save = -> { File.write(out_file, JSON.pretty_generate(results) + "\n") }
save.call
exit if sizes_only

runnable = apps.reject { |app| results[:apps][app[:id]][:build_error] }
(0..runs).each do |round|
  runnable.each do |app|
    run = run_once(app)
    run[:round] = round
    results[:apps][app[:id]][round.zero? ? :warmup : :runs] << run
    warn format("round %d %-12s %8s ms  app %6s MB  helpers %6s MB  rendered=%s %s", round, app[:id], run[:page_loaded_ms] || "-",
                run[:rss_app_kb] && (run[:rss_app_kb] / 1024.0).round(1), run[:rss_helpers_kb] && (run[:rss_helpers_kb] / 1024.0).round(1), run[:page_rendered].inspect, run[:error])
    save.call
    sleep PAUSE_BETWEEN_RUNS
  end
end
