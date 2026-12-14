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

  # Where `werb configure` keeps Spinel and what it compiles on this machine.
  def self.home = ENV["WERB_HOME"] || File.join(Dir.home, ".werb")

  # The Spinel revision the runtime is written against.
  SPINEL_REVISION = "a93fdcb7cf574757f514d56adebaddfe9810648e"

  # A runtime comes from the gem; one compiled on this machine by
  # `werb configure` fills in where the gem has none.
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
    raise Error, "No runtime for #{platform} in this version of the gem (available: #{available.empty? ? "none" : available.join(", ")}). `werb configure` can compile one on a #{platform.split("-").first} machine."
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
    attr_accessor :setup
    attr_writer :icon
    alias author= publisher=

    def initialize
      @window, @splash, @icons, @categories, @bundle = {}, {}, {}, nil, nil
    end

    # app.bundle true                    ship the app itself: its files, its server, Ruby and gems
    # app.bundle ignore: ["docs", "*.psd"]   the same, leaving these files out as well
    # app.bundle without: ["development", "test", "staging"]   gem groups left out
    def bundle(enabled = true, **options)
      @bundle = enabled ? (@bundle || {}).merge(options.transform_keys(&:to_s)) : nil
    end
    alias bundle= bundle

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
    # app.splash false     no splash: a hosted app is requested directly, which shows
    #                      its first page sooner but leaves the window empty until then.
    def splash(enabled = true, **options)
      @splash = enabled ? (@splash || {}).merge(options.transform_keys(&:to_s)) : false
    end

    def to_h
      settings = { "name" => name, "url" => url, "server" => server, "identifier" => identifier, "version" => version, "icon" => icon,
                   "description" => description, "publisher" => publisher, "email" => email, "license" => license,
                   "homepage" => homepage, "categories" => @categories, "copyright" => copyright, "icons" => @icons,
                   "window" => @window, "splash" => @splash }.reject { |_, value| value.nil? || value == {} }
      settings["bundle"] = @bundle if @bundle
      settings["setup"] = setup unless setup.nil?
      settings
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

    # A bundled app (app.bundle) carries the web app itself, with its server,
    # Ruby, gems and database, and runs with no network and nothing installed.
    def bundled? = data.key?("bundle")

    # What is never copied into a bundled app, written as in a .gitignore:
    # "/log" is that folder at the top of the app, "node_modules" and "*.psd"
    # match at any depth.
    BUNDLE_IGNORE = %w[.git .github .DS_Store node_modules *.sqlite3 *.sqlite3-* *.sqlite *.sqlite-* .env .env.*
                       /.bundle /log /tmp /test /spec /coverage /build /dist /storage /vendor/bundle
                       /config/master.key /config/credentials/*.key].freeze

    def bundle_ignore = BUNDLE_IGNORE + Array(bundle_options["ignore"]).map(&:to_s)
    # Gem groups left out. A Hanami app keeps its generators in a group of their own (cli).
    def bundle_without = Array(bundle_options["without"] || (hanami? ? %w[development test cli] : %w[development test])).map(&:to_s)

    def rails? = File.file?(File.join(root, "bin/rails"))

    def hanami?
      app = File.join(root, "config/app.rb")
      File.file?(app) && File.binread(app).include?("Hanami::App")
    end

    def locked_gems
      lock = File.join(root, "Gemfile.lock")
      File.file?(lock) ? File.binread(lock) : ""
    end

    # What a bundled app's server is told besides the usual, as NAME => value;
    # %{data} stands for the user's data folder. A Hanami app reads its
    # database's place from DATABASE_URL, so no file of the app needs editing.
    def bundle_environment
      return {} unless hanami? && locked_gems.match?(/^    hanami-db /) && locked_gems.match?(/^    sqlite3 /)

      { "DATABASE_URL" => "sqlite://%{data}/production.sqlite" }
    end
    def bundle_options = data["bundle"].is_a?(Hash) ? data["bundle"] : {}

    # Whether a path inside the app folder ("config/master.key") stays out of the bundle.
    def bundle_ignores?(relative, ignore = bundle_ignore)
      parts = relative.split("/")
      ignore.any? do |pattern|
        pattern = pattern.delete_suffix("/")
        if pattern.include?("/")
          # the path itself, or a folder it is in
          (1..parts.size).any? { File.fnmatch?(pattern.delete_prefix("/"), parts.first(_1).join("/"), File::FNM_PATHNAME | File::FNM_DOTMATCH) }
        else
          parts.any? { File.fnmatch?(pattern, _1, File::FNM_DOTMATCH) }
        end
      end
    end

    # How a bundled app starts its server: app.server, or what the app's kind suggests.
    def bundle_server
      return server if server

      gems = locked_gems
      if rails? then "bin/rails server -b 127.0.0.1 -p %{port}"
      elsif hanami? && gems.match?(/^    puma /)
        "bundle exec puma #{"-C config/puma.rb " if File.file?(File.join(root, "config/puma.rb"))}-b tcp://127.0.0.1:%{port}"
      elsif File.file?(File.join(root, "config.ru"))
        gems.match?(/^    rackup /) || !gems.match?(/^    puma /) ? "bundle exec rackup -o 127.0.0.1 -p %{port}" : "bundle exec puma -b tcp://127.0.0.1:%{port}"
      end
    end

    # Run once after installing and again after each new version, before the
    # server starts: app.setup, or for a Rails or Hanami app with a database,
    # the command that brings it up to date.
    def setup
      return data["setup"] || nil if data.key?("setup")

      return unless bundled?
      return "bin/rails db:prepare" if rails? && File.file?(File.join(root, "config/database.yml"))

      # Without the dump: it is for the developer, and would be written into the app's own folder.
      "bundle exec hanami db migrate --no-dump" if hanami? && locked_gems.match?(/^    hanami-db /)
    end

    # Where a bundled app keeps what it writes (its database, its log), as the
    # runtime works it out on each system. The app's own folder is read-only.
    def self.data_folder(identifier, system, env = ENV)
      case system
      when /\Amacos/ then File.join(env["HOME"].to_s, "Library/Application Support", identifier)
      when /\Awindows/ then File.join(env["LOCALAPPDATA"].to_s.tr("\\", "/"), identifier)
      else File.join(env["XDG_DATA_HOME"].to_s.empty? ? File.join(env["HOME"].to_s, ".local/share") : env["XDG_DATA_HOME"], identifier)
      end
    end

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
      if bundled?
        validate_bundle!
      else
        problem("app.setup only applies to a bundled app (add app.bundle true)") if data["setup"]
        problem("app.url must be set to your app's address (for example https://app.example.com)") if url.to_s.empty?
      end
      problem("app.url must start with https:// or http://") unless url.to_s.empty? || url.match?(%r{\Ahttps?://\S+\z})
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

    def validate_bundle!
      options = data["bundle"]
      unknown = options.keys - %w[ignore without]
      problem("app.bundle does not know #{unknown.first.inspect} (it takes ignore: and without:)") unless unknown.empty?
      %w[ignore without].each do |key|
        value = options[key]
        next if value.nil?

        problem("app.bundle #{key}: must be a list of names, such as #{key == "ignore" ? '["docs", "*.psd"]' : '["development", "test"]'}") unless value.is_a?(Array) && value.all? { (_1.is_a?(String) || _1.is_a?(Symbol)) && !_1.to_s.strip.empty? && !_1.to_s.match?(/[\r\n\0|]/) }
      end
      problem("app.bundle needs a Gemfile and a Gemfile.lock beside it (run `bundle install` first)") unless %w[Gemfile Gemfile.lock].all? { File.file?(File.join(root, _1)) }
      command = bundle_server
      problem("app.bundle needs app.server, the command that starts the app (for example \"bundle exec rackup -o 127.0.0.1 -p %{port}\")") if command.to_s.strip.empty?
      problem("app.server must be one line of text") if !command.is_a?(String) || command.match?(/[\r\n\0]/)
      problem("app.server must say where the port goes, as %{port} (for example \"bundle exec rackup -o 127.0.0.1 -p %{port}\")") unless command.include?("%{port}")
      problem("app.server must listen on 127.0.0.1 only in a bundled app (for example \"bundle exec rackup -o 127.0.0.1 -p %{port}\")") unless command.match?(/127\.0\.0\.1|localhost/)
      problem("app.setup must be one line of text, such as \"bin/rails db:prepare\"") if data["setup"] && (!data["setup"].is_a?(String) || data["setup"].strip.empty? || data["setup"].match?(/[\r\n\0]/))
      validate_rails_bundle! if rails?
    end

    # Two settings of a Rails app that are right on a server and stop a
    # bundled app from working, named before anything is built.
    def validate_rails_bundle!
      production = File.join(root, "config/environments/production.rb")
      if File.file?(production) && File.binread(production).match?(/^\s*config\.(assume_ssl|force_ssl)\s*=\s*true\b/)
        raise Error, "config/environments/production.rb turns on force_ssl or assume_ssl, but a bundled app is served on the user's own computer, over http. " \
                     "Write them as:\n  config.assume_ssl = ENV[\"WERB_DATA\"].nil?\n  config.force_ssl = ENV[\"WERB_DATA\"].nil?"
      end
      database = File.join(root, "config/database.yml")
      if File.file?(database) && File.binread(database).include?("sqlite3") && !File.binread(database).include?("WERB_DATA")
        raise Error, "config/database.yml must keep the production database in the user's data folder, which a bundled app is given as WERB_DATA " \
                     "(the app's own folder is read-only). Under production, write:\n  database: <%= File.join(ENV.fetch(\"WERB_DATA\", \"storage\"), \"production.sqlite3\") %>"
      end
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
