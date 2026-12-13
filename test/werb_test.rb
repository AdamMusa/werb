require "minitest/autorun"
require "tmpdir"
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
    assert_equal Werb.available_platforms & Werb::DESKTOP_PLATFORMS, Werb.resolve_targets(["all"])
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
    starts = { "macos" => "\xCF\xFA\xED\xFE".b, "linux" => "\x7FELF".b, "windows" => "MZ".b, "ios" => "\xCF\xFA\xED\xFE".b, "android" => "\x7FELF".b }
    refute_empty Werb.available_platforms
    Werb.available_platforms.each do |platform|
      start = starts.fetch(platform.split("-").first)
      assert_equal start, File.binread(Werb.shell_path(platform), start.bytesize), platform
      assert_operator File.size(Werb.shell_path(platform)), :<, 700_000, "#{platform} shell grew past 700 KB"
    end
  end

  def test_mobile_targets
    assert_equal ["ios-arm64"], Werb.resolve_targets(["ios"])
    assert_equal ["ios-simulator-arm64"], Werb.resolve_targets(["ios-simulator"])
    assert_equal ["android-arm64"], Werb.resolve_targets(["android"])
    assert_empty Werb.resolve_targets(["all"]).select { Werb.mobile?(_1) }, "`all` means every desktop system"
  end

  def test_mobile_settings
    in_app do |dir|
      config = configure(dir, %(  app.mobile orientation: :portrait, status_bar: :light, background: "#0b1020", edge_to_edge: true))
      assert config.validate!
      assert_includes config.to_conf, "mobile.status_bar=light\n"
      assert_includes config.to_conf, "mobile.edge_to_edge=true\n"
      { %(app.mobile orientation: :sideways) => /orientation: must be :portrait, :landscape, :all/,
        %(app.mobile status_bar: "pink") => /status_bar: must be/,
        %(app.mobile background: "navy") => /background: must be a colour/,
        %(app.mobile colour: "navy") => /does not know colour/,
        %(app.icon ios: "public/missing.png") => /app.icon ios: was not found/ }.each do |line, message|
        error = assert_raises(Werb::Error) { configure(dir, "  #{line}").validate! }
        assert_match message, error.message
      end
    end
  end

  def test_property_lists_are_written_in_ruby
    plist = Werb::IOS.plist("Name" => "A & B", "Families" => [1, 2], "Phone" => true, "Scene" => { "Class" => "RubySceneDelegate" })
    assert_includes plist, "<key>Name</key>\n  <string>A &amp; B</string>"
    assert_includes plist, "<array>\n    <integer>1</integer>\n    <integer>2</integer>\n  </array>"
    assert_includes plist, "<key>Phone</key>\n  <true/>"
    assert_includes plist, "<key>Class</key>\n    <string>RubySceneDelegate</string>"
    if RUBY_PLATFORM.include?("darwin")
      Dir.mktmpdir do |dir|
        File.write("#{dir}/Info.plist", plist)
        assert system("plutil", "-lint", "#{dir}/Info.plist", out: File::NULL), "macOS does not accept the property list"
      end
    end
  end

  def test_ios_app
    skip "an iOS app is assembled on a Mac" unless RUBY_PLATFORM.include?("darwin")
    in_app do |dir|
      configure(dir, %(  app.icon = "public/icon.png"\n  app.mobile orientation: :portrait, status_bar: :light\n  app.splash background: "#0b1020"))
      app = builder(dir, "ios-simulator-arm64").build[:app]
      assert_equal "\xCF\xFA\xED\xFE".b, File.binread("#{app}/BlueWhale", 4)
      conf = File.read("#{app}/werb.conf")
      assert_includes conf, "url=https://app.example.com\n"
      assert_includes conf, "mobile.status_bar=light\n"
      assert_includes conf, "icon=icon.png\n"
      refute_includes conf, "window."
      info = JSON.parse(IO.popen(["plutil", "-convert", "json", "-o", "-", "#{app}/Info.plist"], &:read))
      assert_equal "com.example.bluewhale", info["CFBundleIdentifier"]
      assert_equal "BlueWhale", info["CFBundleExecutable"]
      assert_equal %w[UIInterfaceOrientationPortrait], info["UISupportedInterfaceOrientations"]
      assert_equal "RubySceneDelegate", info.dig("UIApplicationSceneManifest", "UISceneConfigurations", "UIWindowSceneSessionRoleApplication", 0, "UISceneDelegateClassName")
      assert_equal ["iPhoneSimulator"], info["CFBundleSupportedPlatforms"]
      refute info.key?("NSAppTransportSecurity"), "https needs no exception"
      assert system("codesign", "--verify", app, err: File::NULL), "the Simulator app is not signed"

      # Without Xcode's actool the icon goes in as plain images.
      ENV["WERB_NO_ACTOOL"] = "1"
      plain = builder(dir, "ios-simulator-arm64").build[:app]
      assert File.exist?("#{plain}/AppIcon60x60@2x.png")
      refute File.exist?("#{plain}/Assets.car")
      ENV.delete("WERB_NO_ACTOOL")

      # For iPhones: assembled unsigned, and said so; an .ipa is refused until the developer's signing is set.
      phone = builder(dir, "ios-arm64")
      assert_equal ["iPhoneOS"], JSON.parse(IO.popen(["plutil", "-convert", "json", "-o", "-", "#{phone.build[:app]}/Info.plist"], &:read))["CFBundleSupportedPlatforms"]
      assert_match(/not signed/, phone.note)
      error = assert_raises(Werb::Error) { builder(dir, "ios-arm64", []).build }
      assert_match(/app\.ios identity:/, error.message)
      assert_raises(Werb::Error) { Werb::CLI.new.run(%w[dist ios --dmg]) }
    end
  end

  # The files of an .apk, by name: [bytes, offset of the bytes in the .apk, stored?].
  def apk_files(apk)
    ending = apk.rindex("PK\x05\x06".b)
    count, _, start = apk.byteslice(ending + 10, 10).unpack("vVV")
    position, files = start, {}
    count.times do
      method, packed, name_size, extra_size, comment_size, offset = apk.byteslice(position + 10, 2).unpack1("v"), apk.byteslice(position + 20, 4).unpack1("V"),
        *apk.byteslice(position + 28, 6).unpack("vvv"), apk.byteslice(position + 42, 4).unpack1("V")
      name = apk.byteslice(position + 46, name_size)
      local_name, local_extra = apk.byteslice(offset + 26, 4).unpack("vv")
      data_at = offset + 30 + local_name + local_extra
      data = apk.byteslice(data_at, packed)
      files[name] = [method == 8 ? Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(data) : data, data_at, method.zero?]
      position += 46 + name_size + extra_size + comment_size
    end
    [files, start]
  end

  # Checks the signature the way Android does, and answers the certificate that made it.
  def apk_signer(apk)
    _, central_at = apk_files(apk)
    assert_equal "APK Sig Block 42", apk.byteslice(central_at - 16, 16)
    size = apk.byteslice(central_at - 24, 8).unpack1("Q<")
    block_at = central_at - size - 8
    pair = apk.byteslice(block_at + 8, size - 24)
    assert_equal 0x7109871a, pair.byteslice(8, 4).unpack1("V")
    read = lambda do |bytes, at|
      length = bytes.byteslice(at, 4).unpack1("V")
      [bytes.byteslice(at + 4, length), at + 4 + length]
    end
    signers, = read.call(pair, 12)
    signer, = read.call(signers, 0)
    signed, at = read.call(signer, 0)
    signatures, at = read.call(signer, at)
    public_key, = read.call(signer, at)
    signature, = read.call(read.call(signatures, 0).first, 4)
    digests, at = read.call(signed, 0)
    certificates, = read.call(signed, at)
    digest, = read.call(read.call(digests, 0).first, 4)
    certificate = OpenSSL::X509::Certificate.new(read.call(certificates, 0).first)
    assert_equal certificate.public_key.public_to_der, public_key
    assert certificate.public_key.verify(OpenSSL::Digest.new("SHA256"), signature, signed), "the signature does not match"
    ending = apk.byteslice(apk.rindex("PK\x05\x06".b)..)
    ending[16, 4] = [block_at].pack("V")
    assert_equal Werb::Android.content_digest([apk.byteslice(0, block_at), apk.byteslice(central_at...apk.rindex("PK\x05\x06".b)), ending]), digest, "the contents do not match the signed digest"
    certificate
  end

  def test_android_apk_is_assembled_and_signed_in_ruby
    in_app do |dir|
      ENV["WERB_HOME"] = "#{dir}/home"
      configure(dir, %(  app.icon = "public/icon.png"\n  app.mobile orientation: :portrait, status_bar: :light\n  app.splash background: "#0b1020"))
      result = builder(dir, "android-arm64").build
      assert_equal "build/android-arm64/Blue Whale.apk", result[:app].delete_prefix("#{File.realpath(dir)}/")
      apk = File.binread(result[:app])
      files, = apk_files(apk)
      assert_equal %w[AndroidManifest.xml assets/icon.png assets/werb.conf lib/arm64-v8a/libwerb.so res/icon.png resources.arsc], files.keys.sort
      assert_includes files["assets/werb.conf"][0], "url=https://app.example.com\n"
      assert_includes files["assets/werb.conf"][0], "mobile.status_bar=light\n"
      assert_equal File.binread(Werb.shell("android-arm64")), files["lib/arm64-v8a/libwerb.so"][0]
      # Android runs the library straight from the .apk: stored, and on a 16 KB boundary.
      assert files["lib/arm64-v8a/libwerb.so"][2]
      assert_equal 0, files["lib/arm64-v8a/libwerb.so"][1] % 16_384
      assert_equal 0, files["resources.arsc"][1] % 4
      manifest = files["AndroidManifest.xml"][0]
      assert_equal [0x0003, 8, manifest.bytesize], manifest.unpack("vvV")
      %w[com.example.bluewhale android.app.NativeActivity android.app.lib_name sp_Shell_s_created android.permission.INTERNET].each do |text|
        assert_includes manifest, text.encode("UTF-16LE").b, "the manifest does not name #{text}"
      end
      refute_includes manifest, "usesCleartextTraffic".encode("UTF-16LE").b, "https needs no exception"
      assert_equal "/C=US/O=Android/CN=Android Debug", apk_signer(apk).subject.to_s
      assert_match(/debug key/, builder(dir, "android-arm64").tap(&:build).note)
      assert_equal apk, File.binread(builder(dir, "android-arm64").build[:app]), "the same input must give the same .apk"

      # For handing out: the developer's own key, from a PKCS #12 keystore.
      error = assert_raises(Werb::Error) { builder(dir, "android-arm64", []).build }
      assert_match(/app\.android keystore:/, error.message)
      key = OpenSSL::PKey::RSA.new(2048)
      certificate = OpenSSL::X509::Certificate.new
      certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=Blue Whale Ltd")
      certificate.public_key, certificate.serial, certificate.not_before, certificate.not_after = key.public_key, 1, Time.now - 60, Time.now + 3600
      certificate.sign(key, OpenSSL::Digest.new("SHA256"))
      File.binwrite("release.p12", OpenSSL::PKCS12.create("secret", "release", key, certificate).to_der)
      configure(dir, %(  app.android keystore: "release.p12", password: "secret"))
      release = builder(dir, "android-arm64", []).build[:apk]
      assert_equal "dist/Blue Whale-1.0.0-android.apk", release.delete_prefix("#{File.realpath(dir)}/")
      assert_equal "/CN=Blue Whale Ltd", apk_signer(File.binread(release)).subject.to_s
      configure(dir, %(  app.android keystore: "release.p12", password: "wrong"))
      assert_match(/could not be opened/, assert_raises(Werb::Error) { builder(dir, "android-arm64", []).build }.message)

      configure(dir, %(  app.identifier = "com.blue-whale.app"))
      assert_match(/only letters, numbers and underscores/, assert_raises(Werb::Error) { builder(dir, "android-arm64").build }.message)
    ensure
      ENV.delete("WERB_HOME")
    end
  end

  def test_android_binary_xml
    xml = Werb::Android.binary_xml(["manifest", { "versionCode" => 7, "package" => "a.b" }, [["application", { "label" => "A", "hasCode" => false, "icon" => Werb::Android::Reference.new(0x7f010000) }, []]]])
    assert_equal [0x0003, 8, xml.bytesize], xml.unpack("vvV")
    # The attribute numbers follow the strings, in the strings' order: label, icon, hasCode, versionCode.
    pool_size = xml.byteslice(12, 4).unpack1("V")
    assert_equal [0x0180, 8, 24, 0x01010001, 0x01010002, 0x0101000c, 0x0101021b], xml.byteslice(8 + pool_size, 24).unpack("vvVV4")
    assert_includes xml, [0x7f010000].pack("V")
    table = Werb::Android.resource_table("a.b", "res/icon.png")
    assert_equal [0x0002, 12, table.bytesize, 1], table.unpack("vvVV")
    assert_includes table, "res/icon.png"
  end

  # The promise of the project: every source file is Ruby.
  def test_every_source_file_is_ruby
    other = Dir.chdir(ROOT) { Dir.glob("{lib,exe,shell,test}/**/*.{c,h,m,mm,cc,cpp,rs,go,js,ts,sh,swift,zig}") }
    assert_empty other
    assert_equal %w[desktop_core.rb desktop_linux.rb desktop_macos.rb desktop_windows.rb identity.rb mobile.rb mobile_android.rb mobile_ios.rb setup_windows.rb shell.rb], Dir.children("#{ROOT}/shell").sort
    Dir["#{ROOT}/{lib,shell,test}/**/*.rb"].each do |file|
      assert system(RbConfig.ruby, "-c", file, out: File::NULL, err: File::NULL), "#{file} is not valid Ruby"
    end
  end
end
