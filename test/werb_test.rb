require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "zlib"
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
        File.write("#{dir}/config/desktop.rb", <<~RUBY)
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
      File.write("config/desktop.rb", "Werb.configure { |app| app.name = 'X' }\n")
      error = assert_raises(Werb::Error) { Werb::Builder.new(Werb::Config.load(dir), output: "dist", platform: "linux-x86_64").build }
      assert_match(/app\.url/, error.message)
    end
  end

  def test_builds_windows_app
    skip "no Windows shell in this copy" unless Werb.available_platforms.include?("windows-x86_64")
    in_app do |dir|
      result = Werb::Builder.new(Werb::Config.load(dir), output: "dist", platform: "windows-x86_64").build
      assert_equal %w[Blue\ Whale.exe WebView2Loader.dll desktop.conf icon.ico icon.png], Dir.children(result[:app]).sort
      assert_includes File.read("#{result[:app]}/desktop.conf"), "url=https://app.example.com"
      assert_equal "PK".b, File.binread(result[:archive], 2)
    end
  end

  def test_builds_linux_apps
    %w[linux-x86_64 linux-arm64].each do |platform|
      next unless Werb.available_platforms.include?(platform)

      in_app do |dir|
        result = Werb::Builder.new(Werb::Config.load(dir), output: "dist", platform: platform).build
        assert_equal %w[blue-whale blue-whale.desktop desktop.conf icon.png], Dir.children(result[:app]).sort
        assert File.executable?("#{result[:app]}/blue-whale") unless Gem.win_platform?
        names = Zlib::GzipReader.open(result[:archive]) { |gz| Gem::Package::TarReader.new(gz).map(&:full_name) }
        assert_includes names, "Blue Whale-#{platform}/blue-whale"
      end
    end
  end

  def test_builds_macos_app
    skip "no macOS shell in this copy" unless Werb.available_platforms.include?("macos-arm64")
    in_app do |dir|
      result = Werb::Builder.new(Werb::Config.load(dir), output: "dist", platform: "macos-arm64").build
      assert File.file?("#{result[:app]}/Contents/MacOS/BlueWhale")
      assert_includes File.read("#{result[:app]}/Contents/Info.plist"), "com.example.bluewhale"
      assert_includes File.read("#{result[:app]}/Contents/Resources/desktop.conf"), "name=Blue Whale"
      assert_equal "PK".b, File.binread(result[:archive], 2)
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

  # The promise of the project: every source file is Ruby.
  def test_every_source_file_is_ruby
    other = Dir.chdir(ROOT) { Dir.glob("{lib,exe,shell,test}/**/*.{c,h,m,mm,cc,cpp,rs,go,js,ts,sh,swift,zig}") }
    assert_empty other
    assert_equal %w[desktop_core.rb desktop_linux.rb desktop_macos.rb desktop_windows.rb shell.rb], Dir.children("#{ROOT}/shell").sort
    Dir["#{ROOT}/{lib,shell,test}/**/*.rb"].each do |file|
      assert system(RbConfig.ruby, "-c", file, out: File::NULL, err: File::NULL), "#{file} is not valid Ruby"
    end
  end
end
