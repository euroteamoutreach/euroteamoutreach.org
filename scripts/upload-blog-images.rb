#!/usr/bin/env ruby
# frozen_string_literal: true

# upload-blog-images.rb — upload the legacy blog's images (and its one video)
# to Cloudinary under the exact public IDs scripts/migrate.rb wrote into the
# posts.
#
# Reads tmp/blog-migration/images.tsv (type, public ID, source), written by
# migrate.rb, or the manifest given with --manifest: a new post's images are
# listed in scripts/blog-images/<post>.tsv, kept so their origin is on record.
# Each line is tab-separated: type, public ID, source. Blank lines and lines
# starting with # are ignored. A source is a local file, or a URL that
# Cloudinary fetches itself (the legacy video; a new post's photos copied
# from Joshua's own account).
#
# Uploads through the signed Upload API with explicit public IDs, because UI
# uploads add a random suffix (…_pgk6xo) that the posts could not predict.
# overwrite=false makes a re-run safe: an ID that already exists is left as
# it is, so an interrupted run can simply be run again.
#
# Credentials come from CLOUDINARY_API_KEY and CLOUDINARY_API_SECRET in the
# environment and are never written to disk. Keep 1Password references to them
# (op://<vault>/<item>/<field>) in an env file outside the repo and run through
# `op run`, which hands the secret to this one process:
#
#   op run --env-file <secrets file> -- \
#     ruby scripts/upload-blog-images.rb --manifest scripts/blog-images/<post>.tsv
#   ruby scripts/upload-blog-images.rb --manifest scripts/blog-images/<post>.tsv --verify
#
# --verify checks that every ID delivers and needs no credentials. Without
# --manifest, both read the migration's tmp/blog-migration/images.tsv.
#
# The key is a dedicated, standing one for blog uploads with the Master Admin
# role; Media Library User and Viewer cannot upload. Leave the account's
# original "root" key alone; Bible First Online v1 may use it.
#
# The account's upload limit is 100 MB. The legacy video was 592 MB, so it
# was re-encoded (ffmpeg, libx264 crf 23, maxrate 2M, 720p) and uploaded from
# the local file; since its ID now exists, a re-run skips it.
#
# Ruby stdlib only.

require "net/http"
require "uri"
require "digest"
require "optparse"

DEFAULT_MANIFEST = File.expand_path("../tmp/blog-migration/images.tsv", __dir__)
CLOUD_BASE = File.read(File.expand_path("../hugo.toml", __dir__))[/cloudinaryBase\s*=\s*"([^"]+)"/, 1]
CLOUD = CLOUD_BASE.split("/").last

def load_rows(manifest)
  abort "No manifest at #{manifest}" unless File.exist?(manifest)
  File.readlines(manifest, chomp: true)
      .reject { |line| line.strip.empty? || line.start_with?("#") }
      .map { |line| line.split("\t", 3) }
end

def credentials
  key = ENV.fetch("CLOUDINARY_API_KEY") { abort "CLOUDINARY_API_KEY is not set (run through op run)" }
  secret = ENV.fetch("CLOUDINARY_API_SECRET") { abort "CLOUDINARY_API_SECRET is not set (run through op run)" }
  { key: key, secret: secret }
end

# Signed upload over an open connection to api.cloudinary.com. The signature
# covers every param except file, api_key and the resource type, sorted by
# name (Cloudinary's signing rules). A URL source is fetched by Cloudinary.
# This account uses fixed folders, so the folder comes from the public ID
# itself; no asset_folder param.
def upload(http, type, public_id, source, creds)
  params = {
    "overwrite" => "false",
    "public_id" => public_id,
    "timestamp" => Time.now.to_i.to_s
  }
  to_sign = params.sort.map { |k, v| "#{k}=#{v}" }.join("&")
  params["signature"] = Digest::SHA1.hexdigest(to_sign + creds[:secret])
  params["api_key"] = creds[:key]

  req = Net::HTTP::Post.new("/v1_1/#{CLOUD}/#{type}/upload")
  file = source.start_with?("http") ? source : File.open(File.expand_path(source), "rb")
  req.set_form([["file", file], *params.to_a], "multipart/form-data")
  http.request(req)
ensure
  file.close if file.respond_to?(:close)
end

verify = false
manifest = DEFAULT_MANIFEST
OptionParser.new do |o|
  o.on("--verify", "Check every public ID delivers from Cloudinary") { verify = true }
  o.on("--manifest PATH", "Read this manifest instead of the migration's") { |p| manifest = File.expand_path(p) }
end.parse!

rows = load_rows(manifest)

if verify
  cdn = URI(CLOUD_BASE)
  missing = Net::HTTP.start(cdn.host, cdn.port, use_ssl: true) do |http|
    rows.reject do |type, id, _|
      ext = type == "video" ? ".mp4" : ""
      http.head("#{cdn.path}/#{type}/upload/#{id}#{ext}").is_a?(Net::HTTPSuccess)
    end
  end
  puts "#{rows.size - missing.size}/#{rows.size} deliver from Cloudinary"
  missing.each { |type, id, _| puts "  MISSING #{type} #{id}" }
  exit(missing.empty? ? 0 : 1)
end

creds = credentials
failures = 0
Net::HTTP.start("api.cloudinary.com", 443, use_ssl: true, read_timeout: 300) do |http|
  rows.each_with_index do |(type, id, source), i|
    res = upload(http, type, id, source, creds)
    if res.is_a?(Net::HTTPSuccess)
      status = res.body.include?('"existing":true') ? "exists" : "uploaded"
      puts format("%3d/%d  %-8s %s", i + 1, rows.size, status, id)
    else
      failures += 1
      puts format("%3d/%d  %-8s %s", i + 1, rows.size, "FAILED", id)
      puts "        #{res.code} #{res.body[0, 200]}"
    end
  end
end
puts failures.zero? ? "All #{rows.size} in place." : "#{failures} failed; fix and re-run (existing IDs are skipped)."
exit(failures.zero? ? 0 : 1)
