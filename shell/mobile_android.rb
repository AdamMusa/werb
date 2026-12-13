# The Android side of the shell, in Ruby: one full-screen system web view
# (android.webkit.WebView). There is no Java, Kotlin or C here.
#
# The app is a NativeActivity: an activity Android itself provides for apps
# whose code is a native library and not Java. Ours is this file, compiled
# by Spinel with the Android NDK's compiler into libwerb.so. Android loads it
# and calls Shell.created; from there Ruby creates the web view by calling
# Android's Java classes through JNI, the interface Android gives native code.
#
# JNI is a table of functions reached through a pointer, and Spinel can only
# call functions that have a name. The bridge between the two is `CALLER`
# below: fourteen arm64 instructions that Ruby writes into memory once, which
# call the function at an address. It is the one place where this file is
# not plain Ruby calling named functions (docs/mobile.md says what else
# could stand there).
#
# The rest of the shell uses only the methods of `Desktop` at the bottom, the
# same ones the desktop systems define.

module Droid
  ffi_lib "android"
  ffi_lib "log"

  ffi_func :werb_boot, [], :void # this program's own start-up, made by Spinel (--ext-init)
  ffi_func :__android_log_write, [:int, :str, :str], :int
  ffi_func :__system_property_get, [:str, :ptr], :int
  ffi_func :mmap, [:ptr, :size_t, :int, :int, :int, :long], :ptr
  ffi_func :mprotect, [:ptr, :size_t, :int], :int
  ffi_func :memcpy, [:ptr, :str, :size_t], :ptr
  ffi_func :calloc, [:size_t, :size_t], :ptr
  ffi_func :strdup, [:str], :ptr
  ffi_func :free, [:ptr], :void
  ffi_func :strstr, [:ptr, :str], :str # with "" as the second argument: the text at a pointer
  ffi_func :bsearch, [:ptr, :ptr, :size_t, :size_t, :ptr], :ptr
  ffi_func :creat, [:str, :int], :int
  ffi_func :write, [:int, :ptr, :size_t], :long
  ffi_func :read, [:int, :ptr, :size_t], :long
  ffi_func :close, [:int], :int
  ffi_func :timerfd_create, [:int, :int], :int
  ffi_func :timerfd_settime, [:int, :int, :ptr, :ptr], :int
  ffi_struct :Timer, [[:every_seconds, :long], [:every_nanoseconds, :long], [:first_seconds, :long], [:first_nanoseconds, :long]]

  # What Android's own native library offers by name: files packed in the
  # app, the main thread's event loop, and the keys and touches sent to it.
  ffi_func :AAssetManager_open, [:ptr, :str, :int], :ptr
  ffi_func :AAsset_getLength, [:ptr], :long
  ffi_func :AAsset_getBuffer, [:ptr], :ptr
  ffi_func :AAsset_close, [:ptr], :void
  ffi_func :ALooper_forThread, [], :ptr
  ffi_func :ALooper_removeFd, [:ptr, :int], :int
  ffi_func :AInputQueue_detachLooper, [:ptr], :void
  ffi_func :AInputQueue_getEvent, [:ptr, :ptr], :int
  ffi_func :AInputQueue_preDispatchEvent, [:ptr, :ptr], :int
  ffi_func :AInputQueue_finishEvent, [:ptr, :ptr, :int], :void
  ffi_func :AInputEvent_getType, [:ptr], :int
  ffi_func :AKeyEvent_getKeyCode, [:ptr], :int
  ffi_func :AKeyEvent_getAction, [:ptr], :int

  # Ruby methods that Android calls back.
  extend FFI::Library
  ffi_callback :loop_event, [:int, :int, :ptr], :int
  ffi_callback :activity_event, [:ptr, :ptr], :void
  attach_function :watch_fd, :ALooper_addFd, [:pointer, :int, :int, :int, :loop_event, :pointer], :int
  attach_function :watch_input, :AInputQueue_attachLooper, [:pointer, :pointer, :int, :loop_event, :pointer], :void
  # tsearch files a value in an empty tree and answers where it put it: the
  # address of a Ruby callback, for writing into Android's table of callbacks.
  attach_function :callback_address, :tsearch, [:activity_event, :pointer, :pointer], :pointer

  ffi_read_ptr :pointer_at, 0
  ffi_read_i32 :number_at, 0

  # The activity as native code sees it (ANativeActivity).
  ffi_read_ptr :activity_callbacks, 0
  ffi_read_ptr :activity_env, 16
  ffi_read_ptr :activity_object, 24
  ffi_read_ptr :activity_data_path, 32
  ffi_read_i32 :activity_sdk, 48
  ffi_read_ptr :activity_assets, 64
  ffi_write_ptr :on_destroy, 40
  ffi_write_ptr :on_input_created, 88
  ffi_write_ptr :on_input_destroyed, 96

  # The JNI functions used, by their place in JNI's table (8 bytes each).
  ffi_read_ptr :jni_find_class, 48          # 6
  ffi_read_ptr :jni_exception_describe, 128 # 16
  ffi_read_ptr :jni_exception_clear, 136    # 17
  ffi_read_ptr :jni_new_global_ref, 168     # 21
  ffi_read_ptr :jni_delete_local_ref, 184   # 23
  ffi_read_ptr :jni_new_object, 240         # 30 NewObjectA
  ffi_read_ptr :jni_get_object_class, 248   # 31
  ffi_read_ptr :jni_get_method, 264         # 33
  ffi_read_ptr :jni_call_object, 288        # 36 CallObjectMethodA
  ffi_read_ptr :jni_call_boolean, 312       # 39 CallBooleanMethodA
  ffi_read_ptr :jni_call_int, 408           # 51 CallIntMethodA
  ffi_read_ptr :jni_call_void, 504          # 63 CallVoidMethodA
  ffi_read_ptr :jni_new_string, 1336        # 167 NewStringUTF
  ffi_read_ptr :jni_string_chars, 1352      # 169 GetStringUTFChars
  ffi_read_ptr :jni_release_chars, 1360     # 170 ReleaseStringUTFChars
  ffi_read_ptr :jni_exception_check, 1824   # 228

  # One call through CALLER: the function, five arguments, the answer.
  ffi_write_ptr :set_function, 0
  ffi_write_ptr :set_first, 8
  ffi_write_ptr :set_second, 16
  ffi_write_ptr :set_third, 24
  ffi_write_ptr :set_fourth, 32
  ffi_read_ptr :answer, 56
  ffi_read_i32 :answer_number, 56

  # The arguments of a Java method, eight bytes each (JNI's "jvalue").
  ffi_write_ptr :set_object0, 0
  ffi_write_ptr :set_object1, 8
  ffi_write_ptr :set_object2, 16
  ffi_write_ptr :set_object3, 24
  ffi_write_ptr :set_object4, 32
  ffi_write_u64 :set_number0, 0
  ffi_write_u64 :set_number1, 8
  ffi_write_u64 :set_number2, 16
