require "zlib"

module Werb
  # PNG images read, resized and written in plain Ruby, so that every icon and
  # launch image a phone needs can be made from the one in werb.rb on any
  # computer, with no image program installed.
  #
  # An image is its width, its height and its pixels: four bytes each, red,
  # green, blue and alpha, row after row.
  class Image
    SIGNATURE = "\x89PNG\r\n\x1a\n".b

    attr_reader :width, :height, :pixels

    def initialize(width, height, pixels)
      @width, @height, @pixels = width, height, pixels
    end

    # One colour everywhere. color: "#rrggbb", or nil for fully transparent.
    def self.solid(width, height, color)
      pixel = color ? (Image.rgb(color) + [255]).pack("C4") : "\0\0\0\0".b
      new(width, height, pixel * (width * height))
    end

    def self.rgb(color) = color.delete_prefix("#").scan(/../).map { _1.to_i(16) }

    # Reads a PNG: grey, colour or palette, with or without alpha, 8 or 16 bits
    # a channel (or fewer, for grey and palette images).
    def self.read(png)
      raise Error, "not a PNG image" unless png.byteslice(0, 8) == SIGNATURE

      header, palette, transparency, data, position = nil, nil, nil, "".b, 8
      while position < png.bytesize
        length, type = png.byteslice(position, 8).unpack("Na4")
        body = png.byteslice(position + 8, length)
        case type
        when "IHDR" then header = body.unpack("NNC5")
        when "PLTE" then palette = body.unpack("C*").each_slice(3).to_a
        when "tRNS" then transparency = body.unpack("C*")
        when "IDAT" then data << body
        end
        position += length + 12
      end
      width, height, depth, kind, _, _, interlace = header
      raise Error, "interlaced PNG images are not read: save the image without interlacing" unless interlace.zero?

      channels = { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4 }.fetch(kind) { raise Error, "unknown kind of PNG image" }
      step = [channels * depth / 8, 1].max # bytes between a byte and the one "to its left"
      stride = (width * channels * depth + 7) / 8
      rows = unfilter(Zlib::Inflate.inflate(data), height, stride, step)
      pixels = "".b
      rows.each do |row|
        values = samples(row, depth, width * channels)
        pixels << case kind
                  when 6 then values.pack("C*")
                  when 2 then values.each_slice(3).flat_map { |r, g, b| [r, g, b, 255] }.pack("C*")
                  when 0 then values.flat_map { |v| g = v * 255 / ((1 << [depth, 8].min) - 1); [g, g, g, 255] }.pack("C*")
                  when 4 then values.each_slice(2).flat_map { |g, a| [g, g, g, a] }.pack("C*")
                  when 3 then values.flat_map { |index| palette.fetch(index) + [transparency ? (transparency[index] || 255) : 255] }.pack("C*")
                  end
      end
      new(width, height, pixels)
    end

    # The samples of one row as numbers from 0 to 255 (palette indexes as they are).
    def self.samples(row, depth, count)
      case depth
      when 8 then row
      when 16 then row.each_slice(2).map(&:first)
      else
        bits = row.flat_map { |byte| (8 / depth).times.map { |i| (byte >> (8 - depth * (i + 1))) & ((1 << depth) - 1) } }
        bits.first(count)
      end
    end

    # Undoes PNG's per-row filters; answers the rows as arrays of bytes.
    def self.unfilter(raw, height, stride, step)
      previous = Array.new(stride, 0)
      Array.new(height) do |y|
        filter = raw.getbyte(y * (stride + 1))
        row = raw.byteslice(y * (stride + 1) + 1, stride).unpack("C*")
        case filter
        when 1 then (step...stride).each { |i| row[i] = (row[i] + row[i - step]) & 255 }
        when 2 then stride.times { |i| row[i] = (row[i] + previous[i]) & 255 }
        when 3 then stride.times { |i| row[i] = (row[i] + (((i >= step ? row[i - step] : 0) + previous[i]) >> 1)) & 255 }
        when 4
          stride.times do |i|
            left = i >= step ? row[i - step] : 0
            up = previous[i]
            corner = i >= step ? previous[i - step] : 0
            guess = left + up - corner
            near_left, near_up, near_corner = (guess - left).abs, (guess - up).abs, (guess - corner).abs
            best = if near_left <= near_up && near_left <= near_corner then left
                   elsif near_up <= near_corner then up
                   else corner
                   end
            row[i] = (row[i] + best) & 255
          end
        end
        previous = row
      end
    end

    def square? = width == height

    # True when no pixel is see-through at all.
    def opaque? = (3...pixels.bytesize).step(4).all? { pixels.getbyte(_1) == 255 }

    # The image at another size. Every new pixel is the average of the area it
    # covers in the old one, weighted by how see-through each part is, so
    # edges stay clean and nothing bleeds in from transparent pixels.
    def resize(new_width, new_height = new_width)
      return self if new_width == width && new_height == height

      # Halving is cheap; do it while the image is more than twice too large.
      source = self
      source = source.half while source.width >= new_width * 2 && source.height >= new_height * 2 && source.width.even? && source.height.even?
      return source if new_width == source.width && new_height == source.height

      columns = Image.spans(source.width, new_width)
      lines = Image.spans(source.height, new_height)
      # Across: each row of the source becomes a row of new_width pixels, alpha multiplied in.
      narrow = Array.new(source.height) do |y|
        row = source.pixels.byteslice(y * source.width * 4, source.width * 4).unpack("C*")
        out = Array.new(new_width * 4, 0.0)
        columns.each_with_index do |(first, weights), x|
          red = green = blue = alpha = 0.0
          weights.each_with_index do |weight, offset|
            at = (first + offset) * 4
            covered = row[at + 3] * weight
            red += row[at] * covered
            green += row[at + 1] * covered
            blue += row[at + 2] * covered
            alpha += covered
          end
          at = x * 4
          out[at], out[at + 1], out[at + 2], out[at + 3] = red, green, blue, alpha
        end
        out
      end
      # Down: the same over the rows, then the alpha is divided out again.
      pixels = "".b
      lines.each do |first, weights|
        sum = Array.new(new_width * 4, 0.0)
        weights.each_with_index do |weight, offset|
          row = narrow[first + offset]
          (new_width * 4).times { |i| sum[i] += row[i] * weight }
        end
        bytes = Array.new(new_width * 4)
        new_width.times do |x|
          at = x * 4
          alpha = sum[at + 3]
          if alpha < 0.5
            bytes[at] = bytes[at + 1] = bytes[at + 2] = bytes[at + 3] = 0
          else
            bytes[at] = [(sum[at] / alpha).round, 255].min
            bytes[at + 1] = [(sum[at + 1] / alpha).round, 255].min
            bytes[at + 2] = [(sum[at + 2] / alpha).round, 255].min
            bytes[at + 3] = [alpha.round, 255].min
          end
        end
        pixels << bytes.pack("C*")
      end
      Image.new(new_width, new_height, pixels)
    end

    # For each new pixel along one side: the first old pixel it covers and how
    # much of each one (the amounts add up to 1).
    def self.spans(old, new)
      scale = old.to_f / new
      Array.new(new) do |i|
        from, to = i * scale, (i + 1) * scale
        first, last = from.floor, [to.ceil, old].min - 1
        weights = (first..last).map { |j| ([to, j + 1].min - [from, j].max) / scale }
        [first, weights]
      end
    end

    # Half the size each way: every new pixel is the average of four.
    def half
      return @half if @half

      new_width, new_height = width / 2, height / 2
      out = "".b
      new_height.times do |y|
        upper = pixels.byteslice(y * 2 * width * 4, width * 4).unpack("C*")
        lower = pixels.byteslice((y * 2 + 1) * width * 4, width * 4).unpack("C*")
        row = Array.new(new_width * 4)
        new_width.times do |x|
          a, b, at = x * 8, x * 8 + 4, x * 4
          a1, a2, a3, a4 = upper[a + 3], upper[b + 3], lower[a + 3], lower[b + 3]
          alpha = a1 + a2 + a3 + a4
          if alpha.zero?
            row[at] = row[at + 1] = row[at + 2] = row[at + 3] = 0
          else
            row[at] = (upper[a] * a1 + upper[b] * a2 + lower[a] * a3 + lower[b] * a4 + alpha / 2) / alpha
            row[at + 1] = (upper[a + 1] * a1 + upper[b + 1] * a2 + lower[a + 1] * a3 + lower[b + 1] * a4 + alpha / 2) / alpha
            row[at + 2] = (upper[a + 2] * a1 + upper[b + 2] * a2 + lower[a + 2] * a3 + lower[b + 2] * a4 + alpha / 2) / alpha
            row[at + 3] = (alpha + 2) / 4
          end
        end
        out << row.pack("C*")
      end
      @half = Image.new(new_width, new_height, out)
    end

    # The image in the middle of a larger one: transparent around it, or
    # `color` everywhere behind it.
    def centered_on(canvas_width, canvas_height = canvas_width, color: nil)
      inner = color ? over(color) : self
      left, top = (canvas_width - width) / 2, (canvas_height - height) / 2
      blank = color ? (Image.rgb(color) + [255]).pack("C4") : "\0\0\0\0".b
      out = blank * (canvas_width * top)
      height.times do |y|
        out << blank * left << inner.pixels.byteslice(y * width * 4, width * 4) << blank * (canvas_width - width - left)
      end
      out << blank * (canvas_width * (canvas_height - height - top))
      Image.new(canvas_width, canvas_height, out)
    end

    # The image laid over a colour: nothing see-through is left.
    def over(color)
      red, green, blue = Image.rgb(color)
      solid = [red, green, blue, 255].pack("C4")
      out = "".b
      height.times do |y|
        line = pixels.byteslice(y * width * 4, width * 4)
        next out << solid * width if line.count("\0") == line.bytesize # an empty row, common around a centred image

        row = line.unpack("C*")
        (0...row.size).step(4) do |at|
          alpha = row[at + 3]
          next if alpha == 255

          row[at] = (row[at] * alpha + red * (255 - alpha) + 127) / 255
          row[at + 1] = (row[at + 1] * alpha + green * (255 - alpha) + 127) / 255
          row[at + 2] = (row[at + 2] * alpha + blue * (255 - alpha) + 127) / 255
          row[at + 3] = 255
        end
        out << row.pack("C*")
      end
      Image.new(width, height, out)
    end

    # The image with its corners rounded off, as the splash page shows it:
    # `part` of the width is the radius (22 of 96 pixels there).
    def rounded(part = 22.0 / 96)
      radius = width * part
      bytes = pixels.unpack("C*")
      limit = radius.ceil
      [[0, 0], [width - limit, 0], [0, height - limit], [width - limit, height - limit]].each_with_index do |(left, top), corner|
        center_x = corner.even? ? radius : width - radius
        center_y = corner < 2 ? radius : height - radius
        limit.times do |dy|
          limit.times do |dx|
            x, y = left + dx, top + dy
            # How much of the pixel lies inside the circle, from 16 points in it.
            inside = 0
            4.times { |i| 4.times { |j| inside += 1 if (x + (i + 0.5) / 4 - center_x)**2 + (y + (j + 0.5) / 4 - center_y)**2 <= radius * radius } }
            outer = corner.even? ? x + 1 <= center_x : x >= center_x
            outer &&= corner < 2 ? y + 1 <= center_y : y >= center_y
            next unless outer && inside < 16

            at = (y * width + x) * 4 + 3
            bytes[at] = bytes[at] * inside / 16
          end
        end
      end
      Image.new(width, height, bytes.pack("C*"))
    end

    # Only the shape: every pixel white, as see-through as it was (what
    # Android tints for "themed" icons).
    def silhouette
      bytes = pixels.unpack("C*")
      (0...bytes.size).step(4) { |at| bytes[at] = bytes[at + 1] = bytes[at + 2] = 255 }
      Image.new(width, height, bytes.pack("C*"))
    end

    # The colour of the pixel at (x, y) as "#rrggbb", and how solid it is (0 to 255).
    def at(x, y)
      red, green, blue, alpha = pixels.byteslice((y * width + x) * 4, 4).unpack("C4")
      [format("#%02x%02x%02x", red, green, blue), alpha]
    end

    # The image as a PNG. alpha: false writes it without transparency (the
    # image should have been laid `over` a colour first).
    def to_png(alpha: true)
      rows = "".b
      height.times do |y|
        row = pixels.byteslice(y * width * 4, width * 4)
        row = row.gsub(/(...)./mn, '\1') unless alpha # every fourth byte, the alpha, left out
        rows << "\0".b << row
      end
      chunk = ->(type, data) { [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N") }
      SIGNATURE + chunk.call("IHDR".b, [width, height, 8, alpha ? 6 : 2, 0, 0, 0].pack("NNC5")) +
        chunk.call("IDAT".b, Zlib::Deflate.deflate(rows, Zlib::BEST_COMPRESSION)) + chunk.call("IEND".b, "".b)
    end
  end
end
