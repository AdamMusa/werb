require "fileutils"
require "tmpdir"
require "open3"
require "openssl"
require "zlib"
require "digest"
require_relative "archive"
require_relative "art"
require_relative "dex"
require_relative "app_bundle"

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
    ACTIVITY = "werb.Screen"
    # What app.permissions asks of Android, for the page to be allowed to ask the user.
    PERMISSIONS = { "camera" => %w[android.permission.CAMERA], "microphone" => %w[android.permission.RECORD_AUDIO android.permission.MODIFY_AUDIO_SETTINGS],
                    "location" => %w[android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION] }.freeze
    ENTRY = "sp_Shell_s_created" # Shell.created in shell/mobile_android.rb, as Spinel names it

    # Android's numbers for the manifest attributes used (android.R.attr).
    ATTRIBUTES = {
      "theme" => 0x01010000, "label" => 0x01010001, "icon" => 0x01010002, "name" => 0x01010003,
      "drawable" => 0x01010199, "roundIcon" => 0x0101052c,
      "hasCode" => 0x0101000c, "debuggable" => 0x0101000f, "exported" => 0x01010010, "screenOrientation" => 0x0101001e,
      "configChanges" => 0x0101001f, "value" => 0x01010024, "minSdkVersion" => 0x0101020c,
      "versionCode" => 0x0101021b, "versionName" => 0x0101021c, "targetSdkVersion" => 0x01010270,
      "extractNativeLibs" => 0x010104ea, "usesCleartextTraffic" => 0x010104ec
    }.freeze
    THEME_LIGHT = 0x0103012c     # @android:style/Theme.DeviceDefault.Light.NoActionBar
    THEME_DAY_NIGHT = 0x010302e3 # @android:style/Theme.DeviceDefault.DayNight (Android 10 on): follows dark mode
    TRANSPARENT = 0x0106000d     # @android:color/transparent
    # Theme attributes (android.R.attr) of the launch screen.
    WINDOW_BACKGROUND, WINDOW_NO_TITLE, WINDOW_ACTION_BAR = 0x01010054, 0x01010056, 0x010102cd
    SPLASH_BACKGROUND, SPLASH_ICON = 0x0101062c, 0x0101062d # windowSplashScreenBackground, …AnimatedIcon (Android 12 on)
    # Screen densities Android keeps images for, as dots per inch; the launcher icon is 48 "dp" (48 pixels at 160).
    DENSITIES = { "mdpi" => 160, "hdpi" => 240, "xhdpi" => 320, "xxhdpi" => 480, "xxxhdpi" => 640 }.freeze
    ANY_DENSITY = 0xfffe
    # A style: the theme it starts from and the attributes it sets.
    Style = Struct.new(:parent, :items)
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

    # The number Android knows a resource by: @type/name of this app.
    def self.resource_id(resources, type, name)
      0x7f000000 | ((resources.keys.sort.index(type) + 1) << 16) | resources.fetch(type).keys.index(name)
    end

    # resources.arsc: the table of the app's resources.
    #
    #   { "color" => { "splash_background" => { {} => 0xffffffff, { night: true } => 0xff101114 } },
    #     "mipmap" => { "icon" => { { density: 640 } => "res/mipmap-xxxhdpi/icon.png" } } }
    #
    # Each resource has one value per configuration it differs in (density:
    # of the screen, sdk: Android version from which it holds, night: dark
    # mode). A value is a colour (Integer), a file inside the .apk (String),
    # another resource (Reference), true or false, or a Style.
    def self.resource_table(package, resources)
      files = resources.values.flat_map(&:values).flat_map(&:values).grep(String).uniq
      value = lambda do |item|
        case item
        when Reference then [1, item.id]
        when String then [3, files.index(item)]
        when true, false then [0x12, item ? 0xffffffff : 0]
        else [0x1c, item]
        end
      end
      type_names = resources.keys.sort
      key_names = resources.values.flat_map(&:keys).uniq
      chunks = type_names.each_with_index.map do |type, index|
        entries = resources[type]
        # What the framework must look at to choose between a resource's values.
        flags = entries.values.map do |by_config|
          configs = by_config.keys
          (configs.map { _1[:density] }.uniq.size > 1 ? 0x0100 : 0) | (configs.map { _1[:sdk] }.uniq.size > 1 ? 0x0400 : 0) |
            (configs.map { _1[:night] }.uniq.size > 1 ? 0x1000 : 0)
        end
        spec = [0x0202, 16, 16 + 4 * entries.size, index + 1, 0, 0, entries.size].pack("vvVCCvV") + flags.pack("V*")
        tables = entries.values.flat_map(&:keys).uniq.map do |config|
          offsets, body = [], "".b
          entries.each do |name, by_config|
            next offsets << 0xffffffff unless by_config.key?(config)

            offsets << body.bytesize
            item = by_config[config]
            key = key_names.index(name)
            if item.is_a?(Style)
              body << [16, 1, key, item.parent, item.items.size].pack("vvVVV")
              item.items.sort.each { |attribute, set| body << [attribute, 8, 0, *value.call(set)].pack("VvCCV") }
            else
              body << [8, 0, key, 8, 0, *value.call(item)].pack("vvVvCCV")
            end
          end
          described = [64, 0, 0, 0, 0, config[:density] || 0, 0, 0, config[:sdk] || 0, 0, 0, config[:night] ? 0x20 : 0, 0].pack("VVVCCvVVvvCCv") + "\0".b * 32
          start = 84 + 4 * entries.size
          [0x0201, 84, start + body.bytesize, index + 1, 0, 0, entries.size, start].pack("vvVCCvVV") + described + offsets.pack("V*") + body
        end
        spec + tables.join
      end
      values = string_pool(files, utf8: true)
      types = string_pool(type_names, utf8: false)
      keys = string_pool(key_names, utf8: true)
      name = package.encode("UTF-16LE").b.ljust(256, "\0".b)
      inside = types + keys + chunks.join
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
      path = File.join(Werb.home, "android-debug.pem")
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
      if release?
        raise Error, "#{CONFIG_PATH}: app.url is an address on this computer (#{url}); an app for handing out needs the address of the deployed app." if @config.local_url?

        unless signing["keystore"]
          raise Error, "An Android app for handing out must be signed with your own key. Set it in #{CONFIG_PATH}:\n" \
                       "  app.android keystore: \"android/release.p12\", password: ENV[\"ANDROID_KEYSTORE_PASSWORD\"]\n" \
                       "(`werb build android` makes an .apk signed with a debug key, for emulators and for trying it on your own phone.)"
        end
      end

      key, certificate = release? ? release_key : Android.debug_key
      manifest, resources, files = parts(package)
      folder = release? ? @dist : @output
      FileUtils.mkdir_p(folder)
      result = {}
      # The .apk: what phones install. (Always made for a development build.)
      if !release? || @formats.include?("apk")
        entries = [["AndroidManifest.xml", Android.binary_xml(manifest), nil], ["resources.arsc", Android.resource_table(package, resources), 4]]
        files.each do |path, data|
          next if path.start_with?("lib/") && !apk_processors.include?(path.split("/")[1])

          data = Android.binary_xml(data) if data.is_a?(Array) # an XML file, as its tree
          entries << [path, data, path.end_with?(".so") ? 16_384 : (path.end_with?(".png") && path.start_with?("res/") ? 4 : nil)]
        end
        destination = File.join(folder, release? ? "#{@config.name}-#{@config.version}-android.apk" : "#{@config.name}.apk")
        File.binwrite(destination, Android.sign(*Android.zip(entries), key, certificate))
        result[release? ? :apk : :app] = destination
      end
      # The .aab: what Google Play takes, and makes the .apk files from.
      if @formats.include?("aab")
        destination = File.join(folder, "#{@config.name}-#{@config.version}-android.aab")
        File.binwrite(destination, AppBundle.write(package: package, manifest: manifest, resources: resources, files: files, key: key, certificate: certificate))
        result[:aab] = destination
      end
      result
    end

    # A release is what `werb dist` makes: signed with the developer's key,
    # not debuggable. Anything else is a development build: signed with the
    # debug key, debuggable, and free to talk to a server on this computer.
    def release? = !@formats.empty?

    # The processors whose runtime goes into the .apk. A development build
    # carries both, so it runs on phones and on any emulator. A release .apk
    # carries the one phones have (arm64), which halves it; name more with
    # app.android processors: %w[arm64 x86_64]. (The .aab always carries
    # both: Google Play hands each device only its own.)
    def apk_processors
      wanted = release? ? Array(signing["processors"] || "arm64").map(&:to_s) : %w[arm64 x86_64]
      unknown = wanted - %w[arm64 x86_64]
      raise Error, "#{CONFIG_PATH}: app.android processors: knows arm64 and x86_64 (not #{unknown.first})." unless unknown.empty?

      wanted.map { ABI.fetch("android-#{_1}") }
    end
    def debug_signed? = !release?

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

    # The app in parts, whatever it is then packed as: the manifest (as a
    # tree), the resources, and every other file as [path, bytes] (an XML
    # file as its tree).
    def parts(package)
      settings = @config.shell_data.merge("url" => url)
      settings.delete("window")
      art.icon ? settings["icon"] = "icon.png" : settings.delete("icon")
      html = @config.splash_html_path
      settings["splash"] = settings["splash"].merge("html" => "splash.html") if html
      image = @config.splash_image_path
      settings["splash"] = settings["splash"].merge("image" => "splash.png") if image

      resources, files = resources_and_files
      files << ["assets/icon.png", art.icon.resize(192).to_png] if art.icon
      files << ["assets/splash.png", Image.read(File.binread(image)).then { _1.width > 512 ? _1.resize(512, 512 * _1.height / _1.width) : _1 }.to_png] if image
      files << ["assets/werb.conf", Werb.conf(settings).b]
      files << ["assets/splash.html", File.binread(html)] if html
      # Declarations only, written by lib/werb/dex.rb: their methods are Ruby, in libwerb.so.
      files << ["classes.dex", Dex.write]
      # One app for every processor there is a runtime for: phones (arm64), and
      # the emulators of Intel and AMD computers (x86_64).
      Werb.shell(@platform)
      ABI.each { |platform, abi| files << ["lib/#{abi}/libwerb.so", File.binread(Werb.shell_path(platform))] if File.file?(Werb.shell_path(platform)) }
      [manifest(package, resources), resources, files]
    end

    def art = @art ||= Art.new(@config, "android")

    # The app's resources (see Android.resource_table) and the files they
    # name, as [path, bytes]: the launcher icon in every density and shape,
    # and the launch screen's colours, image and theme.
    def resources_and_files
      resources = { "color" => {}, "style" => {} }
      files = []
      ref = ->(type, name) { Reference.new(Android.resource_id(resources, type, name)) }
      # Types are numbered in alphabetical order, entries in the order given:
      # every type is named before any reference to it is made.
      resources["drawable"] = {} if art.splash
      resources["mipmap"] = {} if art.icon

      resources["color"]["splash_background"] = { {} => 0xff000000 | art.launch_background.delete_prefix("#").to_i(16),
                                                  { night: true } => 0xff000000 | art.launch_background(dark: true).delete_prefix("#").to_i(16) }
      if (icon = art.icon)
        resources["color"]["icon_background"] = { {} => 0xff000000 | art.icon_background.delete_prefix("#").to_i(16) }
        # For launchers before Android 8: the icon as it is, 48 dp.
        resources["mipmap"]["icon"] = DENSITIES.to_h do |name, dpi|
          files << ["res/mipmap-#{name}/icon.png", icon.resize(48 * dpi / 160).to_png]
          [{ density: dpi }, files.last.first]
        end
        # From Android 8: an "adaptive" icon, which every launcher cuts to its
        # own shape (circle, squircle…) out of a 108 dp layer. The artwork is
        # kept inside the part no shape cuts into.
        layer = lambda do |name, image|
          resources["mipmap"][name] = DENSITIES.to_h do |density, dpi|
            canvas = 108 * dpi / 160
            files << ["res/mipmap-#{density}/#{name}.png", image.resize((canvas * 0.47).round).centered_on(canvas).to_png]
            [{ density: dpi }, files.last.first]
          end
        end
        layer.call("icon_foreground", icon)
        layer.call("icon_monochrome", art.monochrome) if art.monochrome
        layers = [["background", { "drawable" => ref.call("color", "icon_background") }, []],
                  ["foreground", { "drawable" => ref.call("mipmap", "icon_foreground") }, []]]
        layers << ["monochrome", { "drawable" => ref.call("mipmap", "icon_monochrome") }, []] if art.monochrome
        files << ["res/mipmap-anydpi-v26/icon.xml", ["adaptive-icon", {}, layers]]
        resources["mipmap"]["icon"][{ density: ANY_DENSITY, sdk: 26 }] = files.last.first
      end

      # The launch screen: what Android shows from the tap on the icon until
      # the runtime has drawn. Its colour is the splash's, so nothing flashes
      # in between. Android 12 on also shows an image in the middle (288 dp,
      # of which a circle two thirds across is seen).
      launch = WINDOW_BACKGROUND
      shown = Reference.new(TRANSPARENT)
      if (image = art.launch_image(288)) # 96 dp at xxhdpi, as on the splash page
        files << ["res/drawable-xxhdpi/splash_image.png", image.centered_on(864).to_png]
        resources["drawable"]["splash_image"] = { { density: 480 } => files.last.first }
        shown = ref.call("drawable", "splash_image")
      end
      background = ref.call("color", "splash_background")
      modern = { launch => background, WINDOW_NO_TITLE => true, WINDOW_ACTION_BAR => false }
      resources["style"]["App"] = { {} => Style.new(THEME_LIGHT, { launch => background }),
                                    { sdk: 29 } => Style.new(THEME_DAY_NIGHT, modern),
                                    { sdk: 31 } => Style.new(THEME_DAY_NIGHT, modern.merge(SPLASH_BACKGROUND => background, SPLASH_ICON => shown)) }
      [resources, files]
    end

    def version_code
      return mobile["build"].to_i if mobile["build"]

      major, minor, patch = @config.version.split(".").map(&:to_i)
      major * 10_000 + minor * 100 + patch
    end

    def manifest(package, resources)
      application = { "label" => @config.name, "extractNativeLibs" => false,
                      "theme" => Reference.new(Android.resource_id(resources, "style", "App")) }
      if resources["mipmap"]
        application["icon"] = application["roundIcon"] = Reference.new(Android.resource_id(resources, "mipmap", "icon"))
      end
      # Android refuses plain http unless the app says it means it.
      application["usesCleartextTraffic"] = true if url.start_with?("http://")
      application["debuggable"] = true unless release?
      # werb.Screen is Android's NativeActivity, declared again (lib/werb/dex.rb)
      # so that Ruby is told of chosen files and answered permissions.
      activity = { "name" => ACTIVITY, "exported" => true, "configChanges" => CONFIG_CHANGES }
      activity["screenOrientation"] = ORIENTATIONS[mobile["orientation"]] if ORIENTATIONS[mobile["orientation"]]
      ["manifest", { "versionCode" => version_code, "versionName" => @config.version, "package" => package }, [
        ["uses-sdk", { "minSdkVersion" => MINIMUM_SDK, "targetSdkVersion" => TARGET_SDK }, []],
        *(%w[android.permission.INTERNET] + PERMISSIONS.values_at(*@config.permissions.keys).flatten.compact).map { ["uses-permission", { "name" => _1 }, []] },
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
      run("shell", "am", "start", "-S", "-n", "#{package}/#{Android::ACTIVITY}", serial: serial)
    end

    # Stays until the app's screen is closed (Back on its first page), or Ctrl-C.
    def wait(serial, package)
      sleep 2
      sleep 1 while run("shell", "dumpsys", "activity", "activities", serial: serial).include?("#{package}/#{Android::ACTIVITY}")
    rescue Interrupt
      nil
    ensure
      run("shell", "am", "force-stop", package, serial: serial) rescue nil
    end
  end
end