end

# arm64 machine instructions: call the function at an address. Given the
# record of one call (x0), they load the function and its arguments from it,
# call it, and store what it answers back into the record.
CALLER = [
  0xa9be7bfd, # stp x29, x30, [sp, #-32]!   keep the caller's frame
  0x910003fd, # mov x29, sp
  0xf9000bf3, # str x19, [sp, #16]
  0xaa0003f3, # mov x19, x0                 x19 = the record
  0xf9400270, # ldr x16, [x19]              the function
  0xa9408660, # ldp x0, x1, [x19, #8]       its arguments
  0xa9418e62, # ldp x2, x3, [x19, #24]
  0xa9429664, # ldp x4, x5, [x19, #40]
  0xd63f0200, # blr x16                     call it
  0xf9001e60, # str x0, [x19, #56]          its answer
  0x52800000, # mov w0, #0
  0xf9400bf3, # ldr x19, [sp, #16]
  0xa8c27bfd, # ldp x29, x30, [sp], #32
  0xd65f03c0  # ret
].freeze

$booted = false
$caller = nil
$record = nil
$arguments = nil
$env = nil
$jni = nil
$activity = nil
$activity_object = nil
$webview = nil
$splash_view = nil
$launch_view = nil
$frame = nil
$loading = false
$input = nil
$event = nil
$timer = -1
$ticks = 0
$splash_html = ""
$background = ""
$status_bar = ""
$edge_to_edge = false
$resources = ""

