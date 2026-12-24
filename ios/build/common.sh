# SPDX-License-Identifier: GPL-2.0-or-later
# What ci.sh and check.sh share on GitHub's machines.

report() { python3 ios/build/report.py "$@"; }

# Leaves a folder as the only content of a branch.
deposit() {     # branch, folder, message
	(cd "$2" && rm -rf .git && git init -q -b "$1" && git config user.name "github-actions[bot]" &&
		git config user.email "41898282+github-actions[bot]@users.noreply.github.com" && git add -A && git commit -q -m "$3" &&
		git -c "http.extraheader=AUTHORIZATION: basic $(printf 'x-access-token:%s' "$TOKEN" | base64)" \
			push -q --force "https://github.com/$GITHUB_REPOSITORY.git" "$1")
}

# The errors and the end of each log, in a branch of its own.
results() {     # branch, how it ended
	mkdir -p results
	[ -f out/build.log ] && grep -E 'error:|warning: .*(Orbe|oneUI)|BUILD' out/build.log | sort -u | head -300 >results/build.txt
	for log in *.log; do
		[ -f "$log" ] && { grep -E "error:|failed|Test run with|Executed [0-9]+ test|recorded an issue" "$log" | head -200; echo ...; tail -40 "$log"; } >"results/$log.txt"
	done
	printf '%s\n' "Logs for commit $GITHUB_SHA: $2" >results/README.md
	deposit "$1" results "Results of $GITHUB_SHA"
}
