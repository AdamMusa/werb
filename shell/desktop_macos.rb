# The macOS side of the shell, in Ruby: a window holding the system web view
# (WKWebView). There is no C here. Ruby talks to macOS through the Objective-C
# runtime, which Spinel's interop can call directly.
#
# The rest of the shell uses only the methods of `Desktop` at the bottom
# (desktop_core.rb lists them); desktop_linux.rb defines the same ones.

module ObjC
  extend FFI::Library
  ffi_lib "objc"
  ffi_cflags "-framework Cocoa -framework WebKit -Wl,-dead_strip"

  ffi_struct :Rect, [[:x, :double], [:y, :double], [:w, :double], [:h, :double]]
  ffi_struct :Size, [[:width, :double], [:height, :double]]
  ffi_struct :Point, [[:x, :double], [:y, :double]]
  ffi_struct :Flag, [[:value, :int8]]

  ffi_func :objc_getClass, [:str], :ptr
  ffi_func :sel_registerName, [:str], :ptr
  ffi_func :objc_allocateClassPair, [:ptr, :str, :size_t], :ptr
  ffi_func :objc_registerClassPair, [:ptr], :void

  # Ruby methods that macOS calls back: (receiver, selector, arguments...).
  ffi_callback :event1, [:ptr, :ptr, :ptr], :void
  ffi_callback :event2, [:ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :event4, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :question1, [:ptr, :ptr, :ptr], :bool
  ffi_callback :answer4, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr], :ptr
  attach_function :add_event1, :class_addMethod, [:pointer, :pointer, :event1, :string], :bool
  attach_function :add_event2, :class_addMethod, [:pointer, :pointer, :event2, :string], :bool
  attach_function :add_event4, :class_addMethod, [:pointer, :pointer, :event4, :string], :bool
  attach_function :add_question1, :class_addMethod, [:pointer, :pointer, :question1, :string], :bool
  attach_function :add_answer4, :class_addMethod, [:pointer, :pointer, :answer4, :string], :bool

  # One entry per shape of message: Objective-C has a single "send" function
  # whose arguments depend on the message.
  attach_function :msg, :objc_msgSend, [:pointer, :pointer], :pointer
  attach_function :msg_p, :objc_msgSend, [:pointer, :pointer, :pointer], :pointer
  attach_function :msg_pp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_ppp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :pointer], :pointer
  attach_function :msg_s, :objc_msgSend, [:pointer, :pointer, :string], :pointer
  attach_function :msg_l, :objc_msgSend, [:pointer, :pointer, :long], :pointer
  attach_function :msg_pl, :objc_msgSend, [:pointer, :pointer, :pointer, :long], :pointer
  attach_function :msg_pplp, :objc_msgSend, [:pointer, :pointer, :pointer, :pointer, :long, :pointer], :pointer
  attach_function :msg_long, :objc_msgSend, [:pointer, :pointer], :long
  attach_function :msg_window, :objc_msgSend, [:pointer, :pointer, :Rect, :long, :long, :bool], :pointer
  attach_function :msg_size, :objc_msgSend, [:pointer, :pointer, :Size], :void
  attach_function :msg_rect_p, :objc_msgSend, [:pointer, :pointer, :Rect, :pointer], :pointer
  attach_function :msg_point, :objc_msgSend, [:pointer, :pointer, :Point], :Point
  attach_function :msg_timer, :objc_msgSend, [:pointer, :pointer, :double, :pointer, :pointer, :pointer, :bool], :pointer
end

# The same "send", for the one message whose answer is text (UTF8String).
module ObjCText
  ffi_func :objc_msgSend, [:ptr, :ptr], :str
end

# The few system calls the shell needs that Ruby's own library would make large.
module LibC
  ffi_struct :Address, [[:length, :uint8], [:family, :uint8], [:port, :uint16], [:host, :uint32], [:zero, :long]]
  ffi_struct :Size, [[:value, :uint32]]
  ffi_callback :on_signal, [:int], :void
  ffi_func :signal, [:int, :on_signal], :ptr
  ffi_func :socket, [:int, :int, :int], :int
  ffi_func :connect, [:int, :ptr, :uint32], :int
  ffi_func :bind, [:int, :ptr, :uint32], :int
  ffi_func :getsockname, [:int, :ptr, :ptr], :int
  ffi_func :close, [:int], :int
  ffi_func :kill, [:int, :int], :int
  ffi_func :waitpid, [:int, :ptr, :int], :int
  ffi_func :_exit, [:int], :void
end

