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
  ffi_struct :Number, [[:value, :long]]
  ffi_struct :Out, [[:value, :ptr]]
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
  ffi_callback :event1, [:ptr, :ptr, :ptr], :void
  ffi_callback :event5, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :media, [:ptr, :ptr, :ptr, :ptr, :ptr, :long, :ptr], :void
  attach_function :add_event2, :class_addMethod, [:pointer, :pointer, :event2, :string], :bool
  attach_function :add_event3, :class_addMethod, [:pointer, :pointer, :event3, :string], :bool
  attach_function :add_question0, :class_addMethod, [:pointer, :pointer, :question0, :string], :bool
  attach_function :add_question2, :class_addMethod, [:pointer, :pointer, :question2, :string], :bool
  attach_function :add_event0, :class_addMethod, [:pointer, :pointer, :event0, :string], :bool
  attach_function :add_event4, :class_addMethod, [:pointer, :pointer, :event4, :string], :bool
  attach_function :add_object4, :class_addMethod, [:pointer, :pointer, :object4, :string], :bool
  attach_function :add_event1, :class_addMethod, [:pointer, :pointer, :event1, :string], :bool
  attach_function :add_event5, :class_addMethod, [:pointer, :pointer, :event5, :string], :bool
  attach_function :add_media, :class_addMethod, [:pointer, :pointer, :media, :string], :bool
  attach_function :add_number0, :class_addMethod, [:pointer, :pointer, :number0, :string], :bool

  # One entry per shape of message: Objective-C has a single "send" function
  # whose arguments depend on the message.
  attach_function :msg, :objc_msgSend, [:pointer, :pointer], :pointer
  attach_function :msg_p, :objc_msgSend, [:pointer, :pointer, :pointer], :pointer
  attach_function :msg_pp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_pppp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_ppp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_ppl_p, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_s, :objc_msgSend, [:pointer, :pointer, :string], :pointer
  attach_function :msg_l, :objc_msgSend, [:pointer, :pointer, :long], :pointer
  attach_function :msg_long, :objc_msgSend, [:pointer, :pointer], :long
  attach_function :msg_pl, :objc_msgSend, [:pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_ppl, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_pplp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long, :pointer], :pointer
  attach_function :msg_plp, :objc_msgSend, [:pointer, :pointer, :pointer, :long, :pointer], :pointer
  attach_function :msg_rect_p, :objc_msgSend, [:pointer, :pointer, :Rect, :pointer], :pointer
  attach_function :msg_d, :objc_msgSend, [:pointer, :pointer, :double], :pointer
  attach_function :msg_ppd, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :double], :pointer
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
$waiting_alert = nil
$download_file = nil
$pull_to_refresh = false
$refreshing = nil
$loading = true      # app.mobile loading:
$spinner = nil
$spinner_plate = nil
$scene_delegate = nil
$past_first = false  # the first page is up, or has failed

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
  $scene_delegate = delegate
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
  if $pull_to_refresh
    control = ObjC.msg(objc_class("UIRefreshControl"), selector("new"))
    ObjC.msg_ppl_p(control, selector("addTarget:action:forControlEvents:"), delegate, selector("refreshPulled:"), 4096) # when its value changes
    ObjC.msg_p(ObjC.msg($webview, selector("scrollView")), selector("setRefreshControl:"), control)
  end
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
    # Until its first page is up the app's own web view is see-through too:
    # an empty web view is a white sheet, which would flash in dark mode.
    ObjC.msg_l($webview, selector("setOpaque:"), 0)
    ObjC.msg_p($webview, selector("setBackgroundColor:"), ObjC.msg(objc_class("UIColor"), selector("clearColor")))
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

  # A page that sets no background of its own expects white behind it.
  ObjC.msg_l($webview, selector("setOpaque:"), 1)
  ObjC.msg_p($webview, selector("setBackgroundColor:"), ObjC.msg(objc_class("UIColor"), selector("whiteColor")))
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

# ── the spinner in the middle of the screen while a page loads ──

