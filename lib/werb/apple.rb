require "open3"
require "digest"
require "time"

module Werb
  # Finds what Apple signing needs on this Mac, so werb.rb does not have to
  # name it: the signing identities in the keychain and the provisioning
  # profiles Xcode or the developer put on the computer. Nothing here signs;
  # it only reads, through `security`, which every Mac has.
  module Apple
    Identity = Struct.new(:hash, :name) do
      def kind = name.split(":").first
      def developer_id? = kind == "Developer ID Application"
    end

    Profile = Struct.new(:path, :name, :uuid, :team, :app_id, :expires, :debuggable, :devices, :everyone, :platforms, :certificates) do
      # :development (your registered devices, debuggable), :ad_hoc (your
      # registered devices), :app_store (TestFlight and the App Store) or
      # :enterprise (any device of your organisation).
      def kind
        return :development if debuggable
        return :enterprise if everyone

        devices ? :ad_hoc : :app_store
      end

      def expired?(now = Time.now) = expires && expires < now
      def wildcard? = app_id.end_with?("*")

      # Does this profile cover the app with this identifier (com.example.app)?
      def covers?(identifier)
        pattern = app_id.delete_prefix("#{team}.")
        pattern.end_with?("*") ? identifier.start_with?(pattern.chomp("*")) : pattern == identifier
      end
    end

    # Where provisioning profiles live: Xcode 16 and later, then earlier.
    PROFILE_FOLDERS = ["~/Library/Developer/Xcode/UserData/Provisioning Profiles", "~/Library/MobileDevice/Provisioning Profiles"].freeze
    # Which kind of profile suits which build, best first.
    RELEASE_KINDS = %i[app_store ad_hoc enterprise development].freeze
    DEVELOPMENT_KINDS = %i[development ad_hoc].freeze

    module_function

    # WERB_SIGN=off: look for nothing (tests, and builds that must not touch the keychain).
    def off? = %w[off 0 false no].include?(ENV["WERB_SIGN"].to_s.downcase)

    def mac? = RUBY_PLATFORM.include?("darwin")

    # The valid code signing identities in the keychain.
    def identities
      return [] if off? || !mac?

      text, status = Open3.capture2e("security", "find-identity", "-v", "-p", "codesigning")
      status.success? ? parse_identities(text) : []
    rescue SystemCallError
      []
    end

    def parse_identities(text)
      text.scan(/^\s*\d+\)\s+(\h{40})\s+"(.+)"\s*$/).map { |hash, name| Identity.new(hash.upcase, name) }.uniq(&:hash)
    end

    # Every provisioning profile on this Mac that can be read.
    def profiles
      return [] if off? || !mac?

      PROFILE_FOLDERS.flat_map { Dir[File.join(File.expand_path(_1), "*.mobileprovision")] }.filter_map { read_profile(_1) }
    end

    def read_profile(path)
      text, status = Open3.capture2("security", "cms", "-D", "-i", path, err: File::NULL)
      status.success? ? parse_profile(text, path) : nil
    rescue SystemCallError
      nil
    end

    # A profile is a signed property list. Apple writes it in one regular
    # form, which is read here as text.
    def parse_profile(text, path = nil)
      text = text.dup.force_encoding("UTF-8").scrub
      string = ->(key) { text[%r{<key>#{Regexp.escape(key)}</key>\s*<string>(.*?)</string>}m, 1] }
      array = ->(key) { text[%r{<key>#{Regexp.escape(key)}</key>\s*<array>(.*?)</array>}m, 1].to_s }
      app_id = string.call("application-identifier") || string.call("com.apple.application-identifier") or return nil
      expires = text[%r{<key>ExpirationDate</key>\s*<date>(.*?)</date>}m, 1]
      Profile.new(path, string.call("Name"), string.call("UUID"), array.call("TeamIdentifier")[%r{<string>(.*?)</string>}, 1] || app_id.split(".").first,
                  app_id, expires && Time.parse(expires), text.match?(%r{<key>get-task-allow</key>\s*<true\s*/>}),
                  text.include?("<key>ProvisionedDevices</key>"), text.match?(%r{<key>ProvisionsAllDevices</key>\s*<true\s*/>}),
                  array.call("Platform").scan(%r{<string>(.*?)</string>}).flatten,
                  array.call("DeveloperCertificates").scan(%r{<data>(.*?)</data>}m).map { Digest::SHA1.hexdigest(_1.first.unpack1("m")).upcase })
    rescue ArgumentError
      nil
    end

    # The identity and profile to sign an iOS app with, as [identity, profile],
    # or nil when this Mac has no pair that fits. A profile fits when it is
    # for iOS, has not run out, covers the identifier, and one of the
    # certificates it names is in the keychain. team: narrows it to one team.
    def ios_signing(identifier, release:, team: nil, identities: self.identities, profiles: self.profiles, now: Time.now)
      order = release ? RELEASE_KINDS : DEVELOPMENT_KINDS
      fitting = profiles.select do |profile|
        (profile.platforms.empty? || profile.platforms.include?("iOS")) && !profile.expired?(now) && profile.covers?(identifier) &&
          order.include?(profile.kind) && (team.nil? || profile.team == team) && identities.any? { profile.certificates.include?(_1.hash) }
      end
      # The kind that suits the build; then a profile made for this app over
      # one for any app; then the one that lasts longest.
      profile = fitting.min_by { [order.index(_1.kind), _1.wildcard? ? 1 : 0, -_1.expires.to_i] } or return nil
      [identities.find { profile.certificates.include?(_1.hash) }, profile]
    end

    # Why no iOS signing was found, in words for the developer.
    def ios_missing(identifier, team: nil, identities: self.identities, profiles: self.profiles)
      return "no code signing identity is in the keychain (Xcode makes one: Settings, Accounts, Manage Certificates)" if identities.empty?

      covering = profiles.select { _1.covers?(identifier) && (team.nil? || _1.team == team) && !_1.expired? }
      return "no provisioning profile on this Mac covers #{identifier}#{" for team #{team}" if team} (make one at developer.apple.com, or let Xcode make one, then run this again)" if covering.empty?

      "the profiles for #{identifier} (#{covering.map(&:name).uniq.first(3).join(", ")}) need a certificate that is not in the keychain"
    end

    # The Developer ID identity that signs a macOS app for download, or nil.
    # More than one is a question for the developer (answered by naming it).
    def developer_id(team: nil, identities: self.identities)
      found = identities.select(&:developer_id?)
      found = found.select { _1.name.end_with?("(#{team})") } if team
      raise Error, "This Mac has more than one Developer ID. Name the one to use in #{CONFIG_PATH}: app.macos identity: #{found.first.name.inspect} (the others: #{found.drop(1).map(&:name).join(", ")})." if found.size > 1

      found.first
    end
  end
end