def objc_class(name) = ObjC.objc_getClass(name)
def selector(name) = ObjC.sel_registerName(name)
def ns_string(text) = ObjC.msg_s(objc_class("NSString"), selector("stringWithUTF8String:"), text)
def ruby_string(ns_string) = ns_string == nil ? "" : (ObjCText.objc_msgSend(ns_string, selector("UTF8String")) || "")
def swap16(n) = ((n & 0xff) << 8) | ((n >> 8) & 0xff)

def loopback(port)
  address = LibC.Address_new
  LibC.Address_set_length(address, 16)
  LibC.Address_set_family(address, 2)
  LibC.Address_set_port(address, swap16(port))
  LibC.Address_set_host(address, 0x0100007f) # 127.0.0.1
  address
end

# ── events from macOS ──

def page_finished(shell, command, webview, navigation)
  page_loaded(ruby_string(ObjC.msg(ObjC.msg(webview, selector("URL")), selector("absoluteString"))))
end

# Each web view titles the window that holds it.
def title_changed(shell, command, key_path, object, change, context)
  window = ObjC.msg(object, selector("window"))
  return if window == nil

  title = ruby_string(ObjC.msg(object, selector("title")))
  ObjC.msg_p(window, selector("setTitle:"), ns_string(title.empty? ? $app_name : title))
end

def make_window(frame)
  # 15 = titled, closable, miniaturisable, resizable; 2 = buffered.
  window = ObjC.msg_window(ObjC.msg(objc_class("NSWindow"), selector("alloc")), selector("initWithContentRect:styleMask:backing:defer:"), frame, 15, 2, false)
  ObjC.msg_p(window, selector("setTitle:"), ns_string($app_name))
  ObjC.msg_l(window, selector("setReleasedWhenClosed:"), 0)
  ObjC.msg_size(window, selector("setContentMinSize:"), $minimum_size) if $minimum_size != nil
  window
end

def make_webview(frame, configuration)
  webview = ObjC.msg_rect_p(ObjC.msg(objc_class("WKWebView"), selector("alloc")), selector("initWithFrame:configuration:"), frame, configuration)
  ObjC.msg_p(webview, selector("setNavigationDelegate:"), $shell)
  ObjC.msg_p(webview, selector("setUIDelegate:"), $shell)
  ObjC.msg_pplp(webview, selector("addObserver:forKeyPath:options:context:"), $shell, ns_string("title"), 0, nil)
  webview
end

# target=_blank links and window.open(): a second window, just below and right
# of the one that asked. WebKit hands over the configuration (that keeps
# window.opener working) and loads the page into the web view returned.
def page_opens_window(shell, command, webview, configuration, action, features)
  window = make_window($frame)
  popup = make_webview($frame, configuration)
  ObjC.msg_p(window, selector("setContentView:"), popup)
  ObjC.msg_p(window, selector("setDelegate:"), shell)
  opener = ObjC.msg(webview, selector("window"))
  if opener == nil
    ObjC.msg(window, selector("center"))
  else
    corner = ObjC.msg_point(opener, selector("cascadeTopLeftFromPoint:"), ObjC.Point_new)
    ObjC.msg_point(window, selector("cascadeTopLeftFromPoint:"), corner)
  end
  ObjC.msg_p(window, selector("makeKeyAndOrderFront:"), nil)
  popup
end

# window.close() from the page.
def page_closed(shell, command, webview)
  window = ObjC.msg(webview, selector("window"))
  ObjC.msg(window, selector("close")) if window != nil
end

# Gives back a second window and its web view once it is closed. The release
# is deferred to the end of the event so nothing still using them is freed.
def window_closing(shell, command, notification)
  window = ObjC.msg(notification, selector("object"))
  # Closing the first window quits, as it always has; the others close one by one.
  return ObjC.msg_p($app, selector("terminate:"), nil) if ObjC.msg_long(window, selector("windowNumber")) == $window_number

  webview = ObjC.msg(window, selector("contentView"))
  ObjC.msg_pp(webview, selector("removeObserver:forKeyPath:"), shell, ns_string("title"))
  ObjC.msg_p(webview, selector("setNavigationDelegate:"), nil)
  ObjC.msg_p(webview, selector("setUIDelegate:"), nil)
  ObjC.msg_p(window, selector("setDelegate:"), nil)
  ObjC.msg(webview, selector("autorelease"))
  ObjC.msg(window, selector("autorelease"))
end

def quit_when_window_closes(shell, command, application) = true

def application_will_terminate(shell, command, notification)
  stop_server
end

# Ctrl-C or `kill`: leave at once, and do not leave the Rails server behind.
def stop_signal(number)
  stop_server
  LibC._exit(130)
end

def poll_server(shell, command, timer)
  ObjC.msg(timer, selector("invalidate")) if check_server
end