# A page begins to load. If it is still loading in 0.3 s, iOS's own spinner
# is shown over it (loading_is_slow); a page that is there at once shows none.
# Not for the first page (the splash has its own progress), and not while
# the page was pulled down to load again (that has its own spinner).
def page_started(delegate, command, webview, navigation)
  return if !$loading || !$past_first || $refreshing != nil || ObjC.msg_long(webview, selector("tag")) == 1

  ObjC.msg_ppp(objc_class("NSObject"), selector("cancelPreviousPerformRequestsWithTarget:selector:object:"), delegate, selector("loadingIsSlow:"), nil)
  ObjC.msg_ppd(delegate, selector("performSelector:withObject:afterDelay:"), selector("loadingIsSlow:"), nil, 0.3)
end

def loading_is_slow(delegate, command, nothing)
  if $spinner == nil
    # A small rounded plate of the system's frosted material, light or dark
    # as the phone is, so that the spinner shows on any page; on it, iOS's
    # large spinner (101), whose colour follows light and dark mode too.
    material = ObjC.msg_l(objc_class("UIBlurEffect"), selector("effectWithStyle:"), 8)
    $spinner_plate = ObjC.msg_p(ObjC.msg(objc_class("UIVisualEffectView"), selector("alloc")), selector("initWithEffect:"), material)
    ObjC.msg_l($spinner_plate, selector("setUserInteractionEnabled:"), 0) # touches go to the page under it
    ObjC.msg_l($spinner_plate, selector("setClipsToBounds:"), 1)
    ObjC.msg_d(ObjC.msg($spinner_plate, selector("layer")), selector("setCornerRadius:"), 16.0)
    ObjC.msg_l($spinner_plate, selector("setTranslatesAutoresizingMaskIntoConstraints:"), 0)
    ObjC.msg_p($root_view, selector("addSubview:"), $spinner_plate)
    pin($spinner_plate, $webview, "centerXAnchor")
    pin($spinner_plate, $webview, "centerYAnchor")
    ObjC.msg_l(ObjC.msg_d(ObjC.msg($spinner_plate, selector("widthAnchor")), selector("constraintEqualToConstant:"), 76.0), selector("setActive:"), 1)
    ObjC.msg_l(ObjC.msg_d(ObjC.msg($spinner_plate, selector("heightAnchor")), selector("constraintEqualToConstant:"), 76.0), selector("setActive:"), 1)
    $spinner = ObjC.msg_l(ObjC.msg(objc_class("UIActivityIndicatorView"), selector("alloc")), selector("initWithActivityIndicatorStyle:"), 101)
    ObjC.msg_l($spinner, selector("setTranslatesAutoresizingMaskIntoConstraints:"), 0)
    ObjC.msg_p(ObjC.msg($spinner_plate, selector("contentView")), selector("addSubview:"), $spinner)
    pin($spinner, $spinner_plate, "centerXAnchor")
    pin($spinner, $spinner_plate, "centerYAnchor")
  end
  ObjC.msg_l($spinner_plate, selector("setHidden:"), 0)
  ObjC.msg($spinner, selector("startAnimating"))
end

# The page is there, or has failed, or was given up: no spinner, shown or still to come.
def loading_over
  return if $scene_delegate == nil

  ObjC.msg_ppp(objc_class("NSObject"), selector("cancelPreviousPerformRequestsWithTarget:selector:object:"), $scene_delegate, selector("loadingIsSlow:"), nil)
  return if $spinner == nil

  ObjC.msg($spinner, selector("stopAnimating"))
  ObjC.msg_l($spinner_plate, selector("setHidden:"), 1)
end

# A page that had begun to show could not be finished.
def page_stopped(delegate, command, webview, navigation, error)
  loading_over if ObjC.msg_long(webview, selector("tag")) != 1
end

