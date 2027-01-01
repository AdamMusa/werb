# The Windows side of the shell, in Ruby: a window holding the system web view
# (WebView2, the Edge engine that ships with Windows 10 and 11). There is no C
# here; Ruby calls Windows directly through Spinel's interop.
#
# WebView2 is a COM library: its objects are tables of functions, and it
# reports events by calling tables of functions that we hand it. Both are
# built here from Ruby (see `com_call` and `com_object`).
#
# It defines the same `Desktop` methods as desktop_macos.rb (desktop_core.rb
# lists them).

module Win
  extend FFI::Library
  ffi_lib "user32"
  ffi_lib "kernel32"
  ffi_lib "ole32"
  ffi_lib "oleaut32"
  ffi_lib "crypt32"
  ffi_cflags "-mwindows" # a window program: no console appears beside it

  ffi_struct :WindowClass, [
    [:size, :uint32], [:style, :uint32], [:procedure, :ptr], [:class_extra, :int32], [:window_extra, :int32],
    [:instance, :ptr], [:icon, :ptr], [:cursor, :ptr], [:background, :size_t], [:menu, :ptr], [:name, :ptr], [:small_icon, :ptr]
  ]
  ffi_struct :Rect, [[:left, :int32], [:top, :int32], [:right, :int32], [:bottom, :int32]]
  ffi_struct :Out, [[:value, :ptr]]
  ffi_struct :Count, [[:value, :uint32]]

  # MINMAXINFO.ptMinTrackSize follows three POINTs, each two 32-bit coordinates.
  ffi_read_i32 :min_track_width, 24
  ffi_read_i32 :min_track_height, 28
  ffi_write_i32 :set_min_track_width, 24
  ffi_write_i32 :set_min_track_height, 28
  ffi_const :WINDOW_STYLE, 0x00cf_0000 # ordinary resizable window

  # Ruby methods that Windows calls back.
  ffi_callback :window_event, [:ptr, :uint32, :size_t, :ptr], :size_t
  ffi_callback :com_query, [:ptr, :ptr, :ptr], :int
  ffi_callback :com_count, [:ptr], :int
  ffi_callback :com_result, [:ptr, :int, :ptr], :int
  ffi_callback :com_event, [:ptr, :ptr, :ptr], :int

  # The address of a Ruby callback, as a plain pointer that can be stored in
  # memory. EncodePointer followed by DecodePointer gives back what it was given.
  attach_function :encode_window_event, :EncodePointer, [:window_event], :pointer
  attach_function :encode_query, :EncodePointer, [:com_query], :pointer
  attach_function :encode_count, :EncodePointer, [:com_count], :pointer
  attach_function :encode_result, :EncodePointer, [:com_result], :pointer
  attach_function :encode_event, :EncodePointer, [:com_event], :pointer
  ffi_func :DecodePointer, [:ptr], :ptr

  # Windows' own way to call a COM method by its position in the object's
  # table, or (with no object) the function at an address. The arguments are
  # handed over as a list of tagged values.
  attach_function :call_method, :DispCallFunc, [:pointer, :size_t, :int, :uint16, :uint32, :pointer, :pointer, :pointer], :int
  attach_function :call_function, :DispCallFunc, [:pointer, :pointer, :int, :uint16, :uint32, :pointer, :pointer, :pointer], :int
  ffi_write_u64 :set_kinds, 0   # the tags of four arguments
  ffi_write_ptr :set_value, 8   # a tagged value's value
  ffi_read_i32 :answer_value, 8
  ffi_write_ptr :set_first, 0
  ffi_write_ptr :set_second, 8
  ffi_write_ptr :set_third, 16
  ffi_write_ptr :set_fourth, 24

  # Positions of the WebView2 methods we call, in their objects' tables.
  ffi_const :KEEP, 1                     # any object (AddRef)
  ffi_const :CREATE_VIEW, 3              # environment
  ffi_const :SET_BOUNDS, 6               # controller
  ffi_const :MOVE_FOCUS, 12              # controller
  ffi_const :GET_WEBVIEW, 25             # controller
  ffi_const :GET_ADDRESS, 4              # web view
  ffi_const :NAVIGATE, 5                 # web view
  ffi_const :NAVIGATE_TO_TEXT, 6         # web view
  ffi_const :ON_NAVIGATION_COMPLETED, 15 # web view
  ffi_const :ON_TITLE_CHANGED, 46        # web view
  ffi_const :GET_TITLE, 48               # web view

  ffi_read_ptr :pointer_at, 0
  ffi_write_ptr :set_pointer, 0
  ffi_read_u16 :character_at, 0

  # The layout of the COM objects we build: a table of four methods, and an
  # object that points at its table and carries its interface's id.
  ffi_write_ptr :set_query, 0
  ffi_write_ptr :set_keep, 8
  ffi_write_ptr :set_release, 16
  ffi_write_ptr :set_invoke, 24
  ffi_write_u32 :set_id_a, 8
  ffi_write_u32 :set_id_b, 12
  ffi_write_u32 :set_id_c, 16
  ffi_write_u32 :set_id_d, 20
  ffi_read_u32 :id_a, 8
  ffi_read_u32 :id_b, 12
  ffi_read_u32 :id_c, 16
  ffi_read_u32 :id_d, 20
  ffi_read_u32 :asked_a, 0
  ffi_read_u32 :asked_b, 4
  ffi_read_u32 :asked_c, 8
  ffi_read_u32 :asked_d, 12
  ffi_func :malloc, [:size_t], :ptr
  ffi_func :free, [:ptr], :void
  ffi_func :memset, [:ptr, :int, :size_t], :ptr

  ffi_func :GetModuleHandleW, [:ptr], :ptr
  ffi_func :GetEnvironmentVariableW, [:ptr, :ptr, :uint32], :uint32
  ffi_func :SetEnvironmentVariableW, [:ptr, :ptr], :bool
  ffi_func :LoadLibraryW, [:ptr], :ptr
  ffi_func :GetProcAddress, [:ptr, :str], :ptr
  ffi_func :MultiByteToWideChar, [:uint32, :uint32, :str, :int, :ptr, :int], :int
  ffi_func :WideCharToMultiByte, [:uint32, :uint32, :ptr, :int, :ptr, :int, :ptr, :ptr], :int

  ffi_func :SetProcessDpiAwarenessContext, [:size_t], :bool
  ffi_func :GetDpiForSystem, [], :uint32
  ffi_func :GetDpiForWindow, [:ptr], :uint32
  ffi_func :AdjustWindowRectExForDpi, [:ptr, :uint32, :bool, :uint32, :uint32], :bool
  ffi_func :RegisterClassExW, [:ptr], :uint16
  ffi_func :CreateWindowExW, [:uint32, :ptr, :ptr, :uint32, :int, :int, :int, :int, :ptr, :ptr, :ptr, :ptr], :ptr
  ffi_func :DefWindowProcW, [:ptr, :uint32, :size_t, :ptr], :size_t
  ffi_func :ShowWindow, [:ptr, :int], :bool
  ffi_func :GetClientRect, [:ptr, :ptr], :bool
  ffi_func :SetWindowTextW, [:ptr, :ptr], :bool
  ffi_func :LoadCursorW, [:ptr, :size_t], :ptr
  ffi_func :LoadImageW, [:ptr, :ptr, :uint32, :int, :int, :uint32], :ptr
  ffi_func :SendMessageW, [:ptr, :uint32, :size_t, :ptr], :size_t
  ffi_func :GetMessageW, [:ptr, :ptr, :uint32, :uint32], :int
  ffi_func :TranslateMessage, [:ptr], :bool
  ffi_func :DispatchMessageW, [:ptr], :size_t
  ffi_func :PostQuitMessage, [:int], :void
  ffi_func :DestroyWindow, [:ptr], :bool
  ffi_func :SetTimer, [:ptr, :size_t, :uint32, :ptr], :size_t
  ffi_func :KillTimer, [:ptr, :size_t], :bool
  ffi_func :MessageBoxW, [:ptr, :ptr, :ptr, :uint32], :int

  ffi_func :CoInitializeEx, [:ptr, :uint32], :int
  ffi_func :CoTaskMemFree, [:ptr], :void
  ffi_func :CryptBinaryToStringA, [:ptr, :uint32, :uint32, :ptr, :ptr], :bool

  ffi_func :_wfopen, [:ptr, :ptr], :ptr
  ffi_func :fseek, [:ptr, :int32, :int], :int
  ffi_func :ftell, [:ptr], :int32
  ffi_func :fread, [:ptr, :size_t, :size_t, :ptr], :size_t
  ffi_func :fclose, [:ptr], :int
