# LineGuard

Find text defects before committing generated files.

## Single-file usage

The executable and all application logic live in [`lineguard.sh`](lineguard.sh).
Copy just that file to a Linux machine and run `bash lineguard.sh --help`.
The original `bin/lineguard` command is a symlink to the same script.

Bash compiles the embedded C11 code on demand with `cc` and reuses it
under `${XDG_CACHE_HOME:-$HOME/.cache}/lineguard/`. Use a private, executable
cache directory. Make is optional for normal use.

## Quick start

Linux with Bash 4.4+, Make, a C11 compiler, GNU coreutils, awk and
util-linux (flock). Run from the checkout as an ordinary user.

```bash
make
make test
printf 'clean\ntrailing \nunfinished' | bin/lineguard lint -
bin/lineguard --limit 200 check README.md
```

## How it works

`lineguard [options] lint|summary|check FILE`

Use - for stdin.
Lint prints line numbers and reasons.
Summary counts affected lines.
Check returns 3 for any defect.
Flags include lines exceeding the byte limit, trailing spaces or tabs, NUL bytes and missing final LF.
CRLF is accepted.
The scanner uses constant memory and measures bytes independently of display width.

The script validates options and dispatches commands to the embedded C engine.
Reports use plain text. Color is automatic on terminals unless NO_COLOR is set.

## Automation

Copy [config.example](config.example) to `~/.config/lineguard/config` or
pass `--config FILE` first. The default limit is 100. Options override
literal settings. Use `--dry-run` to preview arguments or `--quiet` for
status alone. Place options before the command.

`--output NEWFILE` locks the report directory, then publishes a complete
plain report by hard link without replacing existing files. Use a local
filesystem with hard-link support. Threshold violations still produce a
report. Use a distinct filename for each scheduled run.

| Exit | Meaning |
|---|---|
| 0 | Success |
| 1 | Input or execution error |
| 2 | Invalid usage or configuration |
| 3 | Policy violation |
| 75 | Report directory busy |

See `bin/lineguard --help` or `man -l man/lineguard.1`.
