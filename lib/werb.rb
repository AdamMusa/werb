require "json"
require "rbconfig"
require_relative "werb/version"

module Werb
  class Error < StandardError; end

  CONFIG_PATH = "config/desktop.rb"
  ROOT = File.expand_path("..", __dir__)

  # "macos-arm64", "linux-x86_64", "windows-x86_64", ...
  def self.platform
    os = case RbConfig::CONFIG["host_os"]
         when /darwin/ then "macos"
         when /linux/ then "linux"
         when /mswin|mingw/ then "windows"
         else RbConfig::CONFIG["host_os"]
         end
    cpu = RbConfig::CONFIG["host_cpu"].sub(/\Aaarch64\z/, "arm64").sub(/\Aamd64\z/, "x86_64")
    "#{os}-#{cpu}"
  end

  # The native shell for a platform: the program that opens the window and
  # draws the app. One prebuilt shell is needed per platform.
  PLATFORMS = %w[macos-arm64 macos-x86_64 windows-x86_64 linux-x86_64 linux-arm64].freeze

  def self.shells_dir = ENV["WERB_SHELLS"] || File.join(ROOT, "shells")

  # Platforms this copy of the gem carries a shell for.
  def self.available_platforms
    PLATFORMS.select { |platform| File.file?(shell_path(platform)) }
  end

  def self.shell_path(platform)
    File.join(shells_dir, platform, platform.start_with?("windows") ? "werb.exe" : "werb")
  end

  def self.shell(platform = self.platform)
    path = shell_path(platform)
    return path if File.file?(path)

    available = available_platforms
    raise Error, "No shell for #{platform} in this version of the gem (available: #{available.empty? ? "none" : available.join(", ")})."
  end

  # "windows" → "windows-x86_64"; "all" → every platform a shell exists for.
  def self.resolve_targets(names)
    names = [platform] if names.empty?
    names.flat_map do |name|
      next available_platforms if name == "all"
      next [name] if PLATFORMS.include?(name)

      matches = PLATFORMS.select { |candidate| candidate.start_with?("#{name}-") }
      raise Error, "Unknown target #{name.inspect}. Use macos, windows, linux, all, or one of: #{PLATFORMS.join(", ")}." if matches.empty?

      # Prefer this machine's processor, then whichever shell exists.
      cpu = platform.split("-").last
      [matches.find { _1.end_with?(cpu) && File.file?(shell_path(_1)) } || matches.find { File.file?(shell_path(_1)) } || matches.first]
    end.uniq
  end

  # What config/desktop.rb sets:
  #
  #   Werb.configure do |app|
  #     app.name = "Alkimist"
  #     app.url  = "https://app.example.com"
  #     app.window width: 1200, height: 800
  #   end
  class Settings
    attr_accessor :name, :url, :identifier, :version, :icon

    def initialize
      @window, @splash = {}, {}
    end

    # app.window width: 1200, height: 800
    def window(**options) = @window.merge!(options.transform_keys(&:to_s))

    # app.splash background: "#0b1020", color: "#ffffff", text: "Starting…", html: "desktop/splash.html"
    # app.splash false   — no splash: a hosted app is requested directly, which shows
    #                      its first page sooner but leaves the window empty until then.
    def splash(enabled = true, **options)
      @splash = enabled ? (@splash || {}).merge(options.transform_keys(&:to_s)) : false
    end

    def to_h
      { "name" => name, "url" => url, "identifier" => identifier, "version" => version, "icon" => icon,
        "window" => @window, "splash" => @splash }.reject { |_, value| value.nil? || value == {} }
    end
  end

  # Settings in the form the native shell reads: one `key=value` per line,
  # nested settings as `window.width=1200`. The shell is deliberately too small
  # to carry a JSON or Ruby reader.
  def self.conf(settings, prefix = "")
    settings.flat_map do |key, value|
      case value
      when Hash  then conf(value, "#{prefix}#{key}.").lines(chomp: true)
      when false then "#{prefix}#{key}=off"
      when nil   then []
      else "#{prefix}#{key}=#{value.to_s.gsub(/\s*\n\s*/, " ")}"
      end
    end.join("\n") + "\n"
  end

  def self.configure
    @settings = Settings.new
    yield @settings
    @settings
  end

  # Settings from config/desktop.rb, with a default for everything but the address.
  # The file is plain Ruby, so it can read ENV or branch as it likes; it is run
  # by itself, without booting Rails.
  class Config
    attr_reader :root, :data

    def self.load(root = Dir.pwd)
      path = File.join(root, CONFIG_PATH)
      raise Error, "#{CONFIG_PATH} not found. Run `werb init` first." unless File.exist?(path)

      Werb.instance_variable_set(:@settings, nil)
      Kernel.load(path)
      settings = Werb.instance_variable_get(:@settings)
      raise Error, "#{CONFIG_PATH} must call Werb.configure { |app| ... }." unless settings

      new(root, settings.to_h)
    rescue ScriptError, StandardError => e
      raise if e.is_a?(Error)

      raise Error, "#{CONFIG_PATH} could not be loaded: #{e.message}"
    end

    def initialize(root, data)
      @root, @data = root, data
    end

    # The settings in the form the native shell reads.
    def to_conf = Werb.conf(data.merge("name" => name))

    def name       = data["name"] || Config.guess_name(root)
    def url        = data["url"]
    def version    = data["version"] || "1.0.0"
    def identifier = data["identifier"] || "com.example.#{name.downcase.gsub(/[^a-z0-9]+/, "")}"
    def icon_path  = Config.existing(root, data["icon"], "public/icon.png", "public/apple-touch-icon.png")
    def splash_html_path = data["splash"].is_a?(Hash) ? Config.existing(root, data["splash"]["html"]) : nil

    def self.existing(root, *candidates)
      candidates.compact.map { File.join(root, _1) }.find { File.file?(_1) }
    end

    # "module Alkimist" in config/application.rb, else the folder name.
    def self.guess_name(root)
      application = File.join(root, "config/application.rb")
      from_module = File.read(application)[/^module (\w+)/, 1] if File.exist?(application)
      (from_module || File.basename(File.expand_path(root))).gsub(/([a-z])([A-Z])/, '\1 \2').tr("_-", "  ").split.map(&:capitalize).join(" ")
    end
  end
end