# Answers the page's alert()/confirm(): `block` is the reply the web view waits for.
def reply(block, types, flag)
  signature = ObjC.msg_s(objc_class("NSMethodSignature"), selector("signatureWithObjCTypes:"), types)
  invocation = ObjC.msg_p(objc_class("NSInvocation"), selector("invocationWithMethodSignature:"), signature)
  ObjC.msg_pl(invocation, selector("setArgument:atIndex:"), flag, 1) if flag != nil
  ObjC.msg_p(invocation, selector("invokeWithTarget:"), block)
end

def page_alert(shell, command, webview, message, frame, done)
  alert = ObjC.msg(objc_class("NSAlert"), selector("new"))
  ObjC.msg_p(alert, selector("setMessageText:"), message)
  ObjC.msg(alert, selector("runModal")) unless $auto_answer
  reply(done, "v@?", nil)
end

def page_confirm(shell, command, webview, message, frame, done)
  alert = ObjC.msg(objc_class("NSAlert"), selector("new"))
  ObjC.msg_p(alert, selector("setMessageText:"), message)
  ObjC.msg_p(alert, selector("addButtonWithTitle:"), ns_string("OK"))
  ObjC.msg_p(alert, selector("addButtonWithTitle:"), ns_string("Cancel"))
  answer = ObjC.Flag_new
  accepted = $auto_answer || ObjC.msg_long(alert, selector("runModal")) == 1000
  ObjC.Flag_set_value(answer, accepted ? 1 : 0)
  reply(done, "v@?B", answer)
end

def menu_item(menu, title, action, key)
  ObjC.msg_ppp(menu, selector("addItemWithTitle:action:keyEquivalent:"), ns_string(title), selector(action), ns_string(key))
end

# Quit, plus the Edit menu: without it Cmd+C, Cmd+V and Cmd+A do nothing in a web view.
def build_menu(app)
  bar = ObjC.msg(objc_class("NSMenu"), selector("new"))
  app_item = ObjC.msg_ppp(bar, selector("addItemWithTitle:action:keyEquivalent:"), ns_string(""), nil, ns_string(""))
  app_menu = ObjC.msg(objc_class("NSMenu"), selector("new"))
  menu_item(app_menu, "Hide #{$app_name}", "hide:", "h")
  menu_item(app_menu, "Quit #{$app_name}", "terminate:", "q")
  ObjC.msg_p(app_item, selector("setSubmenu:"), app_menu)
  edit_item = ObjC.msg_ppp(bar, selector("addItemWithTitle:action:keyEquivalent:"), ns_string("Edit"), nil, ns_string(""))
  edit = ObjC.msg_p(ObjC.msg(objc_class("NSMenu"), selector("alloc")), selector("initWithTitle:"), ns_string("Edit"))
  menu_item(edit, "Undo", "undo:", "z")
  menu_item(edit, "Redo", "redo:", "Z")
  menu_item(edit, "Cut", "cut:", "x")
  menu_item(edit, "Copy", "copy:", "c")
  menu_item(edit, "Paste", "paste:", "v")
  menu_item(edit, "Select All", "selectAll:", "a")
  ObjC.msg_p(edit_item, selector("setSubmenu:"), edit)
  ObjC.msg_p(app, selector("setMainMenu:"), bar)
end

