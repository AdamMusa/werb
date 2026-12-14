require "openssl"
require "digest"

module Werb
  # An Android App Bundle (.aab), the form Google Play takes new apps in,
  # written in plain Ruby. It holds what the .apk holds, with the manifest
  # and the resource table in Google's "protocol buffers" encoding instead
  # of Android's binary one; Play makes the .apk files for each phone from
  # it. Signed the way Play asks: as a .jar is (a list of every file's
  # digest, signed).
  module AppBundle
    module_function

    # ── protocol buffers: a field is its number, a kind, and the value ──

    def varint(number)
      number &= 0xffff_ffff_ffff_ffff
      bytes = []
      loop do
        byte = number & 0x7f
        number >>= 7
        bytes << (number.zero? ? byte : byte | 0x80)
        break if number.zero?
      end
      bytes.pack("C*")
    end

    def number(field, value) = varint(field << 3) + varint(value)
    def bytes(field, value) = varint((field << 3) | 2) + varint(value.bytesize) + value.b

    # A value of a manifest attribute or a resource, as an "Item".
    def item(value)
      case value
      when Android::Reference then bytes(1, number(2, value.id))
      when true, false then bytes(7, number(8, value ? 1 : 0))
      when Integer then bytes(7, value > 0xffff ? number(7, value) : number(6, value))
      end
    end

    # The same tree Android.binary_xml takes, as the bundle wants it.
    def xml(root)
      element = lambda do |(name, attributes, children), top|
        body = top ? bytes(1, bytes(1, "android") + bytes(2, Android::NAMESPACE)) : "".b
        body << bytes(3, name)
        attributes.sort_by { |key, _| [Android::ATTRIBUTES[key] || 0xffffffff, key] }.each do |key, value|
          known = Android::ATTRIBUTES[key]
          attribute = (known ? bytes(1, Android::NAMESPACE) : "".b) + bytes(2, key)
          attribute << bytes(3, value.to_s) if value.is_a?(String)
          attribute << number(5, known) if known
          attribute << bytes(6, item(value)) unless value.is_a?(String)
          body << bytes(4, attribute)
        end
        children.each { |child| body << bytes(5, bytes(1, element.call(child, false))) }
        body
      end
      bytes(1, element.call(root, true))
    end

    # The same resources Android.resource_table takes, as the bundle wants them.
    def resource_table(package, resources)
      types = resources.keys.sort.each_with_index.map do |type, type_index|
        entries = resources[type].each_with_index.map do |(name, by_config), entry_index|
          values = by_config.map do |config, value|
            described = (config[:night] ? number(17, 1) : "".b) + (config[:density] ? number(18, config[:density]) : "".b) + (config[:sdk] ? number(24, config[:sdk]) : "".b)
            encoded = case value
                      when Android::Style
                        style = bytes(1, number(2, value.parent)) + value.items.sort.map { |key, set| bytes(3, bytes(3, number(2, key)) + bytes(4, item(set))) }.join
                        bytes(5, bytes(2, style))
                      when String then bytes(4, bytes(5, bytes(1, value) + number(2, value.end_with?(".xml") ? 3 : 1))) # a file: a PNG, or XML in this encoding
                      when Integer then bytes(4, bytes(7, number(9, value)))                                           # a colour
                      else bytes(4, item(value))
                      end
            bytes(6, bytes(1, described) + bytes(2, encoded))
          end
          bytes(3, bytes(1, number(1, entry_index)) + bytes(2, name) + values.join)
        end
        bytes(3, bytes(1, number(1, type_index + 1)) + bytes(2, type) + entries.join)
      end
      bytes(2, bytes(1, number(1, 0x7f)) + bytes(2, package) + types.join)
    end

    # Which processor each folder of libraries is for (3: arm64-v8a, 5: x86_64).
    def native_libraries(abis)
      abis.map { |abi| bytes(1, bytes(1, "lib/#{abi}") + bytes(2, bytes(1, bytes(1, number(1, { "arm64-v8a" => 3, "x86_64" => 5 }.fetch(abi)))))) }.join
    end

    # ── the signature of a .jar ──

    # "Name: value", cut into lines of at most 72 bytes as .jar files want them.
    def line(text)
      text.b.scan(/.{1,70}/mn).join("\r\n ") + "\r\n"
    end

    # The three files that sign the others: the list of digests, the digest
    # of that list, and the signature (PKCS #7) of the latter.
    def signature(entries, key, certificate)
      sections = entries.map { |name, data, _| line("Name: #{name}") + line("SHA-256-Digest: #{[Digest::SHA256.digest(data)].pack("m0")}") + "\r\n" }
      manifest = "Manifest-Version: 1.0\r\nCreated-By: werb\r\n\r\n" + sections.join
      signed = "Signature-Version: 1.0\r\nCreated-By: werb\r\nSHA-256-Digest-Manifest: #{[Digest::SHA256.digest(manifest)].pack("m0")}\r\n\r\n" +
               entries.zip(sections).map { |(name, _, _), section| line("Name: #{name}") + line("SHA-256-Digest: #{[Digest::SHA256.digest(section)].pack("m0")}") + "\r\n" }.join
      flags = OpenSSL::PKCS7::DETACHED | OpenSSL::PKCS7::BINARY | OpenSSL::PKCS7::NOATTR
      [["META-INF/MANIFEST.MF", manifest.b, nil], ["META-INF/WERB.SF", signed.b, nil],
       ["META-INF/WERB.RSA", OpenSSL::PKCS7.sign(certificate, key, signed, [], flags).to_der, nil]]
    end

    # The bundle, from the parts of the app (see Android#parts).
    def write(package:, manifest:, resources:, files:, key:, certificate:)
      entries = [["BundleConfig.pb", bytes(1, bytes(2, "1.18.3")), nil], # made as bundletool 1.18.3 makes them
                 ["base/manifest/AndroidManifest.xml", xml(manifest), nil],
                 ["base/resources.pb", resource_table(package, resources), nil]]
      files.each do |path, data|
        data = xml(data) if data.is_a?(Array) # an XML file, as its tree
        entries << [path.start_with?("classes") ? "base/dex/#{path}" : "base/#{path}", data, nil]
      end
      abis = files.filter_map { |path, _| path[%r{\Alib/([^/]+)/}, 1] }.uniq
      entries << ["base/native.pb", native_libraries(abis), nil]
      entries << ["base/assets.pb", bytes(1, bytes(1, "assets") + bytes(2, "")), nil]
      entries += signature(entries, key, certificate)
      Android.zip(entries).join
    end
  end
end
