#!/usr/bin/env bash
# The daily raid-loot workflow's release (.github/workflows/raid-loot.yml): the next patch version
# in dLootTable.toc (past any tag that has it already) and its section at the top of CHANGELOG.md,
# listing the new loot. Prints the version. Run from the repository root.
#
#   tools/bump_for_loot.sh <new-loot.md> [date]
set -euo pipefail

notes=$1
day=${2:-$(date -u +%Y-%m-%d)}

version=$(tr -d '\r' < dLootTable.toc | awk -F': *' '/^## Version:/ { print $2; exit }')
IFS=. read -r major minor patch _ <<< "$version"
minor=${minor:-0}
next_patch=$(( ${patch:-0} + 1 ))
while git rev-parse -q --verify "refs/tags/v$major.$minor.$next_patch" > /dev/null; do
	next_patch=$(( next_patch + 1 ))
done
next="$major.$minor.$next_patch"

sed -i "s/^## Version: .*/## Version: $next/" dLootTable.toc

# the title line, then the new section, then the rest as it was
{
	head -n 1 CHANGELOG.md
	echo
	echo "## $next"
	echo
	echo "New raid loot that players saw drop in WoW Forever (EG Link, $day):"
	echo
	cat "$notes"
	tail -n +2 CHANGELOG.md
} > CHANGELOG.md.new
mv CHANGELOG.md.new CHANGELOG.md

echo "$next"
