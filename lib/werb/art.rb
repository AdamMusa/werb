require_relative "image"

module Werb
  # The pictures a phone app needs, made from what werb.rb names: the icon
  # in every size and shape, and the image of the launch screen. All of it
  # in Ruby (image.rb), so it is the same on every computer.
  class Art
    MINIMUM = 512 # pixels: smaller icons would be blurry at the sizes phones show

    def initialize(config, system)
      @config, @system = config, system
    end

    # The app's icon for this system ("ios", "android"), or nil when the app has none.
    def icon
      return @icon if defined?(@icon)

      path = @config.icon_for(@system) || @config.icon_path
      @icon = path && checked(path, "app.icon")
    end

    # The image of the launch screen: `app.splash image:`, else the icon;
    # none with `app.splash false`.
    def splash
      return nil if @config.splash == false

      path = @config.splash_image_path
      path ? Image.read(File.binread(path)) : icon
    end

    # The same at `side` pixels, with the corners the splash page gives it.
    def launch_image(side)
      image = splash or return nil
      image.resize(side, [side * image.height / image.width, side].min).rounded
    end

    # A one-colour shape of the icon, for Android's themed icons (app.icon monochrome:).
    def monochrome
      path = @config.icon_monochrome_path
      path && checked(path, "app.icon monochrome:").silhouette
    end

    # The colour behind the icon where a system fills or shapes it.
    def icon_background = @config.icon_background || "#ffffff"

    # Launch colours, light and dark: what `app.splash` says, else the
    # splash page's own (white, and near-black in dark mode).
    def launch_background(dark: false)
      splash = @config.splash || {}
      mobile = (@config.data["mobile"] || {})["background"]
      light = splash["background"] || mobile
      return (splash["dark"] || {})["background"] || light || "#101114" if dark

      light || "#ffffff"
    end

    # True when the launch colours are werb's defaults: the system's own
    # light and dark backgrounds can then stand in for them.
    def default_launch_colors? = launch_background == "#ffffff" && launch_background(dark: true) == "#101114"

    private

    def checked(path, setting)
      image = Image.read(File.binread(path))
      relative = path.delete_prefix("#{@config.root}/")
      raise Error, "#{CONFIG_PATH}: #{setting} must be square for a phone app (#{relative} is #{image.width} by #{image.height} pixels)." unless image.square?
      raise Error, "#{CONFIG_PATH}: #{setting} must be at least #{MINIMUM} pixels wide for a phone app, 1024 is best (#{relative} is #{image.width})." if image.width < MINIMUM

      image
    rescue Zlib::Error, KeyError, NoMethodError
      raise Error, "#{CONFIG_PATH}: #{setting} could not be read as a PNG image (#{path.delete_prefix("#{@config.root}/")})."
    end
  end
end
