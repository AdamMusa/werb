require "fileutils"
require "tmpdir"
require "open3"
require "json"
require_relative "archive"
require_relative "art"
require_relative "apple"

module Werb
  # Assembles the iOS app: the shell (shells/ios-*/werb, Ruby compiled by
  # Spinel), the settings, the icon and the Info.plist that describes them to
  # iOS. No Xcode project is made and nothing is compiled here. What it uses
  # of the Mac: codesign and sips, which every Mac has; and, where Xcode is
  # installed, its actool (the icon in the form the App Store asks for) and
  # simctl (the Simulator).
  class IOS
    MINIMUM = "15.0"
    USAGE = { "camera" => "NSCameraUsageDescription", "microphone" => "NSMicrophoneUsageDescription",
              "location" => "NSLocationWhenInUseUsageDescription", "photos" => "NSPhotoLibraryAddUsageDescription" }.freeze
    ORIENTATIONS = {
      "portrait" => %w[UIInterfaceOrientationPortrait],
      "landscape" => %w[UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight],
      "all" => %w[UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight]
    }.freeze

    # A property list (Info.plist) from a Hash, written here in Ruby.
    def self.plist(value)
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" \
        "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n" \
        "<plist version=\"1.0\">\n#{plist_value(value, "")}</plist>\n"
    end

    def self.plist_value(value, indent)
      case value
      when Hash
        "#{indent}<dict>\n#{value.map { |key, item| "#{indent}  <key>#{escape(key)}</key>\n#{plist_value(item, indent + "  ")}" }.join}#{indent}</dict>\n"
      when Array then "#{indent}<array>\n#{value.map { plist_value(_1, indent + "  ") }.join}#{indent}</array>\n"
      when true, false then "#{indent}<#{value}/>\n"
      when Integer then "#{indent}<integer>#{value}</integer>\n"
      else "#{indent}<string>#{escape(value)}</string>\n"
      end
    end

    def self.escape(text) = text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")

    # url: shown instead of app.url (`werb dev ios` passes the local server).
    def initialize(config, platform:, output:, dist:, formats: [], url: nil)
      @config, @platform, @output, @dist, @formats, @url = config, platform, output, dist, formats, url
    end

    def simulator? = @platform.include?("simulator")

    def build
      raise Error, "An iOS app can only be built on a Mac (it is signed by macOS's codesign)." unless Werb.platform.start_with?("macos")
      raise Error, "#{CONFIG_PATH}: app.url is an address on this computer (#{url}); an app for handing out needs the address of the deployed app." if release? && @config.local_url?

      shell = Werb.shell(@platform)
      app = File.join(@output, "#{@config.name}.app")
      FileUtils.rm_rf(app)
      FileUtils.mkdir_p(app)
      executable = @config.name.gsub(/[^A-Za-z0-9]+/, "")
      FileUtils.cp(shell, File.join(app, executable))
      FileUtils.chmod(0o755, File.join(app, executable))
      File.write(File.join(app, "werb.conf"), Werb.conf(settings(app)))
      File.write(File.join(app, "PkgInfo"), "APPL????")
      added = assets(app)
      File.write(File.join(app, "Info.plist"), IOS.plist(info(executable).merge(added)))

      result = { app: app }
      if simulator?
        raise Error, "An .ipa is for iPhones. For the Simulator use: werb dist ios-simulator --zip" if @formats.include?("ipa")

        # The Simulator runs any app signed "ad hoc", which needs no account.
        run("codesign", "--force", "--sign", "-", app)
      elsif signer
        sign(app)
      end
      @formats.each do |format|
        base = "#{File.join(@dist, @config.name)}-#{@config.version}-#{simulator? ? "ios-simulator" : "ios"}"
        base += "-unsigned" if unsigned?
        FileUtils.mkdir_p(@dist)
        FileUtils.rm_f("#{base}.#{format}")
        case format
        when "ipa" then result[:ipa] = ipa(app, "#{base}.ipa")
        when "zip"
          run("ditto", "-c", "-k", "--norsrc", "--noextattr", "--keepParent", app, "#{base}.zip")
          result[:zip] = "#{base}.zip"
        end
      end
      result
    end

    # A release is what `werb dist` makes: for handing out. Anything else is
    # a development build, which may also talk to a server on this computer.
    def release? = !@formats.empty?

    # True when the iPhone build was left unsigned: werb.rb names no
    # identity and this Mac has none that fits (or app.ios sign: false).
    def unsigned? = !simulator? && !signer

    # What the developer should know about the signature, or nil.
    def note
      return if simulator?
      return "not signed, so no iPhone installs it yet: #{@missing || "app.ios sign: false"}. Or name them in #{CONFIG_PATH}: app.ios identity: and profile: (docs/mobile.md)." unless signer
      return if signer[:profile].nil?

      profile = signer[:profile]
      reach = { development: "installs on the devices registered in your Apple account", ad_hoc: "installs on the devices registered in your Apple account",
                app_store: "for TestFlight and the App Store", enterprise: "installs on your organisation's devices" }[profile.kind]
      text = "signed as #{signer[:name]} with the profile #{profile.name.inspect}: #{reach}."
      text += " For the App Store, make an App Store profile for #{@config.identifier} at developer.apple.com and run this again." if release? && profile.kind == :development
      text
    end

    private

    def signing = @config.data["ios"] || {}

    # Who signs the iPhone app: { identity:, name:, profile: }, or nil for
    # nobody. werb.rb can name the identity and profile; when it does not,
    # werb looks in the keychain and among the profiles on this Mac for a
    # pair that fits app.identifier (app.ios team: picks among teams).
    def signer
      return @signer if defined?(@signer)

      @signer =
        if signing["sign"] == false then nil
        elsif signing["identity"] == "-" then { identity: "-", name: "ad hoc" }
        elsif signing["identity"]
          file = signing["profile"] or raise Error, "#{CONFIG_PATH}: app.ios needs profile: (the .mobileprovision from your Apple Developer account) beside identity:."
          file = File.expand_path(file, @config.root)
          raise Error, "#{CONFIG_PATH}: app.ios profile was not found: #{signing["profile"]}." unless File.file?(file)

          profile = Apple.read_profile(file) or raise Error, "#{CONFIG_PATH}: app.ios profile could not be read: #{signing["profile"]}."
          { identity: signing["identity"], name: signing["identity"], profile: profile }
        elsif (identity, profile = Apple.ios_signing(@config.identifier, release: release?, team: signing["team"]))
          { identity: identity.hash, name: identity.name, profile: profile }
        else
          @missing = Apple.off? ? "looking for an Apple identity is switched off (WERB_SIGN)" : Apple.ios_missing(@config.identifier, team: signing["team"])
          nil
        end
    end
    def mobile = @config.data["mobile"] || {}
    def url = @url || @config.url

    def art = @art ||= Art.new(@config, "ios")

    def settings(app)
      settings = @config.shell_data.merge("url" => url)
      settings.delete("window")
      if art.icon
        File.binwrite(File.join(app, "icon.png"), art.icon.resize(288).to_png)
        settings["icon"] = "icon.png"
      else
        settings.delete("icon")
      end
      if (html = @config.splash_html_path)
        FileUtils.cp(html, File.join(app, "splash.html"))
        settings["splash"] = settings["splash"].merge("html" => "splash.html")
      end
      if (image = @config.splash_image_path)
        picture = Image.read(File.binread(image))
        File.binwrite(File.join(app, "splash.png"), (picture.width > 512 ? picture.resize(512, 512 * picture.height / picture.width) : picture).to_png)
        settings["splash"] = settings["splash"].merge("image" => "splash.png")
      end
      # With werb's own colours the launch screen is the system's background
      # (white, black in dark mode): the splash page shows the same through itself.
      settings["splash"] = (settings["splash"] || {}).merge("system" => "on") if @config.splash != false && art.default_launch_colors?
      settings
    end

    def background = mobile["background"] || (@config.data["splash"].is_a?(Hash) ? @config.data["splash"]["background"] : nil)

    def info(executable)
      phone = ORIENTATIONS.fetch((mobile["orientation"] || "all").to_s)
      tablet = mobile["orientation"].to_s == "portrait" ? phone + %w[UIInterfaceOrientationPortraitUpsideDown] : (phone + %w[UIInterfaceOrientationPortraitUpsideDown]).uniq
      info = {
        "CFBundleName" => @config.name, "CFBundleDisplayName" => @config.name,
        "CFBundleIdentifier" => @config.identifier, "CFBundleExecutable" => executable,
        "CFBundleShortVersionString" => @config.version, "CFBundleVersion" => (mobile["build"] || @config.version).to_s,
        "CFBundlePackageType" => "APPL", "CFBundleInfoDictionaryVersion" => "6.0", "CFBundleDevelopmentRegion" => "en",
        "CFBundleSupportedPlatforms" => [simulator? ? "iPhoneSimulator" : "iPhoneOS"],
        "MinimumOSVersion" => MINIMUM, "LSRequiresIPhoneOS" => true, "UIDeviceFamily" => [1, 2],
        "UIRequiredDeviceCapabilities" => ["arm64"],
        # An app with no launch screen is drawn letterboxed, at the size of an old iPhone.
        "UILaunchScreen" => @launch || {},
        # RubySceneDelegate is made at run time by shell/mobile_ios.rb.
        "UIApplicationSceneManifest" => {
          "UIApplicationSupportsMultipleScenes" => false,
          "UISceneConfigurations" => { "UIWindowSceneSessionRoleApplication" => [
            { "UISceneConfigurationName" => "Default", "UISceneDelegateClassName" => "RubySceneDelegate" }
          ] }
        },
        "UISupportedInterfaceOrientations" => phone, "UISupportedInterfaceOrientations~ipad" => tablet,
        "ITSAppUsesNonExemptEncryption" => false
      }
      info["NSHumanReadableCopyright"] = @config.copyright if @config.copyright
      # The reasons iOS shows when the page asks for the camera and the like (app.permissions).
      USAGE.each { |name, key| info[key] = @config.permissions[name].to_s if @config.permissions[name] }
      # iOS refuses plain http unless the app says it means it.
      # A development build may also reach a server on this computer; a release may not.
      if url.start_with?("http://")
        info["NSAppTransportSecurity"] = release? ? { "NSAllowsArbitraryLoadsInWebContent" => true } : { "NSAllowsLocalNetworking" => true, "NSAllowsArbitraryLoadsInWebContent" => true }
      end
      info
    end

    # Every size of the icon iOS asks an app for, in points and scales, by
    # the name iOS finds it under. iPhone: home screen 60, Spotlight 40,
    # Settings 29, notifications 20. iPad: 76 and 83.5 as well.
    ICONS = { "AppIcon20x20" => [[20, 2], [20, 3]], "AppIcon29x29" => [[29, 2], [29, 3]], "AppIcon40x40" => [[40, 2], [40, 3]],
              "AppIcon60x60" => [[60, 2], [60, 3]], "AppIcon76x76" => [[76, 2, "~ipad"]], "AppIcon83.5x83.5" => [[83.5, 2, "~ipad"]] }.freeze

    # Puts the icon and the launch image into the app, made here in Ruby
    # from app.icon and app.splash. Answers what they add to Info.plist.
    def assets(app)
      @launch = launch_screen(app)
      return {} unless (icon = art.icon)

      # iOS allows no transparency in icons: the icon is laid over its background colour.
      flat = icon.opaque? ? icon : icon.over(art.icon_background)
      ICONS.each do |name, sizes|
        sizes.each { |points, scale, device| File.binwrite(File.join(app, "#{name}@#{scale}x#{device}.png"), flat.resize((points * scale).round).to_png(alpha: false)) }
      end
      plist = { "CFBundleIcons" => { "CFBundlePrimaryIcon" => { "CFBundleIconFiles" => %w[AppIcon20x20 AppIcon29x29 AppIcon40x40 AppIcon60x60] } },
                "CFBundleIcons~ipad" => { "CFBundlePrimaryIcon" => { "CFBundleIconFiles" => ICONS.keys } } }
      return plist unless IOS.actool?

      # The App Store also asks for the icon in Xcode's compiled form
      # (Assets.car), with the 1024-pixel image it shows in the store. Only
      # Xcode's actool writes that form, so it is added where Xcode is installed.
      Dir.mktmpdir do |dir|
        catalog = File.join(dir, "Assets.xcassets")
        set = File.join(catalog, "AppIcon.appiconset")
        FileUtils.mkdir_p(set)
        File.write(File.join(catalog, "Contents.json"), JSON.generate("info" => { "author" => "xcode", "version" => 1 }))
        File.binwrite(File.join(set, "icon.png"), flat.resize(1024).to_png(alpha: false))
        File.write(File.join(set, "Contents.json"), JSON.generate(
          "images" => [{ "filename" => "icon.png", "idiom" => "universal", "platform" => "ios", "size" => "1024x1024" }],
          "info" => { "author" => "xcode", "version" => 1 }))
        partial = File.join(dir, "partial.plist")
        compiled = File.join(dir, "compiled")
        FileUtils.mkdir_p(compiled)
        run("xcrun", "actool", catalog, "--compile", compiled, "--platform", simulator? ? "iphonesimulator" : "iphoneos",
            "--minimum-deployment-target", MINIMUM, "--target-device", "iphone", "--target-device", "ipad",
            "--output-partial-info-plist", partial, "--output-format", "human-readable-text", "--app-icon", "AppIcon")
        FileUtils.cp(File.join(compiled, "Assets.car"), app)
      end
      plist.each_value { _1["CFBundlePrimaryIcon"]["CFBundleIconName"] = "AppIcon" }
      plist
    end

    # Whether Xcode's asset compiler is on this Mac (WERB_NO_ACTOOL: act as if not).
    def self.actool? = !ENV["WERB_NO_ACTOOL"] && system("xcrun", "--find", "actool", out: File::NULL, err: File::NULL)

    # The launch screen: what iOS shows from the tap on the icon until the
    # runtime has drawn. iOS takes it from Info.plist (UILaunchScreen): an
    # image, centred and never scaled. With werb's own colours that is the
    # splash image alone, on the system's background. With a colour from
    # app.splash it is one large image of that colour with the splash image
    # in its middle, larger than any screen, so the colour fills them all.
    def launch_screen(app)
      image = art.launch_image(192) # 96 points, as on the splash page
      if art.default_launch_colors?
        return {} unless image

        File.binwrite(File.join(app, "WerbLaunch@2x.png"), image.to_png)
      else
        color = art.launch_background
        canvas = 2732 # 1366 points: the long side of the largest iPad
        File.binwrite(File.join(app, "WerbLaunch@2x.png"), (image ? image.centered_on(canvas, color: color) : Image.solid(canvas, canvas, color)).to_png(alpha: false))
      end
      { "UIImageName" => "WerbLaunch" }
    end

    # Signs the app for iPhones with the developer's Apple identity and
    # provisioning profile (found on this Mac, or named in werb.rb).
    def sign(app)
      # identity: "-" signs "ad hoc": no account and no profile. Such an app
      # runs on no iPhone, but it shows that everything up to signing holds.
      return run("codesign", "--force", "--sign", "-", "--generate-entitlement-der", app) if signer[:identity] == "-"

      profile = signer[:profile]
      FileUtils.cp(profile.path, File.join(app, "embedded.mobileprovision"))
      Dir.mktmpdir do |dir|
        # The profile says what the app is entitled to; the signature must repeat it.
        decoded, entitlements = File.join(dir, "profile.plist"), File.join(dir, "entitlements.plist")
        run("security", "cms", "-D", "-i", profile.path, "-o", decoded)
        text, status = Open3.capture2("/usr/libexec/PlistBuddy", "-x", "-c", "Print :Entitlements", decoded)
        raise Error, "The provisioning profile has no entitlements: #{profile.path}." unless status.success?

        # A profile for any app ("TEAM.*") is narrowed to this one.
        text = text.sub(%r{(<key>application-identifier</key>\s*<string>)[^<]*\*(</string>)}) { "#{$1}#{profile.team}.#{@config.identifier}#{$2}" }
        File.write(entitlements, text)
        run("codesign", "--force", "--sign", signer[:identity], "--entitlements", entitlements, "--generate-entitlement-der", app)
      end
    end

    # The form iPhones install and App Store Connect accepts: a zip holding Payload/<Name>.app.
    def ipa(app, destination)
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "Payload"))
        FileUtils.cp_r(app, File.join(dir, "Payload"), preserve: true)
        run("ditto", "-c", "-k", "--norsrc", "--noextattr", "--keepParent", File.join(dir, "Payload"), destination)
      end
      destination
    end

    def run(*command)
      output, status = Open3.capture2e(*command)
      raise Error, "#{command.first} failed: #{output.strip}" unless status.success?
    end
  end

  # The iOS Simulator, driven through Xcode's simctl.
  module Simulator
    module_function

    def devices
      text, status = Open3.capture2("xcrun", "simctl", "list", "devices", "available", "--json")
      raise Error, "The iOS Simulator was not found. Install Xcode and an iOS simulator runtime." unless status.success?

      JSON.parse(text)["devices"].flat_map do |runtime, list|
        next [] unless runtime.include?("SimRuntime.iOS")

        version = runtime[/iOS-([\d-]+)/, 1].to_s.split("-").map(&:to_i)
        list.map { _1.merge("version" => version) }
      end
    end

    # The simulator to use: the one named (by name or identifier), else one
    # that is already running, else the newest iPhone.
    def pick(wanted = nil)
      all = devices
      if wanted
        return all.select { _1["udid"] == wanted || _1["name"] == wanted }.max_by { _1["version"] } ||
               raise(Error, "No simulator is called #{wanted.inspect}. See: xcrun simctl list devices")
      end
      all.find { _1["state"] == "Booted" } || all.select { _1["name"].start_with?("iPhone") }.max_by { _1["version"] } ||
        raise(Error, "No iPhone simulator is installed. Add one in Xcode (Settings → Components).")
    end

    # Starts the simulator if it is not running. Answers whether it was started here.
    def boot(device)
      return false if device["state"] == "Booted"

      output, status = Open3.capture2e("xcrun", "simctl", "boot", device["udid"])
      raise Error, "The simulator could not be started: #{output.strip}" unless status.success? || output.include?("current state: Booted")

      system("xcrun", "simctl", "bootstatus", device["udid"], "-b", out: File::NULL, err: File::NULL)
      true
    end

    def install(device, app)
      output, status = Open3.capture2e("xcrun", "simctl", "install", device["udid"], app)
      raise Error, "The app could not be installed in the simulator: #{output.strip}" unless status.success?
    end

    # Starts the app and stays with it, printing what it writes, until it is closed.
    def launch(device, identifier, wait: true)
      environment = ENV["WERB_DEBUG"] ? { "SIMCTL_CHILD_WERB_DEBUG" => "1" } : {}
      arguments = wait ? ["--console-pty"] : []
      system(environment, "xcrun", "simctl", "launch", *arguments, "--terminate-running-process", device["udid"], identifier)
    end
  end
end
