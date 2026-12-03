#!/usr/bin/env bash
set -euo pipefail

tag="${1:?Usage: release-notes.sh TAG}"
git rev-parse --verify "refs/tags/$tag^{commit}" >/dev/null

previous=""
while IFS= read -r candidate; do
    if [[ "$candidate" != "$tag" && "$candidate" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] &&
       [[ "$(git rev-parse "refs/tags/$candidate^{commit}")" != "$(git rev-parse "refs/tags/$tag^{commit}")" ]]; then
        previous="$candidate"
        break
    fi
done < <(git tag --merged "refs/tags/$tag" --sort=-version:refname)

range="refs/tags/$tag"
if [[ -n "$previous" ]]; then
    range="refs/tags/$previous..$range"
fi

git log --no-merges -z --format='%h%x00%s%x00%b' "$range" | ruby -e '
groups = {
  "Niezgodne zmiany" => [],
  "Funkcje" => [],
  "Poprawki" => [],
  "Wydajność" => [],
  "Pozostałe zmiany" => []
}

STDIN.read.split("\0", -1).each_slice(3) do |sha, subject, body|
  match = /\A([a-z][a-z0-9-]*)(?:\(([^)]+)\))?(!)?: (.+)\z/.match(subject.to_s)
  next unless match

  type, scope, breaking, message = match.captures
  group = if breaking || body.to_s.match?(/^BREAKING[ -]CHANGE:/)
            "Niezgodne zmiany"
          else
            {"feat" => "Funkcje", "fix" => "Poprawki", "perf" => "Wydajność"}.fetch(type, "Pozostałe zmiany")
          end
  prefix = scope ? "#{scope}: " : ""
  groups.fetch(group) << "- #{prefix}#{message} (\`#{sha}\`)"
end

if groups.values.all?(&:empty?)
  puts "Brak commitów typu Conventional Commits od poprzedniego wydania."
else
  groups.each do |heading, entries|
    next if entries.empty?

    puts "## #{heading}", "", entries, ""
  end
end
'
