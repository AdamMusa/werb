require "fileutils"
require "open3"
require "rbconfig"

module Werb
  # Puts the web app itself inside the package (app.bundle): its files, its
  # gems, and the Ruby that is running this command, made able to run from
  # wherever the app is installed. Beside the runtime it lays out:
  #
  #   app/            the app's files, with its gems in app/vendor/bundle
  #   ruby/bin/ruby   this computer's Ruby
  #   ruby/lib/       Ruby's library, and the shared libraries Ruby and the gems load
  #   werb_boot.rb    starts the server (lib/werb/bundle/boot.rb)
  #
  # Nothing is downloaded but the app's gems, and nothing is installed outside
  # the build folder.
  class Bundle
    SOURCES = File.join(__dir__, "bundle")

    # Libraries every Linux system has: the C library's own family and the
    # loader. Everything else a program names is copied into the package.
    LINUX_SYSTEM = /\A(linux-vdso|linux-gate|ld-linux|ld-musl|libc|libm|libdl|libpthread|librt|libresolv|libutil|libnsl|libanl|libBrokenLocale)[.-]/

    # Gems that look for a library on the computer only when they run. werb
    # follows what a gem is linked to, and cannot see these.
    OPENED_AT_RUN_TIME = { "ruby-vips" => "libvips", "mini_magick" => "ImageMagick", "rmagick" => "ImageMagick" }.freeze

    # What the developer should know about this app's gems, one line each.
    def self.notes(root)
      lock = File.join(root, "Gemfile.lock")
      gems = File.file?(lock) ? File.binread(lock) : ""
      OPENED_AT_RUN_TIME.select { |gem, _| gems.match?(/^    #{Regexp.escape(gem)} /) }.map do |gem, library|
        "#{gem} looks for #{library} on the user's computer when it runs; #{library} is not in the package."
      end
    end

    def initialize(config, platform:, cache:, skip: [], log: nil)
      @config, @platform, @cache, @skip, @log = config, platform, cache, skip, log
    end

    # A bundled app carries this computer's Ruby and gems compiled here.
    def self.check_host!(platform)
      return if platform == Werb.platform

      raise Error, "A bundled app carries the Ruby and the compiled gems of the computer that builds it, so #{platform} is built on #{platform} " \
                   "(this is #{Werb.platform}). Build it there, or in CI on each system."
    end

    # Fills `folder` (where desktop.conf goes) and answers the settings the
    # runtime needs to start the server.
    def install(folder)
      Bundle.check_host!(@platform)
      @folder = folder
      @app, @ruby = File.join(folder, "app"), File.join(folder, "ruby")
      step("Copying the app") { copy_app }
      step("Installing its gems") { install_gems }
      step("Preparing its assets") { precompile_assets } if rails_assets?
      FileUtils.rm_rf(%w[tmp log .bundle].map { File.join(@app, _1) })
      # A Rails server makes these folders when it starts; inside an installed app it cannot.
      %w[tmp/pids tmp/cache tmp/sockets log].each do |name|
        FileUtils.mkdir_p(File.join(@app, name))
        File.write(File.join(@app, name, ".keep"), "")
      end
      # Puma's restart plugin (in a new Rails app's config) makes this file when
      # it is missing, which an installed app does not allow and a signed one
      # does not survive.
      File.write(File.join(@app, "tmp/restart.txt"), "")
      step("Copying Ruby #{RUBY_VERSION}") { copy_ruby }
      step("Making it run from anywhere") { relocate }
      FileUtils.cp(File.join(SOURCES, "boot.rb"), File.join(folder, "werb_boot.rb"))
      { "bundle" => "on", "identifier" => @config.identifier, "version" => @config.version,
        "server" => @config.bundle_server, "setup" => @config.setup,
        "bundle.without" => @config.bundle_without.join(":"),
        "ruby.lib" => library_folders[0], "ruby.arch" => library_folders[1] }.compact
        .merge(@config.bundle_environment.transform_keys { "env.#{_1}" })
    end

    # The app's own files, without what the ignore list names.
    def copy_app
      ignore = @config.bundle_ignore
      Bundle.copy_tree(@config.root, @app) do |relative, path|
        @config.bundle_ignores?(relative, ignore) || @skip.any? { path == _1 || path.start_with?("#{_1}/") }
      end
    end

    # Copies a folder, following links so that the copy stands alone. The
    # block answers true for what to leave out.
    def self.copy_tree(source, destination, relative = "", &skip)
      FileUtils.mkdir_p(destination)
      Dir.children(source).sort.each do |name|
        from, to, inside = File.join(source, name), File.join(destination, name), relative.empty? ? name : "#{relative}/#{name}"
        # debugging symbols (.dSYM) are of no use to the app; a link to nothing cannot be copied
        next if name.end_with?(".dSYM") || skip&.call(inside, from) || !File.exist?(from)

        if File.directory?(from)
          copy_tree(from, to, inside, &skip)
        elsif File.file?(from)
          FileUtils.cp(from, to)
          File.chmod((File.stat(from).mode & 0o777) | 0o600, to)
        end
      end
    end

    # The gems named by Gemfile.lock, installed for this system into the build
    # folder and copied into the app. Nothing is installed on the computer itself.
    def install_gems
      FileUtils.mkdir_p(@cache)
      bundler("install", "--jobs", "4", "BUNDLE_PATH" => @cache)
      bundler("clean", "--force", "BUNDLE_PATH" => @cache)
      vendor = File.join(@app, "vendor/bundle")
      Bundle.copy_tree(@cache, vendor) do |relative, _|
        # downloaded .gem files, generated documentation, and what compiling left behind
        relative.match?(%r{\Aruby/[^/]+/(cache|doc)\z}) || relative.end_with?(".o", "/mkmf.log", "/gem_make.out") || relative.match?(%r{/ext/.*/tmp\z})
      end
      # A command installed by a gem names the developer's Ruby on its first
      # line; "env ruby" is the one Bundler will run inside the bundled Ruby.
      Dir[File.join(vendor, "ruby/*/bin/*"), File.join(vendor, "ruby/*/gems/*/{bin,exe}/*")].select { File.file?(_1) }.each do |script|
        text = File.binread(script)
        File.binwrite(script, text.sub(/\A#!.*ruby.*$/, "#!/usr/bin/env ruby")) if text.match?(/\A#!.*ruby/)
      end
    end

    # Runs Bundler on the copy of the app, never on the developer's folder.
    def bundler(*arguments, **settings)
      run([RbConfig.ruby, Gem.bin_path("bundler", "bundle"), *arguments],
          { "BUNDLE_WITHOUT" => @config.bundle_without.join(":"), "BUNDLE_VERSION" => "system" }.merge(settings), "bundle #{arguments.first}")
    end

    def rails_assets?
      File.file?(File.join(@app, "bin/rails")) && File.directory?(File.join(@app, "app/assets")) && File.binread(File.join(@app, "Gemfile.lock")).match?(/^    (propshaft|sprockets-rails|sprockets) /)
    end

    # A Rails app serves compiled assets in production; they are compiled in
    # the copy, with the gems just installed.
    def precompile_assets
      modules = File.join(@config.root, "node_modules")
      File.symlink(modules, File.join(@app, "node_modules")) if File.directory?(modules)
      run([RbConfig.ruby, "bin/rails", "assets:precompile"],
          { "BUNDLE_PATH" => File.join(@app, "vendor/bundle"), "BUNDLE_WITHOUT" => @config.bundle_without.join(":"), "BUNDLE_VERSION" => "system",
            "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1" }, "bin/rails assets:precompile")
    ensure
      FileUtils.rm_f(File.join(@app, "node_modules"))
    end

    def ruby_version = RbConfig::CONFIG["ruby_version"]
    def windows? = @platform.start_with?("windows")

    # Ruby's library as the runtime names it in RUBYLIB, inside ruby/.
    def library_folders = ["lib/ruby/#{ruby_version}", "lib/ruby/#{ruby_version}/#{RbConfig::CONFIG["arch"]}"]

    # The Ruby running this command: its program, its library, and the list of
    # gems that are part of it. Laid out as Ruby lays itself out, so that it
    # finds its own place from the library's (rbconfig.rb works that out).
    def copy_ruby
      config = RbConfig::CONFIG
      raise Error, "This Ruby (#{RbConfig.ruby}) keeps its library where werb does not expect it, so it cannot be bundled. Use a Ruby from rbenv, asdf, mise, Homebrew or RubyInstaller." unless File.file?(File.join(config["rubylibdir"], "rubygems.rb")) && File.file?(File.join(config["archdir"], "rbconfig.rb"))

      bin = File.join(@ruby, "bin")
      FileUtils.mkdir_p(bin)
      if windows?
        # Ruby for Windows keeps the libraries it loads beside its programs.
        Dir[File.join(config["bindir"], "*.{exe,dll}")].select { File.basename(_1).match?(/\Aruby|\.dll\z/i) }.each { FileUtils.cp(_1, bin) }
        builtin = File.join(config["bindir"], "ruby_builtin_dlls")
        Bundle.copy_tree(builtin, File.join(bin, "ruby_builtin_dlls")) if File.directory?(builtin)
      else
        FileUtils.cp(RbConfig.ruby, File.join(bin, "ruby"))
        File.chmod(0o755, File.join(bin, "ruby"))
      end
      # `bundle` as a file the bundled Ruby can run (werb_boot.rb runs it for "bundle exec …").
      File.write(File.join(bin, "bundle"), "#!/usr/bin/env ruby\nrequire \"rubygems\"\nload Gem.bin_path(\"bundler\", \"bundle\")\n")

      library = File.join(@ruby, library_folders[0])
      Bundle.copy_tree(config["rubylibdir"], library) { |relative, _| relative.end_with?(".a", ".o") }
      # RubyGems settings of the developer's own installation (Homebrew's, a
      # distribution's) name its folders, which do not exist elsewhere. An
      # empty file stands in, so that the bundled Ruby looks for no other.
      # (Ruby for Windows needs its own: it is written to run from any folder.)
      unless windows?
        FileUtils.mkdir_p(File.join(library, "rubygems/defaults"))
        File.write(File.join(library, "rubygems/defaults/operating_system.rb"), "# Left empty by werb: this Ruby lives inside an app.\n")
      end
      architecture = File.join(@ruby, library_folders[1])
      Bundle.copy_tree(config["archdir"], architecture) { |relative, _| relative.end_with?(".a", ".o") } unless File.file?(File.join(architecture, "rbconfig.rb"))
      # Ruby for Windows keeps a part of itself in site_ruby.
      site = config["sitedir"]
      Bundle.copy_tree(site, File.join(@ruby, "lib/ruby/site_ruby")) if windows? && site && File.directory?(site)
      # The gems that are part of Ruby (Bundler among them): their list, and
      # the commands a few of them bring.
      gems = File.join(@ruby, "lib/ruby/gems", ruby_version)
      Bundle.copy_tree(Gem.default_specifications_dir, File.join(gems, "specifications/default")) if File.directory?(Gem.default_specifications_dir)
      Dir[File.join(Gem.default_specifications_dir, "*.gemspec")].each do |specification|
        own = File.join(File.expand_path("../..", Gem.default_specifications_dir), "gems", File.basename(specification, ".gemspec"))
        Bundle.copy_tree(own, File.join(gems, "gems", File.basename(own))) if File.directory?(own)
      end
      FileUtils.cp(File.join(SOURCES, "watch.rb"), File.join(library, "werb_watch.rb"))
    end

    # Every program and library in the package must find what it loads inside
    # the package or in the operating system itself, never in the developer's
    # folders.
    def relocate
      if @platform.start_with?("macos") then relocate_macos
      elsif @platform.start_with?("linux") then relocate_linux
      end
    end

    def binaries(magic)
      Dir.glob(File.join(@folder, "{app/vendor/bundle,ruby}", "**", "*"), File::FNM_DOTMATCH).select do |path|
        File.file?(path) && !File.symlink?(path) && magic.include?(File.binread(path, 4))
      end.sort
    end

    MACH_O = ["\xCF\xFA\xED\xFE".b, "\xCE\xFA\xED\xFE".b, "\xCA\xFE\xBA\xBE".b, "\xBE\xBA\xFE\xCA".b].freeze
    ELF = ["\x7FELF".b].freeze

    # What a macOS program or library loads, as `otool -L` lists it (its own name left out).
    def self.macos_loads(path)
      output, status = Open3.capture2e("otool", "-L", path)
      raise Error, "otool could not read #{path}: #{output.strip}" unless status.success?

      own = Open3.capture2e("otool", "-D", path).first.lines.drop(1).map(&:strip)
      output.lines.drop(1).reject { _1.end_with?(":\n") }.map { _1.strip.sub(/ \(compatibility version.*\z/, "") }.uniq - own
    end

    def self.macos_system?(library) = library.start_with?("/usr/lib/", "/System/")

    # macOS: each library from outside the system is copied into ruby/lib and
    # every reference to it rewritten to "beside the Ruby program"
    # (@executable_path/../lib), with the tools macOS has: otool,
    # install_name_tool, codesign.
    def relocate_macos
      lib = File.join(@ruby, "lib")
      FileUtils.mkdir_p(lib)
      pending, seen = binaries(MACH_O), {}
      until pending.empty?
        binary = pending.shift
        next if seen[binary]

        seen[binary] = true
        changes = []
        Bundle.macos_loads(binary).each do |library|
          next if Bundle.macos_system?(library) || library.start_with?("@executable_path/../lib/")

          source = macos_library(library, binary) or raise Error, "#{binary.delete_prefix("#{@folder}/")} loads #{library}, which was not found on this computer, so the app would not run elsewhere."
          copy = File.join(lib, File.basename(library))
          unless File.exist?(copy)
            FileUtils.cp(source, copy)
            File.chmod(0o755, copy)
            pending << copy
          end
          changes += ["-change", library, "@executable_path/../lib/#{File.basename(copy)}"]
        end
        changes += ["-id", "@executable_path/../lib/#{File.basename(binary)}"] if File.dirname(binary) == lib
        run(["install_name_tool", *changes, binary]) unless changes.empty?
        # Changing a program invalidates its signature, and Apple Silicon runs nothing unsigned.
        run(["codesign", "--force", "--sign", "-", binary])
      end
      loose = Bundle.outside_macos(binaries(MACH_O))
      raise Error, "These files still load libraries from outside the app:\n#{loose.map { |file, names| "  #{file.delete_prefix("#{@folder}/")}: #{names.join(", ")}" }.join("\n")}" unless loose.empty?
    end

    # The file a load command stands for: a path, or a name looked up beside
    # the binary and in Ruby's own library folder.
    def macos_library(library, binary)
      candidates = if library.start_with?("@")
                     name = library.sub(%r{\A@(rpath|loader_path|executable_path)/}, "")
                     [File.join(File.dirname(binary), name), File.join(RbConfig::CONFIG["libdir"], name), File.join(@ruby, "lib", File.basename(name))]
                   else
                     [library]
                   end
      candidates.find { File.file?(_1) }
    end

    # Mach-O files that load something from neither the system nor the package: { file => [libraries] }.
    def self.outside_macos(files)
      files.to_h { |file| [file, macos_loads(file).reject { macos_system?(_1) || _1.start_with?("@executable_path/../lib/") }] }.reject { |_, names| names.empty? }
    end

    # Linux: the libraries Ruby and the gems load, other than the C library's
    # own, are copied into ruby/lib; the runtime starts Ruby with
    # LD_LIBRARY_PATH naming that folder. Found with ldd, which every system has.
    def relocate_linux
      lib = File.join(@ruby, "lib")
      FileUtils.mkdir_p(lib)
      binaries(ELF).each do |binary|
        Bundle.linux_loads(binary, [lib, RbConfig::CONFIG["libdir"]].join(":")).each do |name, path|
          next if name.match?(LINUX_SYSTEM) || File.exist?(File.join(lib, name))
          raise Error, "#{binary.delete_prefix("#{@folder}/")} loads #{name}, which was not found on this computer, so the app would not run elsewhere." unless path && File.file?(path)

          FileUtils.cp(path, File.join(lib, name))
          File.chmod(0o755, File.join(lib, name))
        end
      end
      # Debugging symbols are most of a Ruby built from source (its library
      # alone is 21 MB with them, 4 MB without). Where the system has `strip`,
      # they are left behind; what the programs need to find each other stays.
      if ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(_1, "strip")) }
        binaries(ELF).each { system("strip", "--strip-unneeded", _1, out: File::NULL, err: File::NULL) }
      end
      loose = binaries(ELF).to_h do |binary|
        [binary, Bundle.linux_loads(binary, lib).reject { |name, path| name.match?(LINUX_SYSTEM) || path.to_s.start_with?("#{@folder}/") }.keys]
      end.reject { |_, names| names.empty? }
      raise Error, "These files still load libraries from outside the app:\n#{loose.map { |file, names| "  #{file.delete_prefix("#{@folder}/")}: #{names.join(", ")}" }.join("\n")}" unless loose.empty?
    end

    # What a Linux program or library loads, with everything those load in
    # turn, as ldd resolves it: { "libssl.so.3" => "/usr/lib/…/libssl.so.3" }.
    def self.linux_loads(path, library_path = nil)
      output, = Open3.capture2e({ "LD_LIBRARY_PATH" => library_path }, "ldd", path)
      output.lines.to_h do |line|
        name, found = line.strip.split(" => ", 2)
        name = name.to_s.split.first.to_s
        [File.basename(name), found ? found[/\A(\S+) \(0x/, 1] : (name.start_with?("/") ? name : nil)]
      end.reject { |name, _| name.empty? || name == "statically" || name == "not" }
    end

    private

    def step(title)
      @log&.call(title)
      yield
    end

    # Runs a command on the copy of the app, outside any Bundler this command itself runs under.
    def run(command, env = {}, label = command.first)
      clean = ENV.keys.select { _1.start_with?("BUNDLE_", "BUNDLER_") || _1 == "RUBYOPT" }.to_h { [_1, nil] }
      clean["BUNDLE_GEMFILE"] = File.join(@app, "Gemfile")
      clean["BUNDLE_APP_CONFIG"] = File.join(@cache, ".config")
      output, status = Open3.capture2e(clean.merge(env), *command, chdir: @app)
      raise Error, "#{label} failed:\n#{output.lines.last(25).join}" unless status.success?

      output
    end
  end
end
