require "optparse"
require_relative "../werb"
require_relative "builder"

module Werb
  class CLI
    HELP = <<~TEXT
      werb — turn a Rails app into a desktop app

        werb init --url https://app.example.com   write config/werb.rb
        werb dev                                  open this app in a desktop window, served from this folder
        werb preview                              open the address from config/werb.rb in a desktop window
        werb build [macos] [windows] [linux]      assemble the app into build/ (default: this system)
        werb dist  [macos] [windows] [linux]      package it for handing out, into dist/

      Packages made by `werb dist` (the first of each line is the default):

        macos     --dmg  --zip
        windows   --setup  --zip
        linux     --deb  --tar  --zip

      For example:  werb dist linux --deb --tar      werb dist all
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
      when "build"   then build(argv, package: false)
      when "dist"    then build(argv, package: true)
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
        # Everything about the desktop app. Run `werb dev` to try it,
        # `werb build` to assemble it and `werb dist` to package it.
        Werb.configure do |app|
          app.name = #{name.inspect}

          # The address of your deployed app. The desktop app shows this address;
          # none of your code or data ships inside it.
          app.url = #{(options[:url] || "").inspect}

          app.identifier = #{"com.example.#{name.downcase.gsub(/[^a-z0-9]+/, "")}".inspect}
          app.version = "1.0.0"
          app.window width: 1200, height: 800

          # A square PNG, 256 pixels or larger. It becomes the app's icon on every system.
          #{icon ? "app.icon = #{icon.inspect}" : '# app.icon = "public/icon.png"'}

          # The splash shows the icon and name while the app loads. To change it:
          # app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"
          # app.splash html: "app/views/desktop/splash.html"
          # app.splash false   # request the app directly: faster, but an empty window until it loads

          # Shown by installers and app stores of each system (`werb dist`).
          app.description = #{"#{name} desktop app".inspect}
          # app.publisher = "Your Company"
          # app.email     = "hello@example.com"
          # app.homepage  = "https://example.com"
          # app.copyright = "© #{Time.now.year} Your Company"
          # app.license   = "Proprietary"
          # app.categories "Utility"    # Linux menu sections: Office, Network, Development, …
          # app.icon macos: "art/app.icns", windows: "art/app.ico"   # your own file for one system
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

    # `werb build linux` assembles the app; `werb dist linux --deb` also packages it.
    def build(argv, package:)
      output, dist, targets, formats = "build", "dist", [], []
      OptionParser.new do |parser|
        parser.on("--output DIR", "where the app is assembled (default: build)") { output = _1 }
        parser.on("--dist DIR", "where packages go (default: dist)") { dist = _1 }
        parser.on("--target NAMES", "macos, windows, linux, all (comma-separated)") { targets.concat(_1.split(",")) }
        Builder::FORMATS.values.flatten.uniq.each { |format| parser.on("--#{format}") { formats << format } }
        parser.on("--tarz", "--targz", "the same as --tar") { formats << "tar" }
      end.parse!(argv)
      raise Error, "Packages are made by `werb dist` (for example: werb dist #{argv.join(" ")} --#{formats.first})." unless package || formats.empty?

      config = Config.load
      platforms = Werb.resolve_targets(targets + argv)
      unusable = formats.uniq - platforms.flat_map { Builder.formats_for(_1) }
      raise Error, "--#{unusable.first} does not apply to #{platforms.join(", ")}." unless unusable.empty?

      platforms.each do |platform|
        # Each system takes the packages named for it, or its default.
        wanted = (formats.uniq & Builder.formats_for(platform) if package)
        result = Builder.new(config, output: output, dist: dist, platform: platform, formats: wanted).build
        puts "#{package ? "Packaged" : "Built"} #{config.name} #{config.version} for #{platform}, showing #{config.url}"
        result.each_value { |path| puts "  #{path.delete_prefix("#{Dir.pwd}/")}  (#{megabytes(path)} MB)" }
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
