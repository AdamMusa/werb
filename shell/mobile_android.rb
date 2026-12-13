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
# call the function at an address (`CALLER_X86_64` is the same for Intel and
# AMD processors). It is the one place where this file is
# not plain Ruby calling named functions (docs/mobile.md says what else
# could stand there).
#
# Some things Android hands only to a subclass of its own Java classes: the
# file chosen for an upload, a page asking for the camera, a download, a
# link to another app, a page that failed. The .apk therefore carries four
# class DECLARATIONS (lib/werb/dex.rb writes them, byte by byte, in Ruby;
# there is no Java source) whose methods are all "native": implemented here,
# in Ruby, and handed to Android with JNI's RegisterNatives (see `register`).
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

  # What Android's own native library offers by name: files packed in the
  # app, the main thread's event loop, and the keys and touches sent to it.
  ffi_func :AAssetManager_open, [:ptr, :str, :int], :ptr
  ffi_func :AAsset_getLength, [:ptr], :long
  ffi_func :AAsset_getBuffer, [:ptr], :ptr
  ffi_func :AAsset_close, [:ptr], :void
  ffi_func :ALooper_forThread, [], :ptr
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
  attach_function :watch_input, :AInputQueue_attachLooper, [:pointer, :pointer, :int, :loop_event, :pointer], :void
  # tsearch files a value in an empty tree and answers where it put it: the
  # address of a Ruby callback, for writing into Android's table of callbacks.
  attach_function :callback_address, :tsearch, [:activity_event, :pointer, :pointer], :pointer

  # Ruby methods that stand behind the native methods of the declared Java
  # classes: (JNI, the Java object, the method's arguments...).
  ffi_callback :java_question2, [:ptr, :ptr, :ptr, :ptr], :bool
  ffi_callback :java_event1, [:ptr, :ptr, :ptr], :void
  ffi_callback :java_event2, [:ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :java_event3, [:ptr, :ptr, :ptr, :ptr, :ptr], :void
  ffi_callback :java_question3, [:ptr, :ptr, :ptr, :ptr, :ptr], :bool
  ffi_callback :java_progress, [:ptr, :ptr, :ptr, :int], :void
  ffi_callback :java_result, [:ptr, :ptr, :int, :int, :ptr], :void
  ffi_callback :java_answer, [:ptr, :ptr, :int, :ptr, :ptr], :void
  ffi_callback :java_download, [:ptr, :ptr, :ptr, :ptr, :ptr, :ptr, :long], :void
  attach_function :question2_address, :tsearch, [:java_question2, :pointer, :pointer], :pointer
  attach_function :event2_address, :tsearch, [:java_event2, :pointer, :pointer], :pointer
  attach_function :event1_address, :tsearch, [:java_event1, :pointer, :pointer], :pointer
  attach_function :event3_address, :tsearch, [:java_event3, :pointer, :pointer], :pointer
  attach_function :progress_address, :tsearch, [:java_progress, :pointer, :pointer], :pointer
  attach_function :question3_address, :tsearch, [:java_question3, :pointer, :pointer], :pointer
  attach_function :result_address, :tsearch, [:java_result, :pointer, :pointer], :pointer
  attach_function :answer_address, :tsearch, [:java_answer, :pointer, :pointer], :pointer
  attach_function :download_address, :tsearch, [:java_download, :pointer, :pointer], :pointer

  ffi_read_ptr :pointer_at, 0
  ffi_read_i32 :number_at, 0

  # The activity as native code sees it (ANativeActivity).
  ffi_read_ptr :activity_callbacks, 0
  ffi_read_ptr :activity_env, 16
  ffi_read_ptr :activity_object, 24
  ffi_read_ptr :activity_data_path, 32
  ffi_read_i32 :activity_sdk, 48
  ffi_read_ptr :activity_assets, 64
  ffi_write_ptr :on_pause, 24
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
  ffi_read_ptr :jni_call_long, 432          # 54 CallLongMethodA
  ffi_read_ptr :jni_static_method, 904      # 113 GetStaticMethodID
  ffi_read_ptr :jni_call_static_object, 928 # 116 CallStaticObjectMethodA
  ffi_read_ptr :jni_array_length, 1368      # 171
  ffi_read_ptr :jni_new_object_array, 1376  # 172
  ffi_read_ptr :jni_array_element, 1384     # 173 GetObjectArrayElement
  ffi_read_ptr :jni_set_array_element, 1392 # 174 SetObjectArrayElement
  ffi_read_ptr :jni_register_natives, 1720  # 215

  # One call through CALLER: the function, five arguments, the answer.
  ffi_write_ptr :set_function, 0
  ffi_write_ptr :set_first, 8
  ffi_write_ptr :set_second, 16
  ffi_write_ptr :set_third, 24
  ffi_write_ptr :set_fourth, 32
  ffi_write_u64 :set_second_number, 16
  ffi_write_u64 :set_third_number, 24
  ffi_write_u64 :set_fourth_number, 32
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

# The same for x86_64 (emulators on Intel and AMD computers, a few tablets),
# as bytes: there the record arrives in rdi.
CALLER_X86_64 = [
  0x53,                   # push rbx                 keep the caller's rbx (and the stack even)
  0x48, 0x89, 0xfb,       # mov rbx, rdi             rbx = the record
  0x48, 0x8b, 0x03,       # mov rax, [rbx]           the function
  0x48, 0x8b, 0x7b, 0x08, # mov rdi, [rbx + 8]       its arguments
  0x48, 0x8b, 0x73, 0x10, # mov rsi, [rbx + 16]
  0x48, 0x8b, 0x53, 0x18, # mov rdx, [rbx + 24]
  0x48, 0x8b, 0x4b, 0x20, # mov rcx, [rbx + 32]
  0x4c, 0x8b, 0x43, 0x28, # mov r8, [rbx + 40]
  0x4c, 0x8b, 0x4b, 0x30, # mov r9, [rbx + 48]
  0xff, 0xd0,             # call rax                 call it
  0x48, 0x89, 0x43, 0x38, # mov [rbx + 56], rax      its answer
  0x31, 0xc0,             # xor eax, eax
  0x5b,                   # pop rbx
  0xc3                    # ret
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
$input = nil
$event = nil
$native = nil
$registered = false
$screen_class = nil
$pages_class = nil
$asks_class = nil
$downloads_class = nil
$file_reply = nil
$web_request = nil
$position_reply = nil
$position_origin = ""
$splash_html = ""
$background = ""
$status_bar = ""
$edge_to_edge = false
$resources = ""
$pull_to_refresh = false # app.mobile pull_to_refresh:
$refreshing = false      # the page was pulled down and is loading again
$loading = true          # app.mobile loading:
$spinner = nil
$spinning = false        # the spinner is on its way in, or showing
$past_first = false      # the first page is up, or has failed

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

# The same, with a whole number as the argument in place 2, 3 or 4.
def call_with(function, first, second, third, fourth, place, number)
  Droid.set_function($record, function)
  Droid.set_first($record, first)
  Droid.set_second($record, second)
  Droid.set_third($record, third)
  Droid.set_fourth($record, fourth)
  Droid.set_second_number($record, number) if place == 2
  Droid.set_third_number($record, number) if place == 3
  Droid.set_fourth_number($record, number) if place == 4
  Droid.bsearch($record, $record, 1, 8, $caller)
  $record
end

def prepare_caller
  code = RUBY_PLATFORM.include?("x86_64") ? CALLER_X86_64.pack("C*") : CALLER.pack("V*")
  page = Droid.mmap(nil, 4096, 3, 0x22, -1, 0) # readable and writable, private, not a file
  Droid.memcpy(page, code, code.bytesize)
  Droid.mprotect(page, 4096, 5) # readable and runnable, no longer writable
  $caller = page
  $record = Droid.calloc(1, 96)
  $arguments = Droid.calloc(1, 64)
  $native = Droid.calloc(1, 24)
end

# ── Java, through JNI ──

# Reports and forgets a Java exception, so that the next call can go on.
# Answers whether there was one.
def java_checked
  return false if (Droid.answer_number(call(Droid.jni_exception_check($jni), $env, nil, nil, nil)) & 0xff) == 0

  call(Droid.jni_exception_describe($jni), $env, nil, nil, nil)
  call(Droid.jni_exception_clear($jni), $env, nil, nil, nil)
  log("a Java call failed (see the lines above)")
  true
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

def java_long(object, name, signature)
  call(Droid.jni_call_long($jni), $env, object, method_of(object, name, signature), $arguments)
  java_checked
end

# Class.method(arguments) of one of Android's classes, answering an object.
def java_static(class_name, name, signature)
  of_class = java_class(class_name)
  kept_name = Droid.strdup(name)
  kept_signature = Droid.strdup(signature)
  found = Droid.answer(call(Droid.jni_static_method($jni), $env, of_class, kept_name, kept_signature))
  Droid.free(kept_name)
  Droid.free(kept_signature)
  answer = Droid.answer(call(Droid.jni_call_static_object($jni), $env, of_class, found, $arguments))
  java_checked
  answer
end

def java_string(object) = object == nil ? "" : ruby_text(java_object(object, "toString", "()Ljava/lang/String;"))

# One of the classes declared for this app (lib/werb/dex.rb), by its Java name.
def app_class(name)
  loader = java_object(java_object($activity_object, "getClass", "()Ljava/lang/Class;"), "getClassLoader", "()Ljava/lang/ClassLoader;")
  object0(java_text(name))
  keep(java_object(loader, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;"))
end

# A new object of such a class.
def app_object(of_class)
  made = Droid.answer(call(Droid.jni_new_object($jni), $env, of_class, java_method(of_class, "<init>", "()V"), $arguments))
  java_checked
  made
end

# Tells Android that the native method `name` of a declared class is the
# Ruby method at `address`.
def register(of_class, name, signature, address)
  Droid.set_object0($native, Droid.strdup(name))
  Droid.set_object1($native, Droid.strdup(signature))
  Droid.set_object2($native, address)
  call_with(Droid.jni_register_natives($jni), $env, of_class, $native, nil, 4, 1)
  java_checked
end

# A short message at the bottom of the screen.
def toast(text)
  object0($activity_object)
  object1(java_text(text))
  Droid.set_number2($arguments, 1)
  made = java_static("android/widget/Toast", "makeText", "(Landroid/content/Context;Ljava/lang/CharSequence;I)Landroid/widget/Toast;")
  java_void(made, "show", "()V") if made != nil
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

def dark_color?(hex)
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

# ── what Android tells the declared classes: werb.Pages ──

def web_address?(url)
  url.start_with?("http://") || url.start_with?("https://") || url.start_with?("about:") || url.start_with?("data:") ||
    url.start_with?("blob:") || url.start_with?("file:") || url.start_with?("javascript:")
end

# "https://app.example.com/a/b" → "https://app.example.com"
def origin_of(url) = (url.split("/")[0, 3] || []).join("/")

# A page may ask for the camera, microphone or position only when it is the app's own.
def own_page?(origin) = origin_of(origin) == origin_of($app_url)

# ── pulling the page down to load it again (app.mobile pull_to_refresh: true) ──

# Android has no view for this (the usual one is an extra library in Java),
# so the page itself is taught the gesture: after every page load the web
# view runs these lines of JavaScript in it. They watch the finger without
# taking any touch away from the page. A pull counts only when it starts
# with the page, and everything scrollable under the finger, at the very
# top, goes down more than sideways, and nothing in the page has claimed the
# touch (a map, a slider) or opted out (CSS overscroll-behavior). While the
# finger pulls, a small disc with a turning ring follows it; let go beyond
# the mark and the ring spins while the page asks for the address
# "werb:refresh", which link_followed below answers by loading the page
# again. The disc goes with the old page when the new one arrives.
# (It is drawn through element.style, which a page's content security
# policy cannot forbid.)
PULL_SCRIPT = "(function(){if(window.__werbPull)return;window.__werbPull=1;" \
  "var y0=null,x0=0,p=0,busy=false,disc=null,ring=null,MARK=64,MAX=110;" \
  "function top(t){var d=document,r=d.documentElement,b=d.body;" \
  "if((window.scrollY||r.scrollTop||(b?b.scrollTop:0))>0)return false;" \
  "for(var e=t;e&&e.nodeType===1;e=e.parentNode){if(e.scrollTop>0)return false;" \
  "var o=getComputedStyle(e).overscrollBehaviorY;if(o&&o!=='auto')return false}return true}" \
  "function make(){var dark=window.matchMedia&&matchMedia('(prefers-color-scheme: dark)').matches;" \
  "disc=document.createElement('div');ring=document.createElement('div');var s=disc.style,q=ring.style;" \
  "s.position='fixed';s.left='50%';s.top='-44px';s.width=s.height='40px';s.marginLeft='-20px';s.borderRadius='50%';" \
  "s.background=dark?'#2c2c2e':'#fff';s.boxShadow='0 2px 8px rgba(0,0,0,.3)';s.zIndex='2147483647';s.pointerEvents='none';s.boxSizing='border-box';" \
  "q.width=q.height='20px';q.margin='10px';q.boxSizing='border-box';q.borderRadius='50%';" \
  "q.border='3px solid '+(dark?'#8ab4f8':'#1a73e8');q.borderTopColor='transparent';" \
  "disc.appendChild(ring);document.documentElement.appendChild(disc)}" \
  "function place(){if(!disc)make();disc.style.transform='translateY('+p+'px)';disc.style.opacity=Math.min(1,p/MARK);" \
  "ring.style.transform='rotate('+p*4+'deg)';ring.style.opacity=p>=MARK?1:.5}" \
  "function away(){y0=null;p=0;busy=false;if(disc){disc.remove();disc=ring=null}}" \
  "addEventListener('touchstart',function(e){if(busy)return;" \
  "if(e.touches.length!==1||!top(e.target)){y0=null;return}y0=e.touches[0].clientY;x0=e.touches[0].clientX;p=0},{passive:true});" \
  "addEventListener('touchmove',function(e){if(busy||y0===null)return;var dy=e.touches[0].clientY-y0,dx=e.touches[0].clientX-x0;" \
  "if(e.defaultPrevented||e.touches.length!==1||(!p&&(dy<=0||Math.abs(dx)>dy))||window.scrollY>0){away();return}" \
  "p=Math.max(0,Math.min(MAX,(dy-12)/2));place()},{passive:true});" \
  "function end(){if(busy||y0===null)return;y0=null;if(p<MARK){away();return}" \
  "busy=true;p=MARK;place();ring.style.opacity=1;" \
  "if(ring.animate)ring.animate([{transform:'rotate(0deg)'},{transform:'rotate(360deg)'}],{duration:700,iterations:Infinity});" \
  "setTimeout(away,15000);location.href='werb:refresh'}" \
  "addEventListener('touchend',end,{passive:true});addEventListener('touchcancel',away,{passive:true})})()"

# A link was followed. Web addresses stay in the web view; anything else
# (mailto:, tel:, a map, another app's own links) goes to the system.
def link_followed(jni, pages, view, request)
  url = java_string(java_object(request, "getUrl", "()Landroid/net/Uri;"))
  return false if web_address?(url)

  # The page was pulled down (PULL_SCRIPT): load it again, once.
  if url == "werb:refresh"
    if $pull_to_refresh && !$refreshing && java_yes?(request, "isForMainFrame", "()Z")
      $refreshing = true
      java_void($webview, "reload", "()V")
    end
    return true
  end

  object0(java_text(url))
  address = java_static("android/net/Uri", "parse", "(Ljava/lang/String;)Landroid/net/Uri;")
  object0(java_text("android.intent.action.VIEW"))
  object1(address)
  intent = java_new("android/content/Intent", "(Ljava/lang/String;Landroid/net/Uri;)V")
  object0(intent)
  call(Droid.jni_call_void($jni), $env, $activity_object, method_of($activity_object, "startActivity", "(Landroid/content/Intent;)V"), $arguments)
  toast("Nothing on this phone opens that link.") if java_checked
  true
end

# ── the spinner in the middle of the screen while a page loads ──

# A page is loading. Android's own spinner is made visible, but stays
# see-through for 0.3 s: a page that is there at once shows none. Not for
# the first page (the splash has its own progress), and not while the page
# was pulled down to load again (the disc at the top is spinning).
def loading_begun
  return if $spinning || !$loading || !$past_first || $refreshing || $spinner == nil

  $spinning = true
  number0(0) # 0.0, as the bits of a float
  java_void($spinner, "setAlpha", "(F)V")
  number0(0) # visible
  java_void($spinner, "setVisibility", "(I)V")
  appearing = java_object($spinner, "animate", "()Landroid/view/ViewPropertyAnimator;")
  number0(0x3f800000) # 1.0
  java_object(appearing, "alpha", "(F)Landroid/view/ViewPropertyAnimator;")
  number0(300)
  java_object(appearing, "setStartDelay", "(J)Landroid/view/ViewPropertyAnimator;")
  number0(120)
  java_object(appearing, "setDuration", "(J)Landroid/view/ViewPropertyAnimator;")
end

# Android tells of a page in two ways. How far it has loaded (werb.Asks)
# comes first, as soon as a link is followed or a form is sent; that the
# page has started (werb.Pages) only once the server has answered. Reaching
# 100 also ends the spinner, whatever else was or was not told.
def progress_changed(jni, asks, view, percent)
  percent >= 100 ? loading_over : loading_begun
end

def page_started(jni, pages, view, address, icon)
  loading_begun
end

# The page is there, or has failed, or was given up: no spinner, shown or still to come.
def loading_over
  return if $spinner == nil || !$spinning

  $spinning = false
  java_void(java_object($spinner, "animate", "()Landroid/view/ViewPropertyAnimator;"), "cancel", "()V")
  number0(8) # gone
  java_void($spinner, "setVisibility", "(I)V")
end

def page_finished(jni, pages, view, address)
  url = ruby_text(address)
  loading_over
  $past_first = true
  $refreshing = false
  remove_splash
  if $pull_to_refresh
    object0(java_text(PULL_SCRIPT))
    object1(nil)
    java_void(view, "evaluateJavascript", "(Ljava/lang/String;Landroid/webkit/ValueCallback;)V")
  end
  page_loaded(url)
end

# No network, or the server is away: say so, with a way to try again.
def page_failed(jni, pages, view, request, error)
  return unless java_yes?(request, "isForMainFrame", "()Z")

  loading_over
  $past_first = true
  $refreshing = false
  reason = java_string(java_object(error, "getDescription", "()Ljava/lang/CharSequence;"))
  note "page failed: #{reason}"
  remove_splash
  Desktop.load_html(unreachable_page(reason))
end

# The process that draws pages has ended (Android updated the web view, or
# was short of memory). Without an answer the whole app would be closed;
# instead the screen is made again.
def renderer_gone(jni, pages, view, detail)
  log("the web view's process ended: starting the screen again")
  java_void($activity_object, "recreate", "()V")
  true
end

# ── werb.Asks ──

# <input type=file>: Android's own chooser, whose answer comes to file_chosen.
def file_asked(jni, asks, view, reply, params)
  if $file_reply != nil
    object0(nil)
    java_void($file_reply, "onReceiveValue", "(Ljava/lang/Object;)V")
  end
  $file_reply = keep(reply)
  object0(java_object(params, "createIntent", "()Landroid/content/Intent;"))
  number1(4711)
  call(Droid.jni_call_void($jni), $env, $activity_object, method_of($activity_object, "startActivityForResult", "(Landroid/content/Intent;I)V"), $arguments)
  if java_checked
    object0(nil)
    java_void($file_reply, "onReceiveValue", "(Ljava/lang/Object;)V")
    $file_reply = nil
  end
  true
end

def file_chosen(jni, screen, request, result, data)
  return if request != 4711 || $file_reply == nil

  number0(result)
  object1(data)
  object0(java_static("android/webkit/WebChromeClient$FileChooserParams", "parseResult", "(ILandroid/content/Intent;)[Landroid/net/Uri;"))
  java_void($file_reply, "onReceiveValue", "(Ljava/lang/Object;)V")
  $file_reply = nil
end

def granted?(permission)
  object0(java_text(permission))
  java_number($activity_object, "checkSelfPermission", "(Ljava/lang/String;)I") == 0
end

# Asks the user for one or two Android permissions; the answer comes to permissions_answered.
def ask_user(first, second)
  count = second.empty? ? 1 : 2
  list = Droid.answer(call_with(Droid.jni_new_object_array($jni), $env, nil, java_class("java/lang/String"), nil, 2, count))
  call_with(Droid.jni_set_array_element($jni), $env, list, nil, java_text(first), 3, 0)
  call_with(Droid.jni_set_array_element($jni), $env, list, nil, java_text(second), 3, 1) if count == 2
  object0(list)
  number1(4712)
  java_void($activity_object, "requestPermissions", "([Ljava/lang/String;I)V")
end

# What a page's request for the camera or microphone needs from Android: "" when nothing is.
def needed_for(request, kind, permission)
  wanted = java_object(request, "getResources", "()[Ljava/lang/String;")
  count = Droid.answer_number(call(Droid.jni_array_length($jni), $env, wanted, nil, nil))
  found = ""
  index = 0
  while index < count
    found = permission if ruby_text(Droid.answer(call_with(Droid.jni_array_element($jni), $env, wanted, nil, nil, 3, index))) == kind
    index += 1
  end
  found
end

def answer_web_request(request)
  camera = needed_for(request, "android.webkit.resource.VIDEO_CAPTURE", "android.permission.CAMERA")
  microphone = needed_for(request, "android.webkit.resource.AUDIO_CAPTURE", "android.permission.RECORD_AUDIO")
  if (camera.empty? && microphone.empty?) || (!camera.empty? && !granted?(camera)) || (!microphone.empty? && !granted?(microphone))
    java_void(request, "deny", "()V")
  else
    object0(java_object(request, "getResources", "()[Ljava/lang/String;"))
    java_void(request, "grant", "([Ljava/lang/String;)V")
  end
end

# The page asks for the camera or the microphone (getUserMedia).
def web_asked(jni, asks, request)
  return java_void(request, "deny", "()V") unless own_page?(java_string(java_object(request, "getOrigin", "()Landroid/net/Uri;")))

  camera = needed_for(request, "android.webkit.resource.VIDEO_CAPTURE", "android.permission.CAMERA")
  microphone = needed_for(request, "android.webkit.resource.AUDIO_CAPTURE", "android.permission.RECORD_AUDIO")
  camera = "" if !camera.empty? && granted?(camera)
  microphone = "" if !microphone.empty? && granted?(microphone)
  return answer_web_request(request) if camera.empty? && microphone.empty?

  $web_request = keep(request)
  camera.empty? ? ask_user(microphone, "") : ask_user(camera, microphone)
end

def answer_position(reply, allowed)
  object0(java_text($position_origin))
  number1(allowed ? 1 : 0)
  Droid.set_number2($arguments, 0) # not remembered: asked again next time
  java_void(reply, "invoke", "(Ljava/lang/String;ZZ)V")
end

def position_granted? = granted?("android.permission.ACCESS_FINE_LOCATION") || granted?("android.permission.ACCESS_COARSE_LOCATION")

# The page asks where the phone is (navigator.geolocation).
def position_asked(jni, asks, origin, reply)
  $position_origin = ruby_text(origin)
  return answer_position(reply, false) unless own_page?($position_origin)
  return answer_position(reply, true) if position_granted?

  $position_reply = keep(reply)
  ask_user("android.permission.ACCESS_FINE_LOCATION", "android.permission.ACCESS_COARSE_LOCATION")
end

# The user has answered Android's question; pass the answer on to the page.
def permissions_answered(jni, screen, request, permissions, results)
  if $web_request != nil
    answer_web_request($web_request)
    $web_request = nil
  end
  if $position_reply != nil
    answer_position($position_reply, position_granted?)
    $position_reply = nil
  end
end

# ── werb.Downloads ──

# A link is a file to keep: Android's download manager fetches it into the
# Downloads folder, signed in as the page is (its cookies go along).
def download_asked(jni, downloads, address, agent, disposition, kind, length)
  loading_over # the link was a file, not a page
  url = ruby_text(address)
  return toast("This kind of link cannot be downloaded.") unless url.start_with?("http")

  object0(address)
  object0(java_static("android/net/Uri", "parse", "(Ljava/lang/String;)Landroid/net/Uri;"))
  request = java_new("android/app/DownloadManager$Request", "(Landroid/net/Uri;)V")
  header = "(Ljava/lang/String;Ljava/lang/String;)Landroid/app/DownloadManager$Request;"
  object0(address)
  cookies = java_object(java_static("android/webkit/CookieManager", "getInstance", "()Landroid/webkit/CookieManager;"), "getCookie", "(Ljava/lang/String;)Ljava/lang/String;")
  if cookies != nil
    object0(java_text("Cookie"))
    object1(cookies)
    java_object(request, "addRequestHeader", header)
  end
  if agent != nil
    object0(java_text("User-Agent"))
    object1(agent)
    java_object(request, "addRequestHeader", header)
  end
  object0(address)
  object1(disposition)
  object2(kind)
  name = java_static("android/webkit/URLUtil", "guessFileName", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;")
  object0(java_text("Download"))
  object1(name)
  java_object(request, "setDestinationInExternalPublicDir", header)
  number0(1) # shown while it runs and when it is done
  java_object(request, "setNotificationVisibility", "(I)Landroid/app/DownloadManager$Request;")
  object0(java_text("download"))
  manager = java_object($activity_object, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;")
  object0(request)
  failed = java_long(manager, "enqueue", "(Landroid/app/DownloadManager$Request;)J")
  toast(failed ? "The download could not be started." : "Downloading #{ruby_text(name)}")
end

# ── events of the screen ──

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

# The app goes to the background: write the cookies down, so that a login
# is still there the next time, however the app ends.
def activity_paused(activity, unused)
  java_void(java_static("android/webkit/CookieManager", "getInstance", "()Landroid/webkit/CookieManager;"), "flush", "()V")
end

def activity_destroyed(activity, unused)
  java_void($splash_view, "destroy", "()V") if $splash_view != nil
  $splash_view = nil
  java_void($webview, "destroy", "()V") if $webview != nil
  $webview = nil
  $file_reply = nil
  $web_request = nil
  $position_reply = nil
end

# Hands the native methods of the declared classes (lib/werb/dex.rb) to
# Android, each with the Ruby method that is its body. Once for the program.
def register_natives
  return if $registered

  $registered = true
  $screen_class = app_class("werb.Screen")
  $pages_class = app_class("werb.Pages")
  $asks_class = app_class("werb.Asks")
  $downloads_class = app_class("werb.Downloads")
  view = "Landroid/webkit/WebView;"
  request = "Landroid/webkit/WebResourceRequest;"
  register($screen_class, "onActivityResult", "(IILandroid/content/Intent;)V", Droid.pointer_at(Droid.result_address(method(:file_chosen), Droid.calloc(1, 8), nil)))
  register($screen_class, "onRequestPermissionsResult", "(I[Ljava/lang/String;[I)V", Droid.pointer_at(Droid.answer_address(method(:permissions_answered), Droid.calloc(1, 8), nil)))
  register($pages_class, "shouldOverrideUrlLoading", "(#{view}#{request})Z", Droid.pointer_at(Droid.question2_address(method(:link_followed), Droid.calloc(1, 8), nil)))
  register($pages_class, "onPageStarted", "(#{view}Ljava/lang/String;Landroid/graphics/Bitmap;)V", Droid.pointer_at(Droid.event3_address(method(:page_started), Droid.calloc(1, 8), nil)))
  register($pages_class, "onPageFinished", "(#{view}Ljava/lang/String;)V", Droid.pointer_at(Droid.event2_address(method(:page_finished), Droid.calloc(1, 8), nil)))
  register($pages_class, "onReceivedError", "(#{view}#{request}Landroid/webkit/WebResourceError;)V", Droid.pointer_at(Droid.event3_address(method(:page_failed), Droid.calloc(1, 8), nil)))
  register($pages_class, "onRenderProcessGone", "(#{view}Landroid/webkit/RenderProcessGoneDetail;)Z", Droid.pointer_at(Droid.question2_address(method(:renderer_gone), Droid.calloc(1, 8), nil)))
  register($asks_class, "onShowFileChooser", "(#{view}Landroid/webkit/ValueCallback;Landroid/webkit/WebChromeClient$FileChooserParams;)Z", Droid.pointer_at(Droid.question3_address(method(:file_asked), Droid.calloc(1, 8), nil)))
  register($asks_class, "onProgressChanged", "(#{view}I)V", Droid.pointer_at(Droid.progress_address(method(:progress_changed), Droid.calloc(1, 8), nil)))
  register($asks_class, "onPermissionRequest", "(Landroid/webkit/PermissionRequest;)V", Droid.pointer_at(Droid.event1_address(method(:web_asked), Droid.calloc(1, 8), nil)))
  register($asks_class, "onGeolocationPermissionsShowPrompt", "(Ljava/lang/String;Landroid/webkit/GeolocationPermissions$Callback;)V", Droid.pointer_at(Droid.event2_address(method(:position_asked), Droid.calloc(1, 8), nil)))
  register($downloads_class, "onDownloadStart", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;J)V", Droid.pointer_at(Droid.download_address(method(:download_asked), Droid.calloc(1, 8), nil)))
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
    made = java_new("android/webkit/WebView", "(Landroid/content/Context;)V")
    if made == nil
      # Android's web view is a separate package that can be missing for a
      # moment while it is being updated.
      toast("Android System WebView is not available right now. Please try again in a moment.")
      java_void($activity_object, "finish", "()V")
      return
    end
    $webview = keep(made)
    settings = java_object($webview, "getSettings", "()Landroid/webkit/WebSettings;")
    number0(1)
    java_void(settings, "setJavaScriptEnabled", "(Z)V")
    java_void(settings, "setDomStorageEnabled", "(Z)V")
    # The declared classes, whose methods are the Ruby ones above. (Android
    # shows alert() and confirm() by itself once any WebChromeClient is set.)
    object0(app_object($pages_class))
    java_void($webview, "setWebViewClient", "(Landroid/webkit/WebViewClient;)V")
    object0(app_object($asks_class))
    java_void($webview, "setWebChromeClient", "(Landroid/webkit/WebChromeClient;)V")
    object0(app_object($downloads_class))
    java_void($webview, "setDownloadListener", "(Landroid/webkit/DownloadListener;)V")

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
      status_bar = dark_color?(background) ? "light" : "dark" if status_bar.empty?
    end
    # With no colour asked for, the bars show the theme's: white, near-black in dark mode.
    status_bar = dark? ? "light" : "dark" if status_bar.empty?
    object0($webview)
    java_void(inner, "addView", "(Landroid/view/View;)V")
    # Over the page, in its middle: Android's own turning circle, in the
    # theme's colours (light or dark), unseen until a page takes its time
    # (page_started). It is not something to tap, so touches reach the page.
    $spinner = nil
    if $loading
      object0($activity_object)
      $spinner = keep(java_new("android/widget/ProgressBar", "(Landroid/content/Context;)V"))
      # Behind the ring, a disc of the mode's colour (white, or near black),
      # lifted a little, so that it shows on any page.
      disc = java_new("android/graphics/drawable/GradientDrawable", "()V")
      number0(1) # an oval
      java_void(disc, "setShape", "(I)V")
      number0(dark? ? 0xff2c2c2e : 0xffffffff)
      java_void(disc, "setColor", "(I)V")
      object0(disc)
      java_void($spinner, "setBackground", "(Landroid/graphics/drawable/Drawable;)V")
      number0(0x41400000) # 12.0, as the bits of a float
      java_void($spinner, "setElevation", "(F)V")
      number0(8) # gone
      java_void($spinner, "setVisibility", "(I)V")
      number0(0xfffffffe) # as large as it is
      number1(0xfffffffe)
      Droid.set_number2($arguments, 17) # in the middle
      place = java_new("android/widget/FrameLayout$LayoutParams", "(III)V")
      object0($spinner)
      object1(place)
      java_void(inner, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V")
    end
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
    if !status_bar.empty? && Droid.activity_sdk($activity) >= 30
      controller = java_object(window, "getInsetsController", "()Landroid/view/WindowInsetsController;")
      if status_bar == "hidden" && controller != nil
        number0(1) # the status bar, of the bars there are
        java_void(controller, "hide", "(I)V")
      end
      number0(status_bar == "dark" ? 24 : 0)
      number1(24)
      java_void(controller, "setSystemBarsAppearance", "(II)V") if controller != nil
    end

    note "window created"
  end

  def self.load_url(url)
    return if $webview == nil

    object0(java_text(url))
    java_void($webview, "loadUrl", "(Ljava/lang/String;)V")
  end

  # Shown under the app's own address, so that "Try again" and Back behave.
  def self.load_html(html)
    return if $webview == nil

    object0(java_text($app_url))
    object1(java_text(html))
    object2(java_text("text/html"))
    object3(java_text("utf-8"))
    object4(java_text($app_url))
    java_void($webview, "loadDataWithBaseURL", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V")
  end

  # A file's contents as base64 (for placing the icon inside the splash page).
  def self.file_base64(path) = [File.binread(path)].pack("m0")

  # app.mobile pull_to_refresh: true (see PULL_SCRIPT)
  def self.pull_to_refresh(wanted)
    $pull_to_refresh = wanted
  end

  # app.mobile loading: false
  def self.loading(wanted)
    $loading = wanted
  end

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
    $past_first = false
    $refreshing = false
    $spinning = false

    callbacks = Droid.activity_callbacks(activity)
    root = Droid.calloc(1, 8)
    Droid.on_input_created(callbacks, Droid.pointer_at(Droid.callback_address(method(:input_created), root, nil)))
    root = Droid.calloc(1, 8)
    Droid.on_input_destroyed(callbacks, Droid.pointer_at(Droid.callback_address(method(:input_destroyed), root, nil)))
    root = Droid.calloc(1, 8)
    Droid.on_destroy(callbacks, Droid.pointer_at(Droid.callback_address(method(:activity_destroyed), root, nil)))
    root = Droid.calloc(1, 8)
    Droid.on_pause(callbacks, Droid.pointer_at(Droid.callback_address(method(:activity_paused), root, nil)))
    register_natives
    start_app
    0
  end
end