def page_finished(delegate, command, webview, navigation)
  # The splash view is told apart by its tag (1); the app's web view has none.
  return if ObjC.msg_long(webview, selector("tag")) == 1

  loading_over
  $past_first = true
  url = ruby_string(ObjC.msg(ObjC.msg(webview, selector("URL")), selector("absoluteString")))
  remove_splash
  if $refreshing != nil
    ObjC.msg($refreshing, selector("endRefreshing"))
    $refreshing = nil
  end
  page_loaded(url)
end

# The web view has worked out the page's background colour: once the app is
# showing, continue it behind the status bar, in place of the splash's.
def page_color_changed(delegate, command, key_path, object, change, context)
  return unless $requested

  ObjC.msg_p($root_view, selector("setBackgroundColor:"), ObjC.msg($webview, selector("underPageBackgroundColor")))
  # The clock and the battery must stay readable on the new colour.
  ObjC.msg($controller, selector("setNeedsStatusBarAppearanceUpdate"))
end

# No network, or the server is away: say so, with a way to try again.
def page_failed(delegate, command, webview, navigation, error)
  if ObjC.msg_long(webview, selector("tag")) != 1
    loading_over
    $past_first = true
  end
  # Not failures: a load that became a download (102), or was given up for another (-999).
  code = ObjC.msg_long(error, selector("code"))
  return if code == 102 || code == -999

  reason = ruby_string(ObjC.msg(error, selector("localizedDescription")))
  note "page failed: #{reason}"
  remove_splash
  Desktop.load_html(unreachable_page(reason))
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
  elsif $waiting_kind == "prompt"
    # What was typed, or nothing (null to the page) when cancelled.
    typed = ObjC.Out_new
    if accepted
      field = ObjC.msg(ObjC.msg($waiting_alert, selector("textFields")), selector("firstObject"))
      ObjC.Out_set_value(typed, ObjC.msg(field, selector("text")))
    end
    answer(reply, "v@?@", typed)
  else
    answer(reply, "v@?", nil)
  end
end

def alert_accepted(block, action) = answer_waiting(true)
def alert_cancelled(block, action) = answer_waiting(false)

def alert_button(alert, title, style, name)
  ObjC.msg_p(alert, selector("addAction:"), ObjC.msg_plp(objc_class("UIAlertAction"), selector("actionWithTitle:style:handler:"), ns_string(title), style, block(name)))
end

def show_alert(message, kind, reply) = show_question(message, kind, reply, nil)

def show_question(message, kind, reply, suggested)
  $waiting_reply = ObjC.msg(reply, selector("copy"))
  $waiting_kind = kind
  $waiting_alert = nil
  return answer_waiting(kind != "prompt") if $auto_answer

  alert = ObjC.msg_ppl(objc_class("UIAlertController"), selector("alertControllerWithTitle:message:preferredStyle:"), ns_string($app_name), message, 1)
  alert_button(alert, "Cancel", 1, "alertCancelled:") if kind != "alert"
  $waiting_alert = alert
  alert_button(alert, "OK", 0, "alertAccepted:")
  if kind == "prompt"
    ObjC.msg_p(alert, selector("addTextFieldWithConfigurationHandler:"), nil)
    field = ObjC.msg(ObjC.msg(alert, selector("textFields")), selector("firstObject"))
    ObjC.msg_p(field, selector("setText:"), suggested) if suggested != nil
  end
  ObjC.msg_plp($controller, selector("presentViewController:animated:completion:"), alert, 1, nil)
end

def page_alert(delegate, command, webview, message, frame, done) = show_alert(message, "alert", done)
def page_confirm(delegate, command, webview, message, frame, done) = show_alert(message, "confirm", done)
def page_prompt(delegate, command, webview, message, suggested, frame, done) = show_question(message, "prompt", done, suggested)

# ── links, downloads, what a page may ask for ──

def web_address?(url)
  url.start_with?("http://") || url.start_with?("https://") || url.start_with?("about:") || url.start_with?("data:") ||
    url.start_with?("blob:") || url.start_with?("file:") || url.start_with?("javascript:")
end

# Answers a web view's question whose answer is a number (a "policy").
def decide(handler, choice)
  number = ObjC.Number_new
  ObjC.Number_set_value(number, choice)
  answer(handler, "v@?q", number)
