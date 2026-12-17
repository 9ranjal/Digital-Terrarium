#!/usr/bin/env ruby
# frozen_string_literal: true

# Fetch movie and TV poster URLs from TMDB and write them into _data/media.yml.
# Movies are searched first; entries with `type: tv` search TV first.
#
# Usage:
#   TMDB_API_KEY=your_key ruby scripts/fetch_media_covers.rb
#   REFRESH=1 TMDB_API_KEY=your_key ruby scripts/fetch_media_covers.rb   # refetch all
#
# Requires a free API key from https://www.themoviedb.org/settings/api

require "net/http"
require "uri"
require "json"

MEDIA_PATH  = File.expand_path("../_data/media.yml", __dir__)
API_KEY     = ENV["TMDB_API_KEY"] || "5f2b19b28c5626c2b197ea35612aed1a"
REFRESH     = ENV["REFRESH"] == "1"
BASE_IMG    = "https://image.tmdb.org/t/p/w500"

abort "Missing TMDB_API_KEY env var and no default key" if API_KEY.to_s.empty?

# Search one TMDB endpoint ("movie" or "tv") and return a poster URL, or nil.
def search_poster(kind, title, year = nil)
  params = { "api_key" => API_KEY, "query" => title }
  if year
    params[kind == "tv" ? "first_air_date_year" : "year"] = year.to_s
  end
  uri = URI("https://api.themoviedb.org/3/search/#{kind}?#{URI.encode_www_form(params)}")
  res = Net::HTTP.get_response(uri)
  return nil unless res.is_a?(Net::HTTPSuccess)

  poster = JSON.parse(res.body).dig("results", 0, "poster_path")
  poster ? "#{BASE_IMG}#{poster}" : nil
end

# Entries marked `type: tv` search TV first; everything else searches movies first.
# Either kind is tried, so an entry falls back to the other when the first has no match.
def fetch_poster(title, year = nil, type = "movie")
  kinds = type == "tv" ? %w[tv movie] : %w[movie tv]
  kinds.each do |kind|
    url = search_poster(kind, title, year)
    return url if url
  end
  nil
rescue StandardError => e
  warn "  ⚠ #{title}: #{e.message}"
  nil
end

content = File.read(MEDIA_PATH, encoding: "UTF-8")
blocks  = content.split(/^(?=- title:)/)

new_blocks = blocks.map do |block|
  next block unless block.start_with?("- title:")

  title = block[/title:\s*"(.+?)"/, 1]
  year  = block[/year:\s*(\d+)/, 1]
  type  = block[/^\s*type:\s*(\w+)/, 1] || "movie"
  has_cover = block =~ /cover:\s*"[^"]+"/

  if has_cover && !REFRESH
    puts "✓ #{title} (already has cover)"
    next block
  end

  puts "⟳ #{title} …"
  url = fetch_poster(title, year, type)

  if url
    puts "  → #{url}"
    if block =~ /^\s*cover:\s*(?:\S|$)/
      # Cover key exists — replace value (handles: "url", empty, or URL on next line)
      # Use [ \t]* and explicit \n to avoid consuming next line's indent
      block.sub!(/^(\s*cover:)[ \t]*(?:"[^"]*")?[ \t]*\n/, "\\1 \"#{url}\"\n")
    else
      block.sub!(/^(  year_group:.*)$/m, "  cover: \"#{url}\"\n\\1")
    end
  else
    puts "  ✗ not found"
  end

  block
end

output = new_blocks.map { |b| b.sub(/\n+\z/, "\n") }.join("\n")
File.write(MEDIA_PATH, output, encoding: "UTF-8")
puts "\nDone — #{MEDIA_PATH} updated."
