#!/usr/bin/env bash
# AVX-512 evidence for the fix PRs listed in primesearch/Mlucas#224.
#
# Builds upstream main and main merged with each fix PR set in AVX-512 mode, runs the cases the
# PRs are meant to fix, and compares every residue with references computed on AVX2 and NOSIMD
# builds of the same main. Upstream code only. Needs an x86-64 CPU with AVX-512 (F, CD, DQ, BW, VL).
#
# Usage, on a fresh instance (no clone needed):
#   curl -fsSLO https://raw.githubusercontent.com/leinardi/Mlucas/avx512-evidence/avx512-evidence.sh
#   bash avx512-evidence.sh
#
# The run detaches itself (it survives a closed SSM or SSH session) and this terminal follows its
# log; Ctrl-C stops only the following. Follow it again with: bash avx512-evidence.sh --follow
# Results: ~/avx512-evidence/results/<cpu>-<time>/ (summary.md, verdicts.tsv, results.tsv, logs)
# and a .tar.gz next to it. Set RESULTS_S3=s3://bucket/prefix to also upload the tarball.
# Options: --quick (skip the self-test ladders and config-fermat.sh), --foreground.

set -uo pipefail

REPO=https://github.com/leinardi/Mlucas.git
SCRIPT_REF=avx512-evidence
# Trees: name, fork branch, the exact commit expected at its tip
TREES=(
	"main avx512/main a75ab56d967e4c448c34e1f9ac5f815cf15d0cdc"
	"pr211-214 avx512/pr211-214 b4112c307182a347db64807bffab298a32c48d24"
	"pr364 avx512/pr364 d275c500e8a8e1d2cdacb2b589db6ba0d5fe0c11"
	"pr319 avx512/pr319 2984e8e0fad4c4616771509f656f72897d13cac9"
	"pr1008 avx512/pr1008 f114ee2267784f6d3ce379a9ee9fb1db6ae38f7b"
	"all avx512/all 76b4f07aa33ea4da264fc3bb2f646844c7e9366f"
)
BASE=${AVX512_EVIDENCE_DIR:-$HOME/avx512-evidence}
LOG=$BASE/run.log
RUN_TIMEOUT=${RUN_TIMEOUT:-900}
# Only to test this script on a machine without AVX-512: build and run another mode instead
MODE=${AVX512_EVIDENCE_MODE:-avx512}

QUICK=
FOREGROUND=
LIST_CASES=
for arg in "$@"; do
	case $arg in
	--quick) QUICK=1 ;;
	--foreground) FOREGROUND=1 ;;
	--follow) exec tail -n +1 -F "$LOG" ;;
	--cases) LIST_CASES=1 ;; # print the case list (the references are computed from it)
	*)
		echo "Unknown option: $arg" >&2
		exit 2
		;;
	esac
done