end

# Reads the text at an address (strcat answers its first argument).
module WinText
  ffi_func :strcat, [:ptr, :str], :str
end

# The few system calls the shell needs that Ruby's own library would make
# large: Windows' sockets, and the Unix-style process calls that Spinel's
# Windows runtime provides.
module LibC
  ffi_lib "ws2_32"
  ffi_struct :Address, [[:family, :uint16], [:port, :uint16], [:host, :uint32], [:zero, :size_t]]
  ffi_struct :Size, [[:value, :uint32]]
  ffi_func :WSAStartup, [:uint16, :ptr], :int
  ffi_func :socket, [:int, :int, :int], :size_t
  ffi_func :connect, [:size_t, :ptr, :int], :int
  ffi_func :bind, [:size_t, :ptr, :int], :int
  ffi_func :getsockname, [:size_t, :ptr, :ptr], :int
  ffi_func :closesocket, [:size_t], :int
  ffi_func :kill, [:size_t, :int], :int
  ffi_func :waitpid, [:size_t, :ptr, :int], :size_t
end

def swap16(n) = ((n & 0xff) << 8) | ((n >> 8) & 0xff)

# Windows wants its sockets switched on before the first use.
$sockets_started = false
def new_socket
  LibC.WSAStartup(0x202, Win.malloc(512)) unless $sockets_started
  $sockets_started = true
  LibC.socket(2, 1, 0)