end

# A link is followed. Web addresses stay in the web view (2: as a download,
# where the link says so); anything else (mailto:, tel:, another app's own
# links) goes to the system.
def link_followed(delegate, command, webview, action, handler)
  address = ObjC.msg(ObjC.msg(action, selector("request")), selector("URL"))
  url = ruby_string(ObjC.msg(address, selector("absoluteString")))
  if web_address?(url) || url.empty?
    decide(handler, ObjC.msg_long(action, selector("shouldPerformDownload")) != 0 ? 2 : 1)
  else
    application = ObjC.msg(objc_class("UIApplication"), selector("sharedApplication"))
    ObjC.msg_ppp(application, selector("openURL:options:completionHandler:"), address, ObjC.msg(objc_class("NSDictionary"), selector("dictionary")), nil)
    decide(handler, 0)
  end
end

# An answer has arrived: a page to show (1), or a download (2): something
# the web view cannot show, or that the server marked as a file to keep
# ("Content-Disposition: attachment").
def answer_arrived(delegate, command, webview, response, handler)
  answer = ObjC.msg(response, selector("response"))
  kept = false
  if ruby_string(ObjC.msg(ObjC.msg(answer, selector("URL")), selector("absoluteString"))).start_with?("http")
    kept = ruby_string(ObjC.msg_p(answer, selector("valueForHTTPHeaderField:"), ns_string("Content-Disposition"))).downcase.start_with?("attachment")
  end
  decide(handler, kept || ObjC.msg_long(response, selector("canShowMIMEType")) == 0 ? 2 : 1)
end

def download_began(delegate, command, webview, source, download)
  loading_over
  ObjC.msg_p(download, selector("setDelegate:"), delegate)
end

# Where the file goes: the app's temporary folder, under its own name.
def download_named(delegate, command, download, response, name, handler)
  folder = ObjC.msg(ObjC.msg(objc_class("NSFileManager"), selector("defaultManager")), selector("temporaryDirectory"))
  $download_file = ObjC.msg(ObjC.msg_p(folder, selector("URLByAppendingPathComponent:"), name), selector("retain"))
  ObjC.msg_pp(ObjC.msg(objc_class("NSFileManager"), selector("defaultManager")), selector("removeItemAtURL:error:"), $download_file, nil)
  place = ObjC.Out_new
  ObjC.Out_set_value(place, $download_file)
  answer(handler, "v@?@", place)
end

# The file is here: iOS's own sheet offers to save it to Files, share it or open it.
def download_finished(delegate, command, download)
  return if $download_file == nil

  items = ObjC.msg_p(objc_class("NSArray"), selector("arrayWithObject:"), $download_file)
  sheet = ObjC.msg_pp(ObjC.msg(objc_class("UIActivityViewController"), selector("alloc")), selector("initWithActivityItems:applicationActivities:"), items, nil)
  # On an iPad the sheet is a bubble and must be told what it points at.
  bubble = ObjC.msg(sheet, selector("popoverPresentationController"))
  ObjC.msg_p(bubble, selector("setSourceView:"), $root_view) if bubble != nil
  ObjC.msg_plp($controller, selector("presentViewController:animated:completion:"), sheet, 1, nil)
  ObjC.msg($download_file, selector("release"))
  $download_file = nil
end

# The page asks for the camera or microphone. iOS itself asks the user
# (with the reason from app.permissions); the app's own pages are not made
# to ask a second time (1 = grant), other pages are refused (2).
def media_asked(delegate, command, webview, origin, frame, kind, handler)
  host = ruby_string(ObjC.msg(origin, selector("host")))
  own = ruby_string(ObjC.msg(ObjC.msg_p(objc_class("NSURL"), selector("URLWithString:"), ns_string($app_url)), selector("host")))
  decide(handler, host == own ? 1 : 2)
end

