require "minitest/autorun"
require "tmpdir"
require "open3"
require "json"
require "bundler"
require "fileutils"
require "zlib"
require "stringio"
require "rubygems/package"
require "werb"
require "werb/builder"
require "werb/cli"

class WerbTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  # The smallest valid PNG: one transparent pixel.
  PNG = "\x89PNG\r\n\x1A\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\b\x06\0\0\0\x1F\x15\xC4\x89\0\0\0\rIDATx\x9Cc\0\x01\0\0\x05\0\x01\r\n-\xB4\0\0\0\0IEND\xAEB`\x82".b

  def in_app(config: true)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(%W[#{dir}/bin #{dir}/config #{dir}/public])
      File.write("#{dir}/bin/rails", "")
      File.write("#{dir}/config/application.rb", "module BlueWhale\nend\n")
      File.binwrite("#{dir}/public/icon.png", PNG)
      if config
        File.write("#{dir}/config/werb.rb", <<~RUBY)
          Werb.configure do |app|
            app.url = "https://app.example.com"
            app.icon = "public/icon.png"
            app.window width: 1000, height: 700
            app.splash background: "#000000", text: "Starting"
          end
        RUBY
      end
      Dir.chdir(dir) { yield dir }
    end
  end

  def test_settings_are_written_one_per_line
    conf = Werb.conf("name" => "Demo", "window" => { "width" => 900 }, "splash" => false, "icon" => nil)
    assert_equal "name=Demo\nwindow.width=900\nsplash=off\n", conf
  end

  def test_config_is_loaded_with_defaults
    in_app do |dir|
      config = Werb::Config.load(dir)
      assert_equal "Blue Whale", config.name
      assert_equal "https://app.example.com", config.url
      assert_equal "com.example.bluewhale", config.identifier
      assert_equal "1.0.0", config.version
      assert_includes config.to_conf, "window.width=1000"
      assert_includes config.to_conf, "splash.text=Starting"
    end
  end

  def test_missing_config_is_explained
    in_app(config: false) do |dir|
      error = assert_raises(Werb::Error) { Werb::Config.load(dir) }
      assert_match(/werb init/, error.message)
    end
  end

  def test_init_writes_a_config_that_loads
    in_app(config: false) do |dir|
      capture_io { Werb::CLI.new.run(%w[init --url https://x.example.com]) }
      config = Werb::Config.load(dir)
      assert_equal "https://x.example.com", config.url
      assert_equal "Blue Whale", config.name
      assert config.icon_path
    end
  end

  def test_targets
    assert_equal ["windows-x86_64"], Werb.resolve_targets(["windows"])
    assert_equal ["linux-arm64"], Werb.resolve_targets(["linux-arm64"])
    assert_equal Werb.available_platforms, Werb.resolve_targets(["all"])
    assert_raises(Werb::Error) { Werb.resolve_targets(["amiga"]) }
  end

  def test_build_needs_an_address
    in_app do |dir|
      File.write("config/werb.rb", "Werb.configure { |app| app.name = 'X' }\n")
      error = assert_raises(Werb::Error) { builder(dir, "linux-x86_64").build }
      assert_match(/app\.url/, error.message)
    end
  end

  def builder(dir, platform, formats = nil)
    Werb::Builder.new(Werb::Config.load(dir), platform: platform, formats: formats)
  end

  def test_build_assembles_the_app_without_packaging_it
    in_app do |dir|
      result = builder(dir, "windows-x86_64").build
      assert_equal [:app], result.keys
      assert_equal %w[Blue\ Whale.exe WebView2Loader.dll desktop.conf icon.ico icon.png], Dir.children("build/windows-x86_64/Blue Whale").sort
      assert_includes File.read("#{result[:app]}/desktop.conf"), "url=https://app.example.com"
      refute File.exist?("dist")
    end
  end

  def test_windows_setup_program_carries_every_file
    in_app do |dir|
      setup = builder(dir, "windows-x86_64", []).build[:setup]
      assert_equal "dist/Blue Whale-1.0.0-windows-x86_64-setup.exe", setup.delete_prefix("#{File.realpath(dir)}/")
      bytes = File.binread(setup)
      list = bytes.byteslice(-4096, 4096).delete("\0").force_encoding("utf-8")
      assert list.start_with?("WERB-SETUP 1\nname=Blue Whale\nversion=1.0.0\n")
      files = list.scan(/^file=(.+)\|(\d+)\|(\d+)$/)
      assert_equal "Blue Whale.exe", files.first[0]
      assert_equal "0", files.first[1]
      assert_equal 5, files.size
      files.each do |name, start, size|
        assert_equal File.binread("build/windows-x86_64/Blue Whale/#{name}"), bytes.byteslice(start.to_i, size.to_i), name
      end
    end
  end

  def test_windows_zip
    in_app do |dir|
      assert_equal "PK".b, File.binread(builder(dir, "windows-x86_64", ["zip"]).build[:zip], 2)
    end
  end

  def test_linux_deb_tar_and_zip
    { "linux-x86_64" => "amd64", "linux-arm64" => "arm64" }.each do |platform, architecture|
      in_app do |dir|
        result = builder(dir, platform, %w[deb tar zip]).build
        assert_equal %w[blue-whale blue-whale.desktop desktop.conf icon.png], Dir.children(result[:app]).sort
        assert File.executable?("#{result[:app]}/blue-whale") unless Gem.win_platform?
        names = Zlib::GzipReader.open(result[:tar]) { |gz| Gem::Package::TarReader.new(gz).map(&:full_name) }
        assert_includes names, "blue-whale/blue-whale"
        assert_equal "PK".b, File.binread(result[:zip], 2)

        assert_equal "blue-whale_1.0.0_#{architecture}.deb", File.basename(result[:deb])
        deb = File.binread(result[:deb])
        assert deb.start_with?("!<arch>\ndebian-binary   ")
        parts = deb_parts(deb)
        assert_equal %w[debian-binary control.tar.gz data.tar.gz], parts.keys
        control = untar(parts["control.tar.gz"])["./control"]
        assert_includes control, "Package: blue-whale\nVersion: 1.0.0\n"
        assert_includes control, "Architecture: #{architecture}\n"
        assert_includes control, "Depends: libgtk-3-0, libwebkit2gtk-4.1-0\n"
        installed = untar(parts["data.tar.gz"])
        assert_equal File.binread("#{result[:app]}/blue-whale"), installed["./opt/blue-whale/blue-whale"]
        assert_includes installed["./usr/share/applications/blue-whale.desktop"], "Exec=/opt/blue-whale/blue-whale"
        assert installed.key?("./usr/share/pixmaps/blue-whale.png")
      end
    end
  end

  def deb_parts(deb)
    parts, at = {}, 8
    while at < deb.bytesize
      name, size = deb.byteslice(at, 16).strip, deb.byteslice(at + 48, 10).to_i
      parts[name] = deb.byteslice(at + 60, size)
      at += 60 + size + (size.odd? ? 1 : 0)
    end
    parts
  end

  def untar(gz)
    Gem::Package::TarReader.new(Zlib::GzipReader.new(StringIO.new(gz))).to_h { [_1.full_name, _1.read] }
  end

  def test_macos_app_and_packages
    in_app do |dir|
      mac = RbConfig::CONFIG["host_os"].include?("darwin")
      result = builder(dir, "macos-arm64", mac ? %w[dmg zip] : %w[zip]).build
      assert File.file?("#{result[:app]}/Contents/MacOS/BlueWhale")
      assert_includes File.read("#{result[:app]}/Contents/Info.plist"), "com.example.bluewhale"
      assert_includes File.read("#{result[:app]}/Contents/Info.plist"), "<key>MallocSpaceEfficient</key><string>1</string>"
      assert_includes File.read("#{result[:app]}/Contents/Resources/desktop.conf"), "name=Blue Whale"
      assert_equal "PK".b, File.binread(result[:zip], 2)
      assert_operator File.size(result[:dmg]), :>, 100_000 if mac
      error = assert_raises(Werb::Error) { builder(dir, "macos-arm64", ["deb"]) }
      assert_match(/cannot be built as deb/, error.message)
    end
  end

  def test_commands
    in_app do
      out, = capture_io { Werb::CLI.new.run(%w[dist linux-x86_64 --tarz]) }
      assert_match(/Packaged Blue Whale 1\.0\.0 for linux-x86_64/, out)
      assert File.exist?("dist/blue-whale-1.0.0-linux-x86_64.tar.gz")
      out, = capture_io { Werb::CLI.new.run(%w[build windows]) }
      assert_match(/Built Blue Whale/, out)
      assert_raises(Werb::Error) { Werb::CLI.new.run(%w[build linux --deb]) }
      assert_raises(Werb::Error) { Werb::CLI.new.run(%w[dist linux --dmg]) }
    end
  end

  def configure(dir, body)
    File.write("#{dir}/config/werb.rb", "Werb.configure do |app|\n  app.url = \"https://app.example.com\"\n#{body}\nend\n")
    Werb::Config.load(dir)
  end

  def test_mistakes_in_the_config_are_named
    in_app do |dir|
      { 'app.version = "2"' => /app\.version must be three numbers/,
        'app.identifier = "bluewhale"' => /app\.identifier must look like/,
        'app.url = "app.example.com"' => /app\.url must start with/,
        'app.homepage = "example.com"' => /app\.homepage must start with/,
        'app.icon = "public/missing.png"' => /app\.icon was not found/,
        'app.icon = "config/application.rb"' => /app\.icon must be a PNG/,
        'app.icon windows: "public/icon.png"' => /app\.icon windows: must be a \.ico/,
        'app.icon amiga: "public/icon.png"' => /does not know the system/,
        'app.categories "Not A Category"' => /app\.categories must be plain names/,
        "app.description = \"two\\nlines\"" => /app\.description must be one line/ }.each do |line, message|
        error = assert_raises(Werb::Error, line) { configure(dir, "  #{line}").validate! }
        assert_match(message, error.message)
        assert_match(/\Awerb\.rb: /, error.message)
      end
    end
  end

  def test_package_details_and_own_icons
    in_app do |dir|
      File.binwrite("public/own.ico", "\0\0\1\0own".b)
      File.binwrite("public/own.icns", "icnsown".b)
      config = configure(dir, <<~RUBY)
        app.publisher = "Whale Ltd"
        app.email = "sea@example.com"
        app.license = "MIT"
        app.homepage = "https://whale.example.com"
        app.categories "Office", "Network"
        app.icon = "public/icon.png"
        app.icon windows: "public/own.ico", macos: "public/own.icns"
      RUBY
      assert_equal "Whale Ltd <sea@example.com>", config.maintainer
      windows = Werb::Builder.new(config, platform: "windows-x86_64", formats: []).build
      assert_equal "\0\0\1\0own".b, File.binread("#{windows[:app]}/icon.ico")
      assert_includes File.binread(windows[:setup]).byteslice(-4096, 4096), "publisher=Whale Ltd\n"
      mac = Werb::Builder.new(config, platform: "macos-arm64").build
      assert_equal "icnsown".b, File.binread("#{mac[:app]}/Contents/Resources/AppIcon.icns")
      linux = Werb::Builder.new(config, platform: "linux-x86_64", formats: ["deb"]).build
      assert_includes File.read("#{linux[:app]}/blue-whale.desktop"), "Categories=Office;Network;"
      control = untar(deb_parts(File.binread(linux[:deb]))["control.tar.gz"])["./control"]
      assert_includes control, "Maintainer: Whale Ltd <sea@example.com>\n"
      assert_includes control, "Homepage: https://whale.example.com\n"
      # The shell is not told what it has no use for.
      refute_includes File.read("#{linux[:app]}/desktop.conf"), "Whale Ltd"
    end
  end

  def test_the_same_input_gives_the_same_packages
    in_app do |dir|
      first = builder(dir, "linux-x86_64", %w[deb tar zip]).build.slice(:deb, :tar, :zip).transform_values { File.binread(_1) }
      sleep 2.1
      FileUtils.touch(Dir["#{dir}/**/*"])
      again = builder(dir, "linux-x86_64", %w[deb tar zip]).build.slice(:deb, :tar, :zip).transform_values { File.binread(_1) }
      assert_equal first.keys, again.keys
      first.each_key { |kind| assert first[kind] == again[kind], "#{kind} differs between two builds" }
    end
  end

  def test_rpm
    in_app do |dir|
      unless ENV["PATH"].split(File::PATH_SEPARATOR).any? { File.executable?(File.join(_1, "rpmbuild")) }
        error = assert_raises(Werb::Error) { builder(dir, "linux-x86_64", ["rpm"]).build }
        assert_match(/needs rpmbuild/, error.message)
        return
      end
      rpm = builder(dir, "linux-x86_64", ["rpm"]).build[:rpm]
      assert_equal "blue-whale-1.0.0-1.x86_64.rpm", File.basename(rpm)
      assert_equal "\xED\xAB\xEE\xDB".b, File.binread(rpm, 4)
    end
  end

  def test_new_creates_an_app_that_is_ready_to_package
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        out, = capture_io { Werb::CLI.new.run(%w[new sea_otter]) }
        assert_match(/werb dev/, out)
        assert_equal %w[.gitignore Gemfile app.rb config.ru public views werb.rb], Dir.children("sea_otter").sort
        assert_equal [256, 256], Werb::Archive.png_size(File.binread("sea_otter/public/icon.png"))
        config = Werb::Config.load("sea_otter")
        assert_equal "Sea Otter", config.name
        assert_equal "bundle exec rackup -o 127.0.0.1 -p %{port}", config.server
        assert_raises(Werb::Error) { Werb::CLI.new.run(%w[new sea_otter]) }
        # Once it has an address it packages, icon and all.
        File.write("sea_otter/werb.rb", File.read("sea_otter/werb.rb").sub('app.url = ""', 'app.url = "https://otter.example.com"'))
        Dir.chdir("sea_otter") { capture_io { Werb::CLI.new.run(%w[dist linux-x86_64 --deb]) } }
        assert File.exist?("sea_otter/dist/sea-otter_1.0.0_amd64.deb")
        refute_includes File.read("sea_otter/build/linux-x86_64/sea-otter/desktop.conf"), "rackup"
      end
    end
  end

  def test_init_knows_rails_sinatra_and_rack
    { { "bin/rails" => "", "config/application.rb" => "module BlueWhale\nend\n" } => ["config/werb.rb", "Rails", nil],
      { "config.ru" => "run App", "Gemfile" => "gem \"sinatra\"" } => ["werb.rb", "Sinatra", "bundle exec rackup -o 127.0.0.1 -p %{port}"],
      { "config.ru" => "run Hanami.app", "config/app.rb" => "class App < Hanami::App\nend\n", "Gemfile" => "gem \"hanami\", \"~> 2.2\"" } => ["config/werb.rb", "Hanami", "bundle exec rackup -o 127.0.0.1 -p %{port}"],
      { "config.ru" => "run App" } => ["werb.rb", "Rack", "bundle exec rackup -o 127.0.0.1 -p %{port}"],
      { "app.rb" => "", "Gemfile" => "gem 'sinatra'" } => ["werb.rb", "Sinatra", "bundle exec ruby app.rb -o 127.0.0.1 -p %{port}"],
      { "hello.rb" => "" } => ["werb.rb", "Ruby", nil] }.each do |files, (path, framework, server)|
      Dir.mktmpdir do |dir|
        app = File.join(dir, "blue_whale")
        files.each { |name, body| FileUtils.mkdir_p(File.dirname("#{app}/#{name}")) && File.write("#{app}/#{name}", body) }
        Dir.chdir(app) do
          out, = capture_io { Werb::CLI.new.run(%w[init --url https://x.example.com]) }
          assert_match(/Wrote #{Regexp.escape(path)} for “Blue Whale” \(#{framework == "Ruby" ? "web" : framework} app\)/, out)
          config = Werb::Config.load(app)
          assert_equal "Blue Whale", config.name
          server ? assert_equal(server, config.server) : assert_nil(config.server)
          assert config.validate!
          assert_raises(Werb::Error) { Werb::CLI.new.run(%w[init]) }
        end
      end
    end
  end

  def test_configure_reports_readiness
    in_app do
      out, = capture_io { Werb::CLI.new.run(%w[configure --check]) }
      assert_match(/#{Werb.platform}\s+ready: shipped with the gem/, out)
      assert_match(/Windows setup\s+ready: made by werb itself/, out)
      assert_match(%r{config/werb\.rb  ready: Blue Whale 1\.0\.0}, out)
      assert_match(/This computer is ready/, out)
      File.write("config/werb.rb", "Werb.configure { |app| app.url = \"https://x.example.com\"; app.version = \"1\" }\n")
      out, = capture_io { Werb::CLI.new.run(%w[configure --check]) }
      assert_match(/needs attention: werb\.rb: app\.version must be three numbers/, out)
    end
  end

  def test_a_runtime_compiled_here_fills_in_for_a_missing_one
    Dir.mktmpdir do |dir|
      old_home, old_shells = ENV["WERB_HOME"], ENV["WERB_SHELLS"]
      ENV["WERB_HOME"], ENV["WERB_SHELLS"] = "#{dir}/home", "#{dir}/none"
      refute File.file?(Werb.shell_path("linux-x86_64"))
      FileUtils.mkdir_p("#{dir}/home/shells/linux-x86_64")
      File.write("#{dir}/home/shells/linux-x86_64/werb", "x")
      assert_equal "#{dir}/home/shells/linux-x86_64/werb", Werb.shell_path("linux-x86_64")
    ensure
      ENV["WERB_HOME"], ENV["WERB_SHELLS"] = old_home, old_shells
    end
  end

  def test_shells_are_programs_for_their_systems
    starts = { "macos" => "\xCF\xFA\xED\xFE".b, "linux" => "\x7FELF".b, "windows" => "MZ".b }
    refute_empty Werb.available_platforms
    Werb.available_platforms.each do |platform|
      start = starts.fetch(platform.split("-").first)
      assert_equal start, File.binread(Werb.shell_path(platform), start.bytesize), platform
      assert_operator File.size(Werb.shell_path(platform)), :<, 700_000, "#{platform} shell grew past 700 KB"
    end
  end

  # ── bundled apps (app.bundle) ──

  # A Sinatra-shaped app with a lock file that names no gems, so that it can
  # be bundled without the network.
  def in_bundled_app(settings = "app.bundle true\n  app.server = \"ruby server.rb -o 127.0.0.1 -p %{port}\"")
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      { "Gemfile" => "source \"https://rubygems.org\"\n",
        "Gemfile.lock" => "GEM\n  remote: https://rubygems.org/\n  specs:\n\nPLATFORMS\n  ruby\n\nDEPENDENCIES\n\nBUNDLED WITH\n   #{Bundler::VERSION}\n",
        "config.ru" => "run ->(env) { [200, {}, [\"hello\"]] }\n", "server.rb" => "puts \"serving\"\n",
        "views/index.erb" => "<h1>Hello</h1>\n", "public/icon.png" => PNG,
        "werb.rb" => "Werb.configure do |app|\n  app.name = \"Sea Otter\"\n  #{settings}\nend\n",
        # what must stay out of the package
        ".git/HEAD" => "ref\n", ".env" => "SECRET=1\n", ".env.production" => "SECRET=2\n", "log/development.log" => "log\n",
        "tmp/pids/server.pid" => "1\n", "node_modules/left-pad/index.js" => "x\n", "test/app_test.rb" => "\n", "spec/app_spec.rb" => "\n",
        "build/old/app" => "x\n", "dist/old.deb" => "x\n", "storage/development.sqlite3" => "db\n", "db/notes.sqlite3" => "db\n",
        "db/notes.sqlite3-wal" => "db\n", "config/master.key" => "key\n", "vendor/bundle/ruby/gem.rb" => "\n", "docs/manual.md" => "\n",
        "art/logo.psd" => "x\n", ".DS_Store" => "x\n",
        # and what must not be mistaken for it
        "app/models/log.rb" => "\n", "lib/test/helper.rb" => "\n", "vendor/assets/app.css" => "\n", "config/credentials.yml.enc" => "x\n",
        "db/schema.rb" => "\n" }.each do |name, body|
        FileUtils.mkdir_p(File.dirname("#{dir}/#{name}"))
        File.binwrite("#{dir}/#{name}", body)
      end
      Dir.chdir(dir) { yield dir }
    end
  end

  def test_bundle_is_one_setting_and_hosted_apps_are_untouched
    in_bundled_app do |dir|
      config = Werb::Config.load(dir)
      assert config.bundled?
      assert config.validate!, "a bundled app needs no address"
      assert_nil config.url
      assert_equal "ruby server.rb -o 127.0.0.1 -p %{port}", config.bundle_server
      assert_nil config.setup
      assert_equal %w[development test], config.bundle_without
    end
    in_bundled_app("app.bundle ignore: [\"docs\", \"*.psd\"], without: [:development, :test, :staging]\n  app.setup = \"ruby setup.rb\"") do |dir|
      config = Werb::Config.load(dir)
      assert_equal "bundle exec rackup -o 127.0.0.1 -p %{port}", config.bundle_server, "a rack app starts with rackup unless app.server says otherwise"
      assert_equal "ruby setup.rb", config.setup
      assert_equal %w[development test staging], config.bundle_without
      assert_includes config.bundle_ignore, "*.psd"
      assert config.validate!
    end
    in_app do |dir|
      config = Werb::Config.load(dir)
      refute config.bundled?
      # The settings file of a hosted app is what it always was: nothing of bundling reaches it.
      assert_equal "url=https://app.example.com\nicon=icon.png\nwindow.width=1000\nwindow.height=700\nsplash.background=#000000\nsplash.text=Starting\nname=Blue Whale\n",
                   File.read("#{builder(dir, "linux-x86_64").build[:app]}/desktop.conf")
      assert_equal %w[blue-whale blue-whale.desktop desktop.conf icon.png], Dir.children("build/linux-x86_64/blue-whale").sort
    end
  end

  def test_rails_and_rack_apps_are_detected_for_bundling
    in_app do |dir|
      File.write("config/werb.rb", "Werb.configure { |app| app.bundle true }\n")
      File.write("Gemfile", "")
      File.write("Gemfile.lock", "")
      config = Werb::Config.load(dir)
      assert_equal "bin/rails server -b 127.0.0.1 -p %{port}", config.bundle_server
      assert_nil config.setup, "no database, nothing to prepare"
      File.write("config/database.yml", "production:\n  adapter: sqlite3\n  database: storage/production.sqlite3\n")
      assert_equal "bin/rails db:prepare", config.setup
      error = assert_raises(Werb::Error) { config.validate! }
      assert_match(%r{config/database\.yml must keep the production database in the user's data folder.*WERB_DATA}m, error.message)
      File.write("config/database.yml", "production:\n  adapter: sqlite3\n  database: <%= File.join(ENV.fetch(\"WERB_DATA\", \"storage\"), \"production.sqlite3\") %>\n")
      assert config.validate!
      FileUtils.mkdir_p("config/environments")
      File.write("config/environments/production.rb", "Rails.application.configure do\n  config.force_ssl = true\nend\n")
      error = assert_raises(Werb::Error) { config.validate! }
      assert_match(/force_ssl or assume_ssl.*config\.force_ssl = ENV\["WERB_DATA"\]\.nil\?/m, error.message)
      File.write("config/environments/production.rb", "Rails.application.configure do\n  # config.force_ssl = true\n  config.force_ssl = ENV[\"WERB_DATA\"].nil?\nend\n")
      assert config.validate!
      File.write("config/werb.rb", "Werb.configure { |app| app.bundle true; app.setup = false }\n")
      assert_nil Werb::Config.load(dir).setup, "app.setup = false turns the Rails default off"
    end
    Dir.mktmpdir do |dir|
      File.write("#{dir}/werb.rb", "Werb.configure { |app| app.bundle true }\n")
      File.write("#{dir}/config.ru", "")
      File.write("#{dir}/Gemfile.lock", "GEM\n  specs:\n    puma (6.4.0)\n    sinatra (4.0.0)\n")
      assert_equal "bundle exec puma -b tcp://127.0.0.1:%{port}", Werb::Config.load(dir).bundle_server
      File.write("#{dir}/Gemfile.lock", "GEM\n  specs:\n    puma (6.4.0)\n    rackup (2.1.0)\n")
      assert_equal "bundle exec rackup -o 127.0.0.1 -p %{port}", Werb::Config.load(dir).bundle_server
    end
  end

  def test_a_hanami_app_is_bundled_with_one_line
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/config")
      File.write("#{dir}/werb.rb", "Werb.configure { |app| app.bundle true }\n")
      File.write("#{dir}/config/app.rb", "require \"hanami\"\n\nmodule Bookshelf\n  class App < Hanami::App\n  end\nend\n")
      File.write("#{dir}/config.ru", "require \"hanami/boot\"\nrun Hanami.app\n")
      File.write("#{dir}/config/puma.rb", "port ENV.fetch(\"HANAMI_PORT\", 2300)\n")
      File.write("#{dir}/Gemfile", "gem \"hanami\"\n")
      File.write("#{dir}/Gemfile.lock", "GEM\n  specs:\n    hanami (2.2.1)\n    hanami-db (2.2.1)\n    puma (6.4.0)\n    rackup (2.1.0)\n    sqlite3 (2.1.0)\n")
      config = Werb::Config.load(dir)
      assert_equal %w[ruby Hanami], [config.plan.kind, config.plan.framework]
      assert_equal "bundle exec puma -C config/puma.rb -b tcp://127.0.0.1:%{port}", config.bundle_server
      assert_equal "bundle exec hanami db migrate --no-dump", config.setup
      assert_equal %w[development test cli], config.bundle_without, "Hanami's generators stay out of the package"
      assert_equal "sqlite://%{data_url}/production.sqlite", config.plan.table("env")["DATABASE_URL"], "the database goes in the user's data folder"
      assert_equal "production", config.plan.table("env")["HANAMI_ENV"]
      assert config.validate!
      refute config.bundle_ignores?("config/db/migrate/1_create_books.rb")
      assert config.bundle_ignores?("db/bookshelf.sqlite"), "the developer's own database stays out"
      assert config.bundle_ignores?(".env")

      # another database, or none: nothing is assumed
      File.write("#{dir}/Gemfile.lock", "GEM\n  specs:\n    hanami (2.2.1)\n    hanami-db (2.2.1)\n    pg (1.5.0)\n    puma (6.4.0)\n")
      refute Werb::Config.load(dir).plan.table("env").key?("DATABASE_URL")
      File.write("#{dir}/Gemfile.lock", "GEM\n  specs:\n    hanami (2.2.1)\n    puma (6.4.0)\n")
      assert_nil Werb::Config.load(dir).setup
      File.delete("#{dir}/config/puma.rb")
      assert_equal "bundle exec puma -b tcp://127.0.0.1:%{port}", Werb::Config.load(dir).bundle_server
      # what the developer sets wins
      File.write("#{dir}/werb.rb", "Werb.configure { |app| app.bundle without: [\"development\"]; app.server = \"bundle exec rackup -o 127.0.0.1 -p %{port}\"; app.setup = \"bundle exec hanami db prepare\" }\n")
      config = Werb::Config.load(dir)
      assert_equal ["bundle exec rackup -o 127.0.0.1 -p %{port}", "bundle exec hanami db prepare", %w[development]], [config.bundle_server, config.setup, config.bundle_without]
    end
    in_bundled_app { |dir| refute Werb::Config.load(dir).plan.table("env").key?("DATABASE_URL"), "only a Hanami app is given a DATABASE_URL" }
  end

  def test_mistakes_in_a_bundled_app_are_named
    in_bundled_app do |dir|
      set = ->(body) { File.write("#{dir}/werb.rb", "Werb.configure do |app|\n  app.name = \"Sea Otter\"\n#{body}\nend\n") && Werb::Config.load(dir) }
      { "  app.bundle true\n  app.server = \"ruby server.rb\"" => /app\.server must say where the port goes, as %\{port\}/,
        "  app.bundle true\n  app.server = \"ruby server.rb -p %{port}\"" => /app\.server must listen on 127\.0\.0\.1 only/,
        "  app.bundle true\n  app.server = \"ruby server.rb -o 0.0.0.0 -p %{port}\"" => /app\.server must listen on 127\.0\.0\.1 only/,
        "  app.bundle true\n  app.server = \"ruby a.rb -o 127.0.0.1 -p %{port}\\nruby b.rb\"" => /app\.server must be one line/,
        "  app.bundle true\n  app.setup = \"\"" => /app\.setup must be one line of text/,
        "  app.bundle true\n  app.setup = 5" => /app\.setup must be one line of text/,
        "  app.bundle ignore: \"docs\"" => /app\.bundle ignore: must be a list of names/,
        "  app.bundle without: [\"\"]" => /app\.bundle without: must be a list of names/,
        "  app.bundle compress: true" => /app\.bundle does not know "compress"/,
        "  app.url = \"https://x.example.com\"\n  app.setup = \"ruby setup.rb\"" => /app\.setup only applies to a bundled app/ }.each do |body, message|
        error = assert_raises(Werb::Error, body) { set.call(body).validate! }
        assert_match(message, error.message)
        assert_match(/\Awerb\.rb: /, error.message)
      end
      File.delete("config.ru")
      error = assert_raises(Werb::Error) { set.call("  app.bundle true").validate! }
      assert_match(/\Awerb\.rb: app\.bundle needs app\.server/, error.message)
      File.delete("Gemfile.lock")
      error = assert_raises(Werb::Error) { set.call("  app.bundle true\n  app.server = \"ruby server.rb -o 127.0.0.1 -p %{port}\"").validate! }
      assert_match(/\Awerb\.rb: app\.bundle needs a Gemfile and a Gemfile\.lock/, error.message)
    end
  end

  def test_what_stays_out_of_a_bundled_app
    config = Werb::Config.new(".", "bundle" => { "ignore" => ["docs", "*.psd", "/private/"] })
    %w[.git/HEAD .github/workflows/ci.yml log/production.log tmp/cache/x node_modules/a/b.js app/javascript/node_modules/a.js
       test/app_test.rb spec/app_spec.rb build/macos-arm64/x dist/app.dmg storage/production.sqlite3 db/development.sqlite3
       db/development.sqlite3-shm vendor/bundle/ruby/x config/master.key config/credentials/production.key .env .env.local
       .bundle/config coverage/index.html .DS_Store app/.DS_Store docs/manual.md art/logo.psd private/notes.txt].each do |path|
      assert config.bundle_ignores?(path), "#{path} should stay out"
    end
    %w[app/models/log.rb app/views/test/show.erb lib/build/tool.rb lib/tmp.rb vendor/assets/app.css config/credentials.yml.enc
       config/credentials/production.yml.enc db/schema.rb db/migrate/1_create_notes.rb public/assets/app.css app/private/x.rb
       Gemfile.lock config.ru environment.rb].each do |path|
      refute config.bundle_ignores?(path), "#{path} should go in"
    end
    refute Werb::Config.new(".", "bundle" => {}).bundle_ignores?("docs/manual.md"), "only the app's own list names docs"
  end

  def test_gems_that_open_a_library_at_run_time_are_pointed_out
    in_bundled_app do |dir|
      assert_empty Werb::Bundle.notes(Werb::Config.load(dir))
      File.write("Gemfile.lock", "GEM\n  specs:\n    image_processing (1.14.0)\n      ruby-vips (>= 2.0.17, < 3)\n    ruby-vips (2.2.5)\n    sinatra (4.0.0)\n")
      assert_equal ["ruby-vips looks for libvips on the user's computer when it runs; libvips is not in the package."], Werb::Bundle.notes(Werb::Config.load(dir))
    end
  end

  def test_the_data_folder_is_the_users_own_on_each_system
    id = "com.example.seaotter"
    assert_equal "/Users/ada/Library/Application Support/#{id}", Werb::Config.data_folder(id, "macos-arm64", "HOME" => "/Users/ada")
    assert_equal "/home/ada/.local/share/#{id}", Werb::Config.data_folder(id, "linux-x86_64", "HOME" => "/home/ada")
    assert_equal "/home/ada/.local/share/#{id}", Werb::Config.data_folder(id, "linux-arm64", "HOME" => "/home/ada", "XDG_DATA_HOME" => "")
    assert_equal "/data/ada/#{id}", Werb::Config.data_folder(id, "linux-x86_64", "HOME" => "/home/ada", "XDG_DATA_HOME" => "/data/ada")
    assert_equal "C:/Users/ada/AppData/Local/#{id}", Werb::Config.data_folder(id, "windows-x86_64", "LOCALAPPDATA" => "C:\\Users\\ada\\AppData\\Local")
    # The runtime works the same folders out by itself, and never one inside the app.
    shell = File.read("#{ROOT}/shell/shell.rb")
    ["Library/Application Support/\#{identifier}", "XDG_DATA_HOME", ".local/share", "LOCALAPPDATA"].each { assert_includes shell, _1 }
  end

  def test_a_bundled_app_is_built_on_the_system_it_is_for
    in_bundled_app do |dir|
      other = (Werb::PLATFORMS - [Werb.platform]).find { File.file?(Werb.shell_path(_1)) }
      error = assert_raises(Werb::Error) { builder(dir, other).build }
      assert_match(/A bundled app carries the interpreter and the compiled dependencies of the computer that builds it, so #{other} is built on #{other}/, error.message)
      refute File.exist?("build/#{other}"), "nothing is assembled for another system"
    end
  end

  def test_a_bundled_app_holds_the_app_its_interpreter_and_what_starts_them
    skip "no runtime for #{Werb.platform} in this checkout" unless File.file?(Werb.shell_path(Werb.platform))
    in_bundled_app("app.bundle ignore: [\"docs\", \"*.psd\"]\n  app.server = \"ruby server.rb -o 127.0.0.1 -p %{port}\"\n  app.setup = \"bundle exec ruby setup.rb\"\n  app.version = \"1.2.0\"") do |dir|
      result = builder(dir, Werb.platform).build
      root = Werb.platform.start_with?("macos") ? "#{result[:app]}/Contents/Resources" : result[:app]
      conf = File.read("#{root}/desktop.conf").lines(chomp: true).to_h { _1.split("=", 2) }
      version, arch = RbConfig::CONFIG.values_at("ruby_version", "arch")
      windows = Gem.win_platform?
      assert_equal({ "name" => "Sea Otter", "icon" => "icon.png", "bundle" => "on", "identifier" => "com.example.seaotter", "version" => "1.2.0",
                     "server" => "ruby server.rb -o 127.0.0.1 -p %{port}", "setup" => "ruby -rbundler/setup setup.rb",
                     "path" => "app/vendor/bundle/ruby/#{version}/bin|runtime/bin", "folders" => "tmp|tmp/pids|tmp/cache",
                     "unset" => "BUNDLER_SETUP|BUNDLE_BIN_PATH|BUNDLER_VERSION|RUBYOPT|RUBYLIB" }, conf.reject { |key, _| key.start_with?("env.") })
      refute conf.key?("url")
      assert_equal "%{secret}", conf["env.SECRET_KEY_BASE"]
      assert_equal "%{app}/Gemfile", conf["env.BUNDLE_GEMFILE"]
      assert_equal "development:test", conf["env.BUNDLE_WITHOUT"]
      assert_equal "%{root}/runtime/lib/ruby/#{version}:%{root}/runtime/lib/ruby/#{version}/#{arch}", conf["env.RUBYLIB"] unless windows
      refute_includes File.read("#{root}/desktop.conf"), dir, "nothing in the settings names a folder of this computer"

      # the app's files, without what the ignore list names
      inside = Dir.glob("**/*", File::FNM_DOTMATCH, base: "#{root}/app").select { File.file?("#{root}/app/#{_1}") }.reject { _1.start_with?("vendor/bundle/") }.sort
      assert_equal %w[Gemfile Gemfile.lock app/models/log.rb config.ru config/credentials.yml.enc db/schema.rb lib/test/helper.rb public/icon.png server.rb
                      vendor/assets/app.css views/index.erb werb.rb].sort, inside
      assert File.directory?("#{root}/app/vendor/bundle"), "the gems go in a vendor/bundle folder inside the app"
      assert File.exist?("#{dir}/build/#{Werb.platform}/.cache/vendor_bundle"), "dependencies are installed in the build folder, not on this computer"

      # the interpreter, laid out as it lays itself out, and the program that starts the server
      ruby = "#{root}/runtime/bin/#{windows ? "ruby.exe" : "ruby"}"
      assert File.file?(ruby)
      assert File.file?("#{root}/runtime/bin/rubyw.exe") if windows
      assert File.file?("#{root}/runtime/lib/ruby/#{version}/rubygems.rb")
      assert File.file?("#{root}/runtime/lib/ruby/#{version}/#{arch}/rbconfig.rb")
      refute_empty Dir["#{root}/runtime/lib/ruby/gems/#{version}/specifications/default/bundler-*.gemspec"]
      assert File.file?("#{root}/#{windows ? "werb-serve.exe" : "werb-serve"}")
      refute File.exist?("#{root}/werb_boot.rb"), "no script of any language starts the server"
      assert_match(/\A# Left empty by werb/, File.read("#{root}/runtime/lib/ruby/#{version}/rubygems/defaults/operating_system.rb")) unless windows

      # That interpreter runs from where it now is, with nothing of this computer's in its environment.
      env = conf.select { |key, _| %w[env.RUBYLIB env.RUBYOPT env.LD_LIBRARY_PATH].include?(key) }.to_h { |key, value| [key.delete_prefix("env."), value.gsub("%{root}", root)] }
      env = windows ? ENV.to_h.reject { |key, _| key.match?(/\A(RUBY|GEM_|BUNDLE)/i) }.merge(env, "PATH" => "#{ENV["SystemRoot"]}\\System32") : env.merge("HOME" => Dir.home, "PATH" => "/usr/bin:/bin")
      out, status = Open3.capture2e(env, ruby, "-e", "require 'json'; require 'openssl'; require 'psych'; require 'bundler'; print [RbConfig::CONFIG['prefix'], Gem.default_dir, $LOAD_PATH.grep_v(/\\A\#{Regexp.escape(RbConfig::CONFIG['prefix'])}/i)].to_json", unsetenv_others: true)
      assert status.success?, out
      prefix, gems, foreign = JSON.parse(out)
      assert_equal File.realpath("#{root}/runtime").downcase, File.realpath(prefix).downcase, "the interpreter finds itself inside the app"
      assert_equal File.realpath("#{root}/runtime/lib/ruby/gems/#{version}").downcase, File.realpath(gems).downcase
      assert_empty foreign, "nothing outside the app is on its load path"

      if Werb.platform.start_with?("macos")
        binaries = Dir.glob("#{root}/**/*").select { File.file?(_1) && Werb::Bundle::MACH_O.include?(File.binread(_1, 4)) }
        assert_operator binaries.size, :>, 20
        assert_empty Werb::Bundle.outside_macos(binaries), "every program and library loads only from the app and from macOS"
        assert system("codesign", "--verify", "--deep", "--strict", result[:app], err: File::NULL), "the app's signature verifies, nested programs included"
      elsif Werb.platform.start_with?("linux")
        loads = Werb::Bundle.linux_loads(ruby, env["LD_LIBRARY_PATH"])
        refute_empty loads
        loads.each { |name, path| assert name.match?(Werb::Bundle::LINUX_SYSTEM) || path.to_s.start_with?("#{root}/"), "#{name} is loaded from #{path}" }
      end
    end
  end

  # ── the general mechanism: descriptions are data, the engine knows no language ──

  def test_the_engine_names_no_language
    words = /ruby|python|php|node|rails|django|laravel|hanami|sinatra|bundler|gemfile|\bpip\b|composer|npm/i
    %w[lib/werb/bundle.rb lib/werb/plan.rb shell/serve.rb shell/serve_windows.rb].each do |file|
      code = File.read("#{ROOT}/#{file}", encoding: "UTF-8").lines.reject { _1.strip.start_with?("#") }.join.gsub(/\s#\s.*$/, "")
      # the program that runs werb itself is asked for by its Ruby name, and Ruby's own constants are not a language of an app
      code = code.gsub("RbConfig.ruby", "").gsub("RUBY_PLATFORM", "")
      assert_nil code[words], "#{file} names a language: every language is a description in runtimes.rb"
    end
    Werb::RUNTIMES.each do |kind, description|
      assert_empty description.keys - Werb::Plan::WORDS, "#{kind} is described in the words a developer may use"
      Array(description["rules"]).each { |rule| assert_empty rule.keys - Werb::Plan::WORDS - %w[if], "a rule of #{kind} uses the same words" }
      (description["platforms"] || {}).each_value { |over| assert_empty over.keys - Werb::Plan::WORDS }
    end
  end

  def test_what_runs_an_app_is_found_from_its_start_command_and_its_files
    skip "lays out programs the Unix way" if Gem.win_platform?
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      bin = "#{dir}/tools"
      FileUtils.mkdir_p(["#{dir}/app/venv/bin", bin])
      # programs as a developer's computer has them: real ones, and scripts that name their interpreter
      { "python3.12" => "", "php" => "", "node" => "", "gunicorn" => "#!#{bin}/python3.12\n", "npm" => "#!/usr/bin/env node\n", "composer" => "#!/usr/bin/env php\n" }.each do |name, text|
        File.write("#{bin}/#{name}", text)
        File.chmod(0o755, "#{bin}/#{name}")
      end
      File.write("#{dir}/app/manage.py", "#!/usr/bin/env python3.12\n")
      File.write("#{dir}/app/artisan", "#!/usr/bin/env php\n")
      old = ENV["PATH"]
      ENV["PATH"] = bin
      plan = ->(server, files = {}) do
        files.each { |name, text| File.write("#{dir}/app/#{name}", text) }
        Werb::Plan.new("#{dir}/app", {}, server: server, platform: "linux-x86_64")
      ensure
        files.each_key { File.delete("#{dir}/app/#{_1}") }
      end
      # the first word of the command, traced to an interpreter a description knows
      assert_equal ["python", "#{bin}/python3.12"], plan.call("gunicorn mysite.wsgi -b 127.0.0.1:%{port}").then { [_1.kind, _1.found] }, "a script's first line names its interpreter"
      assert_equal ["python", "#{bin}/python3.12"], plan.call("./manage.py runserver 127.0.0.1:%{port}").then { [_1.kind, _1.found] }, "so does a file of the project"
      assert_equal ["php", "#{bin}/php"], plan.call("php artisan serve --host=127.0.0.1 --port=%{port}").then { [_1.kind, _1.found] }
      assert_equal "php", plan.call("artisan serve --host=127.0.0.1 --port=%{port}").kind
      assert_equal ["node", "#{bin}/node"], plan.call("npm start -- --host 127.0.0.1 --port %{port}").then { [_1.kind, _1.found] }
      assert_equal "node", plan.call("node server.js --host 127.0.0.1 --port %{port}", "Gemfile.lock" => "").kind, "the command says more than the files beside it"
      # no command: the project's own files
      File.delete("#{dir}/app/manage.py", "#{dir}/app/artisan")
      assert_equal "python", plan.call(nil, "requirements.txt" => "django\n").kind
      assert_equal "node", plan.call(nil, "package.json" => "{}").kind
      assert_equal "ruby", plan.call(nil, "package.json" => "{}", "Gemfile.lock" => "").kind, "a Ruby app with a package.json is a Ruby app"
      assert_nil plan.call(nil).kind
      assert_nil plan.call("./start --port %{port} --host 127.0.0.1").kind
      # frameworks are rules over a description, by what the project holds
      FileUtils.mkdir_p("#{dir}/app/mysite")
      File.write("#{dir}/app/mysite/wsgi.py", "")
      File.write("#{dir}/app/mysite/settings.py", "DEBUG = True\n")
      django = plan.call(nil, "manage.py" => "", "requirements.txt" => "Django==5.1\ngunicorn==23.0\n")
      assert_equal ["Django", "mysite", "python -m gunicorn %{project}.wsgi --bind 127.0.0.1:%{port} --threads 4", "python manage.py migrate --noinput"],
                   [django.framework, django.located["project"], django["server"], django["setup"]]
      laravel = plan.call(nil, "artisan" => "", "composer.json" => "{}")
      assert_equal ["Laravel", "php artisan migrate --force", "%{data}/storage"], [laravel.framework, laravel["setup"], laravel.table("env")["LARAVEL_STORAGE_PATH"]]
      # and a project's files are checked in the same way: Django must keep its database in WERB_DATA
      File.write("#{dir}/app/werb.rb", "Werb.configure { |app| app.name = \"Shop\"; app.bundle true }\n")
      File.write("#{dir}/app/manage.py", "")
      File.write("#{dir}/app/requirements.txt", "Django==5.1\n")
      error = assert_raises(Werb::Error) { Werb::Config.load("#{dir}/app").validate! }
      assert_match(%r{mysite/settings\.py must keep the database in the user's data folder.*WERB_DATA}m, error.message)
      File.write("#{dir}/app/mysite/settings.py", "NAME = os.environ.get(\"WERB_DATA\")\n")
      assert Werb::Config.load("#{dir}/app").validate!
    ensure
      ENV["PATH"] = old
    end
  end

  def test_a_builtin_description_says_nothing_a_developer_could_not_write
    in_bundled_app do |dir|
      known = Werb::Plan.new(dir, {}, platform: "linux-x86_64")
      assert_equal "ruby", known.kind
      # the same description, handed over as app.bundle would hand it: no built-in one is consulted
      written = Werb::Plan.new(dir, Werb::RUNTIMES["ruby"].merge("runtime" => Werb::RUNTIMES["ruby"]["runtime"]), platform: "linux-x86_64", runtimes: {})
      assert_equal "custom", written.kind
      Werb::Plan::WORDS.each { |word| assert known[word] == written[word], "#{word} comes out the same" unless %w[rules platforms].include?(word) }
      assert known.framework == written.framework
    end
  end

  # A language werb has never heard of, bundled from werb.rb alone: its "interpreter" is a folder with a program in it.
  def test_any_runtime_can_be_described_in_werb_rb
    skip "starts programs the Unix way" if Gem.win_platform?
    skip "no runtime for #{Werb.platform} in this checkout" unless File.file?(Werb.shell_path(Werb.platform))
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      FileUtils.mkdir_p(["#{dir}/lang/bin", "#{dir}/lang/lib/words", "#{dir}/lang/docs", "#{dir}/shop"])
      File.write("#{dir}/lang/bin/talk", "#!/bin/sh\n# an interpreter: prints what it is told to run, and what it was given\necho \"talk runs $1 with $2 on $SHOP_PORT, data $SHOP_DATA, mode $SHOP_MODE\"\n[ \"$1\" = prepare.talk ] && echo prepared > \"$SHOP_DATA/prepared.txt\"\nexit 0\n")
      File.chmod(0o755, "#{dir}/lang/bin/talk")
      File.write("#{dir}/lang/lib/words/hello.txt", "hello\n")
      File.write("#{dir}/lang/docs/manual.txt", "long\n")
      File.write("#{dir}/shop/shop.talk", "#!/usr/local/odd/place/talk\nserve\n")
      File.write("#{dir}/shop/prepare.talk", "prepare\n")
      File.write("#{dir}/shop/werb.rb", <<~RUBY)
        Werb.configure do |app|
          app.name = "Shop"
          app.bundle runtime: #{"#{dir}/lang".inspect}, exclude: ["docs"], path: ["runtime/bin"],
                     install: ["#{dir}/lang/bin/talk fetch %{stage}"], write: { "app/fetched.txt" => "by the install step\\n" },
                     env: { "SHOP_PORT" => "%{port}", "SHOP_DATA" => "%{data}", "SHOP_MODE" => "production" }, folders: ["uploads"], unset: ["SHOP_DEBUG"]
          app.server = "shop.talk --host 127.0.0.1 --port %{port}"
          app.setup = "talk prepare.talk now"
        end
      RUBY
      config = Werb::Config.load("#{dir}/shop")
      assert_equal "custom", config.plan.kind
      result = Dir.chdir("#{dir}/shop") { Werb::Builder.new(config, platform: Werb.platform).build }
      root = Werb.platform.start_with?("macos") ? "#{result[:app]}/Contents/Resources" : result[:app]
      assert_equal %w[bin/talk lib/words/hello.txt], Dir.glob("**/*", base: "#{root}/runtime").select { File.file?("#{root}/runtime/#{_1}") }.sort, "the runtime folder, without what was excluded"
      assert_equal "by the install step\n", File.read("#{root}/app/fetched.txt")
      assert_equal "#!/usr/bin/env talk\nserve\n", File.read("#{root}/app/shop.talk"), "a script no longer names where its interpreter was on this computer"
      conf = File.read("#{root}/desktop.conf")
      ["server=shop.talk --host 127.0.0.1 --port %{port}", "setup=talk prepare.talk now", "path=runtime/bin", "folders=uploads", "unset=SHOP_DEBUG", "env.SHOP_DATA=%{data}"].each { assert_includes conf, _1 }

      # and it runs: werb-serve, as the runtime starts it, finds the interpreter inside the package by its name
      data = "#{dir}/user data"
      keeper = "#{root}/werb-serve"
      system({ "SHOP_DEBUG" => "1" }, keeper, root, data, "4321", Process.pid.to_s)
      log = File.read("#{data}/server.log")
      assert_includes log, "werb: setting up 1.0.0: talk prepare.talk now"
      assert_includes log, "talk runs prepare.talk with now on 4321, data #{data}, mode production"
      assert_includes log, "werb: starting #{root}/runtime/bin/talk #{root}/app/shop.talk --host 127.0.0.1 --port 4321"
      assert_includes log, "talk runs #{root}/app/shop.talk with --host on 4321"
      assert_equal "prepared\n", File.read("#{data}/prepared.txt")
      assert File.directory?("#{data}/uploads")
      assert_equal "1.0.0", File.read("#{data}/version")

      # a folder of this computer written into the settings is caught before the app leaves
      File.write("#{dir}/shop/werb.rb", File.read("#{dir}/shop/werb.rb").sub('"SHOP_MODE" => "production"', "\"SHOP_MODE\" => #{"#{dir}/lang/mode".inspect}"))
      error = assert_raises(Werb::Error) { Dir.chdir("#{dir}/shop") { Werb::Builder.new(Werb::Config.load("#{dir}/shop"), platform: Werb.platform).build } }
      assert_match(/desktop\.conf in the package names a folder of this computer/, error.message)
    end
  end

  # shell/serve.rb is plain Ruby, so what werb-serve does is tried here as Ruby runs it:
  # first start, same version again, a newer version, a setup that fails.
  def test_first_run_upgrades_and_the_environment_the_server_gets
    skip "starts programs the Unix way" if Gem.win_platform?
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      root, data = "#{dir}/Sea Otter.app/Resources", "#{dir}/Application Support/com.example.seaotter"
      FileUtils.mkdir_p(["#{root}/app/bin", "#{root}/runtime/bin"])
      File.symlink(RbConfig.ruby, "#{root}/runtime/bin/ruby")
      File.write("#{root}/app/server.rb", "File.write(File.join(ENV['WERB_DATA'], 'served.txt'), [ARGV.join(' '), Dir.pwd, *ENV.to_h.slice('PORT', 'WERB_ROOT', 'WERB_DATA', 'WERB_PORT', 'WERB_VERSION', 'WERB_SECRET', 'MODE', 'SECRET_KEY_BASE', 'APP_KEY', 'DATABASE_URL', 'UPLOADS', 'EMPTY', 'BUNDLER_SETUP', 'GEM_HOME').map { |k, v| \"\#{k}=\#{v}\" }].join(\"\\n\"))\n")
      File.write("#{root}/app/bin/prepare", "#!/opt/a/developers/own/ruby\nexit 1 if ENV['WERB_VERSION'] == '9.9.9'\nFile.write(File.join(ENV['WERB_DATA'], 'setups.txt'), \"\#{ENV['WERB_VERSION']} after \#{ENV['WERB_PREVIOUS_VERSION']} \#{ARGV.inspect}\\n\", mode: 'a')\n")
      start = lambda do |version|
        File.write("#{root}/desktop.conf", Werb.conf("name" => "Sea Otter", "bundle" => "on", "version" => version, "server" => "ruby server.rb --port %{port}", "setup" => "bin/prepare \"two words\" %{version}",
                                                     "path" => "runtime/bin", "folders" => "tmp|tmp/pids|storage/framework/views", "unset" => "BUNDLER_SETUP|GEM_HOME",
                                                     "env.MODE" => "production", "env.SECRET_KEY_BASE" => "%{secret}", "env.APP_KEY" => "%{key}", "env.EMPTY" => "",
                                                     "env.DATABASE_URL" => "sqlite://%{data_url}/production.sqlite", "env.UPLOADS" => "%{data}/uploads"))
        FileUtils.rm_f("#{data}/served.txt")
        # as the runtime starts it, from a terminal where a developer's tools are at work
        env = { "GEM_HOME" => "/the/developers/gems", "BUNDLER_SETUP" => "/the/developers/bundler/setup", "RUBYOPT" => nil, "BUNDLE_GEMFILE" => nil }
        system(env, RbConfig.ruby, "--disable-gems", "#{ROOT}/shell/serve.rb", root, data, "4321", Process.pid.to_s, chdir: dir, out: File::NULL, err: ENV["WERB_TEST_TRACE"] ? $stderr : File::NULL)
      end

      assert start.call("1.0.0")
      served = File.read("#{data}/served.txt").lines(chomp: true)
      assert_equal "--port 4321", served[0]
      assert_equal "#{root}/app", served[1], "the server runs in the app's folder"
      env = served.drop(2).to_h { _1.split("=", 2) }
      secret = env["WERB_SECRET"]
      assert_match(/\A\h{128}\z/, secret)
      # the data folder has a space in its name: an address writes it %20, a path as it is
      assert_equal({ "PORT" => "4321", "WERB_ROOT" => root, "WERB_DATA" => data, "WERB_PORT" => "4321", "WERB_VERSION" => "1.0.0", "WERB_SECRET" => secret,
                     "MODE" => "production", "SECRET_KEY_BASE" => secret, "APP_KEY" => secret[0, 32], "EMPTY" => "",
                     "DATABASE_URL" => "sqlite://#{data.gsub(" ", "%20")}/production.sqlite", "UPLOADS" => "#{data}/uploads" }, env)
      refute env.key?("BUNDLER_SETUP") || env.key?("GEM_HOME"), "what the description says to take out of the environment is gone"
      assert_equal secret, File.read("#{data}/secret")
      assert_equal 0o600, File.stat("#{data}/secret").mode & 0o777
      assert File.directory?("#{data}/storage/framework/views"), "the folders the app writes to are made"
      assert_equal "1.0.0", File.read("#{data}/version")
      assert_equal "1.0.0 after  [\"two words\", \"1.0.0\"]\n", File.read("#{data}/setups.txt"), "a script is started by the interpreter inside the app, whatever its first line says"
      log = File.read("#{data}/server.log")
      assert_includes log, "werb: Sea Otter 1.0.0 on port 4321, data in #{data}"
      assert_includes log, "werb: setting up 1.0.0: bin/prepare"
      assert_includes log, "werb: starting #{root}/runtime/bin/ruby server.rb --port 4321"
      File.write("#{data}/notes.sqlite3", "the user's data")

      assert start.call("1.0.0")
      assert_equal 1, File.read("#{data}/setups.txt").lines.size, "the same version is not set up twice"
      assert_includes File.read("#{data}/served.txt"), "WERB_SECRET=#{secret}", "the secret is made once"

      assert start.call("1.1.0")
      assert_equal "1.1.0 after 1.0.0 [\"two words\", \"1.1.0\"]\n", File.read("#{data}/setups.txt").lines.last, "a new version is set up, and told the one before"
      assert_equal "1.1.0", File.read("#{data}/version")
      assert_equal "the user's data", File.read("#{data}/notes.sqlite3"), "what the user has survives a new version"

      refute start.call("9.9.9"), "a setup that fails stops the start"
      refute File.exist?("#{data}/served.txt"), "the server is not started on a half-prepared database"
      assert_equal "1.1.0", File.read("#{data}/version"), "and the setup runs again next time"
      assert_includes File.read("#{data}/server.log"), "the setup command failed"
    end
  end

  # However the window's process ends, the server and what the server started end too.
  def test_the_server_does_not_outlive_the_window
    skip "starts programs the Unix way" if Gem.win_platform?
    keeper = File.join(File.dirname(Werb.shell_path(Werb.platform)), "werb-serve")
    skip "no werb-serve for #{Werb.platform} in this checkout" unless File.file?(keeper)
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      FileUtils.mkdir_p("#{dir}/root/app")
      # a server that starts a helper of its own, as some do
      File.write("#{dir}/root/app/serve", "#!/bin/sh\nsleep 300 &\necho $! > \"$WERB_DATA/child.pid\"\necho $$ > \"$WERB_DATA/server.pid\"\nwait\n")
      File.chmod(0o755, "#{dir}/root/app/serve")
      File.write("#{dir}/root/desktop.conf", "name=T\nversion=1.0.0\nserver=serve %{port}\n")
      alive = ->(pid) { Process.kill(0, pid) && true rescue false }
      [:asked, :window_killed].each do |ending|
        data = "#{dir}/data-#{ending}"
        window = Process.spawn("sleep", "300")
        kept = Process.spawn(keeper, "#{dir}/root", data, "4321", window.to_s)
        sleep 0.1 until File.exist?("#{data}/child.pid") && File.size?("#{data}/server.pid")
        server, child = File.read("#{data}/server.pid").to_i, File.read("#{data}/child.pid").to_i
        assert alive.call(server) && alive.call(child)
        ending == :asked ? Process.kill("TERM", kept) : Process.kill("KILL", window)
        Process.wait(window) if ending == :window_killed
        Process.wait(kept)
        sleep 0.3
        refute alive.call(server), "the server is gone (#{ending})"
        refute alive.call(child), "and so is what the server started (#{ending})"
      ensure
        [window, kept, server, child].compact.each { Process.kill("KILL", _1) rescue nil }
        Process.wait(window) rescue nil
      end
    end
  end

  # The promise of the project: every source file is Ruby.
  def test_every_source_file_is_ruby
    other = Dir.chdir(ROOT) { Dir.glob("{lib,exe,shell,test}/**/*.{c,h,m,mm,cc,cpp,rs,go,js,ts,sh,swift,zig}") }
    assert_empty other
    assert_equal %w[desktop_core.rb desktop_linux.rb desktop_macos.rb desktop_windows.rb serve.rb serve_windows.rb setup_windows.rb shell.rb], Dir.children("#{ROOT}/shell").sort
    Dir["#{ROOT}/{lib,shell,test}/**/*.rb"].each do |file|
      assert system(RbConfig.ruby, "-c", file, out: File::NULL, err: File::NULL), "#{file} is not valid Ruby"
    end
  end
end
