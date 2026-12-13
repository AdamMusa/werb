require "fileutils"
require "tmpdir"
require "open3"
require_relative "archive"

module Werb
  # Assembles the installable app: the shell, the settings and the icon.
  # Nothing of the Rails app itself is included; it stays on the server.
  class Builder
    def initialize(config, output:, platform: Werb.platform)
      @config, @output, @platform = config, File.expand_path(output), platform
    end

    def build
      raise Error, "Set app.url in #{CONFIG_PATH} to your app's address (for example https://app.example.com)." if @config.url.to_s.empty?
      raise Error, "app.url must start with https:// or http://." unless @config.url.match?(%r{\Ahttps?://})

      case @platform
      when /\Amacos/   then build_macos
      when /\Awindows/ then build_windows
      when /\Alinux/   then build_linux
      else raise Error, "Unknown platform #{@platform}."
      end
    end

    private

    def build_macos
      shell = Werb.shell(@platform)
      app = File.join(@output, "#{@config.name}.app")
      FileUtils.rm_rf(app)
      macos, resources = File.join(app, "Contents/MacOS"), File.join(app, "Contents/Resources")
      FileUtils.mkdir_p([macos, resources])

      executable = @config.name.gsub(/[^A-Za-z0-9]+/, "")
      FileUtils.cp(shell, File.join(macos, executable))
      FileUtils.chmod(0o755, File.join(macos, executable))

      File.write(File.join(resources, "desktop.conf"), Werb.conf(packaged_settings(resources)))
      has_icon = write_icns(File.join(resources, "AppIcon.icns"))
      File.write(File.join(app, "Contents/Info.plist"), info_plist(executable, has_icon))

      archive = "#{app.delete_suffix(".app")}-#{@platform}.zip"
      FileUtils.rm_f(archive)
      if mac_host?
        # Ad-hoc signature so macOS will run it on this machine. Distributing it
        # to other people needs a Developer ID signature and notarization.
        run("codesign", "--force", "--deep", "--sign", "-", app)
        run("ditto", "-c", "-k", "--keepParent", app, archive)
      else
        Archive.zip(app, archive)
      end
      { app: app, archive: archive }
    end

    # Windows: a folder holding the program, its settings and its icon.
    def build_windows
      folder = fresh_folder("#{@config.name}-#{@platform}")
      shell = Werb.shell(@platform)
      FileUtils.cp(shell, File.join(folder, "#{@config.name}.exe"))
      # The WebView2 loader travels with the shell when it was not linked in.
      Dir[File.join(File.dirname(shell), "*.dll")].each { FileUtils.cp(_1, folder) }
      settings = packaged_settings(folder)
      if (ico = windows_icon)
        File.binwrite(File.join(folder, "icon.ico"), ico)
      end
      File.write(File.join(folder, "desktop.conf"), Werb.conf(settings))
      { app: folder, archive: Archive.zip(folder, "#{folder}.zip") }
    end

    # Linux: a folder holding the program, its settings, its icon and a launcher entry.
    def build_linux
      folder = fresh_folder("#{@config.name}-#{@platform}")
      executable = @config.name.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
      FileUtils.cp(Werb.shell(@platform), File.join(folder, executable))
      FileUtils.chmod(0o755, File.join(folder, executable))
      settings = packaged_settings(folder)
      File.write(File.join(folder, "desktop.conf"), Werb.conf(settings))
      File.write(File.join(folder, "#{executable}.desktop"), <<~ENTRY)
        [Desktop Entry]
        Type=Application
        Name=#{@config.name}
        Exec=#{executable}
        Icon=#{settings["icon"] ? File.basename(settings["icon"], ".*") : executable}
        Terminal=false
        Categories=Utility;
      ENTRY
      { app: folder, archive: Archive.tar_gz(folder, "#{folder}.tar.gz") }
    end

    # An .ico can hold at most 256 pixels. A larger icon is scaled down where
    # this machine has a tool for it (macOS); elsewhere the .ico is left out.
    def windows_icon
      icon = @config.icon_path
      return nil unless icon && File.extname(icon).casecmp?(".png")

      png = File.binread(icon)
      width, = Archive.png_size(png)
      if width && width > 256 && mac_host?
        Dir.mktmpdir do |dir|
          small = File.join(dir, "icon-256.png")
          run("sips", "-z", "256", "256", icon, "--out", small)
          png = File.binread(small)
        end
      end
      Archive.ico(png)
    end

    def fresh_folder(name)
      folder = File.join(@output, name)
      FileUtils.rm_rf(folder)
      FileUtils.rm_f(["#{folder}.zip", "#{folder}.tar.gz"])
      FileUtils.mkdir_p(folder)
      folder
    end

    def mac_host? = Werb.platform.start_with?("macos")

    # The settings as the shell reads them from inside the app, with files copied alongside.
    def packaged_settings(resources)
      settings = @config.data.merge("name" => @config.name, "url" => @config.url)
      if (icon = @config.icon_path)
        FileUtils.cp(icon, File.join(resources, "icon#{File.extname(icon)}"))
        settings["icon"] = "icon#{File.extname(icon)}"
      else
        settings.delete("icon")
      end
      if (html = @config.splash_html_path)
        FileUtils.cp(html, File.join(resources, "splash.html"))
        settings["splash"] = settings["splash"].merge("html" => "splash.html")
      end
      settings
    end

    def write_icns(destination)
      icon = @config.icon_path
      return false unless icon && File.extname(icon).casecmp?(".png")

      unless mac_host?
        icns = Archive.icns(File.binread(icon))
        File.binwrite(destination, icns) if icns
        return !icns.nil?
      end

      Dir.mktmpdir do |dir|
        iconset = File.join(dir, "AppIcon.iconset")
        FileUtils.mkdir_p(iconset)
        # Sizes above the source image would only be blurry copies that add weight.
        source = Open3.capture2e("sips", "-g", "pixelWidth", icon).first[/pixelWidth: (\d+)/, 1].to_i
        [16, 32, 128, 256, 512].select { |size| size == 16 || size <= source }.each do |size|
          run("sips", "-z", size.to_s, size.to_s, icon, "--out", File.join(iconset, "icon_#{size}x#{size}.png"))
          next if size * 2 > source && size > 16

          run("sips", "-z", (size * 2).to_s, (size * 2).to_s, icon, "--out", File.join(iconset, "icon_#{size}x#{size}@2x.png"))
        end
        run("iconutil", "-c", "icns", iconset, "-o", destination)
      end
      true
    end

    def info_plist(executable, has_icon)
      entries = {
        "CFBundleName" => @config.name, "CFBundleDisplayName" => @config.name,
        "CFBundleIdentifier" => @config.identifier, "CFBundleExecutable" => executable,
        "CFBundleShortVersionString" => @config.version, "CFBundleVersion" => @config.version,
        "CFBundlePackageType" => "APPL", "LSMinimumSystemVersion" => "11.0",
        "LSApplicationCategoryType" => "public.app-category.productivity"
      }
      entries["CFBundleIconFile"] = "AppIcon" if has_icon
      strings = entries.map { |key, value| "  <key>#{key}</key><string>#{escape(value)}</string>" }.join("\n")
      <<~PLIST
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        #{strings}
          <key>NSHighResolutionCapable</key><true/>
        </dict></plist>
      PLIST
    end

    def escape(text) = text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")

    def run(*command)
      output, status = Open3.capture2e(*command)
      raise Error, "#{command.first} failed: #{output.strip}" unless status.success?
    end
  end
end