def log(text) = Droid.__android_log_write(4, "werb", text)

# Calls the function at `function` with up to four arguments and answers the
# record holding its answer (read it with Droid.answer or Droid.answer_number).
def call(function, first, second, third, fourth)
  Droid.set_function($record, function)
  Droid.set_first($record, first)
  Droid.set_second($record, second)
  Droid.set_third($record, third)
  Droid.set_fourth($record, fourth)
  # bsearch looks for the record in a list of one by calling the comparing
  # function it is given, which is CALLER: the only named function at hand
  # that calls another.
  Droid.bsearch($record, $record, 1, 8, $caller)
  $record
end

def prepare_caller
  size = CALLER.size * 4
  page = Droid.mmap(nil, 4096, 3, 0x22, -1, 0) # readable and writable, private, not a file
  Droid.memcpy(page, CALLER.pack("V*"), size)
  Droid.mprotect(page, 4096, 5) # readable and runnable, no longer writable
  $caller = page
  $record = Droid.calloc(1, 96)
  $arguments = Droid.calloc(1, 64)
end

# ── Java, through JNI ──

# Reports and forgets a Java exception, so that the next call can go on.
def java_checked
  if (Droid.answer_number(call(Droid.jni_exception_check($jni), $env, nil, nil, nil)) & 0xff) != 0
    call(Droid.jni_exception_describe($jni), $env, nil, nil, nil)
    call(Droid.jni_exception_clear($jni), $env, nil, nil, nil)
    log("a Java call failed (see the lines above)")
  end
end

def java_text(text)
  kept = Droid.strdup(text)
  made = Droid.answer(call(Droid.jni_new_string($jni), $env, kept, nil, nil))
  Droid.free(kept)
  made
end

def ruby_text(java_string)
  return "" if java_string == nil

  chars = Droid.answer(call(Droid.jni_string_chars($jni), $env, java_string, nil, nil))
  text = Droid.strstr(chars, "") || ""
  copy = text + ""
  call(Droid.jni_release_chars($jni), $env, java_string, chars, nil)
  copy
end

def java_class(name)
  kept = Droid.strdup(name)
  found = Droid.answer(call(Droid.jni_find_class($jni), $env, kept, nil, nil))
  Droid.free(kept)
  java_checked
  found
end

def java_method(of_class, name, signature)
  kept_name = Droid.strdup(name)
  kept_signature = Droid.strdup(signature)
  found = Droid.answer(call(Droid.jni_get_method($jni), $env, of_class, kept_name, kept_signature))
  Droid.free(kept_name)
  Droid.free(kept_signature)
  java_checked
  found
end

def method_of(object, name, signature)
  java_method(Droid.answer(call(Droid.jni_get_object_class($jni), $env, object, nil, nil)), name, signature)
end

# The arguments of the next Java call are placed first, with these.
def object0(value) = Droid.set_object0($arguments, value)
def object1(value) = Droid.set_object1($arguments, value)
def object2(value) = Droid.set_object2($arguments, value)
def object3(value) = Droid.set_object3($arguments, value)
def object4(value) = Droid.set_object4($arguments, value)
def number0(value) = Droid.set_number0($arguments, value)
def number1(value) = Droid.set_number1($arguments, value)

# new Name(arguments): signature as Java writes it, "(Landroid/content/Context;)V".
def java_new(class_name, signature)
  of_class = java_class(class_name)
  made = Droid.answer(call(Droid.jni_new_object($jni), $env, of_class, java_method(of_class, "<init>", signature), $arguments))
  java_checked
  made
end

def java_object(object, name, signature)
  answer = Droid.answer(call(Droid.jni_call_object($jni), $env, object, method_of(object, name, signature), $arguments))
  java_checked
  answer
end

def java_void(object, name, signature)
  call(Droid.jni_call_void($jni), $env, object, method_of(object, name, signature), $arguments)
  java_checked
end

def java_number(object, name, signature)
  answer = Droid.answer_number(call(Droid.jni_call_int($jni), $env, object, method_of(object, name, signature), $arguments))
  java_checked
  answer
