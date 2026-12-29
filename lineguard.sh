#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Native implementation. Keep the quoted delimiter so Bash leaves C intact.
native_source() {
    cat <<'END_NATIVE_C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct line {
    size_t bytes;
    int trailing, nul;
};

static int inspect(struct line row, size_t number, size_t limit, int unfinished, int verbose)
{
    int wide = row.bytes > limit;
    if (!(wide || row.trailing || row.nul || unfinished)) return 0;
    if (verbose)
        printf("line=%zu bytes=%zu%s%s%s%s\n", number, row.bytes,
               wide ? " long" : "", row.trailing ? " whitespace" : "",
               row.nul ? " NUL" : "", unfinished ? " missing-LF" : "");
    return 1;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    size_t limit = strtoul(argv[2], NULL, 10), lines = 0, issues = 0;
    int verbose = !strcmp(argv[1],"lint"), ch;
    struct line row = {0};
    /* Delay CR by one byte so a CRLF pair counts as a single delimiter. */
    int cr = 0;
    while ((ch = getchar()) != EOF) {
        if (ch == '\n') {
            issues += inspect(row, ++lines, limit, 0, verbose);
            row = (struct line){0};
            cr = 0;
            continue;
        }
        if (cr) {
            row.bytes++;
            row.trailing = 1;
        }
        cr = ch == '\r';
        if (!cr) {
            row.bytes++;
            row.trailing = ch == ' ' || ch == '\t';
            row.nul |= ch == 0;
        }
    }
    if (ferror(stdin)) return 1;
    if (cr) { row.bytes++; row.trailing = 1; }
    if (row.bytes) issues += inspect(row, ++lines, limit, 1, verbose);
    printf("lines=%zu flagged=%zu\n", lines, issues);
    if (fflush(stdout) || ferror(stdout)) return 1;
    return !strcmp(argv[1],"check") && issues ? 3 : 0;
}
END_NATIVE_C
}

# Compile once per source revision. Publish atomically for concurrent runs.
prepare_engine() {
    local cache digest
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/lineguard"
    digest=$(native_source | sha256sum)
    engine="$cache/${digest%% *}"
    mkdir -p -- "$cache"
    if [[ ! -O $cache || -L $cache || $(stat -c %a -- "$cache") != 700 ]]; then
        printf 'Expected a private cache directory (0700) at %s\n' "$cache" >&2
        return 1
    fi
    if [[ ! -x $engine ]]; then
        (
            stage=$(mktemp -d -- "$cache/.compile.XXXXXXXX")
            trap 'rm -rf -- "$stage"' EXIT
            native_source | "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Wpedantic -x c - -o "$stage/program"
            mv -fT -- "$stage/program" "$engine"
        )
    fi
}

if [[ ${1-} == --build ]]; then
    prepare_engine
    exit 0
fi


# --- Options ---
fail() { printf '%s\n' "$2" >&2; exit "$1"; }

config() {
    local row
    [[ -f $1 && -r $1 ]] || fail 2 'Unreadable configuration'
    while IFS= read -r row || [[ -n $row ]]; do
        case $row in
            ''|'#'*) ;;
            limit=*) limit=${row#*=} ;;
            color=*) color=${row#*=} ;;
            *) fail 2 'Unknown config entry' ;;
        esac
    done < "$1"
}

parse() {
    local file=${XDG_CONFIG_HOME:-$HOME/.config}/lineguard/config
    limit=100 color=auto quiet=0 dry=0 output=
    if [[ ${1-} == --help ]]; then usage; exit 0; fi
    if [[ ${1-} == --config ]]; then
        config "${2-}"; shift 2
    elif [[ -e $file ]]; then
        config "$file"
    fi
    while (($#)); do
        case $1 in
            --help|-h) usage; exit 0 ;;
            --quiet) quiet=1 ;;
            --dry-run) dry=1 ;;
            --plain) color=never ;;
            --limit|--color|--output)
                [[ -n ${2-} ]] || fail 2 "Missing value for $1"
                printf -v "${1#--}" '%s' "$2"; shift ;;
            *) break ;;
        esac
        shift
    done
    [[ $limit =~ ^(0|[1-9][0-9]{0,8})$ ]] || fail 2 'Invalid limit'
    [[ $color =~ ^(auto|never|always)$ ]] || fail 2 'Invalid color'
    (($# >= 2)) || fail 2 'See --help for usage'
    action=$1
    shift
    args=("$@")
}

usage() {
    cat <<'HELP'
Find text defects before committing generated files
Usage: lineguard [options] lint|summary|check FILE
Use - for stdin. Lint prints line numbers and reasons. Summary counts affected lines. Check returns 3 for any defect. Flags include lines exceeding the byte limit, trailing spaces or tabs, NUL bytes and missing final LF. CRLF is accepted. The scanner uses constant memory and measures bytes independently of display width.

--config FILE (first)   --limit N (default 100)   --output NEWFILE
--color auto|always|never   --plain   --quiet   --dry-run   --help
HELP
}

parse "$@"

# --- Actions ---
case $action in
    lint|summary|check) ;;
    *) fail 2 'Invalid command' ;;
esac
((${#args[@]} == 1)) || fail 2 'Expected one FILE'
input=${args[0]}
[[ $input == - || ( -f $input && -r $input ) ]] || fail 1 'Expected a readable file'
run() {
    if [[ $input == - ]]; then
        "$engine" "$action" "$limit"
    else
        "$engine" "$action" "$limit" < "$input"
    fi
}

if ((dry)); then
    printf 'Plan: %q ' "$action"
    printf '%q ' "${args[@]}"
    printf '(limit %s, output %q)\n' "$limit" "${output:-stdout}"
    exit 0
fi

prepare_engine

# Keep machine-readable reports free of terminal control sequences.
if [[ -n $output ]]; then
    dir=$(dirname -- "$output")
    exec 9<"$dir"
    flock -n 9 || fail 75 'Output directory busy'
    [[ ! -e $output && ! -L $output ]] || fail 1 'Report already exists'
    tmp=$(mktemp -- "$dir/.report.XXXXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    rc=0
    run 9<&- >"$tmp" || rc=$?
    ((rc == 0 || rc == 3)) || exit "$rc"
    ln -T -- "$tmp" "$output"
    exit "$rc"
elif ((quiet)); then
    run >/dev/null
elif [[ $color == always || ( $color == auto && -t 1 && -z ${NO_COLOR-} ) ]]; then
    run | awk '{printf "\033[36m%s\033[0m\n",$0}'
else
    run
fi
