require "optparse"
require "fileutils"
require_relative "../werb"
require_relative "builder"

module Werb
  class CLI
    HELP = <<~TEXT
      werb — ship your Ruby web app as a native app

        werb new my_app                           create a new app, ready to run
        werb init --url https://app.example.com   add werb to the app in this folder (Rails, Sinatra, any Rack app)
        werb dev                                  open this app in a desktop window, served from this folder
        werb preview                              open the address from werb.rb in a desktop window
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
      when "new"     then new_app(argv)
      when "init"    then init(argv)
      when "dev"     then dev(argv)
      when "preview" then open_window(Config.load.url.to_s.then { _1.empty? ? raise(Error, "Set app.url in #{CONFIG_PATH} first.") : _1 })
      when "build"   then build(argv, package: false)
      when "dist"    then build(argv, package: true)
      when "version", "--version" then puts VERSION
      else puts HELP
      end
    end

    private

    # How `werb dev` starts each kind of Ruby web app. Rails has none: the
    # shell starts it itself, so its splash shows while Rails boots.
    def detect_framework
      gems = File.exist?("Gemfile") ? File.read("Gemfile") : ""
      script = %w[app.rb main.rb server.rb].find { File.exist?(_1) }
      if File.exist?("bin/rails") then ["Rails", nil]
      elsif File.exist?("config.ru") then [gems[/sinatra|hanami|roda|padrino/i]&.capitalize || "Rack", "bundle exec rackup -o 127.0.0.1 -p %{port}"]
      elsif script && gems.match?(/sinatra/i) then ["Sinatra", "bundle exec ruby #{script} -o 127.0.0.1 -p %{port}"]
      else ["Ruby", nil]
      end
    end

    def config_text(name:, url:, icon:, server:, framework:)
      start = if framework == "Rails" then "# `werb dev` starts Rails by itself. To start it another way:\n  # app.server = \"bin/rails server -b 127.0.0.1 -p %{port}\""
              elsif server then "# How `werb dev` starts the app on this computer.\n  app.server = #{server.inspect}"
              else "# How `werb dev` starts the app on this computer, for example:\n  # app.server = \"bundle exec rackup -o 127.0.0.1 -p %{port}\""
              end
      <<~RUBY
        # Everything about the desktop app. Run `werb dev` to try it,
        # `werb build` to assemble it and `werb dist` to package it.
        Werb.configure do |app|
          app.name = #{name.inspect}

          # The address of your deployed app. The desktop app shows this address;
          # none of your code or data ships inside it.
          app.url = #{url.to_s.inspect}

          #{start}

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
    end

    # Adds werb to the Ruby web app in this folder: Rails, Sinatra, any Rack app.
    def init(argv)
      options = {}
      OptionParser.new do |parser|
        parser.on("--url URL") { options[:url] = _1 }
        parser.on("--name NAME") { options[:name] = _1 }
        parser.on("--force") { options[:force] = true }
      end.parse!(argv)
      existing = Werb.config_path
      raise Error, "#{existing} already exists (use --force to replace it)." if existing && !options[:force]

      path = existing || Werb.new_config_path
      framework, server = detect_framework
      name = options[:name] || Config.guess_name(Dir.pwd)
      icon = Config.existing(Dir.pwd, "public/icon.png") && "public/icon.png"
      File.write(path, config_text(name: name, url: options[:url], icon: icon, server: server, framework: framework))
      puts "Wrote #{path} for “#{name}” (#{framework} app)."
      puts "Set app.url to your app's address before building." if options[:url].to_s.empty?
      puts "Set app.server so that `werb dev` can start the app." if framework == "Ruby"
      puts "No public/icon.png found: set app.icon to give the app an icon." unless icon
    end

    # Creates a new app, ready for `werb dev`: a small Sinatra app with its werb.rb.
    def new_app(argv)
      folder = argv.shift or raise Error, "Name the app: werb new my_app"
      raise Error, "#{folder} already exists." if File.exist?(folder)

      name = File.basename(folder).tr("_-", "  ").split.map(&:capitalize).join(" ")
      FileUtils.mkdir_p(%W[#{folder}/views #{folder}/public])
      Dir.chdir(folder) do
        File.binwrite("public/icon.png", Archive.sample_icon)
        File.write("Gemfile", "source \"https://rubygems.org\"\n\ngem \"sinatra\"\ngem \"puma\"\ngem \"rackup\"\ngem \"werb\"\n")
        File.write("config.ru", "require_relative \"app\"\n\nrun Sinatra::Application\n")
        File.write("app.rb", "require \"sinatra\"\n\nset :public_folder, File.join(__dir__, \"public\")\n\nget \"/\" do\n  erb :index\nend\n")
        File.write("views/index.erb", <<~HTML)
          <!doctype html>
          <html>
            <head>
              <meta charset="utf-8">
              <title>#{name}</title>
              <style>
                body { margin: 0; min-height: 100vh; display: grid; place-items: center; font: 16px system-ui, sans-serif; background: #0b1020; color: #fff; }
                main { text-align: center; }
                img { width: 96px; height: 96px; border-radius: 22px; }
                code { background: #ffffff22; padding: 2px 6px; border-radius: 6px; }
              </style>
            </head>
            <body>
              <main>
                <img src="/icon.png" alt="">
                <h1>#{name}</h1>
                <p>Edit <code>views/index.erb</code> and reload.</p>
                <p>It is <%= Time.now.strftime("%H:%M") %> on your computer.</p>
              </main>
            </body>
          </html>
        HTML
        File.write(".gitignore", "/build/\n/dist/\n")
        File.write("werb.rb", config_text(name: name, url: nil, icon: "public/icon.png", framework: "Sinatra",
                                          server: "bundle exec rackup -o 127.0.0.1 -p %{port}"))
      end
      puts "Created #{folder}: a Sinatra app with its werb.rb.", "", "  cd #{folder}", "  bundle install", "  werb dev", "",
           "When it is deployed, set app.url in werb.rb and run `werb dist`."
    end

    # `werb dev`: the app from this folder, in a desktop window.
    def dev(argv)
      config = Werb.config_path && Config.load
      return open_window(Dir.pwd, *argv) if config&.server.nil? && File.exist?("bin/rails")
      raise Error, "Set app.server in #{CONFIG_PATH} so that `werb dev` can start the app (for example \"bundle exec rackup -o 127.0.0.1 -p %{port}\")." unless config&.server

      require "socket"
      port = TCPServer.open("127.0.0.1", 0) { _1.addr[1] }
      server = Process.spawn({ "PORT" => port.to_s }, config.server.gsub("%{port}", port.to_s), **(Gem.win_platform? ? {} : { pgroup: true }))
      begin
        puts "Starting #{config.name} on port #{port}…"
        deadline = Time.now + 60
        until listening?(port)
          raise Error, "The app stopped before it was ready. Run it by hand to see why: #{config.server.gsub("%{port}", port.to_s)}" if Process.wait(server, Process::WNOHANG)
          raise Error, "The app did not answer on port #{port} within a minute." if Time.now > deadline

          sleep 0.1
        end
        system(settings_handoff, Werb.shell, "http://127.0.0.1:#{port}#{argv.first || "/"}")
      ensure
        Process.kill(Gem.win_platform? ? "KILL" : "TERM", Gem.win_platform? ? server : -server) rescue nil
      end
    end

    def listening?(port)
      TCPSocket.open("127.0.0.1", port).close
      true
    rescue SystemCallError
      false
    end

    # The shell cannot read Ruby, so the settings are handed to it as a temporary settings file.
    def settings_handoff
      return {} unless Werb.config_path

      require "tmpdir"
      handoff = File.join(Dir.tmpdir, "werb-#{Process.pid}.conf")
      File.write(handoff, Config.load.to_conf)
      { "WERB_CONFIG" => handoff }
    end

    # Starts the shell on a folder (embedded) or an address (hosted).
    def open_window(target, *rest) = exec(settings_handoff, Werb.shell, target, *rest)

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