end

def java_yes?(object, name, signature)
  answer = Droid.answer_number(call(Droid.jni_call_boolean($jni), $env, object, method_of(object, name, signature), $arguments))
  java_checked
  (answer & 0xff) != 0
end

# Keeps a Java object beyond the call it was made in.
def keep(object) = Droid.answer(call(Droid.jni_new_global_ref($jni), $env, object, nil, nil))

# ── files packed inside the app ──

# Copies assets/<name> out of the app into its data folder, where the rest
# of the shell reads it as an ordinary file. Without the asset, removes it.
def unpack(name)
  path = File.join($resources, name)
  File.delete(path) if File.exist?(path)
  asset = Droid.AAssetManager_open(Droid.activity_assets($activity), name, 3)
  return if asset == nil

  file = Droid.creat(path, 0o600)
  Droid.write(file, Droid.AAsset_getBuffer(asset), Droid.AAsset_getLength(asset))
  Droid.close(file)
  Droid.AAsset_close(asset)
end

# ── events from Android ──

# "#0b1020" → the number Android uses for an opaque colour, or -1.
def color_number(hex)
  return -1 unless hex.size == 7 && hex.start_with?("#")

  0xff000000 | hex[1, 6].to_i(16)
end

def dark?(hex)
  red = hex[1, 2].to_i(16)
  green = hex[3, 2].to_i(16)
  blue = hex[5, 2].to_i(16)
  red * 299 + green * 587 + blue * 114 < 128_000
end

# Every 50 ms until the app's first page is up: has the page finished loading?
# Without Java of our own there is nothing for the web view to call back, so
# the shell asks.
def remove_splash
  return if $splash_view == nil

  object0($splash_view)
  java_void($frame, "removeView", "(Landroid/view/View;)V")
  java_void($splash_view, "destroy", "()V")
  $splash_view = nil
  return if $launch_view == nil

  object0($launch_view)
  java_void($frame, "removeView", "(Landroid/view/View;)V")
  $launch_view = nil
end

# Every 20 ms until the app's first page is up: has it finished loading?
# Without Java of our own there is nothing for the web view to call back, so
# the shell asks. "Finished" is the progress reaching 100 after having been
# seen below it (before a page is asked for, it reads 100 too).
def page_tick(fd, events, data)
  Droid.read(fd, $event, 8)
  $ticks += 1
  progress = $requested ? java_number($webview, "getProgress", "()I") : 0
  $loading = true if $requested && progress < 100
  if $loading && progress >= 100
    remove_splash
    page_loaded(ruby_text(java_object($webview, "getUrl", "()Ljava/lang/String;")))
    $first_page = true
  end
  return 1 unless $first_page || $ticks > 3000

  remove_splash
  Droid.close(fd)
  $timer = -1
  0 # done: stop calling
end

# Keys and touches arrive here first. All are passed on to the web view but
# one: Back goes back a page while there is one to go back to.
def input_ready(fd, events, data)
  while Droid.AInputQueue_getEvent($input, $event) >= 0
    event = Droid.pointer_at($event)
    next if Droid.AInputQueue_preDispatchEvent($input, event) != 0

    handled = 0
    if Droid.AInputEvent_getType(event) == 1 && Droid.AKeyEvent_getKeyCode(event) == 4 && $webview != nil && java_yes?($webview, "canGoBack", "()Z")
      java_void($webview, "goBack", "()V") if Droid.AKeyEvent_getAction(event) == 1 # on release
      handled = 1
    end
    Droid.AInputQueue_finishEvent($input, event, handled)
  end
  1
end

def input_created(activity, queue)
  $input = queue
  Droid.watch_input(queue, Droid.ALooper_forThread, -2, method(:input_ready), nil)
end

def input_destroyed(activity, queue)
  Droid.AInputQueue_detachLooper(queue)
  $input = nil
end

def activity_destroyed(activity, unused)
  if $timer >= 0
    Droid.ALooper_removeFd(Droid.ALooper_forThread, $timer)
    Droid.close($timer)
    $timer = -1
  end
  java_void($splash_view, "destroy", "()V") if $splash_view != nil
  $splash_view = nil
  java_void($webview, "destroy", "()V") if $webview != nil
  $webview = nil
