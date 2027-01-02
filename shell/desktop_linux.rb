# The Linux side of the shell, in Ruby: a GTK window holding the system web
# view (WebKitGTK). There is no C here; Ruby calls the GTK functions directly
# through Spinel's interop.
#
# It defines the same `Desktop` methods as desktop_macos.rb (desktop_core.rb
# lists them).

module Gtk
  extend FFI::Library
  ffi_lib "webkit2gtk-4.1"
  ffi_lib "gtk-3"
  ffi_lib "gobject-2.0"
  ffi_lib "glib-2.0"

  ffi_struct :Out, [[:value, :ptr]]
  ffi_struct :Length, [[:value, :long]]
  ffi_struct :Names, [[:first, :ptr]]
  ffi_struct :GValue, [[:type, :size_t], [:a, :uint64], [:b, :uint64]]

  ffi_func :gtk_init, [:ptr, :ptr], :void
  ffi_func :gtk_window_new, [:int], :ptr
  ffi_func :gtk_window_set_title, [:ptr, :str], :void
  ffi_func :gtk_window_set_default_size, [:ptr, :int, :int], :void
  ffi_func :gtk_window_maximize, [:ptr], :void
  ffi_func :gtk_widget_set_size_request, [:ptr, :int, :int], :void
  ffi_func :gtk_window_set_icon_from_file, [:ptr, :str, :ptr], :bool
  ffi_func :gtk_container_add, [:ptr, :ptr], :void
  ffi_func :gtk_widget_show_all, [:ptr], :void
  ffi_func :gtk_settings_get_default, [], :ptr
  ffi_func :gtk_main, [], :void
  ffi_func :gtk_main_quit, [], :void
  ffi_func :webkit_web_view_new, [], :ptr
  ffi_func :webkit_web_view_get_type, [], :size_t
  ffi_func :webkit_web_view_get_settings, [:ptr], :ptr
  ffi_func :webkit_settings_get_hardware_acceleration_policy, [:ptr], :int
  ffi_func :webkit_website_policies_get_type, [], :size_t
  ffi_func :webkit_autoplay_policy_get_type, [], :size_t
  ffi_func :g_value_init, [:ptr, :size_t], :ptr
  ffi_func :g_value_set_boolean, [:ptr, :int], :void
  ffi_func :g_value_set_enum, [:ptr, :int], :void
  ffi_func :g_value_set_object, [:ptr, :ptr], :void
  ffi_func :g_value_unset, [:ptr], :void
  ffi_func :g_strdup, [:str], :ptr
  ffi_func :g_free, [:ptr], :void
  ffi_func :g_object_new_with_properties, [:size_t, :uint32, :ptr, :ptr], :ptr
  ffi_func :g_object_set_property, [:ptr, :str, :ptr], :void
  ffi_func :g_object_unref, [:ptr], :void
  ffi_func :webkit_web_view_load_uri, [:ptr, :str], :void
  ffi_func :webkit_web_view_load_html, [:ptr, :str, :ptr], :void
  ffi_func :webkit_web_view_get_title, [:ptr], :str
  ffi_func :webkit_web_view_get_uri, [:ptr], :str
  ffi_func :g_file_get_contents, [:str, :ptr, :ptr, :ptr], :bool
  ffi_func :g_base64_encode, [:ptr, :size_t], :str

  # Ruby methods that GTK calls back.
  ffi_callback :on_load, [:ptr, :int, :ptr], :void
  ffi_callback :on_notify, [:ptr, :ptr, :ptr], :void
  ffi_callback :on_destroy, [:ptr, :ptr], :void
  ffi_callback :on_tick, [:ptr], :bool
  attach_function :connect_load, :g_signal_connect_data, [:pointer, :string, :on_load, :pointer, :pointer, :int], :ulong
  attach_function :connect_notify, :g_signal_connect_data, [:pointer, :string, :on_notify, :pointer, :pointer, :int], :ulong
  attach_function :connect_destroy, :g_signal_connect_data, [:pointer, :string, :on_destroy, :pointer, :pointer, :int], :ulong
  ffi_func :g_timeout_add, [:uint32, :on_tick, :ptr], :uint32
end

# The few system calls the shell needs that Ruby's own library would make large.
module LibC
  ffi_struct :Address, [[:family, :uint16], [:port, :uint16], [:host, :uint32], [:zero, :long]]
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

def swap16(n) = ((n & 0xff) << 8) | ((n >> 8) & 0xff)

def loopback(port)
  address = LibC.Address_new
  LibC.Address_set_family(address, 2)
  LibC.Address_set_port(address, swap16(port))
  LibC.Address_set_host(address, 0x0100007f) # 127.0.0.1
  LibC.Address_set_zero(address, 0)
  address
end

# ── events from GTK ──

def load_changed(webview, event, data)
  page_loaded(Gtk.webkit_web_view_get_uri(webview) || "") if event == 3 # 3 = finished
end

def title_changed(webview, property, data)
  title = Gtk.webkit_web_view_get_title(webview) || ""
  Gtk.gtk_window_set_title($window, title.empty? ? $app_name : title)
