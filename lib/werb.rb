require "json"
require "rbconfig"
require_relative "werb/version"

module Werb
  class Error < StandardError; end

  # The settings file: config/werb.rb where the app has a config folder
  # (Rails), werb.rb at the top of the app otherwise (Sinatra, Rack, …).
  CONFIG_PATHS = %w[config/werb.rb werb.rb].freeze
  CONFIG_PATH = "werb.rb" # how messages name it

  def self.config_path(root = Dir.pwd) = CONFIG_PATHS.find { File.file?(File.join(root, _1)) }
  def self.new_config_path(root = Dir.pwd) = File.directory?(File.join(root, "config")) ? CONFIG_PATHS[0] : CONFIG_PATHS[1]
  ROOT = File.expand_path("..", __dir__)

  # "macos-arm64", "linux-x86_64", "windows-x86_64", ...
  def self.platform
    os = case RbConfig::CONFIG["host_os"]
         when /darwin/ then "macos"
         when /linux/ then "linux"
         when /mswin|mingw/ then "windows"
         else RbConfig::CONFIG["host_os"]
         end
    cpu = RbConfig::CONFIG["host_cpu"].sub(/\Aaarch64\z/, "arm64").sub(/\A(amd64|x64)\z/, "x86_64")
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

  # Where `werb configure --spinel` keeps what it builds on this machine.
  def self.home = ENV["WERB_HOME"] || File.join(Dir.home, ".werb")

  # The Spinel revision the runtime is written against.
  SPINEL_REVISION = "a93fdcb7cf574757f514d56adebaddfe9810648e"

  # A runtime comes from the gem; one compiled on this machine by
  # `werb configure --spinel` fills in where the gem has none.
  def self.shell_path(platform)
    name = platform.start_with?("windows") ? "werb.exe" : "werb"
    shipped = File.join(shells_dir, platform, name)
    local = File.join(home, "shells", platform, name)
    File.file?(shipped) || !File.file?(local) ? shipped : local
  end

  def self.shell(platform = self.platform)
    path = shell_path(platform)
    return path if File.file?(path)

    available = available_platforms
    raise Error, "No runtime for #{platform} in this version of the gem (available: #{available.empty? ? "none" : available.join(", ")}). `werb configure --spinel` can compile one on a #{platform.split("-").first} machine."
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

  # What config/werb.rb sets:
  #
  #   Werb.configure do |app|
  #     app.name = "Alkimist"
  #     app.url  = "https://app.example.com"
  #     app.window width: 1200, height: 800
  #   end
  class Settings
    attr_accessor :name, :url, :identifier, :version, :server,
                  :description, :publisher, :email, :license, :homepage, :copyright
    attr_writer :icon
    alias author= publisher=

    def initialize
      @window, @splash, @icons, @categories = {}, {}, {}, nil
    end

    # app.icon = "public/icon.png"          one PNG, converted for every system
    # app.icon macos: "art/app.icns", windows: "art/app.ico", linux: "art/app.png"
    #                                       your own file for a system, used as it is
    def icon(path = nil, **systems)
      @icon = path if path
      @icons.merge!(systems.transform_keys(&:to_s))
      @icon
    end

    # app.categories "Office", "Network"    sections of the Linux applications menu
    def categories(*names) = @categories = names.flatten.map(&:to_s)
    def category=(name)
      @categories = [name.to_s]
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
      { "name" => name, "url" => url, "server" => server, "identifier" => identifier, "version" => version, "icon" => icon,
        "description" => description, "publisher" => publisher, "email" => email, "license" => license,
        "homepage" => homepage, "categories" => @categories, "copyright" => copyright, "icons" => @icons,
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

  # Settings from config/werb.rb, with a default for everything but the address.
  # The file is plain Ruby, so it can read ENV or branch as it likes; it is run
  # by itself, without booting Rails.
  class Config
    attr_reader :root, :data

    def self.load(root = Dir.pwd)
      relative = Werb.config_path(root) or raise Error, "#{CONFIG_PATH} not found. Run `werb init` first."
      path = File.join(root, relative)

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

    # What the shell needs once it runs; the rest only describes the package.
    SHELL_KEYS = %w[name url icon window splash].freeze

    # The settings in the form the native shell reads.
    def to_conf = Werb.conf(shell_data)
    def shell_data = data.slice(*SHELL_KEYS).merge("name" => name)

    # How `werb dev` starts the app on this computer; %{port} is filled in.
    def server = data["server"]

    def description = data["description"] || "#{name} desktop app"
    def homepage    = data["homepage"]
    def categories  = data["categories"] || ["Utility"]
    def copyright   = data["copyright"]
    def license     = data["license"] || "Proprietary"
    def publisher   = data["publisher"] || name
    def maintainer  = "#{publisher} <#{data["email"] || "nobody@localhost"}>"

    ICON_KINDS = { "macos" => %w[.icns], "windows" => %w[.ico], "linux" => %w[.png .svg] }.freeze

    # Your own icon file for one system ("macos", "windows", "linux"), if config/werb.rb names one.
    def icon_for(system)
      path = (data["icons"] || {})[system]
      path && File.join(root, path)
    end

    # Checked before anything is built, so that a mistake in config/werb.rb is
    # reported in its own words rather than as a broken package.
    def validate!
      { "name" => name, "description" => description, "publisher" => publisher, "license" => license }.each do |field, value|
        problem("app.#{field} must be one line of text") if value.to_s.strip.empty? || value.match?(/[\r\n\0]/) || value.bytesize > 500
      end
      problem("app.name must contain letters or numbers") unless name.match?(/[A-Za-z0-9]/)
      problem("app.url must be set to your app's address (for example https://app.example.com)") if url.to_s.empty?
      problem("app.url must start with https:// or http://") unless url.match?(%r{\Ahttps?://\S+\z})
      problem("app.homepage must start with https:// or http://") if homepage && !homepage.match?(%r{\Ahttps?://\S+\z})
      problem("app.identifier must look like com.example.app") unless identifier.match?(/\A[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+)+\z/)
      problem("app.version must be three numbers, such as 1.2.0") unless version.match?(/\A\d+\.\d+\.\d+\z/)
      problem("app.categories must be plain names such as Utility or Office") if categories.empty? || categories.any? { !_1.match?(/\A[A-Za-z][A-Za-z0-9-]*\z/) }
      if data["icon"]
        path = File.join(root, data["icon"])
        problem("app.icon was not found: #{data["icon"]}") unless File.file?(path)
        problem("app.icon must be a PNG image") unless File.binread(path, 8) == "\x89PNG\r\n\x1a\n".b
      end
      (data["icons"] || {}).each do |system, relative|
        kinds = ICON_KINDS[system] or problem("app.icon does not know the system #{system.inspect} (use macos, windows, linux)")
        problem("app.icon #{system}: was not found: #{relative}") unless File.file?(File.join(root, relative))
        problem("app.icon #{system}: must be a #{kinds.join(" or ")} file") unless kinds.include?(File.extname(relative).downcase)
      end
      self
    end

    def problem(message) = raise(Error, "#{CONFIG_PATH}: #{message}.")
    # "Blue Whale" → "blue-whale": the program and package name on Linux.
    def slug = name.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "").then { _1.size < 2 ? "app-#{_1}" : _1 }

    def name       = data["name"] || Config.guess_name(root)
    def url        = data["url"]
    def version    = data["version"] || "1.0.0"
    def identifier = data["identifier"] || "com.example.#{name.downcase.gsub(/[^a-z0-9]+/, "")}"
    # The one PNG every system's icon is made from.
    def icon_path  = Config.existing(root, data["icon"], "public/icon.png", "public/apple-touch-icon.png")
    def splash_html_path = data["splash"].is_a?(Hash) ? Config.existing(root, data["splash"]["html"]) : nil

    def self.existing(root, *candidates)
      candidates.compact.map { File.join(root, _1) }.find { File.file?(_1) }
    end

    # "module Alkimist" in config/application.rb, else the folder name.
    def self.guess_name(root)
      application = File.join(root, "config/application.rb")
      from_module = File.read(application)[/^module (\w+)/, 1] if File.exist?(application) && File.exist?(File.join(root, "bin/rails"))
      (from_module || File.basename(File.expand_path(root))).gsub(/([a-z])([A-Z])/, '\1 \2').tr("_-", "  ").split.map(&:capitalize).join(" ")
    end
  end
end
