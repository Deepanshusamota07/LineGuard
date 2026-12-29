#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Older checkouts used --build to prepare a binary. Bash runs directly.
if [[ ${1-} == --build ]]; then exit 0; fi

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
# Read bytes in bounded chunks so NULs and a missing final LF survive.
inspect() {
    od -An -v -tu1 | awk -v mode="$action" -v limit="$limit" '
    function finish(unfinished, flags) {
        lines++
        flags = (width > limit ? " long" : "") (space ? " whitespace" : "") \
                (nul ? " NUL" : "") (unfinished ? " missing-LF" : "")
        if (flags != "") {
            issues++
            if (mode == "lint") printf "line=%d bytes=%d%s\n",lines,width,flags
        }
        width=space=nul=cr=0
    }
    {
        for (i=1; i<=NF; i++) {
            byte=$i
            if (byte == 10) { finish(0); continue }
            if (cr) { width++; space=1 }
            cr=(byte == 13)
            if (cr) continue
            width++
            space=(byte == 32 || byte == 9)
            if (byte == 0) nul=1
        }
    }
    END {
        if (cr) { width++; space=1 }
        if (width) finish(1)
        printf "lines=%d flagged=%d\n",lines,issues
        if (mode == "check" && issues) exit 3
    }' || {
        local -a status=("${PIPESTATUS[@]}")
        ((status[0] == 0)) || return 1
        return "${status[1]}"
    }
}

run() {
    if [[ $input == - ]]; then
        inspect
    else
        inspect < "$input"
    fi
}

if ((dry)); then
    printf 'Plan: %q ' "$action"
    printf '%q ' "${args[@]}"
    printf '(limit %s, output %q)\n' "$limit" "${output:-stdout}"
    exit 0
fi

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
