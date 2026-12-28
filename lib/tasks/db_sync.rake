# frozen_string_literal: true

require "English"
require "fileutils"
require "securerandom"
require "shellwords"

module DbSync
  module_function

  DEPLOY_PATHS = {
    "integration" => "/var/www/brueschhueslidev",
    "production" => "/var/www/brueschhuesliprod"
  }.freeze
  REMOTE_STAGES = DEPLOY_PATHS.keys.freeze
  # The migration bookkeeping stays with the target, which keeps its own schema.
  SKIPPED_TABLES = %w[schema_migrations ar_internal_metadata].freeze
  TRUNCATE_STATEMENTS_SQL =
    "SELECT CONCAT('TRUNCATE TABLE ', table_name, ';') FROM information_schema.tables " \
    "WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE' " \
    "AND table_name NOT IN (#{SKIPPED_TABLES.map { |table| "'#{table}'" }.join(', ')})".freeze

  def require_stage!
    stage = ENV.fetch("STAGE", nil) or abort "Usage: STAGE=integration rails db:pull / db:push"
    abort "Unknown stage: #{stage}. Known: #{REMOTE_STAGES.join(', ')}" unless REMOTE_STAGES.include?(stage)
    stage
  end

  def confirm_production!(stage)
    return unless stage == "production"

    print "Wirklich Production überschreiben? Tippe 'yes': "
    abort "Abgebrochen." unless $stdin.gets.to_s.strip == "yes"
  end

  def stage_credentials(stage)
    prefix = "DEPLOY_#{stage.upcase}_"
    {
      host: ENV.fetch("#{prefix}HOST") { abort "#{prefix}HOST not set (lokal in .env)" },
      user: ENV.fetch("#{prefix}USER") { abort "#{prefix}USER not set (lokal in .env)" },
      env_file: "#{DEPLOY_PATHS.fetch(stage)}/shared/config/env"
    }
  end

  def ssh_target_for(stage)
    cfg = stage_credentials(stage)
    "#{cfg[:user]}@#{cfg[:host]}"
  end

  def parse_db_url(url)
    uri = URI.parse(url)
    { host: uri.host, user: uri.user, password: uri.password,
      database: uri.path.delete_prefix("/") }
  end

  def dump_filename(label)
    "brueschhuesli-#{label}-#{Time.zone.now.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(4)}.sql"
  end

  def ignore_table_flags(database)
    SKIPPED_TABLES.map { |table| "--ignore-table=#{database}.#{table}" }.join(" ")
  end

  def mysqldump_cmd(db)
    "mysqldump --no-create-info --no-tablespaces --single-transaction " \
      "#{ignore_table_flags(db[:database])} " \
      "-h #{db[:host]} -u #{db[:user]} #{db[:database]}"
  end

  # The dump holds only rows, so the target tables are emptied first: rows
  # missing from the source must not survive. Truncating and importing in one
  # session with foreign key checks off lets referenced tables be emptied.
  def truncate_and_import_cmd(client, connection, dump_path)
    "set -o pipefail; " \
      "{ echo 'SET FOREIGN_KEY_CHECKS = 0;'; " \
      "#{client} -N -B #{connection} -e \"#{TRUNCATE_STATEMENTS_SQL}\"; " \
      "cat #{dump_path}; } | #{client} #{connection}"
  end

  def local_dump(db, path)
    system({ "MYSQL_PWD" => db[:password] }, "#{mysqldump_cmd(db)} > #{path}") or
      abort "Fehler beim Dump."
    File.chmod(0o600, path)
  end

  def local_import(db, path)
    connection = "-h #{db[:host]} -u #{db[:user]} #{db[:database]}"
    system({ "MYSQL_PWD" => db[:password] }, "bash", "-c", truncate_and_import_cmd("mysql", connection, path)) or
      abort "Fehler beim Import."
  end

  PARSE_DB_URL_BASH = <<~'BASH'
    : "${DATABASE_URL:?DATABASE_URL not set in env_file}"
    _rest="${DATABASE_URL#*://}"
    _auth="${_rest%%@*}"
    _hostpath="${_rest#*@}"
    _user_enc="${_auth%%:*}"
    _pass_enc="${_auth#*:}"
    _hostport="${_hostpath%%/*}"
    _dbpath="${_hostpath#*/}"
    _db_enc="${_dbpath%%\?*}"
    DB_HOST="${_hostport%%:*}"
    _decode() { printf '%b' "${1//%/\x}"; }
    DB_USER=$(_decode "$_user_enc")
    DB_PASS=$(_decode "$_pass_enc")
    DB_NAME=$(_decode "$_db_enc")
  BASH

  def remote_dump(ssh, env_file, dump_path)
    run_remote ssh, <<~BASH
      set -eo pipefail
      source "#{env_file}"
      #{PARSE_DB_URL_BASH}
      MYSQL_PWD="$DB_PASS" mariadb-dump --no-create-info --no-tablespaces --single-transaction \\
        #{ignore_table_flags('"$DB_NAME"')} \\
        -h "$DB_HOST" -u "$DB_USER" "$DB_NAME" > "#{dump_path}"
      chmod 600 "#{dump_path}"
    BASH
  end

  def remote_import(ssh, env_file, dump_path)
    run_remote ssh, <<~BASH
      set -eo pipefail
      source "#{env_file}"
      #{PARSE_DB_URL_BASH}
      export MYSQL_PWD="$DB_PASS"
      #{truncate_and_import_cmd('mariadb', '-h "$DB_HOST" -u "$DB_USER" "$DB_NAME"', %("#{dump_path}"))}
    BASH
  end

  # The import truncates before it inserts, so a schema mismatch that makes
  # the inserts fail would leave the target empty: refuse before touching it.
  def ensure_same_migrations!(stage, ssh, env_file)
    local_versions = local_migration_versions
    remote_versions = remote_migration_versions(ssh, env_file)
    only_local = (local_versions - remote_versions).sort
    only_remote = (remote_versions - local_versions).sort
    return if only_local.empty? && only_remote.empty?

    abort "Migrationsstand weicht ab, es wurde nichts verändert.\n" \
          "Nur lokal: #{only_local.join(', ').presence || '–'}\n" \
          "Nur auf #{stage}: #{only_remote.join(', ').presence || '–'}"
  end

  def local_migration_versions
    ActiveRecord::Base.connection.select_values("SELECT version FROM schema_migrations")
  end

  def remote_migration_versions(ssh, env_file)
    output = capture_remote ssh, <<~BASH
      set -eo pipefail
      source "#{env_file}"
      #{PARSE_DB_URL_BASH}
      MYSQL_PWD="$DB_PASS" mariadb -N -B -h "$DB_HOST" -u "$DB_USER" "$DB_NAME" -e "SELECT version FROM schema_migrations"
    BASH
    # The login shell may print its own lines to stdout.
    output.lines.map(&:strip).grep(/\A\d+\z/)
  end

  def scp_from_remote(ssh, remote, local) = sh!("scp #{Shellwords.shellescape("#{ssh}:#{remote}")} #{Shellwords.shellescape(local)}")
  def scp_to_remote(local, ssh, remote)   = sh!("scp #{Shellwords.shellescape(local)} #{Shellwords.shellescape("#{ssh}:#{remote}")}")

  def remove_local_file(path)
    FileUtils.rm_f(path)
  end

  def remove_remote_file(ssh, path)
    system("ssh #{Shellwords.shellescape(ssh)} rm -f #{Shellwords.shellescape(path)}")
  end

  def run_remote(ssh, script)
    IO.popen([ "ssh", ssh, "bash", "-l", "-s" ], "w") { |io| io.write(script) }
    abort "Schritt fehlgeschlagen." unless $CHILD_STATUS.success?
  end

  def capture_remote(ssh, script)
    output = IO.popen([ "ssh", ssh, "bash", "-l", "-s" ], "r+") do |io|
      io.write(script)
      io.close_write
      io.read
    end
    abort "Schritt fehlgeschlagen." unless $CHILD_STATUS.success?
    output
  end

  def step(label)
    puts "#{label}..."
    yield
  end

  def sh!(cmd)
    system(cmd) or abort "Schritt fehlgeschlagen."
  end
end

namespace :db do
  desc "Pull data from remote stage, replacing local dev DB. Usage: STAGE=integration rails db:pull"
  task pull: :environment do
    stage      = DbSync.require_stage!
    cfg        = DbSync.stage_credentials(stage)
    ssh_target = DbSync.ssh_target_for(stage)
    local_db   = DbSync.parse_db_url(ENV.fetch("DATABASE_URL"))
    dump_path  = "/tmp/#{DbSync.dump_filename(stage)}"

    DbSync.step("Migrationsstand vergleichen") { DbSync.ensure_same_migrations!(stage, ssh_target, cfg[:env_file]) }

    begin
      DbSync.step("1/4 Dump auf #{stage} erstellen")   { DbSync.remote_dump(ssh_target, cfg[:env_file], dump_path) }
      DbSync.step("2/4 Dump nach lokal kopieren")      { DbSync.scp_from_remote(ssh_target, dump_path, dump_path) }
      DbSync.step("3/4 Dump in lokale DB importieren") { DbSync.local_import(local_db, dump_path) }
    ensure
      DbSync.step("4/4 Dump-Dateien aufräumen") do
        DbSync.remove_remote_file(ssh_target, dump_path)
        DbSync.remove_local_file(dump_path)
      end
    end

    puts "Done."
  end

  desc "Push local dev data to remote stage, replacing its DB. Usage: STAGE=integration rails db:push"
  task push: :environment do
    stage      = DbSync.require_stage!
    cfg        = DbSync.stage_credentials(stage)
    ssh_target = DbSync.ssh_target_for(stage)
    local_db   = DbSync.parse_db_url(ENV.fetch("DATABASE_URL"))
    dump_path  = "/tmp/#{DbSync.dump_filename('dev')}"

    DbSync.step("Migrationsstand vergleichen") { DbSync.ensure_same_migrations!(stage, ssh_target, cfg[:env_file]) }
    DbSync.confirm_production!(stage)

    begin
      DbSync.step("1/4 Dump lokal erstellen")          { DbSync.local_dump(local_db, dump_path) }
      DbSync.step("2/4 Dump nach #{stage} kopieren")   { DbSync.scp_to_remote(dump_path, ssh_target, dump_path) }
      DbSync.step("3/4 Dump auf #{stage} importieren") { DbSync.remote_import(ssh_target, cfg[:env_file], dump_path) }
    ensure
      DbSync.step("4/4 Dump-Dateien aufräumen") do
        DbSync.remove_local_file(dump_path)
        DbSync.remove_remote_file(ssh_target, dump_path)
      end
    end

    puts "Done."
  end
end