# iOS has stopped the web view's own process (it does, to free memory, while
# the app is in the background): the page is gone, so it is loaded again.
def web_view_stopped(delegate, command, webview)
  loading_over
  ObjC.msg(webview, selector("reload"))
end

# Pulled down from the top of the page (app.mobile pull_to_refresh: true): load it again.
# (The spinner is put away when the page has finished: see page_finished.)
def refresh_pulled(delegate, command, control)
  $refreshing = control
  ObjC.msg($webview, selector("reload"))
end

# 0 = chosen by iOS from light or dark mode, 1 = light text, 3 = dark text.
# Left to werb, the text is chosen to be readable on the colour behind it.
def status_bar_style(controller, command)
  return 1 if $status_bar == "light"
  return 3 if $status_bar == "dark"
  return 0 if $root_view == nil

  red, green, blue, alpha = ObjC.Rect_new, ObjC.Rect_new, ObjC.Rect_new, ObjC.Rect_new
  ObjC.msg_pppp(ObjC.msg($root_view, selector("backgroundColor")), selector("getRed:green:blue:alpha:"), red, green, blue, alpha)
  ObjC.Rect_get_x(red) * 299 + ObjC.Rect_get_x(green) * 587 + ObjC.Rect_get_x(blue) * 114 < 500 ? 1 : 3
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
    ObjC.add_event2(scene_class, selector("webView:didStartProvisionalNavigation:"), method(:page_started), "v@:@@")
    ObjC.add_event1(scene_class, selector("loadingIsSlow:"), method(:loading_is_slow), "v@:@")
    ObjC.add_event3(scene_class, selector("webView:didFailNavigation:withError:"), method(:page_stopped), "v@:@@@")
    ObjC.add_event2(scene_class, selector("webView:didFinishNavigation:"), method(:page_finished), "v@:@@")
    ObjC.add_event3(scene_class, selector("webView:didFailProvisionalNavigation:withError:"), method(:page_failed), "v@:@@@")
    ObjC.add_object4(scene_class, selector("webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"), method(:page_wants_window), "@@:@@@@")
    ObjC.add_event4(scene_class, selector("webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_alert), "v@:@@@@?")
    ObjC.add_event4(scene_class, selector("webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_confirm), "v@:@@@@?")
    ObjC.add_event5(scene_class, selector("webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:"), method(:page_prompt), "v@:@@@@@?")
    ObjC.add_event3(scene_class, selector("webView:decidePolicyForNavigationAction:decisionHandler:"), method(:link_followed), "v@:@@@?")
    ObjC.add_event3(scene_class, selector("webView:decidePolicyForNavigationResponse:decisionHandler:"), method(:answer_arrived), "v@:@@@?")
    ObjC.add_event3(scene_class, selector("webView:navigationAction:didBecomeDownload:"), method(:download_began), "v@:@@@")
    ObjC.add_event3(scene_class, selector("webView:navigationResponse:didBecomeDownload:"), method(:download_began), "v@:@@@")
    ObjC.add_event4(scene_class, selector("download:decideDestinationUsingResponse:suggestedFilename:completionHandler:"), method(:download_named), "v@:@@@@?")
    ObjC.add_event1(scene_class, selector("downloadDidFinish:"), method(:download_finished), "v@:@")
    ObjC.add_media(scene_class, selector("webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:"), method(:media_asked), "v@:@@@q@?")
    ObjC.add_event1(scene_class, selector("webViewWebContentProcessDidTerminate:"), method(:web_view_stopped), "v@:@")
    ObjC.add_event1(scene_class, selector("refreshPulled:"), method(:refresh_pulled), "v@:@")
    conforms(scene_class, "WKDownloadDelegate")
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

  # app.mobile pull_to_refresh: true
  def self.pull_to_refresh(wanted)
    $pull_to_refresh = wanted
  end

  # app.mobile loading: false
  def self.loading(wanted)
    $loading = wanted
  end

  # Hands the program to iOS, which runs it until the app is closed.
  def self.run
    ObjC.UIApplicationMain(0, nil, nil, ns_string("RubyAppDelegate"))
  end
end
