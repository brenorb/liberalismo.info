#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
cd "$ROOT_DIR"
build_site

bundle exec ruby - "$ROOT_DIR" "$BUILD_DIR" <<'RUBY'
require "jekyll"
require "nokogiri"
require "tmpdir"
require "uri"
require "fileutils"
root, build_dir = ARGV
{
  "index.html" => "index.md",
  "library/the-law/index.html" => "library/the-law.md",
  "authors/frederic-bastiat/index.html" => "authors/frederic-bastiat.md",
  "docs/VISION/index.html" => "docs/VISION.md"
}.each do |output, source|
  document = Nokogiri::HTML(File.read(File.join(build_dir, output)))
  issues = document.css("a[data-report-page]")
  abort "Missing or repeated issue link for #{output}" unless issues.size == 1
  url = URI(issues.first["href"])
  abort "Unexpected issue destination" unless url.scheme == "https" && url.host == "github.com" && url.path == "/brenorb/liberalismo.info/issues/new"
  fields = URI.decode_www_form(url.query).to_h
  route = output.delete_suffix("index.html")
  abort "Missing public page" unless fields.fetch("body").include?("https://liberalismo.info/#{route}\n")
  abort "Missing source context" unless fields.fetch("body").include?(source)
  abort "Missing issue title" if fields.fetch("title").empty?
  links = document.css("a[data-edit-page]")
  expected = "https://github.com/brenorb/liberalismo.info/edit/main/#{source}"
  abort "Wrong or missing source edit link for #{output}" unless links.size == 1 && links.first["href"] == expected
end

Dir.mktmpdir("edit-page-fixture") do |directory|
  FileUtils.mkdir_p(File.join(directory, "_includes"))
  FileUtils.mkdir_p(File.join(directory, "nested"))
  FileUtils.cp(File.join(root, "_includes/edit-page.html"), File.join(directory, "_includes/edit-page.html"))
  File.write(File.join(directory, "nested", "two words #.md"), "---\npermalink: /different-public-url/\n---\n{% include edit-page.html %}\n")
  File.write(File.join(directory, "hidden.md"), "---\nedit_page: false\n---\n{% include edit-page.html %}\n")
  File.write(File.join(directory, "report.md"), "---\ntitle: 'A & B #1 + ação'\nedit_page: false\npermalink: /report/\n---\n{% include edit-page.html %}\n")
  File.write(File.join(directory, "disabled.md"), "---\nreport_page: false\n---\n{% include edit-page.html %}\n")
  config = Jekyll.configuration({ "source" => directory, "destination" => File.join(directory, "_site"), "repository_url" => "https://github.com/example/archive", "repository_branch" => "release/v2", "quiet" => true, "plugins" => [] })
  Jekyll::Site.new(config).process
  document = Nokogiri::HTML(File.read(File.join(directory, "_site/different-public-url/index.html")))
  expected = "https://github.com/example/archive/edit/release%2Fv2/nested/two%20words%20%23.md"
  abort "Source path / branch were not encoded correctly" unless document.at_css("a[data-edit-page]")&.[]("href") == expected
  issue = URI(document.at_css("a[data-report-page]")["href"])
  fields = URI.decode_www_form(issue.query).to_h
  abort "Wrong repository" unless issue.path == "/example/archive/issues/new"
  abort "Source or permalink lost" unless fields["body"].include?("nested/two words #.md") && fields["body"].include?("/different-public-url/")
  report = Nokogiri::HTML(File.read(File.join(directory, "_site/report/index.html")))
  query = URI(report.at_css("a[data-report-page]")["href"]).query
  abort "Broken title escaping" unless URI.decode_www_form(query).to_h["title"].include?("A & B #1 + ação")
  disabled = Nokogiri::HTML(File.read(File.join(directory, "_site/disabled.html")))
  abort "Report opt-out affects edit" unless !disabled.at_css("a[data-report-page]") && disabled.at_css("a[data-edit-page]")
  abort "Disabled page still has edit link" if Nokogiri::HTML(File.read(File.join(directory, "_site/hidden.html"))).at_css("a[data-edit-page]")
end
puts "Source edit links passed"
RUBY