# ---------------------------------------------------------------------------------------------
# The cases: id|Mlucas arguments. ALL is 4 threads, as upstream CI runs on its 4-CPU runners (more
# threads trip "more threads than this leading radix can handle" at the small lengths). Every run starts in an
# empty directory with -iters 100 (or 1000), so Mlucas also checks its own reference residues.
# ---------------------------------------------------------------------------------------------
cases() {
	# 1. #211 + #214: 8K radix set 16,16,16 halts with ERR_CARRY at iteration 1 (LL and PRP)
	echo "c1-ll-shift0|-fft 8 -iters 100 -radset 16,16,16 -shift 0 -cpu $ALL"
	echo "c1-ll-shift105588|-fft 8 -iters 100 -radset 16,16,16 -shift 105588 -cpu $ALL"
	echo "c1-prp-shift0|-prp -fft 8 -iters 100 -radset 16,16,16 -shift 0 -cpu $ALL"
	echo "c1-prp-shift5406|-prp -fft 8 -iters 100 -radset 16,16,16 -shift 5406 -cpu $ALL"
	#    The same length as a stability tester runs it: every radix set, 1000 iterations, one thread
	echo "c1-8k-iters1000-1thread|-fft 8 -iters 1000 -shift 0 -cpu 0"
	# 2. #211 + #214: all-zero residues with leading radix 8 at 4K and 8K (every radix set)
	echo "c2-4k|-fft 4 -iters 100 -shift 0 -cpu $ALL"
	echo "c2-8k|-fft 8 -iters 100 -shift 0 -cpu $ALL"
	# 3. #364: wrong PRP-3 residues at 15K (60,8,16) and 704K (44,8,8,8,16)
	echo "c3-15k-shift0|-prp -fft 15 -iters 100 -radset 60,8,16 -shift 0 -cpu $ALL"
	echo "c3-15k-shift12345|-prp -fft 15 -iters 100 -radset 60,8,16 -shift 12345 -cpu $ALL"
	echo "c3-704k-shift0|-prp -fft 704 -iters 100 -radset 44,8,8,8,16 -shift 0 -cpu $ALL"
	echo "c3-704k-shift12345|-prp -fft 704 -iters 100 -radset 44,8,8,8,16 -shift 12345 -cpu $ALL"
	# 4. #319: Fermat runs with leading radix 224 halt (every radix set at these lengths)
	local f fft
	for f in 22 23 24 25; do
		fft=$((224 << (f - 22)))
		echo "c4-F$f-${fft}k-shift0|-f $f -fft $fft -iters 100 -shift 0 -cpu $ALL"
		echo "c4-F$f-${fft}k-shift12345|-f $f -fft $fft -iters 100 -shift 12345 -cpu $ALL"
	done
	# 5. #205 + #207: radix 1008, Mersenne (every radix set) and F24 (radix set 0), 1 and 4 threads
	#    (1008K and 4032K have no self-test exponent: these are the ones #224 and #207 use)
	echo "c5-m1008k-1thread|-m 18999997 -fft 1008 -iters 100 -radset 0 -shift 0 -cpu 0"
	echo "c5-m1008k-4threads|-m 18999997 -fft 1008 -iters 100 -radset 0 -shift 0 -cpu 0:3"
	echo "c5-m4032k-1thread|-m 72123137 -fft 4032 -iters 100 -radset 0 -shift 0 -cpu 0"
	echo "c5-m4032k-2threads|-m 72123137 -fft 4032 -iters 100 -radset 0 -shift 0 -cpu 0:1"
	echo "c5-F24-1008k-1thread|-f 24 -fft 1008 -iters 100 -radset 0 -shift 0 -cpu 0"
	echo "c5-F24-1008k-4threads|-f 24 -fft 1008 -iters 100 -radset 0 -shift 0 -cpu 0:3"
}

# 6. The self-test ladders as upstream CI runs them, on main and all only (random shifts; Mlucas
#    checks the residues against its own table)
ladders() {
	local s
	for s in tt t s; do echo "c6-s-$s|-s $s -cpu $ALL"; done
	for s in tt t s; do echo "c6-prp-s-$s|-prp -s $s -cpu $ALL"; done
}

THREADS=$(nproc --all)
CI_THREADS=${CI_THREADS:-4}
if [[ -n $LIST_CASES ]]; then
	ALL=${CASES_CPU:-0:$((CI_THREADS - 1))}
	cases
	exit 0
fi
ALL=0:$((CI_THREADS - 1))

# ---------------------------------------------------------------------------------------------
# Detach: run again in the background, immune to the session closing, and follow the log
# ---------------------------------------------------------------------------------------------
if [[ -z $FOREGROUND ]]; then
	mkdir -p "$BASE"
	if [[ -f $BASE/run.pid ]] && kill -0 "$(<"$BASE/run.pid")" 2>/dev/null; then
		echo "A run is already going (pid $(<"$BASE/run.pid")); following its log. Ctrl-C stops only the following."
		exec tail -n +1 -F "$LOG"
	fi
	: >"$LOG"
	self=$(readlink -f -- "$0")
	extra=()
	[[ -n $QUICK ]] && extra+=(--quick)
	setsid nohup bash "$self" --foreground "${extra[@]}" >>"$LOG" 2>&1 </dev/null &
	echo $! >"$BASE/run.pid"
	echo "Started in the background (pid $!), log $LOG. Following it; Ctrl-C stops only the following."
	echo "Follow it again later with: bash $self --follow"
	sleep 1
	exec tail -n +1 -F "$LOG"
fi

