# Who the app is: its name, address, icon and splash page. Shared by the
# desktop shell (shell.rb) and the mobile one (mobile.rb). Settings arrive as
# `key=value` lines, written by the gem from the developer's werb.rb.

def escape(text)
  text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub("\"", "&quot;")
end

def titleize(folder)
  words = folder.tr("-_", "  ").split(" ").map { |word| word[0].upcase + word[1..] }
  words.empty? ? "Rails" : words.join(" ")
end

# Reads `key=value` lines into a Hash; missing file means no settings.
def read_settings(path)
  settings = {}
  return settings unless File.exist?(path)

  File.read(path).each_line do |line|
    at = line.index("=")
    settings[line[0, at]] = line[(at + 1)..].chomp if at && !line.start_with?("#")
  end
  settings
end

# Name, icon, splash and window size: from desktop.conf when there is one,
# otherwise from the app folder itself.
class Identity
  attr_reader :name, :url, :icon_path, :width, :height, :min_width, :min_height, :maximized, :autoplay, :settings

  def initialize(base, config_file, default_name)
    @settings = read_settings(config_file)
    @name = @settings["name"] || default_name
    @url = @settings["url"] || ""
    @icon_path = ""
    candidates = ["public/icon.png", "public/apple-touch-icon.png", "icon.png"]
    candidates = [@settings["icon"]] if @settings["icon"]
    candidates.each do |candidate|
      path = File.join(base, candidate)
      @icon_path = path if @icon_path.empty? && File.exist?(path)
    end
    @width = (@settings["window.width"] || "1100").to_i
    @height = (@settings["window.height"] || "760").to_i
    @min_width = (@settings["window.min_width"] || "0").to_i
    @min_height = (@settings["window.min_height"] || "0").to_i
    @width = @min_width if @width < @min_width
    @height = @min_height if @height < @min_height
    @maximized = @settings["window.maximized"] == "true"
    @autoplay = @settings["window.autoplay"] == "true"
    @base = base
  end

  # Any other setting, such as "mobile.status_bar"; `fallback` when it is not set.
  def setting(key, fallback)
    @settings[key] || fallback
  end

  def splash_page
    # `splash=off`: an empty page, so the app is requested without waiting.
    return "<!doctype html><meta charset=utf-8><title>#{escape(@name)}</title>" if @settings["splash"] == "off"

    custom = @settings["splash.html"]
    return File.read(File.join(@base, custom)) if custom && File.exist?(File.join(@base, custom))

    colors = "body{background:#fff;color:#111}@media(prefers-color-scheme:dark){body{background:#101114;color:#f2f2f2}}"
    # On a phone the launch screen behind may already be the right colour: let it show through.
    colors = "body{background:transparent;color:#111}@media(prefers-color-scheme:dark){body{color:#f2f2f2}}" if @settings["splash.system"] == "on"
    background = @settings["splash.background"]
    color = @settings["splash.color"]
    dark_background = @settings["splash.dark.background"]
    dark_color = @settings["splash.dark.color"]
    if background || color || dark_background || dark_color
      colors = "body{background:#{background || "#fff"};color:#{color || "#111"}}"
      if dark_background || dark_color
        colors = colors + "@media(prefers-color-scheme:dark){body{background:#{dark_background || background || "#101114"};color:#{dark_color || color || "#f2f2f2"}}}"
      end
    end
    # The picture: app.splash image:, else the app's icon.
    picture = @icon_path
    image = @settings["splash.image"]
    picture = File.join(@base, image) if image && File.exist?(File.join(@base, image))
    icon = ""
    icon = "<img src=\"data:image/png;base64,#{Desktop.file_base64(picture)}\" alt=\"\">" unless picture.empty?
    words = "<div>#{escape(@settings["splash.text"] || @name)}</div><div class=bar></div>"
    # The picture sits exactly in the middle, where a phone's launch screen
    # shows it too, with the name and the bar hung below it.
    mark = picture.empty? ? words : "<div class=mark>#{icon}<div class=below>#{words}</div></div>"
    "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>#{escape(@name)}</title><style>" \
      "html,body{height:100%;margin:0}" \
      "body{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:22px;font:500 15px system-ui,sans-serif}" \
      "#{colors}" \
      "img{width:96px;height:96px;border-radius:22px}" \
      ".bar{width:132px;height:3px;border-radius:3px;background:rgba(127,127,127,.25);overflow:hidden}" \
      ".bar:after{content:'';display:block;width:40%;height:100%;border-radius:3px;background:currentColor;animation:slide 1.1s ease-in-out infinite}" \
      "@keyframes slide{from{transform:translateX(-100%)}to{transform:translateX(250%)}}" \
      ".mark{position:relative;width:96px;height:96px}.mark img{display:block}" \
      ".below{position:absolute;top:118px;left:50%;transform:translateX(-50%);display:flex;flex-direction:column;align-items:center;gap:22px;white-space:nowrap}" \
      "</style>#{mark}"
  end

  def failure_page
    "<!doctype html><meta charset=utf-8><title>#{escape(@name)}</title>" \
      "<body style=\"font:14px system-ui,sans-serif;margin:48px;max-width:760px;background:#fff;color:#111\">" \
      "<h2>#{escape(@name)} could not start</h2><p>Its server stopped before it could serve a page.</p>"
  end
end
