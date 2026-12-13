require "fileutils"
require "tmpdir"
require "open3"
require "openssl"
require "zlib"
require "digest"
require_relative "archive"

module Werb
  # Assembles the Android app, an .apk, in plain Ruby: no Android SDK, no
  # Gradle and no Java are needed to build one. The .apk holds the shell
  # (shells/android-arm64/werb, Ruby compiled by Spinel, as libwerb.so), the
  # settings and the icon, described to Android by a manifest and signed.
  #
  # The app has no Java code of its own (android:hasCode="false"): its screen
  # is Android's own NativeActivity, which loads libwerb.so.
  class Android
    ABI = { "android-arm64" => "arm64-v8a", "android-x86_64" => "x86_64" }.freeze
    MINIMUM_SDK = 24 # Android 7
    TARGET_SDK = 35  # Android 15
    ENTRY = "sp_Shell_s_created" # Shell.created in shell/mobile_android.rb, as Spinel names it

    # Android's numbers for the manifest attributes used (android.R.attr).
    ATTRIBUTES = {
      "theme" => 0x01010000, "label" => 0x01010001, "icon" => 0x01010002, "name" => 0x01010003,
      "hasCode" => 0x0101000c, "exported" => 0x01010010, "screenOrientation" => 0x0101001e,
      "configChanges" => 0x0101001f, "value" => 0x01010024, "minSdkVersion" => 0x0101020c,
      "versionCode" => 0x0101021b, "versionName" => 0x0101021c, "targetSdkVersion" => 0x01010270,
      "extractNativeLibs" => 0x010104ea, "usesCleartextTraffic" => 0x010104ec
    }.freeze
    THEME_DARK = 0x01030129  # @android:style/Theme.DeviceDefault.NoActionBar
    THEME_LIGHT = 0x0103012c # @android:style/Theme.DeviceDefault.Light.NoActionBar
    ICON = 0x7f010000        # @mipmap/icon, the one resource of the app
    # Turning the phone, a keyboard, dark mode and the like reach the web
    # view as they are, without Android restarting the screen.
    CONFIG_CHANGES = 0x40001ff0
    ORIENTATIONS = { "portrait" => 1, "landscape" => 6 }.freeze
    NAMESPACE = "http://schemas.android.com/apk/res/android".freeze

    Reference = Struct.new(:id) # a value that names a resource, such as @mipmap/icon

    # ── the manifest, in Android's binary XML ──

    # element: [name, { attribute => value }, [children]]. Attributes named in
    # ATTRIBUTES are Android's; any other (only `package`) is plain.
    def self.binary_xml(root)
      used = []
      collect = lambda do |(_, attributes, children)|
        used.concat(attributes.keys.select { ATTRIBUTES[_1] })
        children.each(&collect)
      end
      collect.call(root)
      # Android finds attributes by number: their names come first among the
      # strings, in the order of the numbers listed after them.
      strings = used.uniq.sort_by { ATTRIBUTES[_1] }
      numbered = strings.size
      index = ->(text) { strings.index(text) || (strings << text).size - 1 }
      index.call("android")
      index.call(NAMESPACE)

      body = "".b
      write = lambda do |(name, attributes, children)|
        listed = attributes.sort_by { |key, _| [ATTRIBUTES[key] || 0xffffffff, key] }.map do |key, value|
          own = ATTRIBUTES[key] ? index.call(NAMESPACE) : 0xffffffff
          raw, type, data = case value
                            when Reference then [0xffffffff, 0x01, value.id]
                            when true, false then [0xffffffff, 0x12, value ? 0xffffffff : 0]
                            when Integer then [0xffffffff, value > 0xffff ? 0x11 : 0x10, value & 0xffffffff]
                            else [index.call(value.to_s), 0x03, index.call(value.to_s)]
                            end
          [own, index.call(key), raw, 8, 0, type, data].pack("VVVvCCV")
        end
        body << [0x0102, 16, 36 + 20 * listed.size, 1, 0xffffffff, 0xffffffff, index.call(name), 20, 20, listed.size, 0, 0, 0].pack("vvVVVVVvvvvvv") << listed.join
        children.each(&write)
        body << [0x0103, 16, 24, 1, 0xffffffff, 0xffffffff, index.call(name)].pack("vvVVVVV")
      end
      write.call(root)

      space = [1, 0xffffffff, index.call("android"), index.call(NAMESPACE)].pack("VVVV")
      pool = string_pool(strings, utf8: false)
      map = [0x0180, 8, 8 + 4 * numbered].pack("vvV") + strings.first(numbered).map { ATTRIBUTES[_1] }.pack("V*")
      inside = pool + map + [0x0100, 16, 24].pack("vvV") + space + body + [0x0101, 16, 24].pack("vvV") + space
      [0x0003, 8, 8 + inside.bytesize].pack("vvV") + inside
    end

    # Android's list of strings, as its binary files hold them.
    def self.string_pool(strings, utf8:)
      data = strings.map do |text|
        if utf8
          [text.size, text.bytesize].pack("CC") + text.b + "\0".b
        else
          units = text.encode("UTF-16LE").b
          [units.bytesize / 2].pack("v") + units + "\0\0".b
        end
      end
      offsets, position = [], 0
      data.each do |entry|
        offsets << position
        position += entry.bytesize
      end
      joined = data.join
      joined << "\0".b * (-joined.bytesize % 4)
      start = 28 + 4 * strings.size
      [0x0001, 28, start + joined.bytesize, strings.size, 0, utf8 ? 0x100 : 0, start, 0].pack("vvVVVVVV") + offsets.pack("V*") + joined
    end

    # resources.arsc: the table that says @mipmap/icon is the file `path`
    # (an image for the densest screens, which Android scales down for the rest).
    def self.resource_table(package, path)
      values = string_pool([path], utf8: true)
      types = string_pool(["mipmap"], utf8: false)
      keys = string_pool(["icon"], utf8: true)
      spec = [0x0202, 16, 20, 1, 0, 1, 1, 0].pack("vvVCCvVV")
      config = [64, 0, 0, 0, 0, 640].pack("VVVCCv") + "\0".b * 48 # density: xxxhdpi
      entry = [8, 0, 0, 8, 0, 3, 0].pack("vvVvCCV")
      type = [0x0201, 84, 84 + 4 + entry.bytesize, 1, 0, 0, 1, 88].pack("vvVCCvVV") + config + [0].pack("V") + entry
      name = package.encode("UTF-16LE").b.ljust(256, "\0".b)
      inside = types + keys + spec + type
      packaged = [0x0200, 288, 288 + inside.bytesize, 0x7f].pack("vvVV") + name + [288, 0, 288 + types.bytesize, 0, 0].pack("VVVVV") + inside
      [0x0002, 12, 12 + values.bytesize + packaged.bytesize, 1].pack("vvVV") + values + packaged
    end

    # ── the .apk: a zip whose stored files start where Android can map them ──

    # entries: [[name, bytes, alignment or nil]]; an alignment means "stored,
    # not compressed, starting at a multiple of it" (4 for the resource table,
    # 16384 for the library, which Android runs straight from the .apk).
    def self.zip(entries)
      now = Archive.stamp
      time = (now.hour << 11) | (now.min << 5) | (now.sec / 2)
      date = ((now.year - 1980) << 9) | (now.month << 5) | now.day
      out, central = "".b, "".b
      entries.each do |name, data, alignment|
        name = name.b
        packed, method, extra = data, 0, "".b
        if alignment
          padding = -(out.bytesize + 30 + name.bytesize + 6) % alignment
          extra = [0xd935, 2 + padding, alignment].pack("vvv") + "\0".b * padding
        else
          deflate = Zlib::Deflate.new(Zlib::BEST_COMPRESSION, -Zlib::MAX_WBITS)
          packed, method = deflate.deflate(data, Zlib::FINISH), 8
          deflate.close
        end
        sizes = [Zlib.crc32(data), packed.bytesize, data.bytesize, name.bytesize]
        central << [0x02014b50, 20, 20, 0x0800, method, time, date, *sizes, 0, 0, 0, 0, 0, out.bytesize].pack("VvvvvvvVVVvvvvvVV") << name
        out << [0x04034b50, 20, 0x0800, method, time, date, *sizes, extra.bytesize].pack("VvvvvvVVVvv") << name << extra << packed
      end
      [out, central, [0x06054b50, 0, 0, entries.size, entries.size, central.bytesize, out.bytesize, 0].pack("VvvvvVVv")]
    end

    # ── the signature (APK Signature Scheme v2), with Ruby's OpenSSL ──

    def self.prefixed(bytes) = [bytes.bytesize].pack("V") + bytes

    # The digest Android checks: of the three parts of the zip, in pieces of 1 MB.
    def self.content_digest(parts)
      pieces = parts.flat_map { |part| (0...part.bytesize).step(1_048_576).map { part.byteslice(_1, 1_048_576) } }
      digests = pieces.map { Digest::SHA256.digest("\xa5".b + [_1.bytesize].pack("V") + _1) }
      Digest::SHA256.digest("\x5a".b + [pieces.size].pack("V") + digests.join)
    end

    def self.sign(files, central, ending, key, certificate)
      algorithm = 0x0103 # RSA (PKCS #1 v1.5) with SHA-256
      digest = prefixed([algorithm].pack("V") + prefixed(content_digest([files, central, ending])))
      signed = prefixed(digest) + prefixed(prefixed(certificate.to_der)) + prefixed("".b)
      signature = prefixed([algorithm].pack("V") + prefixed(key.sign(OpenSSL::Digest.new("SHA256"), signed)))
      signer = prefixed(signed) + prefixed(signature) + prefixed(key.public_to_der)
      pair = [0x7109871a].pack("V") + prefixed(prefixed(signer))
      pairs = [pair.bytesize].pack("Q<") + pair
      size = [pairs.bytesize + 24].pack("Q<")
      block = size + pairs + size + "APK Sig Block 42".b
      # The signature sits between the files and their list; the end of the zip says where the list now starts.
      moved = ending.dup
      moved[16, 4] = [files.bytesize + block.bytesize].pack("V")
      files + block + central + moved
    end

    # The key every build on this computer is signed with until the developer
    # sets their own (app.android keystore:). Good for emulators and for
    # trying the app on a phone; app stores want the developer's own key.
    def self.debug_key
      path = File.join(ENV["WERB_HOME"] || File.join(Dir.home, ".werb"), "android-debug.pem")
      unless File.file?(path)
        key = OpenSSL::PKey::RSA.new(2048)
        certificate = OpenSSL::X509::Certificate.new
        certificate.version = 2
        certificate.serial = 1
        certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/C=US/O=Android/CN=Android Debug")
        certificate.public_key = key.public_key
        certificate.not_before = Time.at(1_700_000_000)
        certificate.not_after = Time.at(1_700_000_000 + 30 * 365 * 86_400)
        certificate.sign(key, OpenSSL::Digest.new("SHA256"))
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, key.to_pem + certificate.to_pem, perm: 0o600)
      end
      text = File.read(path)
      [OpenSSL::PKey::RSA.new(text), OpenSSL::X509::Certificate.new(text)]
    end

    # url: shown instead of app.url (`werb dev android` passes the local server).
    def initialize(config, platform:, output:, dist:, formats: [], url: nil)
      @config, @platform, @output, @dist, @formats, @url = config, platform, output, dist, formats, url
    end

    def build
      package = @config.identifier
      unless package.match?(/\A[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+\z/)
        raise Error, "#{CONFIG_PATH}: on Android app.identifier may hold only letters, numbers and underscores between its dots (#{package} does not)."
      end
      release = @formats.include?("apk")
      if release && !signing["keystore"]
        raise Error, "An .apk for handing out must be signed with your own key. Set it in #{CONFIG_PATH}:\n" \
                     "  app.android keystore: \"android/release.p12\", password: ENV[\"ANDROID_KEYSTORE_PASSWORD\"]\n" \
                     "(`werb build android` makes an .apk signed with a debug key, for emulators and for trying it on your own phone.)"
      end

      key, certificate = release ? release_key : Android.debug_key
      apk = Android.sign(*Android.zip(entries(package)), key, certificate)
      folder = release ? @dist : @output
      FileUtils.mkdir_p(folder)
      destination = File.join(folder, release ? "#{@config.name}-#{@config.version}-android.apk" : "#{@config.name}.apk")
      File.binwrite(destination, apk)
      release ? { app: destination, apk: destination } : { app: destination }
    end

    def debug_signed? = !@formats.include?("apk")

    private

    def signing = @config.data["android"] || {}
    def mobile = @config.data["mobile"] || {}
    def url = @url || @config.url
    def background = mobile["background"] || (@config.data["splash"].is_a?(Hash) ? @config.data["splash"]["background"] : nil)

    def dark?(hex)
      red, green, blue = hex.delete_prefix("#").scan(/../).map { _1.to_i(16) }
      red * 299 + green * 587 + blue * 114 < 128_000
    end

    # The developer's own key and certificate, from a PKCS #12 keystore (what
    # `keytool -genkeypair` has made by default since Java 9).
    def release_key
      path = File.expand_path(signing["keystore"], @config.root)
      raise Error, "#{CONFIG_PATH}: app.android keystore was not found: #{signing["keystore"]}." unless File.file?(path)

      store = OpenSSL::PKCS12.new(File.binread(path), signing["password"].to_s)
      [store.key, store.certificate]
    rescue OpenSSL::PKCS12::PKCS12Error => e
      raise Error, "#{CONFIG_PATH}: app.android keystore could not be opened (#{e.message}). It must be a PKCS #12 file (.p12) and password: must be its password; " \
                   "an old .jks is converted with: keytool -importkeystore -srckeystore old.jks -destkeystore release.p12 -deststoretype PKCS12"
    end

    def entries(package)
      icon = @config.icon_for("android") || @config.icon_path
      settings = @config.shell_data.merge("url" => url)
      settings.delete("window")
      icon ? settings["icon"] = "icon.png" : settings.delete("icon")
      html = @config.splash_html_path
      settings["splash"] = settings["splash"].merge("html" => "splash.html") if html

      entries = [["AndroidManifest.xml", Android.binary_xml(manifest(package, icon)), nil]]
      if icon
        entries << ["resources.arsc", Android.resource_table(package, "res/icon.png"), 4]
        entries << ["res/icon.png", launcher_icon(icon), 4]
        entries << ["assets/icon.png", File.binread(icon), nil]
      end
      entries << ["assets/werb.conf", Werb.conf(settings).b, nil]
      entries << ["assets/splash.html", File.binread(html), nil] if html
      entries << ["lib/#{ABI.fetch(@platform)}/libwerb.so", File.binread(Werb.shell(@platform)), 16_384]
    end

    # 192 pixels is the launcher's largest size; a bigger image only adds weight.
    def launcher_icon(icon)
      width, = Archive.png_size(File.binread(icon))
      return File.binread(icon) unless width && width > 192 && Werb.platform.start_with?("macos")

      Dir.mktmpdir do |dir|
        small = File.join(dir, "icon.png")
        _, status = Open3.capture2e("sips", "-z", "192", "192", icon, "--out", small)
        File.binread(status.success? ? small : icon)
      end
    end

    def version_code
      return mobile["build"].to_i if mobile["build"]

      major, minor, patch = @config.version.split(".").map(&:to_i)
      major * 10_000 + minor * 100 + patch
    end

    def manifest(package, icon)
      application = { "label" => @config.name, "hasCode" => false, "extractNativeLibs" => false,
                      "theme" => Reference.new(background && dark?(background) ? THEME_DARK : THEME_LIGHT) }
      application["icon"] = Reference.new(ICON) if icon
      # Android refuses plain http unless the app says it means it.
      application["usesCleartextTraffic"] = true if url.start_with?("http://")
      activity = { "name" => "android.app.NativeActivity", "exported" => true, "configChanges" => CONFIG_CHANGES }
      activity["screenOrientation"] = ORIENTATIONS[mobile["orientation"]] if ORIENTATIONS[mobile["orientation"]]
      ["manifest", { "versionCode" => version_code, "versionName" => @config.version, "package" => package }, [
        ["uses-sdk", { "minSdkVersion" => MINIMUM_SDK, "targetSdkVersion" => TARGET_SDK }, []],
        ["uses-permission", { "name" => "android.permission.INTERNET" }, []],
        ["application", application, [
          ["activity", activity, [
            # The library Android loads for the activity, and the Ruby method it calls in it.
            ["meta-data", { "name" => "android.app.lib_name", "value" => "werb" }, []],
            ["meta-data", { "name" => "android.app.func_name", "value" => ENTRY }, []],
            ["intent-filter", {}, [
              ["action", { "name" => "android.intent.action.MAIN" }, []],
              ["category", { "name" => "android.intent.category.LAUNCHER" }, []]
            ]]
          ]]
        ]]
      ]]
    end
  end

  # An Android emulator or phone, driven through the Android SDK's adb.
  # Only `werb dev android` and `werb preview android` need it; building does not.
  module Emulator
    module_function

    def adb
      @adb ||= begin
        homes = [ENV["ANDROID_HOME"], ENV["ANDROID_SDK_ROOT"], File.join(Dir.home, "Library/Android/sdk"), File.join(Dir.home, "Android/Sdk")].compact
        candidates = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "adb") } + homes.map { File.join(_1, "platform-tools", "adb") }
        candidates.find { File.executable?(_1) } or
          raise Error, "adb was not found. Running on an emulator or phone needs the Android SDK's platform-tools (building an .apk does not)."
      end
    end

    def run(*arguments, serial: nil)
      output, status = Open3.capture2e(adb, *(serial ? ["-s", serial] : []), *arguments)
      raise Error, "adb #{arguments.first} failed: #{output.strip.lines.last(3).join.strip}" unless status.success?

      output
    end

    # The emulator or phone to use: the one named, else the only one connected.
    def pick(wanted = nil)
      connected = run("devices").lines.drop(1).filter_map { |line| line.split("\t").then { _1[0] if _1[1].to_s.strip == "device" } }
      return wanted if wanted && connected.include?(wanted)
      raise Error, "No emulator or phone is called #{wanted.inspect} (connected: #{connected.empty? ? "none" : connected.join(", ")})." if wanted
      raise Error, "No Android emulator or phone is connected. Start an emulator (Android Studio → Device Manager) or plug in a phone with USB debugging on." if connected.empty?
      raise Error, "Several Android devices are connected (#{connected.join(", ")}). Choose one with --device." if connected.size > 1

      connected.first
    end

    # Installs the .apk and starts it. `port`: a server on this computer the
    # app must reach as 127.0.0.1:port, from inside the emulator or phone.
    def launch(serial, apk, package, port: nil)
      run("reverse", "tcp:#{port}", "tcp:#{port}", serial: serial) if port
      output = run("install", "-r", apk, serial: serial)
      raise Error, "The app could not be installed: #{output.strip.lines.last}" unless output.include?("Success")

      run("shell", "setprop", "debug.werb", ENV["WERB_DEBUG"] ? "1" : "0", serial: serial)
      run("shell", "am", "start", "-S", "-n", "#{package}/android.app.NativeActivity", serial: serial)
    end

    # Stays until the app's screen is closed (Back on its first page), or Ctrl-C.
    def wait(serial, package)
      sleep 2
      sleep 1 while run("shell", "dumpsys", "activity", "activities", serial: serial).include?("#{package}/android.app.NativeActivity")
    rescue Interrupt
      nil
    ensure
      run("shell", "am", "force-stop", package, serial: serial) rescue nil
    end
  end
end