end

def loopback(port)
  address = LibC.Address_new
  LibC.Address_set_family(address, 2)
  LibC.Address_set_port(address, swap16(port))
  LibC.Address_set_host(address, 0x0100007f) # 127.0.0.1
  LibC.Address_set_zero(address, 0)
  address
end

# ── text: Ruby strings are UTF-8, Windows wants UTF-16 ──

def wide(text)
  buffer = Win.malloc(text.bytesize * 2 + 2)
  Win.MultiByteToWideChar(65_001, 0, text, -1, buffer, text.bytesize + 1)
  buffer
end

def ruby_string(wide_text)
  return "" if wide_text == nil

  size = Win.WideCharToMultiByte(65_001, 0, wide_text, -1, nil, 0, nil, nil)
  buffer = Win.malloc(size + 1)
  Win.WideCharToMultiByte(65_001, 0, wide_text, -1, buffer, size, nil, nil)
  text = WinText.strcat(buffer, "") || ""
  Win.free(buffer)
  text
end

# ── COM ──

# One tagged value: 21 means "a 64-bit number", which is also how a pointer travels.
def com_value
  value = Win.malloc(24)
  Win.memset(value, 0, 24)
  value
end

# The argument list is built once and refilled for every call.
def prepare_arguments
  $argument_a = com_value
  $argument_b = com_value
  $argument_c = com_value
  $argument_d = com_value
  $arguments = Win.malloc(32)
  Win.set_first($arguments, $argument_a)
  Win.set_second($arguments, $argument_b)
  Win.set_third($arguments, $argument_c)
  Win.set_fourth($arguments, $argument_d)
  $kinds = Win.malloc(8)
  Win.set_kinds($kinds, 0x0015_0015_0015_0015)
  $answer = com_value
end

def fill_arguments(a, b, c, d)
  prepare_arguments if $arguments == nil
  Win.set_value($argument_a, a)
  Win.set_value($argument_b, b)
  Win.set_value($argument_c, c)
  Win.set_value($argument_d, d)
end

# Calls the method at `position` in a COM object's table with up to three
# arguments, and answers its result code (0 = success).
def com_call(object, position, a, b, c)
  fill_arguments(a, b, c, nil)
  # 4 = the standard calling convention, 3 = the answer is a 32-bit number
  failed = Win.call_method(object, position * 8, 4, 3, 3, $kinds, $arguments, $answer)
  failed != 0 ? failed : Win.answer_value($answer)
end

# Calls the plain function at an address with four arguments.
def call_function(address, a, b, c, d)
  fill_arguments(a, b, c, d)
  failed = Win.call_function(nil, address, 4, 3, 4, $kinds, $arguments, $answer)
  failed != 0 ? failed : Win.answer_value($answer)
end

# Every COM object answers "do you support this interface?". Ours support
# exactly two: the basic one (IUnknown) and the one stored beside the table.
def com_query(object, interface, out)
  a = Win.asked_a(interface)
  b = Win.asked_b(interface)
  c = Win.asked_c(interface)
  d = Win.asked_d(interface)
  basic = a == 0 && b == 0 && c == 0xc0 && d == 0x4600_0000
  mine = a == Win.id_a(object) && b == Win.id_b(object) && c == Win.id_c(object) && d == Win.id_d(object)
  if basic || mine
    Win.set_pointer(out, object)
    0
  else
    Win.set_pointer(out, nil)
    -2_147_467_262 # "no such interface"
  end
