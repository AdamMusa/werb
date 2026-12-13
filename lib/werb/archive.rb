require "zlib"
require "rubygems/package"

module Werb
  # Archives and icon files written in plain Ruby, so that an app for any
  # system can be packaged on any other with nothing installed but Ruby.
  module Archive
    module_function

    def files_in(folder)
      Dir.glob(File.join(folder, "**", "*"), File::FNM_DOTMATCH).select { File.file?(_1) }.sort
    end

    # A .zip of `folder` (kept as the top-level entry), with Unix permissions.
    def zip(folder, destination)
      base = File.dirname(folder) + "/"
      now = Time.now
      time = (now.hour << 11) | (now.min << 5) | (now.sec / 2)
      date = ((now.year - 1980) << 9) | (now.month << 5) | now.day
      central = "".b
      offset = 0
      File.open(destination, "wb") do |out|
        entries = files_in(folder)
        entries.each do |path|
          name = path.delete_prefix(base).b
          data = File.binread(path)
          deflate = Zlib::Deflate.new(Zlib::BEST_COMPRESSION, -Zlib::MAX_WBITS)
          packed = deflate.deflate(data, Zlib::FINISH)
          deflate.close
          sizes = [Zlib.crc32(data), packed.bytesize, data.bytesize, name.bytesize]
          local = [0x04034b50, 20, 0x0800, 8, time, date, *sizes, 0].pack("VvvvvvVVVvv")
          out.write(local, name, packed)
          unix_mode = (0o100000 | (File.stat(path).mode & 0o777)) << 16
          central << [0x02014b50, 0x031e, 20, 0x0800, 8, time, date, *sizes, 0, 0, 0, 0, unix_mode, offset].pack("VvvvvvvVVVvvvvvVV") << name
          offset += local.bytesize + name.bytesize + packed.bytesize
        end
        out.write(central, [0x06054b50, 0, 0, entries.size, entries.size, central.bytesize, offset, 0].pack("VvvvvVVv"))
      end
      destination
    end

    # A .tar.gz of `folder` (kept as the top-level entry), with Unix permissions.
    def tar_gz(folder, destination)
      base = File.dirname(folder) + "/"
      Zlib::GzipWriter.open(destination, Zlib::BEST_COMPRESSION) do |gzip|
        Gem::Package::TarWriter.new(gzip) do |tar|
          files_in(folder).each do |path|
            data = File.binread(path)
            tar.add_file_simple(path.delete_prefix(base), File.stat(path).mode & 0o777, data.bytesize) { _1.write(data) }
          end
        end
      end
      destination
    end

    # Width and height of a PNG, read from its header.
    def png_size(png)
      png.byteslice(0, 8) == "\x89PNG\r\n\x1a\n".b ? png.byteslice(16, 8).unpack("NN") : nil
    end

    # A Windows .ico holding the PNG as it is (Windows Vista and later read these).
    def ico(png)
      width, height = png_size(png)
      return nil unless width && width <= 256 && height <= 256

      [0, 1, 1].pack("vvv") + [width % 256, height % 256, 0, 0, 1, 32, png.bytesize, 22].pack("CCCCvvVV") + png
    end

    ICNS_TYPES = { 16 => "icp4", 32 => "icp5", 64 => "icp6", 128 => "ic07", 256 => "ic08", 512 => "ic09", 1024 => "ic10" }.freeze

    # A macOS .icns holding the PNG as it is. Works without macOS tools, but
    # only when the image is square and one of the standard sizes.
    def icns(png)
      width, height = png_size(png)
      type = ICNS_TYPES[width] if width == height
      return nil unless type

      entry = type.b + [png.bytesize + 8].pack("N") + png
      "icns".b + [entry.bytesize + 8].pack("N") + entry
    end
  end
end