die() {
	echo "FATAL: $*"
	exit 1
}
say() { printf '\n=== %s UTC  %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# ---------------------------------------------------------------------------------------------
# 1. Machine and packages
# ---------------------------------------------------------------------------------------------
say "Machine"
[[ $MODE == avx512 ]] || echo "TEST RUN: building and running $MODE, not avx512"
for flag in avx512f avx512cd avx512dq avx512bw avx512vl; do
	[[ $MODE == avx512 ]] || break
	grep -qw "$flag" /proc/cpuinfo || die "this CPU lacks $flag: the AVX-512 build cannot run here"
done
CPU_MODEL=$(grep -m1 'model name' /proc/cpuinfo | sed 's/.*: //')
echo "CPU: $CPU_MODEL, $THREADS CPUs"
[[ $THREADS -ge $CI_THREADS ]] || die "needs at least $CI_THREADS CPUs"

need=()
for tool in gcc make git; do command -v "$tool" >/dev/null || need+=("$tool"); done
if [[ ${#need[@]} -gt 0 ]]; then
	say "Installing ${need[*]}"
	if [[ $(id -u) -eq 0 ]]; then
		dnf -y install "${need[@]}" || die "could not install ${need[*]}"
	else
		sudo -n dnf -y install "${need[@]}" || die "could not install ${need[*]} (sudo -n dnf failed)"
	fi
fi

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
CPU_TAG=$(echo "$CPU_MODEL" | tr -cs 'A-Za-z0-9' '-' | sed 's/^-//; s/-$//' | cut -c1-40)
OUT=$BASE/results/$CPU_TAG-$STAMP
mkdir -p "$OUT/logs"
{
	echo "date: $(date -u)"
	echo "cpu: $CPU_MODEL"
	echo "cpus: $THREADS, runs use $CI_THREADS threads (-cpu $ALL) unless the case says otherwise"
	echo "kernel: $(uname -r)"
	# shellcheck source=/dev/null # the system's file, not part of this script
	echo "os: $(. /etc/os-release && echo "$PRETTY_NAME")"
	echo "gcc: $(gcc --version | head -n1)"
	echo "avx512 flags: $(grep -o 'avx512[a-z0-9_]*' /proc/cpuinfo | sort -u | tr '\n' ' ')"
} >"$OUT/machine.txt"
lscpu >"$OUT/lscpu.txt"
cat "$OUT/machine.txt"

# ---------------------------------------------------------------------------------------------
# 2. Sources: one worktree per tree, each checked against the expected commit
# ---------------------------------------------------------------------------------------------
say "Fetching the trees"
SRC=$BASE/src
if [[ ! -d $SRC/.git ]]; then
	git clone -q --no-checkout --filter=blob:none "$REPO" "$SRC" || die "git clone failed"
fi
git -C "$SRC" fetch -q origin "+refs/heads/avx512/*:refs/remotes/origin/avx512/*" \
	"+refs/heads/$SCRIPT_REF:refs/remotes/origin/$SCRIPT_REF" || die "git fetch failed"
git -C "$SRC" show "origin/$SCRIPT_REF:avx512-references.tsv" >"$OUT/references.tsv" || die "references missing"
for tree in "${TREES[@]}"; do
	read -r name branch commit <<<"$tree"
	have=$(git -C "$SRC" rev-parse "origin/$branch") || die "branch $branch missing"
	[[ $have == "$commit" ]] || die "$branch is at $have, expected $commit"
	if [[ ! -d $BASE/trees/$name ]]; then
		git -C "$SRC" worktree add -q --detach "$BASE/trees/$name" "$commit" || die "worktree $name"
	fi
	echo "$name: $commit ($(git -C "$SRC" log -1 --format=%s "$commit"))" | tee -a "$OUT/machine.txt"
done

# ---------------------------------------------------------------------------------------------
# 3. Builds
# ---------------------------------------------------------------------------------------------
for tree in "${TREES[@]}"; do
	read -r name _ _ <<<"$tree"
	say "Building $name ($MODE)"
	if ! (cd "$BASE/trees/$name" && bash makemake.sh no_gmp "$MODE" >"$OUT/logs/build-$name.log" 2>&1); then
		tail -n 20 "$OUT/logs/build-$name.log"
		echo "BUILD FAILED: $name" | tee -a "$OUT/build-failures.txt"
	fi
done

# ---------------------------------------------------------------------------------------------
# 4. Runs
# ---------------------------------------------------------------------------------------------
# One row per radix set the run printed (tree, case, radices, Res64, MaxErr, notes), then one
# (exit) row with the exit status
parse() {
	awk -v tree="$1" -v id="$2" -v ec="$3" '
		function flush() {
			if (rad != "") printf "%s\t%s\t%s\t%s\t%s\t%s\n", tree, id, rad, (res == "" ? "-" : res), (err == "" ? "-" : err), (note == "" ? "-" : note)
			rad = ""; res = ""; err = ""; note = ""
		}
		/Using complex FFT radices/ { flush(); $1 = $2 = $3 = $4 = ""; gsub(/^ +| +$/, ""); gsub(/ +/, ","); rad = $0; next }
		/Res64: [0-9A-F]+\./ {
			match($0, /Res64: [0-9A-F]+/); res = substr($0, RSTART + 7, RLENGTH - 7)
			if (match($0, /MaxErr = [0-9]+\.[0-9]+/)) err = substr($0, RSTART + 9, RLENGTH - 9)
			next
		}
		/Res64 Error|ERROR|Halting|Return with code|Assertion|nonzero exit carry|roundoff|skipping this radix set|more threads than/ {
			line = $0; gsub(/\t/, " ", line); if (length(line) > 140) line = substr(line, 1, 140)
			note = (note == "" ? line : note " | " line)
		}
		END { flush(); printf "%s\t%s\t(exit)\t%s\t-\t-\n", tree, id, ec }
	'
}

run_one() { # tree binary id args...
	local name=$1 bin=$2 id=$3
	shift 3
	local dir=$OUT/runs/$name/$id ec
	mkdir -p "$dir"
	(cd "$dir" && timeout "$RUN_TIMEOUT" stdbuf -oL -eL "$bin" "$@" >run.log 2>&1)
	ec=$?
	cp "$dir/run.log" "$OUT/logs/$name.$id.log"
	parse "$name" "$id" "$ec" <"$dir/run.log" >>"$OUT/results.tsv"
	printf '  %-10s %-28s exit %3s  %s residue(s)\n' "$name" "$id" "$ec" "$(grep -c 'Res64: [0-9A-F]' "$dir/run.log")"
}

printf 'tree\tcase\tradices\tres64\tmaxerr\tnotes\n' >"$OUT/results.tsv"
mapfile -t CASES < <(cases)
mapfile -t LADDERS < <(ladders)
for tree in "${TREES[@]}"; do
	read -r name _ _ <<<"$tree"
	bin=$BASE/trees/$name/obj_$MODE/Mlucas
	[[ -x $bin ]] || continue
	say "Running the cases on $name"
	for c in "${CASES[@]}"; do
		read -r -a args <<<"${c#*|}"
		run_one "$name" "$bin" "${c%%|*}" "${args[@]}"
	done
	if [[ -z $QUICK && ($name == main || $name == all) ]]; then
		say "Self-test ladders and config-fermat.sh (F15 to F26) on $name"
		for c in "${LADDERS[@]}"; do
			read -r -a args <<<"${c#*|}"
			run_one "$name" "$bin" "${c%%|*}" "${args[@]}"
		done
		dir=$OUT/runs/$name/c6-config-fermat
		mkdir -p "$dir"
		sed 's/^MAX=29/MAX=26/' "$BASE/trees/$name/config-fermat.sh" >"$dir/config-fermat.sh"
		ln -sf "$bin" "$dir/Mlucas"
		(cd "$dir" && timeout 3600 bash config-fermat.sh -cpu "$ALL" >run.log 2>&1)
		ec=$?
		cat "$dir/run.log" >"$OUT/logs/$name.c6-config-fermat.log"
		parse "$name" c6-config-fermat "$ec" <"$dir/config-fermat.log" >>"$OUT/results.tsv"
		printf '  %-10s %-28s exit %3s\n' "$name" c6-config-fermat "$ec"
	fi
done

# ---------------------------------------------------------------------------------------------
# 5. Verdicts: each radix set against the AVX2/NOSIMD reference of the case (every radix set of a
#    case computes the same residue)
# ---------------------------------------------------------------------------------------------
say "Summary"
awk -F'\t' '
	FNR == NR { if (FNR > 1) ref[$1] = $2; next }
	FNR == 1 { next }
	$3 == "(exit)" { exitc[$1 "|" $2] = $4; key = $1 "|" $2; if (!(key in order)) { order[key] = ++k; keys[k] = key }; next }
	{
		key = $1 "|" $2
		if (!(key in order)) { order[key] = ++k; keys[k] = key }
		r = ref[$2]
		v = "OK"
		if ($4 == "-") {
			if ($6 ~ /skipping this radix set|more threads than|ERR_RADIX0_UNAVAILABLE|ERR_SKIP_RADIX_SET/) v = "SKIP"
			else if ($6 ~ /Halting|nonzero exit carry|roundoff|ERR_ROUNDOFF|ERR_CARRY/) v = "HALT"
			else if ($6 ~ /Assertion|ERR_ASSERT/) v = "ASSERT"
			else v = "NO-RESIDUE"
		}
		else if (r != "" && $4 != r) v = "WRONG"
		else if (r == "" && $2 !~ /^c6-/) v = "NO-REFERENCE"
		if ($6 ~ /Res64 Error/) v = "WRONG"
		if (v == "OK" && $5 != "-" && $5 + 0 >= 0.4) v = "OK-HIGH-ERR"
		if (v == "OK" && $6 ~ /ERROR|Halting|nonzero exit carry|Assertion/) v = "ERROR"
		if (v == "SKIP") { skip[key]++; next }
		n[key]++; if (v != "OK") { bad[key]++; nw[key]++; if (nw[key] <= 6) what[key] = what[key] " " $3 "=" v }
	}
	END {
		for (i = 1; i <= k; i++) {
			key = keys[i]; split(key, p, "|")
			if (nw[key] > 6) what[key] = what[key] " (+" nw[key] - 6 " more)"
			if (skip[key]) what[key] = what[key] " (" skip[key] " skipped)"
			printf "%s\t%s\t%d/%d\t%s\t%s\n", p[1], p[2], n[key] - bad[key], n[key], exitc[key], what[key]
		}
	}
' "$OUT/references.tsv" "$OUT/results.tsv" >"$OUT/verdicts.tsv"

{
	echo "# AVX-512 evidence, $CPU_MODEL"
	echo
	echo "~~~text"
	cat "$OUT/machine.txt"
	echo "~~~"
	echo
	echo "Each cell: radix sets whose Res64 matched the AVX2/NOSIMD reference (and Mlucas's own table)"
	echo "out of those run, the exit status, then the others: WRONG (wrong Res64), HALT (fatal roundoff"
	echo "or carry error), ASSERT, OK-HIGH-ERR (right Res64, MaxErr >= 0.4), NO-RESIDUE. Skipped radix"
	echo "sets (unsupported by the build) are only counted. Self-test (c6) residues are checked by Mlucas."
	echo
	header="| case |"
	rule="| --- |"
	for t in "${TREES[@]}"; do
		read -r n _ _ <<<"$t"
		header="$header $n |"
		rule="$rule --- |"
	done
	echo "$header"
	echo "$rule"
	cut -f2 "$OUT/verdicts.tsv" | awk '!s[$0]++' | while read -r id; do
		row="| $id |"
		for t in "${TREES[@]}"; do
			read -r n _ _ <<<"$t"
			cell=$(awk -F'\t' -v t="$n" -v c="$id" '$1 == t && $2 == c { printf "%s exit %s%s", $3, $4, $5 }' "$OUT/verdicts.tsv")
			row="$row ${cell:--} |"
		done
		echo "$row"
	done
	if [[ -f $OUT/build-failures.txt ]]; then
		echo
		echo "Build failures:"
		cat "$OUT/build-failures.txt"
	fi
} >"$OUT/summary.md"

tar -C "$(dirname "$OUT")" -czf "$OUT.tar.gz" --exclude=runs "$(basename "$OUT")"
cat "$OUT/summary.md"
echo
echo "Results: $OUT (tarball $OUT.tar.gz, $(du -h "$OUT.tar.gz" | cut -f1))"
if [[ -n ${RESULTS_S3-} ]]; then
	aws s3 cp "$OUT.tar.gz" "$RESULTS_S3/" && echo "Uploaded to $RESULTS_S3/"
fi
say "Done"