module Desktop
  # Opens the window and shows the splash page. icon_path may be empty.
  def self.open(title, width, height, min_width, min_height, maximized, icon_path, splash_html, autoplay)
    $app_name = title
    $app = ObjC.msg(objc_class("NSApplication"), selector("sharedApplication"))
    ObjC.msg_l($app, selector("setActivationPolicy:"), 0)

    shell_class = ObjC.objc_allocateClassPair(objc_class("NSObject"), "RubyShell", 0)
    ObjC.add_event2(shell_class, selector("webView:didFinishNavigation:"), method(:page_finished), "v@:@@")
    ObjC.add_event4(shell_class, selector("observeValueForKeyPath:ofObject:change:context:"), method(:title_changed), "v@:@@@^v")
    ObjC.add_question1(shell_class, selector("applicationShouldTerminateAfterLastWindowClosed:"), method(:quit_when_window_closes), "B@:@")
    ObjC.add_event1(shell_class, selector("applicationWillTerminate:"), method(:application_will_terminate), "v@:@")
    ObjC.add_event1(shell_class, selector("pollServer:"), method(:poll_server), "v@:@")
    ObjC.add_event4(shell_class, selector("webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_alert), "v@:@@@@?")
    ObjC.add_event4(shell_class, selector("webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:"), method(:page_confirm), "v@:@@@@?")
    ObjC.add_answer4(shell_class, selector("webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"), method(:page_opens_window), "@@:@@@@")
    ObjC.add_event1(shell_class, selector("webViewDidClose:"), method(:page_closed), "v@:@")
    ObjC.add_event1(shell_class, selector("windowWillClose:"), method(:window_closing), "v@:@")
    ObjC.objc_registerClassPair(shell_class)
    $shell = ObjC.msg(shell_class, selector("new"))
    ObjC.msg_p($app, selector("setDelegate:"), $shell)
    build_menu($app)

    # A packaged app already gets its Dock icon from the bundle; decoding the
    # image again here would only cost memory.
    bundle_icon = ObjC.msg_p(ObjC.msg(objc_class("NSBundle"), selector("mainBundle")), selector("objectForInfoDictionaryKey:"), ns_string("CFBundleIconFile"))
    if !icon_path.empty? && bundle_icon == nil
      image = ObjC.msg_p(ObjC.msg(objc_class("NSImage"), selector("alloc")), selector("initWithContentsOfFile:"), ns_string(icon_path))
      ObjC.msg_p($app, selector("setApplicationIconImage:"), image) if image != nil
    end

    frame = ObjC.Rect_new
    ObjC.Rect_set_w(frame, width.to_f)
    ObjC.Rect_set_h(frame, height.to_f)
    $frame = frame
    $minimum_size = nil
    if min_width > 0 || min_height > 0
      $minimum_size = ObjC.Size_new
      ObjC.Size_set_width($minimum_size, min_width.to_f)
      ObjC.Size_set_height($minimum_size, min_height.to_f)
    end
    $window = make_window(frame)
    ObjC.msg_p($window, selector("setDelegate:"), $shell)
    ObjC.msg($window, selector("center"))
    configuration = ObjC.msg(objc_class("WKWebViewConfiguration"), selector("new"))
    # 0 = WKAudiovisualMediaTypeNone
    ObjC.msg_l(configuration, selector("setMediaTypesRequiringUserActionForPlayback:"), 0) if autoplay
    $webview = make_webview(frame, configuration)
    ObjC.msg_p($window, selector("setContentView:"), $webview)
    load_html(splash_html)
    ObjC.msg_p($window, selector("zoom:"), nil) if maximized
    ObjC.msg_p($window, selector("makeKeyAndOrderFront:"), nil)
    $window_number = ObjC.msg_long($window, selector("windowNumber"))
    ObjC.msg_l($app, selector("activateIgnoringOtherApps:"), 1)
    note "window created"
  end

  def self.load_url(url)
    address = ObjC.msg_p(objc_class("NSURL"), selector("URLWithString:"), ns_string(url))
    ObjC.msg_p($webview, selector("loadRequest:"), ObjC.msg_p(objc_class("NSURLRequest"), selector("requestWithURL:"), address))
  end

  def self.load_html(html)
    ObjC.msg_pp($webview, selector("loadHTMLString:baseURL:"), ns_string(html), nil)
  end

  # Calls `check_server` (desktop_core.rb) every 20 ms until it answers true.
  def self.start_polling
    ObjC.msg_timer(objc_class("NSTimer"), selector("scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:"), 0.02, $shell, selector("pollServer:"), nil, true)
  end

  def self.port_open?(port)
    socket = LibC.socket(2, 1, 0)
    open = LibC.connect(socket, loopback(port), 16) == 0
    LibC.close(socket)
    open
  end

  # A local port nothing is listening on, for the Rails server.
  def self.free_port
    socket = LibC.socket(2, 1, 0)
    address = loopback(0)
    LibC.bind(socket, address, 16)
    size = LibC.Size_new
    LibC.Size_set_value(size, 16)
    LibC.getsockname(socket, address, size)
    LibC.close(socket)
    swap16(LibC.Address_get_port(address))
  end

  # A file's contents as base64 (for placing the icon inside the splash page).
  def self.file_base64(path)
    data = ObjC.msg_p(objc_class("NSData"), selector("dataWithContentsOfFile:"), ns_string(path))
    data == nil ? "" : ruby_string(ObjC.msg_l(data, selector("base64EncodedStringWithOptions:"), 0))
  end

  # Runs until the window is closed or the app is quit.
  def self.run
    LibC.signal(15, method(:stop_signal))
    LibC.signal(2, method(:stop_signal))
    # Test hook: quit by itself after this many seconds, the way the Quit menu item does.
    quit_after = ENV["WERB_QUIT_AFTER"]
    if quit_after
      ObjC.msg_timer(objc_class("NSTimer"), selector("scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:"), quit_after.to_f, $app, selector("terminate:"), nil, false)
    end
    ObjC.msg($app, selector("run"))
  end
end
