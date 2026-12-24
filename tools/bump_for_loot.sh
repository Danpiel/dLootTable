#!/usr/bin/env bash
# The release of a new LibForeverLoot (.github/workflows/raid-loot.yml): the next patch version
# in dLootTable.toc (past any tag that has it already) and its section at the top of CHANGELOG.md,
# naming the library's version and listing the raids' new loot (the file may be empty). Prints the version. Run
# from the repository root.
#
#   tools/bump_for_loot.sh <new-loot.md> <LibForeverLoot version>
set -euo pipefail

notes=$1
library=$2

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
	echo "Fresh loot, chances and drops: LibForeverLoot $library."
	if [[ -s $notes ]]; then
		echo
		echo "New raid loot:"
		echo
		cat "$notes"
	fi
	tail -n +2 CHANGELOG.md
} > CHANGELOG.md.new
mv CHANGELOG.md.new CHANGELOG.md

echo "$next"
