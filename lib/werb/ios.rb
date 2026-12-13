require "fileutils"
require "tmpdir"
require "open3"
require "json"
require_relative "archive"

module Werb
  # Assembles the iOS app: the shell (shells/ios-*/werb, Ruby compiled by
  # Spinel), the settings, the icon and the Info.plist that describes them to
  # iOS. No Xcode project is made and nothing is compiled here. What it uses
  # of the Mac: codesign and sips, which every Mac has; and, where Xcode is
  # installed, its actool (the icon in the form the App Store asks for) and
  # simctl (the Simulator).
  class IOS
    MINIMUM = "15.0"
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

      shell = Werb.shell(@platform)
      app = File.join(@output, "#{@config.name}.app")
      FileUtils.rm_rf(app)
      FileUtils.mkdir_p(app)
      executable = @config.name.gsub(/[^A-Za-z0-9]+/, "")
      FileUtils.cp(shell, File.join(app, executable))
      FileUtils.chmod(0o755, File.join(app, executable))
      File.write(File.join(app, "werb.conf"), Werb.conf(settings(app)))
      File.write(File.join(app, "PkgInfo"), "APPL????")
      File.write(File.join(app, "Info.plist"), IOS.plist(info(executable).merge(assets(app))))

      result = { app: app }
      if simulator?
        # The Simulator runs any app signed "ad hoc", which needs no account.
        run("codesign", "--force", "--sign", "-", app)
      elsif signing["identity"]
        sign(app)
        result[:ipa] = ipa(app) if @formats.include?("ipa")
      elsif @formats.include?("ipa")
        raise Error, "An .ipa for iPhones must be signed. Set your Apple signing in #{CONFIG_PATH}:\n" \
                     "  app.ios identity: \"Apple Distribution: Your Company (TEAMID)\", profile: \"path/to/app.mobileprovision\"\n" \
                     "(`werb build ios` assembles the unsigned app; `werb dev ios` runs it in the Simulator, which needs no signing.)"
      end
      result
    end

    # True when the device build was left unsigned (no identity in werb.rb).
    def unsigned? = !simulator? && !signing["identity"]

    private

    def signing = @config.data["ios"] || {}
    def mobile = @config.data["mobile"] || {}
    def url = @url || @config.url

    def settings(app)
      settings = @config.shell_data.merge("url" => url)
      settings.delete("window")
      if (icon = @config.icon_for("ios") || @config.icon_path)
        FileUtils.cp(icon, File.join(app, "icon.png"))
        settings["icon"] = "icon.png"
      else
        settings.delete("icon")
      end
      if (html = @config.splash_html_path)
        FileUtils.cp(html, File.join(app, "splash.html"))
        settings["splash"] = settings["splash"].merge("html" => "splash.html")
      end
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
        "UILaunchScreen" => background && IOS.actool? ? { "UIColorName" => "LaunchBackground" } : {},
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
      # iOS refuses plain http unless the app says it means it.
      info["NSAppTransportSecurity"] = { "NSAllowsLocalNetworking" => true, "NSAllowsArbitraryLoadsInWebContent" => true } if url.start_with?("http://")
      info
    end

    # The icon and the launch colour, compiled into the form iOS reads
    # (Assets.car) by Xcode's actool. Answers what that adds to Info.plist.
    def assets(app)
      icon = @config.icon_for("ios") || @config.icon_path
      return {} unless icon || background
      return loose_icons(app, icon) unless IOS.actool?

      Dir.mktmpdir do |dir|
        catalog = File.join(dir, "Assets.xcassets")
        FileUtils.mkdir_p(catalog)
        File.write(File.join(catalog, "Contents.json"), JSON.generate("info" => { "author" => "xcode", "version" => 1 }))
        arguments = []
        if icon
          set = File.join(catalog, "AppIcon.appiconset")
          FileUtils.mkdir_p(set)
          # One 1024-pixel image, opaque: iOS makes every other size from it.
          run("sips", "-s", "format", "png", "-z", "1024", "1024", icon, "--out", File.join(set, "icon.png"))
          File.write(File.join(set, "Contents.json"), JSON.generate(
            "images" => [{ "filename" => "icon.png", "idiom" => "universal", "platform" => "ios", "size" => "1024x1024" }],
            "info" => { "author" => "xcode", "version" => 1 }))
          arguments += %w[--app-icon AppIcon]
        end
        if background
          set = File.join(catalog, "LaunchBackground.colorset")
          FileUtils.mkdir_p(set)
          red, green, blue = background.delete_prefix("#").scan(/../).map { "0x#{_1.upcase}" }
          File.write(File.join(set, "Contents.json"), JSON.generate(
            "colors" => [{ "idiom" => "universal", "color" => { "color-space" => "srgb", "components" => { "red" => red, "green" => green, "blue" => blue, "alpha" => "1.000" } } }],
            "info" => { "author" => "xcode", "version" => 1 }))
        end
        partial = File.join(dir, "partial.plist")
        run("xcrun", "actool", catalog, "--compile", app, "--platform", simulator? ? "iphonesimulator" : "iphoneos",
            "--minimum-deployment-target", MINIMUM, "--target-device", "iphone", "--target-device", "ipad",
            "--output-partial-info-plist", partial, "--output-format", "human-readable-text", *arguments)
        added, = Open3.capture2("plutil", "-convert", "json", "-o", "-", partial)
        JSON.parse(added)
      end
    end

    # Whether Xcode's asset compiler is on this Mac (WERB_NO_ACTOOL: act as if not).
    def self.actool? = !ENV["WERB_NO_ACTOOL"] && system("xcrun", "--find", "actool", out: File::NULL, err: File::NULL)

    # Without Xcode: the icon as plain images inside the app, which iPhones
    # show on the home screen. (The App Store also wants the compiled form,
    # so a build for the store needs Xcode installed.)
    def loose_icons(app, icon)
      return {} unless icon

      { "AppIcon60x60@2x.png" => 120, "AppIcon60x60@3x.png" => 180, "AppIcon76x76@2x~ipad.png" => 152, "AppIcon83.5x83.5@2x~ipad.png" => 167 }.each do |name, size|
        run("sips", "-s", "format", "png", "-z", size.to_s, size.to_s, icon, "--out", File.join(app, name))
      end
      { "CFBundleIcons" => { "CFBundlePrimaryIcon" => { "CFBundleIconFiles" => %w[AppIcon60x60] } },
        "CFBundleIcons~ipad" => { "CFBundlePrimaryIcon" => { "CFBundleIconFiles" => %w[AppIcon60x60 AppIcon76x76 AppIcon83.5x83.5] } } }
    end

    # Signs the app for iPhones with the developer's own Apple identity and
    # provisioning profile (app.ios identity: ..., profile: ... in werb.rb).
    def sign(app)
      profile = signing["profile"] or raise Error, "#{CONFIG_PATH}: app.ios needs profile: (the .mobileprovision from your Apple Developer account) beside identity:."
      profile = File.expand_path(profile, @config.root)
      raise Error, "#{CONFIG_PATH}: app.ios profile was not found: #{signing["profile"]}." unless File.file?(profile)

      FileUtils.cp(profile, File.join(app, "embedded.mobileprovision"))
      Dir.mktmpdir do |dir|
        # The profile says what the app is entitled to; the signature must repeat it.
        decoded, entitlements = File.join(dir, "profile.plist"), File.join(dir, "entitlements.plist")
        run("security", "cms", "-D", "-i", profile, "-o", decoded)
        text, status = Open3.capture2("/usr/libexec/PlistBuddy", "-x", "-c", "Print :Entitlements", decoded)
        raise Error, "The provisioning profile has no entitlements: #{signing["profile"]}." unless status.success?

        File.write(entitlements, text)
        run("codesign", "--force", "--sign", signing["identity"], "--entitlements", entitlements, "--generate-entitlement-der", app)
      end
    end

    # The form iPhones install and App Store Connect accepts: a zip holding Payload/<Name>.app.
    def ipa(app)
      FileUtils.mkdir_p(@dist)
      destination = File.join(@dist, "#{@config.name}-#{@config.version}-ios.ipa")
      FileUtils.rm_f(destination)
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "Payload"))
        FileUtils.cp_r(app, File.join(dir, "Payload"), preserve: true)
        run("ditto", "-c", "-k", "--keepParent", File.join(dir, "Payload"), destination)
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