end

module Desktop
  # Whether the phone is in dark mode (known from Android 11 on).
  def self.dark?
    return false if Droid.activity_sdk($activity) < 30

    resources = java_object($activity_object, "getResources", "()Landroid/content/res/Resources;")
    java_yes?(java_object(resources, "getConfiguration", "()Landroid/content/res/Configuration;"), "isNightModeActive", "()Z")
  end

  # The folder the app's settings and icon are read from.
  def self.resources
    unpack("werb.conf")
    unpack("icon.png")
    unpack("splash.html")
    unpack("splash.png")
    $resources
  end

  # Puts the web view on the screen and shows the splash page.
  # background: "#rrggbb" behind the system's bars, or "" for the theme's.
  # status_bar: "light" or "dark" text, or "" to suit the background.
  def self.open(title, splash_html, background, follow_page, status_bar, edge_to_edge)
    $app_name = title
    window = java_object($activity_object, "getWindow", "()Landroid/view/Window;")
    # A NativeActivity draws its window itself. Handing the drawing back
    # lets ordinary views, such as the web view, appear in it.
    object0(nil)
    java_void(window, "takeSurface", "(Landroid/view/SurfaceHolder$Callback2;)V")

    object0($activity_object)
    $webview = keep(java_new("android/webkit/WebView", "(Landroid/content/Context;)V"))
    settings = java_object($webview, "getSettings", "()Landroid/webkit/WebSettings;")
    number0(1)
    java_void(settings, "setJavaScriptEnabled", "(Z)V")
    java_void(settings, "setDomStorageEnabled", "(Z)V")
    # Android's own clients: links stay in the web view, and alert() and confirm() show.
    object0(java_new("android/webkit/WebViewClient", "()V"))
    java_void($webview, "setWebViewClient", "(Landroid/webkit/WebViewClient;)V")
    object0(java_new("android/webkit/WebChromeClient", "()V"))
    java_void($webview, "setWebChromeClient", "(Landroid/webkit/WebChromeClient;)V")

    # The page stays clear of the status and navigation bars: the frame
    # around the web view takes their space, in the background colour.
    # The splash lies over all of it, bars included, as Android's launch screen does.
    object0($activity_object)
    inner = java_new("android/widget/FrameLayout", "(Landroid/content/Context;)V")
    object0($activity_object)
    frame = keep(java_new("android/widget/FrameLayout", "(Landroid/content/Context;)V"))
    $frame = frame
    unless edge_to_edge
      number0(1)
      java_void(inner, "setFitsSystemWindows", "(Z)V")
    end
    if color_number(background) != -1
      number0(color_number(background))
      java_void(frame, "setBackgroundColor", "(I)V")
      status_bar = dark?(background) ? "light" : "dark" if status_bar.empty?
    end
    # With no colour asked for, the bars show the theme's: white, near-black in dark mode.
    status_bar = dark? ? "light" : "dark" if status_bar.empty?
    object0($webview)
    java_void(inner, "addView", "(Landroid/view/View;)V")
    object0(inner)
    java_void(frame, "addView", "(Landroid/view/View;)V")

    # The splash is a web view of its own, laid over the app's until the
    # first page is up: the app loads behind it meanwhile, and the splash is
    # never a page that Back leads to.
    unless splash_html.empty?
      # Under it, the launch screen's own image in the same place: Android
      # takes its launch screen away at the first frame, before the splash
      # page has drawn, and this keeps the picture standing meanwhile.
      resources = java_object($activity_object, "getResources", "()Landroid/content/res/Resources;")
      object0(java_text("splash_image"))
      object1(java_text("drawable"))
      object2(java_object($activity_object, "getPackageName", "()Ljava/lang/String;"))
      picture = java_number(resources, "getIdentifier", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)I")
      if picture != 0
        object0($activity_object)
        $launch_view = keep(java_new("android/widget/ImageView", "(Landroid/content/Context;)V"))
        number0(picture)
        java_void($launch_view, "setImageResource", "(I)V")
        number0(0xfffffffe) # as large as the image is
        number1(0xfffffffe)
        Droid.set_number2($arguments, 17) # in the middle
        place = java_new("android/widget/FrameLayout$LayoutParams", "(III)V")
        object0($launch_view)
        object1(place)
        java_void(frame, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V")
      end
      object0($activity_object)
      $splash_view = keep(java_new("android/webkit/WebView", "(Landroid/content/Context;)V"))
      number0(0) # see-through until its page is drawn
      java_void($splash_view, "setBackgroundColor", "(I)V")
      object0(nil)
      object1(java_text(splash_html))
      object2(java_text("text/html"))
      object3(java_text("utf-8"))
      object4(nil)
      java_void($splash_view, "loadDataWithBaseURL", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V")
      object0($splash_view)
      java_void(frame, "addView", "(Landroid/view/View;)V")
    end
    object0(frame)
    java_void($activity_object, "setContentView", "(Landroid/view/View;)V")

    # 8 and 16: dark icons in the status and navigation bars (Android 11 on).
    if !status_bar.empty? && status_bar != "hidden" && Droid.activity_sdk($activity) >= 30
      controller = java_object(window, "getInsetsController", "()Landroid/view/WindowInsetsController;")
      number0(status_bar == "dark" ? 24 : 0)
      number1(24)
      java_void(controller, "setSystemBarsAppearance", "(II)V") if controller != nil
    end

    watch_page
    note "window created"
  end

  def self.watch_page
    $ticks = 0
    $loading = false
    $timer = Droid.timerfd_create(1, 0)
    every = Droid.Timer_new
    Droid.Timer_set_every_nanoseconds(every, 20_000_000)
    Droid.Timer_set_first_nanoseconds(every, 20_000_000)
    Droid.timerfd_settime($timer, 0, every, nil)
    Droid.watch_fd(Droid.ALooper_forThread, $timer, -2, 1, method(:page_tick), nil)
  end

  def self.load_url(url)
    object0(java_text(url))
    java_void($webview, "loadUrl", "(Ljava/lang/String;)V")
  end

  def self.load_html(html)
    object0(nil)
    object1(java_text(html))
    object2(java_text("text/html"))
    object3(java_text("utf-8"))
    object4(nil)
    java_void($webview, "loadDataWithBaseURL", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V")
  end

  # A file's contents as base64 (for placing the icon inside the splash page).
  def self.file_base64(path) = [File.binread(path)].pack("m0")

  # Android already runs the loop that calls the methods above. Nothing to
  # wait for either: the splash lies over the app's web view, so the app is
  # requested now.
  def self.run
    page_loaded("about:blank")
  end
end

module Shell
  # Android calls this when the app's screen is created (it is named in the
  # app's manifest), on the main thread, with the address of ANativeActivity.
  #: (Integer, Integer, Integer) -> Integer
  def self.created(address, saved_state, saved_size)
    unless $booted
      Droid.werb_boot
      prepare_caller
      $event = Droid.calloc(1, 16)
      $booted = true
    end
    Droid.set_number0($event, address)
    activity = Droid.pointer_at($event)
    $activity = activity
    $env = Droid.activity_env(activity)
    $jni = Droid.pointer_at($env)
    $activity_object = Droid.activity_object(activity)
    $resources = Droid.strstr(Droid.activity_data_path(activity), "") || ""
    property = Droid.calloc(1, 96)
    # adb shell setprop debug.werb 1: trace to the system log (adb logcat -s werb).
    Droid.__system_property_get("debug.werb", property)
    $debug = Droid.strstr(property, "") == "1"
    $started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    $splash_shown = false
    $requested = false
    $first_page = false

    callbacks = Droid.activity_callbacks(activity)
    root = Droid.calloc(1, 8)
    Droid.on_input_created(callbacks, Droid.pointer_at(Droid.callback_address(method(:input_created), root, nil)))
    root = Droid.calloc(1, 8)
    Droid.on_input_destroyed(callbacks, Droid.pointer_at(Droid.callback_address(method(:input_destroyed), root, nil)))
    root = Droid.calloc(1, 8)
    Droid.on_destroy(callbacks, Droid.pointer_at(Droid.callback_address(method(:activity_destroyed), root, nil)))
    start_app
    0
  end
end
