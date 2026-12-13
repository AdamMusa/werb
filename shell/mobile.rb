# The mobile shell, in Ruby: the app's address in a full-screen system web
# view. Compiled ahead of time by Spinel: for iOS into a program, with
# Xcode's compiler; for Android into a library, with the Android NDK's. The
# screen comes from mobile_ios.rb or mobile_android.rb, which are Ruby too.
#
# Settings are read from werb.conf inside the app, `key=value` lines written
# by the gem from the developer's werb.rb:
#
#   name=Alkimist
#   url=https://app.example.com
#   icon=icon.png
#   splash.background=#0b1020
#   mobile.status_bar=light
#   mobile.pull_to_refresh=true
#   mobile.loading=off

if RUBY_PLATFORM.include?("darwin")
  require_relative "mobile_ios"
else
  require_relative "mobile_android"
end
require_relative "desktop_core"
require_relative "identity"

if RUBY_PLATFORM.include?("linux")
  # An Android app has no terminal: its trace goes to the system log (adb logcat -s werb).
  def note(text)
    log("#{text} at #{((Process.clock_gettime(Process::CLOCK_MONOTONIC) - $started) * 1000).to_i} ms") if $debug
  end
end

# What is shown when the app's address cannot be reached, with a way to try again.
def unreachable_page(reason)
  "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\">" \
    "<body style=\"font:16px system-ui,sans-serif;margin:48px 28px;text-align:center\">" \
    "<h3>#{escape($app_name)} could not be reached</h3><p style=\"opacity:.7\">#{escape(reason)}</p>" \
    "<p><a href=\"#{escape($app_url)}\" style=\"display:inline-block;padding:10px 22px;border-radius:10px;background:#007aff;color:#fff;text-decoration:none\">Try again</a></p>"
end

def start_app
  resources = Desktop.resources
  identity = Identity.new(resources, File.join(resources, "werb.conf"), "App")
  # Behind the status bar: the colour asked for, else the splash's until the
  # first page is up and the page's own from then on.
  fixed = identity.setting("mobile.background", "")
  launch = identity.setting("splash.background", "")
  launch = identity.setting("splash.dark.background", launch) if Desktop.dark?
  background = fixed.empty? ? launch : fixed
  # The splash is a web view of its own, laid over the app's until the first
  # page is up; the app is requested at once, behind it. `app.splash false`: none.
  splash = identity.setting("splash", "") == "off" ? "" : identity.splash_page
  Desktop.pull_to_refresh(identity.setting("mobile.pull_to_refresh", "") == "true")
  # A spinner in the middle of the screen while a later page loads, unless turned off.
  Desktop.loading(identity.setting("mobile.loading", "") != "off")
  Desktop.open(identity.name, splash, background, fixed.empty?, identity.setting("mobile.status_bar", ""), identity.setting("mobile.edge_to_edge", "") == "true")
  Desktop.show(identity.url)
  Desktop.run
end

# iOS starts the program, which runs from here. Android loads the library
# and calls Shell.created (mobile_android.rb), which calls start_app.
start_app if RUBY_PLATFORM.include?("darwin")
