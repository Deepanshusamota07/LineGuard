# LineGuard

Find text defects before committing generated files.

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

The Bash entry point validates options in `lib/options.sh` and dispatches
through `lib/actions.sh`. The C engine in `src/engine.c` produces plain
reports. Color is automatic on terminals unless NO_COLOR is set.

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