end

# Our objects live as long as the program, so counting their users is a formality.
def com_keep(object) = 2

# Builds a COM object whose one real method is `invoke`: what WebView2 calls
# when something has finished or happened. a..d are the interface's id.
def com_object(invoke, a, b, c, d)
  methods = Win.malloc(32)
  Win.set_query(methods, Win.DecodePointer(Win.encode_query(method(:com_query))))
  Win.set_keep(methods, Win.DecodePointer(Win.encode_count(method(:com_keep))))
  Win.set_release(methods, Win.DecodePointer(Win.encode_count(method(:com_keep))))
  Win.set_invoke(methods, invoke)
  object = Win.malloc(24)
  Win.set_pointer(object, methods)
  Win.set_id_a(object, a)
  Win.set_id_b(object, b)
  Win.set_id_c(object, c)
  Win.set_id_d(object, d)
  object
end

# ── events from WebView2 ──

def fail_start(reason)
  Win.MessageBoxW($window, wide("#{$app_name} needs Microsoft Edge WebView2 to show its pages.\n\n#{reason}"), wide($app_name), 0x10)
  stop_server
  Win.PostQuitMessage(1)
end

# Step 1 finished: the browser engine is running. Ask for a view in our window.
def environment_ready(handler, result, environment)
  if result != 0
    fail_start("WebView2 could not start (error #{result}).")
    return 0
  end

  note "engine started"
  # {6c4819f3-c9b7-4260-8127-c9f5bde7f68c}
  created = com_object(Win.DecodePointer(Win.encode_result(method(:view_ready))), 0x6c48_19f3, 0x4260_c9b7, 0xf5c9_2781, 0x8cf6_e7bd)
  com_call(environment, Win::CREATE_VIEW, $window, created, nil)
  0
end

# Step 2 finished: the view exists. Size it, listen to it, load what is waiting.
def view_ready(handler, result, controller)
  if result != 0
    fail_start("The web view could not be created (error #{result}).")
    return 0
  end

  com_call(controller, Win::KEEP, nil, nil, nil) # we hold on to it
  $controller = controller
  out = Win.Out_new
  com_call(controller, Win::GET_WEBVIEW, out, nil, nil)
  $webview = Win.Out_get_value(out)
  fit_view
  token = Win.malloc(8)
  # {d33a35bf-1c49-4f98-93ab-006e0533fe1c}
  loaded = com_object(Win.DecodePointer(Win.encode_event(method(:navigation_completed))), 0xd33a_35bf, 0x4f98_1c49, 0x6e00_ab93, 0x1cfe_3305)
  com_call($webview, Win::ON_NAVIGATION_COMPLETED, loaded, token, nil)
  # {f5f2b923-953e-4042-9f95-f3a118e1afd4}
  titled = com_object(Win.DecodePointer(Win.encode_event(method(:title_changed))), 0xf5f2_b923, 0x4042_953e, 0xa1f3_959f, 0xd4af_e118)
  com_call($webview, Win::ON_TITLE_CHANGED, titled, token, nil)
  com_call(controller, Win::MOVE_FOCUS, nil, nil, nil)
  note "web view created"
  if !$waiting_url.empty?
    Desktop.load_url($waiting_url)
  elsif !$waiting_html.empty?
    Desktop.load_html($waiting_html)
  end
  0
end

def navigation_completed(handler, webview, details)
  out = Win.Out_new
  com_call($webview, Win::GET_ADDRESS, out, nil, nil)
  address = Win.Out_get_value(out)
  url = ruby_string(address)
  Win.CoTaskMemFree(address)
  page_loaded(url)
  0
end

def title_changed(handler, webview, details)
  out = Win.Out_new
  com_call($webview, Win::GET_TITLE, out, nil, nil)
  title = Win.Out_get_value(out)
  named = title != nil && Win.character_at(title) != 0 && !ruby_string(title).start_with?("about:")
  Win.SetWindowTextW($window, named ? title : wide($app_name))
  Win.CoTaskMemFree(title)
  0
end

# The view fills the window.
def fit_view
  return if $controller == nil

  area = Win.Rect_new
  Win.GetClientRect($window, area)
  com_call($controller, Win::SET_BOUNDS, area, nil, nil)
