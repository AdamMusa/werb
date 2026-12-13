require "optparse"
require_relative "../werb"
require_relative "builder"

module Werb
  class CLI
    HELP = <<~TEXT
      werb — turn a Rails app into a desktop app

        werb init --url https://app.example.com   write config/desktop.rb
        werb dev                                  open this app in a desktop window, served from this folder
        werb preview                              open the address from config/desktop.rb in a desktop window
        werb build [--target macos,windows,linux]  build the installable app (default: this system)
    TEXT

    def self.start(argv)
      new.run(argv)
    rescue Error, OptionParser::ParseError => e
      warn "werb: #{e.message}"
      exit 1
    end

    def run(argv)
      case argv.shift
      when "init"    then init(argv)
      when "dev"     then open_window(Dir.pwd, *argv)
      when "preview" then open_window(Config.load.url.to_s.then { _1.empty? ? raise(Error, "Set app.url in #{CONFIG_PATH} first.") : _1 })
      when "build"   then build(argv)
      when "version", "--version" then puts VERSION
      else puts HELP
      end
    end

    private

    def init(argv)
      options = {}
      OptionParser.new do |parser|
        parser.on("--url URL") { options[:url] = _1 }
        parser.on("--name NAME") { options[:name] = _1 }
        parser.on("--force") { options[:force] = true }
      end.parse!(argv)
      raise Error, "This is not a Rails app folder (no bin/rails here)." unless File.exist?("bin/rails")
      raise Error, "#{CONFIG_PATH} already exists (use --force to replace it)." if File.exist?(CONFIG_PATH) && !options[:force]

      name = options[:name] || Config.guess_name(Dir.pwd)
      icon = Config.existing(Dir.pwd, "public/icon.png") && "public/icon.png"
      File.write(CONFIG_PATH, <<~RUBY)
        # Settings for the desktop app. Run `werb dev` to try it and
        # `werb build` to package it.
        Werb.configure do |app|
          app.name = #{name.inspect}

          # The address of your deployed app. The desktop app shows this address;
          # none of your code or data ships inside it.
          app.url = #{(options[:url] || "").inspect}

          app.identifier = #{"com.example.#{name.downcase.gsub(/[^a-z0-9]+/, "")}".inspect}
          app.version = "1.0.0"
          #{icon ? "app.icon = #{icon.inspect}" : '# app.icon = "public/icon.png"'}

          app.window width: 1200, height: 800

          # The splash shows the icon and name while the app loads. To change it:
          # app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"
          # app.splash html: "app/views/desktop/splash.html"
          # app.splash false   # request the app directly: faster, but an empty window until it loads
        end
      RUBY
      puts "Wrote #{CONFIG_PATH} for “#{name}”."
      puts "Set app.url to your app's address before building." if options[:url].to_s.empty?
      puts "No public/icon.png found: set app.icon to give the app an icon." unless icon
    end

    # Starts the shell on a folder (embedded) or an address (hosted). The shell
    # cannot read Ruby, so the settings are handed to it as a temporary settings file.
    def open_window(target, *rest)
      env = {}
      if File.exist?(CONFIG_PATH)
        require "tmpdir"
        handoff = File.join(Dir.tmpdir, "werb-#{Process.pid}.conf")
        File.write(handoff, Config.load.to_conf)
        env["WERB_CONFIG"] = handoff
      end
      exec(env, Werb.shell, target, *rest)
    end

    def build(argv)
      output, targets = "dist", []
      OptionParser.new do |parser|
        parser.on("--output DIR") { output = _1 }
        parser.on("--target NAMES", "macos, windows, linux, all (comma-separated)") { targets.concat(_1.split(",")) }
      end.parse!(argv)
      config = Config.load
      Werb.resolve_targets(targets).each do |platform|
        result = Builder.new(config, output: output, platform: platform).build
        puts "Built #{config.name} #{config.version} for #{platform}, showing #{config.url}"
        result.each_value { |path| puts "  #{path}  (#{megabytes(path)} MB)" }
        note = File.join(File.dirname(Werb.shell(platform)), "UNTESTED")
        puts "  Note: #{File.read(note).strip}" if File.exist?(note)
      end
    end

    def megabytes(path)
      bytes = File.directory?(path) ? Dir[File.join(path, "**/*")].select { File.file?(_1) }.sum { File.size(_1) } : File.size(path)
      (bytes / 1_048_576.0).round(1)
    end
  end
end
