require "fileutils"

# A small web app that keeps its records in SQLite, as a bundled app
# (app.bundle): what `rake bundled:packages` builds and CI installs and runs
# on each system. It is also the smallest example of the three things such an
# app does: keep its database in WERB_DATA, create its tables in the setup
# command, and listen on 127.0.0.1.
module BundledSample
  NAME = "Werb Notes"
  IDENTIFIER = "com.example.werb.notes"

  FILES = {
    "Gemfile" => <<~TEXT,
      source "https://rubygems.org"

      gem "sinatra"
      gem "puma"
      gem "rackup"
      gem "sqlite3"
    TEXT
    "config.ru" => <<~TEXT,
      require_relative "app"

      run Sinatra::Application
    TEXT
    "database.rb" => <<~TEXT,
      require "sqlite3"

      # In the desktop app the database lives in the user's own data folder
      # (WERB_DATA); while developing it sits beside the code.
      DB = SQLite3::Database.new(File.join(ENV.fetch("WERB_DATA", __dir__), "notes.sqlite3"))
    TEXT
    "setup.rb" => <<~TEXT,
      # Run by werb after installing and after each new version (app.setup).
      require_relative "database"

      DB.execute("create table if not exists notes (id integer primary key, title text not null)")
      DB.execute("create table if not exists visits (id integer primary key, at text not null)")
      File.write(File.join(ENV.fetch("WERB_DATA", __dir__), "setups.txt"), "\#{ENV["WERB_VERSION"]} (was \#{ENV["WERB_PREVIOUS_VERSION"]})\\n", mode: "a")
    TEXT
    "app.rb" => <<~TEXT,
      require "sinatra"
      require_relative "database"

      get "/" do
        DB.execute("insert into visits (at) values (?)", [Time.now.utc.to_s])
        @notes = DB.execute("select title from notes order by id").flatten
        @visits = DB.get_first_value("select count(*) from visits")
        erb :index
      end

      post "/notes" do
        DB.execute("insert into notes (title) values (?)", [params["title"].to_s])
        redirect "/"
      end

      # What is stored, as plain text, for checks from outside the window.
      get "/notes.txt" do
        content_type "text/plain"
        root = ENV["WERB_ROOT"].to_s.downcase
        outside = $LOADED_FEATURES.select { File.absolute_path?(_1) && !_1.downcase.start_with?(root) }
        lines = ["visits=\#{DB.get_first_value("select count(*) from visits")}", "ruby=\#{RbConfig.ruby}", "env=\#{settings.environment}",
                 "loaded_from_outside_the_app=\#{outside.size} \#{outside.first(3).join(" ")}"]
        (lines + DB.execute("select title from notes order by id").flatten.map { "note=\#{_1}" }).join("\\n") + "\\n"
      end
    TEXT
    "views/index.erb" => <<~TEXT,
      <!doctype html>
      <html>
        <head>
          <meta charset="utf-8">
          <title>Notes</title>
          <style>body { font: 16px system-ui, sans-serif; max-width: 560px; margin: 48px auto; } input { font: inherit; padding: 6px 10px; }</style>
        </head>
        <body>
          <h1>Notes</h1>
          <p>Opened <%= @visits %> times. Ruby <%= RUBY_VERSION %>, running from inside the app.</p>
          <form method="post" action="/notes"><input name="title" placeholder="A note" autofocus> <input type="submit" value="Add"></form>
          <ul><% @notes.each do |title| %><li><%= Rack::Utils.escape_html(title) %></li><% end %></ul>
        </body>
      </html>
    TEXT
    "werb.rb" => <<~TEXT,
      Werb.configure do |app|
        app.name = #{NAME.inspect}
        app.identifier = #{IDENTIFIER.inspect}
        app.version = ENV.fetch("NOTES_VERSION", "1.0.0")
        app.publisher = "Werb"
        app.email = "sample@example.com"

        app.bundle true
        app.server = "bundle exec rackup -o 127.0.0.1 -p %{port}"
        app.setup = "bundle exec ruby setup.rb"
      end
    TEXT
    # None of these may reach the package.
    "log/development.log" => "a log\n",
    "tmp/cache/junk" => "junk\n",
    "test/app_test.rb" => "# a test\n",
    "notes.sqlite3" => "the developer's own database\n",
    ".env" => "SECRET=the developer's\n"
  }.freeze

  def self.write(folder)
    FILES.each do |name, text|
      FileUtils.mkdir_p(File.dirname(File.join(folder, name)))
      File.write(File.join(folder, name), text)
    end
    folder
  end
end