end

# ── events from the window ──

# Windows asks for the outside size in pixels. Include the title bar and
# borders at the current monitor's scale, keeping the system's own minimum.
def minimum_window_size(window, info)
  dpi = Win.GetDpiForWindow(window)
  dpi = Win.GetDpiForSystem if dpi == 0
  rect = Win.Rect_new
  Win.Rect_set_right(rect, ($min_width * dpi + 95) / 96)
  Win.Rect_set_bottom(rect, ($min_height * dpi + 95) / 96)
  Win.AdjustWindowRectExForDpi(rect, Win::WINDOW_STYLE, false, 0, dpi)
  width = Win.Rect_get_right(rect) - Win.Rect_get_left(rect)
  height = Win.Rect_get_bottom(rect) - Win.Rect_get_top(rect)
  Win.free(rect)
  Win.set_min_track_width(info, width) if $min_width > 0 && width > Win.min_track_width(info)
  Win.set_min_track_height(info, height) if $min_height > 0 && height > Win.min_track_height(info)
end

def window_event(window, message, a, b)
  if message == 5 # resized
    fit_view
    0
  elsif message == 0x24 && ($min_width > 0 || $min_height > 0) # WM_GETMINMAXINFO
    minimum_window_size(window, b)
    0
  elsif message == 7 # focused: pass the keyboard to the page
    com_call($controller, Win::MOVE_FOCUS, nil, nil, nil) if $controller != nil
    0
  elsif message == 0x113 # timer
    if a == 1
      Win.KillTimer(window, 1) if check_server
    else
      Win.DestroyWindow(window)
    end
    0
  elsif message == 2 # closed
    stop_server
    Win.PostQuitMessage(0)
    0
  else
    Win.DefWindowProcW(window, message, a, b)
  end
end

$window = nil
$controller = nil
$webview = nil
$waiting_url = ""
$waiting_html = ""
$arguments = nil

