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