end

def window_closed(window, data)
  stop_server
  Gtk.gtk_main_quit
end

def poll_server(data) = !check_server # GTK repeats the call while it answers true

def quit_now(data)
  stop_server
  Gtk.gtk_main_quit
  false
end

# Ctrl-C or `kill`: leave at once, and do not leave the Rails server behind.
def stop_signal(number)
  stop_server
  LibC._exit(130)
end

# Non-variadic GObject construction avoids variadic C ABI issues under FFI.
def make_autoplay_webview
  names = Gtk.Names_new
  value = Gtk.GValue_new
  prop = Gtk.g_strdup("autoplay")
  Gtk.Names_set_first(names, prop)
  Gtk.g_value_init(value, Gtk.webkit_autoplay_policy_get_type)
  Gtk.g_value_set_enum(value, 0) # 0 = WEBKIT_AUTOPLAY_ALLOW
  policies = Gtk.g_object_new_with_properties(Gtk.webkit_website_policies_get_type, 1, names, value)
  Gtk.g_value_unset(value)
  Gtk.g_free(prop)

  prop = Gtk.g_strdup("website-policies")
  Gtk.Names_set_first(names, prop)
  Gtk.g_value_init(value, Gtk.webkit_website_policies_get_type)
  Gtk.g_value_set_object(value, policies)
  webview = Gtk.g_object_new_with_properties(Gtk.webkit_web_view_get_type, 1, names, value)
  Gtk.g_value_unset(value)
  Gtk.g_free(prop)
  Gtk.g_object_unref(policies)
  webview
end

# WebKitGTK 2.52 can enter accelerated compositing during view transitions even
# when hardware acceleration is disabled (WEBKIT_HARDWARE_ACCELERATION_POLICY_NEVER = 2).
# Disabling GTK animations exposes prefers-reduced-motion: reduce to the web view.
def disable_animations_without_compositing(webview)
  settings = Gtk.webkit_web_view_get_settings(webview)
  return if settings == nil || Gtk.webkit_settings_get_hardware_acceleration_policy(settings) != 2

  gtk_settings = Gtk.gtk_settings_get_default
  return if gtk_settings == nil

  value = Gtk.GValue_new
  Gtk.GValue_set_type(value, 0)
  Gtk.g_value_init(value, 20) # 20 = G_TYPE_BOOLEAN
  Gtk.g_value_set_boolean(value, 0)
  Gtk.g_object_set_property(gtk_settings, "gtk-enable-animations", value)
  Gtk.g_value_unset(value)
end

module Desktop
  # Opens the window and shows the splash page. icon_path may be empty.
  def self.open(title, width, height, min_width, min_height, maximized, icon_path, splash_html, autoplay)
    $app_name = title
    Gtk.gtk_init(nil, nil)
    $window = Gtk.gtk_window_new(0)
    Gtk.gtk_window_set_title($window, title)
    Gtk.gtk_window_set_default_size($window, width, height)
    Gtk.gtk_window_set_icon_from_file($window, icon_path, nil) unless icon_path.empty?
    $webview = autoplay ? make_autoplay_webview : Gtk.webkit_web_view_new
    disable_animations_without_compositing($webview)
    if min_width > 0 || min_height > 0
      Gtk.gtk_widget_set_size_request($webview, min_width > 0 ? min_width : -1, min_height > 0 ? min_height : -1)
    end
    Gtk.connect_load($webview, "load-changed", method(:load_changed), nil, nil, 0)
    Gtk.connect_notify($webview, "notify::title", method(:title_changed), nil, nil, 0)
    Gtk.connect_destroy($window, "destroy", method(:window_closed), nil, nil, 0)
    Gtk.gtk_container_add($window, $webview)
    load_html(splash_html)
    Gtk.gtk_window_maximize($window) if maximized
    Gtk.gtk_widget_show_all($window)
    note "window created"
  end

  def self.load_url(url) = Gtk.webkit_web_view_load_uri($webview, url)

  def self.load_html(html) = Gtk.webkit_web_view_load_html($webview, html, nil)

  # Calls `check_server` (desktop_core.rb) every 20 ms until it answers true.
  def self.start_polling
    Gtk.g_timeout_add(20, method(:poll_server), nil)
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
    contents = Gtk.Out_new
    length = Gtk.Length_new
    return "" unless Gtk.g_file_get_contents(path, contents, length, nil)

    Gtk.g_base64_encode(Gtk.Out_get_value(contents), Gtk.Length_get_value(length)) || ""
  end

  # Runs until the window is closed or the app is quit.
  def self.run
    LibC.signal(15, method(:stop_signal))
    LibC.signal(2, method(:stop_signal))
    # Test hook: quit by itself after this many seconds.
    quit_after = ENV["WERB_QUIT_AFTER"]
    Gtk.g_timeout_add((quit_after.to_f * 1000).to_i, method(:quit_now), nil) if quit_after
    Gtk.gtk_main
  end
end
