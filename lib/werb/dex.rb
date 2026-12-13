require "zlib"
require "digest"

module Werb
  # classes.dex, written here byte by byte. No Java or Kotlin is written or
  # compiled anywhere: this file only DECLARES classes, in the form Android
  # loads, whose methods are all "native", which means: implemented in the
  # app's native library. That library is werb's runtime, so the methods are
  # Ruby (shell/mobile_android.rb registers a Ruby method for each).
  #
  # Why they exist at all: Android hands some things only to a subclass of
  # its own Java classes: the file a user chose for an upload, a page asking
  # for the camera, a download, a link to another app, a page that failed to
  # load. Without these declarations a web view app cannot receive them.
  #
  # The only executable bytes in the file are each class's constructor, which
  # does what an empty Java constructor does: call the parent's constructor
  # and return (two Dalvik instructions, CONSTRUCTOR below).
  module Dex
    # What werb declares. Every method is native; `params` and `returns` are
    # Java type descriptors (Z boolean, I int, J long, V void, L…; a class).
    CLASSES = [
      # The app's screen. NativeActivity is Android's activity for apps whose
      # code is a native library; the two methods are how Android returns the
      # result of a file chooser and of a permission question.
      { name: "Lwerb/Screen;", parent: "Landroid/app/NativeActivity;", methods: [
        ["onActivityResult", %w[I I Landroid/content/Intent;], "V"],
        ["onRequestPermissionsResult", ["I", "[Ljava/lang/String;", "[I"], "V"]
      ] },
      # What the web view tells its owner about pages: a link was followed, a
      # page started, finished or failed, the process drawing the page died.
      { name: "Lwerb/Pages;", parent: "Landroid/webkit/WebViewClient;", methods: [
        ["shouldOverrideUrlLoading", %w[Landroid/webkit/WebView; Landroid/webkit/WebResourceRequest;], "Z"],
        ["onPageStarted", %w[Landroid/webkit/WebView; Ljava/lang/String; Landroid/graphics/Bitmap;], "V"],
        ["onPageFinished", %w[Landroid/webkit/WebView; Ljava/lang/String;], "V"],
        ["onReceivedError", %w[Landroid/webkit/WebView; Landroid/webkit/WebResourceRequest; Landroid/webkit/WebResourceError;], "V"],
        ["onRenderProcessGone", %w[Landroid/webkit/WebView; Landroid/webkit/RenderProcessGoneDetail;], "Z"]
      ] },
      # What a page asks of the app around it: a file to upload, the camera
      # or microphone, the phone's position. And how far a page has loaded:
      # the first word Android gives that a link was followed (onPageStarted
      # comes only when the server has answered).
      { name: "Lwerb/Asks;", parent: "Landroid/webkit/WebChromeClient;", methods: [
        ["onShowFileChooser", %w[Landroid/webkit/WebView; Landroid/webkit/ValueCallback; Landroid/webkit/WebChromeClient$FileChooserParams;], "Z"],
        ["onPermissionRequest", %w[Landroid/webkit/PermissionRequest;], "V"],
        ["onProgressChanged", %w[Landroid/webkit/WebView; I], "V"],
        ["onGeolocationPermissionsShowPrompt", %w[Ljava/lang/String; Landroid/webkit/GeolocationPermissions$Callback;], "V"]
      ] },
      # A link that is a file to keep rather than a page to show.
      { name: "Lwerb/Downloads;", parent: "Ljava/lang/Object;", interfaces: %w[Landroid/webkit/DownloadListener;], methods: [
        ["onDownloadStart", %w[Ljava/lang/String; Ljava/lang/String; Ljava/lang/String; Ljava/lang/String; J], "V"]
      ] }
    ].freeze

    PUBLIC, NATIVE, CONSTRUCTOR_FLAG = 0x1, 0x100, 0x10000

    module_function

    def uleb(number)
      bytes = []
      loop do
        byte = number & 0x7f
        number >>= 7
        bytes << (number.zero? ? byte : byte | 0x80)
        break if number.zero?
      end
      bytes.pack("C*")
    end

    def shorty(params, returns) = ([returns] + params).map { _1.start_with?("L", "[") ? "L" : _1 }.join

    # The file for these classes (see CLASSES for the shape).
    def write(classes = CLASSES)
      # Everything named anywhere: methods as [class, name, params, returns].
      methods = classes.flat_map do |c|
        [[c[:parent], "<init>", [], "V"], [c[:name], "<init>", [], "V"]] + c[:methods].map { |name, params, returns| [c[:name], name, params, returns] }
      end.uniq
      protos = methods.map { |_, _, params, returns| [returns, params] }.uniq
      types = (classes.flat_map { [_1[:name], _1[:parent], *_1[:interfaces]] } + protos.flat_map { |returns, params| [returns, *params] }).uniq
      strings = (types + methods.map { _1[1] } + protos.map { |returns, params| shorty(params, returns) }).uniq.sort
      # Android wants each table sorted: types by their text, signatures by
      # return type then parameters, methods by class, name, signature.
      types = types.sort_by { strings.index(_1) }
      type = ->(descriptor) { types.index(descriptor) }
      protos = protos.sort_by { |returns, params| [type.call(returns), params.map(&type)] }
      methods = methods.sort_by { |owner, name, params, returns| [type.call(owner), strings.index(name), protos.index([returns, params])] }
      method = ->(owner, name, params, returns) { methods.index([owner, name, params, returns]) }
      lists = (protos.map(&:last) + classes.map { _1[:interfaces] || [] }).reject(&:empty?).uniq

      header_size = 0x70
      strings_at = header_size
      types_at = strings_at + 4 * strings.size
      protos_at = types_at + 4 * types.size
      methods_at = protos_at + 12 * protos.size
      classes_at = methods_at + 8 * methods.size
      data_at = classes_at + 32 * classes.size

      data = "".b
      place = lambda do |bytes, align = 1|
        data << "\0".b * (-(data_at + data.bytesize) % align)
        at = data_at + data.bytesize
        data << bytes
        at
      end
      lists_at = lists.to_h { |list| [list, place.call([list.size].pack("V") + list.map(&type).pack("v*"), 4)] }
      first_list = lists_at.values.min
      # A constructor: call the parent's, return.  invoke-direct {v0}, parent.<init>()V; return-void
      codes_at = classes.to_h do |c|
        parent = method.call(c[:parent], "<init>", [], "V")
        [c[:name], place.call([1, 1, 1, 0, 0, 4, 0x1070, parent, 0x0000, 0x000e].pack("vvvvVVvvvv"), 4)]
      end
      strings_data_at = strings.map { |text| place.call(uleb(text.size) + text.b + "\0".b) }
      class_data_at = classes.to_h do |c|
        constructor = method.call(c[:name], "<init>", [], "V")
        natives = c[:methods].map { |name, params, returns| method.call(c[:name], name, params, returns) }.sort
        body = uleb(0) + uleb(0) + uleb(1) + uleb(natives.size) + uleb(constructor) + uleb(PUBLIC | CONSTRUCTOR_FLAG) + uleb(codes_at[c[:name]])
        previous = 0
        natives.each do |index|
          body << uleb(index - previous) << uleb(PUBLIC | NATIVE) << uleb(0)
          previous = index
        end
        [c[:name], place.call(body)]
      end
      # The map: where every kind of thing in the file is, in order.
      map_at = data_at + data.bytesize + (-(data_at + data.bytesize) % 4)
      sections = [[0x0000, 1, 0], [0x0001, strings.size, strings_at], [0x0002, types.size, types_at], [0x0003, protos.size, protos_at],
                  [0x0005, methods.size, methods_at], [0x0006, classes.size, classes_at]]
      sections << [0x1001, lists.size, first_list] unless lists.empty?
      sections += [[0x2001, classes.size, codes_at.values.min], [0x2002, strings.size, strings_data_at.min],
                   [0x2000, classes.size, class_data_at.values.min], [0x1000, 1, map_at]]
      place.call([sections.size].pack("V") + sections.map { |kind, count, at| [kind, 0, count, at].pack("vvVV") }.join, 4)

      body = strings_data_at.pack("V*") + types.map { strings.index(_1) }.pack("V*") +
             protos.map { |returns, params| [strings.index(shorty(params, returns)), type.call(returns), params.empty? ? 0 : lists_at[params]].pack("VVV") }.join +
             methods.map { |owner, name, params, returns| [type.call(owner), protos.index([returns, params]), strings.index(name)].pack("vvV") }.join +
             classes.map do |c|
               interfaces = c[:interfaces] || []
               [type.call(c[:name]), PUBLIC, type.call(c[:parent]), interfaces.empty? ? 0 : lists_at[interfaces], 0xffffffff, 0, class_data_at[c[:name]], 0].pack("V8")
             end.join + data
      size = header_size + body.bytesize
      rest = [size, header_size, 0x12345678, 0, 0, map_at, strings.size, strings_at, types.size, types_at, protos.size, protos_at, 0, 0,
              methods.size, methods_at, classes.size, classes_at, data.bytesize, data_at].pack("V*") + body
      signature = Digest::SHA1.digest(rest)
      "dex\n035\0".b + [Zlib.adler32(signature + rest)].pack("V") + signature + rest
    end
  end
end
