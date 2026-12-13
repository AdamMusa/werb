# The iOS side of the shell, in Ruby: one full-screen system web view
# (WKWebView). There is no Swift, Objective-C or C here. Ruby talks to iOS
# through the Objective-C runtime, exactly as desktop_macos.rb talks to macOS;
# the classes iOS expects (an app delegate, a scene delegate, a view
# controller) are made at run time out of Ruby methods.
#
# The rest of the shell uses only the methods of `Desktop` at the bottom, the
# same ones the desktop systems define ("Desktop" is the shell's name for the
# screen it draws on, kept from there).

module ObjC
  extend FFI::Library
  ffi_lib "objc"
  ffi_cflags "-framework UIKit -framework WebKit -framework Foundation -Wl,-dead_strip"

  ffi_struct :Rect, [[:x, :double], [:y, :double], [:w, :double], [:h, :double]]
  ffi_struct :Flag, [[:value, :int8]]
  # A "block": what iOS calls when a button of an alert is tapped. It is a
  # small record naming the function to call (see `block` below).
  ffi_struct :Block, [[:kind, :ptr], [:flags, :int32], [:reserved, :int32], [:function, :ptr], [:description, :ptr]]
  ffi_struct :BlockDescription, [[:reserved, :long], [:size, :long]]

  ffi_func :objc_getClass, [:str], :ptr
  ffi_func :sel_registerName, [:str], :ptr
  ffi_func :objc_allocateClassPair, [:ptr, :str, :size_t], :ptr
  ffi_func :objc_registerClassPair, [:ptr], :void
  ffi_func :objc_getProtocol, [:str], :ptr
  ffi_func :class_addProtocol, [:ptr, :ptr], :bool
  ffi_func :UIApplicationMain, [:int, :ptr, :ptr, :ptr], :int
  ffi_func :class_getMethodImplementation, [:ptr, :ptr], :ptr
  ffi_func :dlopen, [:ptr, :int], :ptr
  ffi_func :dlsym, [:ptr, :str], :ptr

  # Ruby methods that iOS calls back: (receiver, selector, arguments...).
  ffi_callback :event2, [:ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :event3, [:ptr, :ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :question0, [:ptr, :ptr], :bool
  ffi_callback :question2, [:ptr, :ptr, :ptr, :ptr], :bool
  ffi_callback :number0, [:ptr, :ptr], :long
  ffi_callback :event0, [:ptr, :ptr], :void
  ffi_callback :event4, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :object4, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr], :ptr
  attach_function :add_event2, :class_addMethod, [:pointer, :pointer, :event2, :string], :bool
  attach_function :add_event3, :class_addMethod, [:pointer, :pointer, :event3, :string], :bool
  attach_function :add_question0, :class_addMethod, [:pointer, :pointer, :question0, :string], :bool
  attach_function :add_question2, :class_addMethod, [:pointer, :pointer, :question2, :string], :bool
  attach_function :add_event0, :class_addMethod, [:pointer, :pointer, :event0, :string], :bool
  attach_function :add_event4, :class_addMethod, [:pointer, :pointer, :event4, :string], :bool
  attach_function :add_object4, :class_addMethod, [:pointer, :pointer, :object4, :string], :bool
  attach_function :add_number0, :class_addMethod, [:pointer, :pointer, :number0, :string], :bool

  # One entry per shape of message: Objective-C has a single "send" function
  # whose arguments depend on the message.
  attach_function :msg, :objc_msgSend, [:pointer, :pointer], :pointer
  attach_function :msg_p, :objc_msgSend, [:pointer, :pointer, :pointer], :pointer
  attach_function :msg_pp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_s, :objc_msgSend, [:pointer, :pointer, :string], :pointer
  attach_function :msg_l, :objc_msgSend, [:pointer, :pointer, :long], :pointer
  attach_function :msg_long, :objc_msgSend, [:pointer, :pointer], :long
  attach_function :msg_pl, :objc_msgSend, [:pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_ppl, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_pplp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long, :pointer], :pointer
  attach_function :msg_plp, :objc_msgSend, [:pointer, :pointer, :pointer, :long, :pointer], :pointer
  attach_function :msg_rect_p, :objc_msgSend, [:pointer, :pointer, :Rect, :pointer], :pointer
  attach_function :msg_color, :objc_msgSend, [:pointer, :pointer, :double, :double, :double, :double], :pointer
end

# The same "send", for the one message whose answer is text (UTF8String).
module ObjCText
  ffi_func :objc_msgSend, [:ptr, :ptr], :str
end

def objc_class(name) = ObjC.objc_getClass(name)
def selector(name) = ObjC.sel_registerName(name)
def ns_string(text) = ObjC.msg_s(objc_class("NSString"), selector("stringWithUTF8String:"), text)
def ruby_string(ns_string) = ns_string == nil ? "" : (ObjCText.objc_msgSend(ns_string, selector("UTF8String")) || "")

$window = nil
$webview = nil
$root_view = nil
$splash_html = ""
$background = ""
$status_bar = ""
$edge_to_edge = false
$follow_page = true
$controller = nil
$splash_view = nil
$launch_view = nil
$scene_class = nil
$waiting_reply = nil # the page's alert() or confirm(), waiting for its answer
$waiting_kind = ""

# Declares that a class made here answers what iOS asks of, say, a UISceneDelegate.
def conforms(made_class, protocol)
  found = ObjC.objc_getProtocol(protocol)
  ObjC.class_addProtocol(made_class, found) if found != nil
end

# "#0b1020" → a UIColor; anything else → nil.
def color(hex)
  return nil unless hex.size == 7 && hex.start_with?("#")

  red = hex[1, 2].to_i(16) / 255.0
  green = hex[3, 2].to_i(16) / 255.0
  blue = hex[5, 2].to_i(16) / 255.0
  ObjC.msg_color(objc_class("UIColor"), selector("colorWithRed:green:blue:alpha:"), red, green, blue, 1.0)
end

# Ties one edge of the web view to the same edge of `guide`.
def pin(view, guide, anchor)
  constraint = ObjC.msg_p(ObjC.msg(view, selector(anchor)), selector("constraintEqualToAnchor:"), ObjC.msg(guide, selector(anchor)))
  ObjC.msg_l(constraint, selector("setActive:"), 1)
end

# ── events from iOS ──

def did_finish_launching(delegate, command, application, options) = true

# iOS hands over the screen ("scene"): put a window on it, holding the web view.
def scene_connected(delegate, command, scene, session, options)
  $window = ObjC.msg_p(ObjC.msg(objc_class("UIWindow"), selector("alloc")), selector("initWithWindowScene:"), scene)
  $controller = ObjC.msg(objc_class("RubyViewController"), selector("new"))
  $root_view = ObjC.msg($controller, selector("view"))
  background = color($background) || ObjC.msg(objc_class("UIColor"), selector("systemBackgroundColor"))
  ObjC.msg_p($root_view, selector("setBackgroundColor:"), background)

  configuration = ObjC.msg(objc_class("WKWebViewConfiguration"), selector("new"))
  ObjC.msg_l(configuration, selector("setAllowsInlineMediaPlayback:"), 1)
  $webview = ObjC.msg_rect_p(ObjC.msg(objc_class("WKWebView"), selector("alloc")), selector("initWithFrame:configuration:"), ObjC.Rect_new, configuration)
  ObjC.msg_p($webview, selector("setNavigationDelegate:"), delegate)
  ObjC.msg_p($webview, selector("setUIDelegate:"), delegate)
  ObjC.msg_pplp($webview, selector("addObserver:forKeyPath:options:context:"), delegate, ns_string("underPageBackgroundColor"), 0, nil) if $follow_page
  ObjC.msg_l($webview, selector("setAllowsBackForwardNavigationGestures:"), 1)
  ObjC.msg_l($webview, selector("setTranslatesAutoresizingMaskIntoConstraints:"), 0)
  ObjC.msg_p($root_view, selector("addSubview:"), $webview)

  # The page stays clear of the notch, the status bar and the home indicator
  # (the "safe area") unless it asked to draw under them itself.
  guide = $root_view
  if $edge_to_edge
    ObjC.msg_l(ObjC.msg($webview, selector("scrollView")), selector("setContentInsetAdjustmentBehavior:"), 2) # never
  else
    guide = ObjC.msg($root_view, selector("safeAreaLayoutGuide"))
  end
  pin($webview, guide, "topAnchor")
  pin($webview, guide, "bottomAnchor")
  pin($webview, guide, "leadingAnchor")
  pin($webview, guide, "trailingAnchor")

  unless $splash_html.empty?
    # The splash is a web view of its own, laid over the app's until the first
    # page is up: the app loads behind it meanwhile, and the splash is never a
    # page one can swipe back to.
    # Under it, the launch screen's own image in the same place: iOS takes
    # its launch screen away at the first frame, before the splash page has
    # drawn, and this keeps the picture standing meanwhile.
    launch_image = ObjC.msg_p(objc_class("UIImage"), selector("imageNamed:"), ns_string("WerbLaunch"))
    if launch_image != nil
      $launch_view = ObjC.msg_p(ObjC.msg(objc_class("UIImageView"), selector("alloc")), selector("initWithImage:"), launch_image)
      ObjC.msg_l($launch_view, selector("setContentMode:"), 4) # centred, at its own size
      ObjC.msg_l($launch_view, selector("setClipsToBounds:"), 1)
      ObjC.msg_l($launch_view, selector("setTranslatesAutoresizingMaskIntoConstraints:"), 0)
      ObjC.msg_p($root_view, selector("addSubview:"), $launch_view)
      pin($launch_view, $root_view, "topAnchor")
      pin($launch_view, $root_view, "bottomAnchor")
      pin($launch_view, $root_view, "leadingAnchor")
      pin($launch_view, $root_view, "trailingAnchor")
    end
    $splash_view = ObjC.msg_rect_p(ObjC.msg(objc_class("WKWebView"), selector("alloc")), selector("initWithFrame:configuration:"), ObjC.Rect_new, ObjC.msg(objc_class("WKWebViewConfiguration"), selector("new")))
    ObjC.msg_p($splash_view, selector("setNavigationDelegate:"), delegate)
    # Until its page is drawn it shows what is behind it, not a white sheet.
    ObjC.msg_l($splash_view, selector("setOpaque:"), 0)
    ObjC.msg_l($splash_view, selector("setTag:"), 1)
    clear = ObjC.msg(objc_class("UIColor"), selector("clearColor"))
    ObjC.msg_p($splash_view, selector("setBackgroundColor:"), clear)
    ObjC.msg_p(ObjC.msg($splash_view, selector("scrollView")), selector("setBackgroundColor:"), clear)
    ObjC.msg_l($splash_view, selector("setTranslatesAutoresizingMaskIntoConstraints:"), 0)
    ObjC.msg_l(ObjC.msg($splash_view, selector("scrollView")), selector("setContentInsetAdjustmentBehavior:"), 2)
    ObjC.msg_p($root_view, selector("addSubview:"), $splash_view)
    pin($splash_view, $root_view, "topAnchor")
    pin($splash_view, $root_view, "bottomAnchor")
    pin($splash_view, $root_view, "leadingAnchor")
    pin($splash_view, $root_view, "trailingAnchor")
    ObjC.msg_pp($splash_view, selector("loadHTMLString:baseURL:"), ns_string($splash_html), nil)
  end

  ObjC.msg_p($window, selector("setRootViewController:"), $controller)
  ObjC.msg($window, selector("makeKeyAndVisible"))
  note "window created"
  # Nothing to wait for: the splash lies over the app's web view, so the app is requested now.
  page_loaded("about:blank")
end

def remove_splash
  return if $splash_view == nil

  ObjC.msg($splash_view, selector("removeFromSuperview"))
  # Let go of it, so that iOS ends the process that drew it.
  ObjC.msg($splash_view, selector("release"))
  if $launch_view != nil
    ObjC.msg($launch_view, selector("removeFromSuperview"))
    ObjC.msg($launch_view, selector("release"))
    $launch_view = nil
  end
  $splash_view = nil
end

def page_finished(delegate, command, webview, navigation)
  # The splash view is told apart by its tag (1); the app's web view has none.
  return if ObjC.msg_long(webview, selector("tag")) == 1

  url = ruby_string(ObjC.msg(ObjC.msg(webview, selector("URL")), selector("absoluteString")))
  remove_splash
  page_loaded(url)
end

# The web view has worked out the page's background colour: once the app is
# showing, continue it behind the status bar, in place of the splash's.
def page_color_changed(delegate, command, key_path, object, change, context)
  return unless $requested

  ObjC.msg_p($root_view, selector("setBackgroundColor:"), ObjC.msg($webview, selector("underPageBackgroundColor")))
end

# No network, or the server is away: say so, with a way to try again.
def page_failed(delegate, command, webview, navigation, error)
  reason = ruby_string(ObjC.msg(error, selector("localizedDescription")))
  note "page failed: #{reason}"
  Desktop.load_html("<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\">" \
    "<body style=\"font:16px system-ui,sans-serif;margin:48px 28px;text-align:center\">" \
    "<h3>#{escape($app_name)} could not be reached</h3><p style=\"opacity:.7\">#{escape(reason)}</p>" \
    "<p><a href=\"#{escape($app_url)}\" style=\"display:inline-block;padding:10px 22px;border-radius:10px;background:#007aff;color:#fff;text-decoration:none\">Try again</a></p>")
end

# A link that asks for a new window (target="_blank") opens in this one: there is only one.
def page_wants_window(delegate, command, webview, configuration, action, features)
  ObjC.msg_p($webview, selector("loadRequest:"), ObjC.msg(action, selector("request")))
  nil
end

# A block that calls the Ruby method behind `name`, a message of RubySceneDelegate.
def block(name)
  made = ObjC.Block_new
  ObjC.Block_set_kind(made, ObjC.dlsym(ObjC.dlopen(nil, 1), "_NSConcreteGlobalBlock"))
  ObjC.Block_set_flags(made, 0x10000000) # global: never copied or freed
  ObjC.Block_set_function(made, ObjC.class_getMethodImplementation($scene_class, selector(name)))
  description = ObjC.BlockDescription_new
  ObjC.BlockDescription_set_size(description, 32)
  ObjC.Block_set_description(made, description)
  made
end

# Answers the page's alert()/confirm(): `reply` is the block the web view waits on.
def answer(reply, types, flag)
  signature = ObjC.msg_s(objc_class("NSMethodSignature"), selector("signatureWithObjCTypes:"), types)
  invocation = ObjC.msg_p(objc_class("NSInvocation"), selector("invocationWithMethodSignature:"), signature)
  ObjC.msg_pl(invocation, selector("setArgument:atIndex:"), flag, 1) if flag != nil
  ObjC.msg_p(invocation, selector("invokeWithTarget:"), reply)
end

def answer_waiting(accepted)
  return if $waiting_reply == nil

  reply = $waiting_reply
  $waiting_reply = nil
  if $waiting_kind == "confirm"
    flag = ObjC.Flag_new
    ObjC.Flag_set_value(flag, accepted ? 1 : 0)
    answer(reply, "v@?B", flag)
  else
    answer(reply, "v@?", nil)
  end
end

def alert_accepted(block, action) = answer_waiting(true)
def alert_cancelled(block, action) = answer_waiting(false)

def alert_button(alert, title, style, name)
  ObjC.msg_p(alert, selector("addAction:"), ObjC.msg_plp(objc_class("UIAlertAction"), selector("actionWithTitle:style:handler:"), ns_string(title), style, block(name)))
end

def show_alert(message, kind, reply)
  $waiting_reply = ObjC.msg(reply, selector("copy"))
  $waiting_kind = kind
  return answer_waiting(true) if $auto_answer

  alert = ObjC.msg_ppl(objc_class("UIAlertController"), selector("alertControllerWithTitle:message:preferredStyle:"), ns_string($app_name), message, 1)
  alert_button(alert, "Cancel", 1, "alertCancelled:") if kind == "confirm"
  alert_button(alert, "OK", 0, "alertAccepted:")
  ObjC.msg_plp($controller, selector("presentViewController:animated:completion:"), alert, 1, nil)
end

def page_alert(delegate, command, webview, message, frame, done) = show_alert(message, "alert", done)
def page_confirm(delegate, command, webview, message, frame, done) = show_alert(message, "confirm", done)

# 0 = chosen by iOS from light or dark mode, 1 = light text, 3 = dark text.
def status_bar_style(controller, command)
  return 1 if $status_bar == "light"
  return 3 if $status_bar == "dark"

  0
end

def status_bar_hidden(controller, command) = $status_bar == "hidden"

module Desktop
  # Whether the phone is in dark mode.
  def self.dark?
    screen = ObjC.msg(objc_class("UIScreen"), selector("mainScreen"))
    ObjC.msg_long(ObjC.msg(screen, selector("traitCollection")), selector("userInterfaceStyle")) == 2
  end

  # The folder inside the app that holds its settings and icon.
  def self.resources
    ruby_string(ObjC.msg(ObjC.msg(objc_class("NSBundle"), selector("mainBundle")), selector("resourcePath")))
  end

  # Remembers what to show; iOS asks for the window later (scene_connected).
  # background: "#rrggbb" behind the bars, or "" for the system's.
  # status_bar: "light", "dark", "hidden", or "" to follow light and dark mode.
  # follow_page: after the first page, take the page's own background instead.
  def self.open(title, splash_html, background, follow_page, status_bar, edge_to_edge)
    $app_name = title
    $splash_html = splash_html
    $background = background
    $status_bar = status_bar
    $edge_to_edge = edge_to_edge
    $follow_page = follow_page

    app_class = ObjC.objc_allocateClassPair(objc_class("UIResponder"), "RubyAppDelegate", 0)
    ObjC.add_question2(app_class, selector("application:didFinishLaunchingWithOptions:"), method(:did_finish_launching), "B@:@@")
    conforms(app_class, "UIApplicationDelegate")
    ObjC.objc_registerClassPair(app_class)

    # Named in the app's Info.plist (UISceneDelegateClassName), which is how iOS finds it.
    scene_class = ObjC.objc_allocateClassPair(objc_class("UIResponder"), "RubySceneDelegate", 0)
    ObjC.add_event3(scene_class, selector("scene:willConnectToSession:options:"), method(:scene_connected), "v@:@@@")
    ObjC.add_event2(scene_class, selector("webView:didFinishNavigation:"), method(:page_finished), "v@:@@")
    ObjC.add_event3(scene_class, selector("webView:didFailProvisionalNavigation:withError:"), method(:page_failed), "v@:@@@")
    ObjC.add_object4(scene_class, selector("webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"), method(:page_wants_window), "@@:@@@@")
    ObjC.add_event4(scene_class, selector("webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_alert), "v@:@@@@?")
    ObjC.add_event4(scene_class, selector("webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_confirm), "v@:@@@@?")
    ObjC.add_event4(scene_class, selector("observeValueForKeyPath:ofObject:change:context:"), method(:page_color_changed), "v@:@@@^v")
    ObjC.add_event0(scene_class, selector("alertAccepted:"), method(:alert_accepted), "v@:")
    ObjC.add_event0(scene_class, selector("alertCancelled:"), method(:alert_cancelled), "v@:")
    conforms(scene_class, "WKUIDelegate")
    $scene_class = scene_class
    conforms(scene_class, "UISceneDelegate")
    conforms(scene_class, "UIWindowSceneDelegate")
    conforms(scene_class, "WKNavigationDelegate")
    ObjC.objc_registerClassPair(scene_class)

    controller_class = ObjC.objc_allocateClassPair(objc_class("UIViewController"), "RubyViewController", 0)
    ObjC.add_number0(controller_class, selector("preferredStatusBarStyle"), method(:status_bar_style), "q@:")
    ObjC.add_question0(controller_class, selector("prefersStatusBarHidden"), method(:status_bar_hidden), "B@:")
    ObjC.objc_registerClassPair(controller_class)
  end

  def self.load_url(url)
    address = ObjC.msg_p(objc_class("NSURL"), selector("URLWithString:"), ns_string(url))
    ObjC.msg_p($webview, selector("loadRequest:"), ObjC.msg_p(objc_class("NSURLRequest"), selector("requestWithURL:"), address))
  end

  def self.load_html(html)
    ObjC.msg_pp($webview, selector("loadHTMLString:baseURL:"), ns_string(html), nil)
  end

  # A file's contents as base64 (for placing the icon inside the splash page).
  def self.file_base64(path)
    data = ObjC.msg_p(objc_class("NSData"), selector("dataWithContentsOfFile:"), ns_string(path))
    data == nil ? "" : ruby_string(ObjC.msg_l(data, selector("base64EncodedStringWithOptions:"), 0))
  end

  # Hands the program to iOS, which runs it until the app is closed.
  def self.run
    ObjC.UIApplicationMain(0, nil, nil, ns_string("RubyAppDelegate"))
  end
end