module Desktop
  # Opens the window and shows the splash page. icon_path may be empty.
  def self.open(title, width, height, min_width, min_height, maximized, icon_path, splash_html, autoplay)
    $app_name = title
    $min_width = min_width
    $min_height = min_height
    Win.SetProcessDpiAwarenessContext(-4) # sharp on high-density screens
    scale = Win.GetDpiForSystem
    Win.CoInitializeEx(nil, 2)
    instance = Win.GetModuleHandleW(nil)
    name = wide("RubyShell")
    window_class = Win.WindowClass_new
    Win.memset(window_class, 0, 80)
    Win.WindowClass_set_size(window_class, 80)
    Win.WindowClass_set_procedure(window_class, Win.DecodePointer(Win.encode_window_event(method(:window_event))))
    Win.WindowClass_set_instance(window_class, instance)
    Win.WindowClass_set_cursor(window_class, Win.LoadCursorW(nil, 32_512))
    Win.WindowClass_set_background(window_class, 6) # the standard window colour
    Win.WindowClass_set_name(window_class, name)
    Win.RegisterClassExW(window_class)
    # -2147483648 = "you choose the position"
    $window = Win.CreateWindowExW(0, name, wide(title), Win::WINDOW_STYLE, -2_147_483_648, -2_147_483_648,
                                  width * scale / 96, height * scale / 96, nil, nil, instance, nil)
    set_icon(icon_path)
    load_html(splash_html)
    if maximized
      # A shortcut's STARTUPINFO overrides the first ShowWindow call.
      Win.ShowWindow($window, 3)
      Win.ShowWindow($window, 3)
    else
      Win.ShowWindow($window, 5)
    end
    note "window created"
    start_engine(title, autoplay) unless ENV["WERB_NO_ENGINE"] # test hook: a window with no web view
  end

  # The window's icon comes from an .ico file beside the app's .png.
  def self.set_icon(icon_path)
    return if icon_path.empty?

    dot = icon_path.rindex(".")
    ico = dot ? icon_path[0, dot] + ".ico" : icon_path
    return unless File.exist?(ico)

    big = Win.LoadImageW(nil, wide(ico), 1, 32, 32, 0x10)
    small = Win.LoadImageW(nil, wide(ico), 1, 16, 16, 0x10)
    Win.SendMessageW($window, 0x80, 1, big)
    Win.SendMessageW($window, 0x80, 0, small)
  end

  def self.enable_autoplay
    var = wide("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS")
    size = Win.GetEnvironmentVariableW(var, nil, 0)
    flags = ""
    if size > 0
      buffer = Win.malloc(size * 2)
      flags = ruby_string(buffer) if Win.GetEnvironmentVariableW(var, buffer, size) > 0
      Win.free(buffer)
    end
    return if flags.include?("--autoplay-policy=")

    updated = flags.empty? ? "--autoplay-policy=no-user-gesture-required" : "#{flags} --autoplay-policy=no-user-gesture-required"
    Win.SetEnvironmentVariableW(var, wide(updated))
  end

  # Starts WebView2. Its loader library sits beside the program.
  def self.start_engine(title, autoplay)
    enable_autoplay if autoplay
    loader = Win.LoadLibraryW(wide("WebView2Loader.dll"))
    return fail_start("WebView2Loader.dll is missing from the app's folder.") if loader == nil

    create = Win.GetProcAddress(loader, "CreateCoreWebView2EnvironmentWithOptions")
    # Browser data (cookies, cache) goes in the user's own app-data folder.
    data = "#{ENV["LOCALAPPDATA"] || "."}\\#{title}\\WebView2"
    # {4e8a3389-c9d8-4bd2-b6b5-124fee6cc14d}
    started = com_object(Win.DecodePointer(Win.encode_result(method(:environment_ready))), 0x4e8a_3389, 0x4bd2_c9d8, 0x4f12_b5b6, 0x4dc1_6cee)
    # Normally Windows' own copy of WebView2 is used. WERB_WEBVIEW2 names
    # a folder holding another copy (one shipped with the app, say).
    own_engine = ENV["WERB_WEBVIEW2"]
    result = call_function(create, own_engine ? wide(own_engine) : nil, wide(data), nil, started)
    fail_start("WebView2 could not be started (error #{result}). If it is not installed, get it from https://go.microsoft.com/fwlink/p/?LinkId=2124703") if result != 0
  end

  def self.load_url(url)
    $waiting_url = url
    com_call($webview, Win::NAVIGATE, wide(url), nil, nil) if $webview != nil
  end

  def self.load_html(html)
    $waiting_html = html
    $waiting_url = ""
    com_call($webview, Win::NAVIGATE_TO_TEXT, wide(html), nil, nil) if $webview != nil
  end

  # A message in a box, for problems that leave no window to show them in.
  def self.alert(title, text) = Win.MessageBoxW(nil, wide(text), wide(title), 0x10)

  # Calls `check_server` (desktop_core.rb) every 20 ms until it answers true.
  def self.start_polling
    Win.SetTimer($window, 1, 20, nil)
  end

  def self.port_open?(port)
    socket = new_socket
    open = LibC.connect(socket, loopback(port), 16) == 0
    LibC.closesocket(socket)
    open
  end

  # A local port nothing is listening on, for the Rails server.
  def self.free_port
    socket = new_socket
    address = loopback(0)
    LibC.bind(socket, address, 16)
    size = LibC.Size_new
    LibC.Size_set_value(size, 16)
    LibC.getsockname(socket, address, size)
    LibC.closesocket(socket)
    swap16(LibC.Address_get_port(address))
  end

  # A file's contents as base64 (for placing the icon inside the splash page).
  def self.file_base64(path)
    file = Win._wfopen(wide(path), wide("rb"))
    return "" if file == nil

    Win.fseek(file, 0, 2)
    size = Win.ftell(file)
    Win.fseek(file, 0, 0)
    bytes = Win.malloc(size + 1)
    Win.fread(bytes, 1, size, file)
    Win.fclose(file)
    count = Win.Count_new
    Win.Count_set_value(count, size * 2 + 16)
    text = Win.malloc(size * 2 + 16)
    # 0x40000001 = base64 on a single line
    return "" unless Win.CryptBinaryToStringA(bytes, size, 0x4000_0001, text, count)

    WinText.strcat(text, "") || ""
  end

  # Runs until the window is closed or the app is quit.
  def self.run
    # Test hook: quit by itself after this many seconds.
    quit_after = ENV["WERB_QUIT_AFTER"]
    Win.SetTimer($window, 2, (quit_after.to_f * 1000).to_i, nil) if quit_after
    message = Win.malloc(64)
    while Win.GetMessageW(message, nil, 0, 0) > 0
      Win.TranslateMessage(message)
      Win.DispatchMessageW(message)
    end
  end
end
