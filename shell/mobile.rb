# The mobile shell, in Ruby: the app's address in a full-screen system web
# view. Compiled ahead of time to a native program by Spinel, for iOS with
# Xcode's compiler. The screen comes from mobile_ios.rb, which is Ruby too.
#
# Settings are read from werb.conf inside the app, `key=value` lines written
# by the gem from the developer's werb.rb:
#
#   name=Alkimist
#   url=https://app.example.com
#   icon=icon.png
#   splash.background=#0b1020
#   mobile.status_bar=light

require_relative "mobile_ios"
require_relative "desktop_core"
require_relative "identity"

resources = Desktop.resources
identity = Identity.new(resources, File.join(resources, "werb.conf"), "App")
background = identity.setting("mobile.background", identity.setting("splash.background", ""))
Desktop.open(identity.name, identity.splash_page, background, identity.setting("mobile.status_bar", ""), identity.setting("mobile.edge_to_edge", "") == "true")
Desktop.show(identity.url)
Desktop.run
