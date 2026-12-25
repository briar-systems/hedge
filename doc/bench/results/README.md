# Results

One file per run, named `<date>-<hostname>.md`. Each names the machine, the tool
versions and the hedge version it came from, because a number from a different
machine is a different number.

| run | hedge | notes |
| --- | --- | --- |
| [2026-12-25-D00-0.33.0](2026-12-25-D00-0.33.0.md) | 0.33.0 | the machine was busier than in the run before, most of all during HTTP/3, so compare the servers in it with each other only |
| [2026-12-25-D00-0.31.0](2026-12-25-D00-0.31.0.md) | 0.31.0 | the machine was in ordinary use, so the rates of all three servers are lower than in the run before. CPU per request compares |
| [2026-12-24-D00-0.28.0](2026-12-24-D00-0.28.0.md) | 0.28.0 | the third run of the day, started and finished with nothing else busy on the machine |
| [2026-12-24-D00-0.27.0](2026-12-24-D00-0.27.0.md) | 0.27.0 | the second run of a day carries its hedge version in the name. Built with mach 8.24.6 where the one before used 8.24.5 |
| [2026-12-24-D00](2026-12-24-D00.md) | 0.25.0 | first run with nginx, and first with CPU per request. The rates of some HTTP/1.1 TLS cells look disturbed by other work on the machine, so read those loosely |
| [2026-09-05-D00](2026-09-05-D00.md) | 0.2.0 plus the fixes for #69, #70 and #71 | first published run |

Cells are marked one of three ways. An unmarked cell served every request it was
offered. A cell marked † served some and lost the rest, and keeps its numbers,
because a rate over what completed still says how far the server got. A cell
reading "served nothing" completed no request at all, and has no numbers because
a rate computed from zero completions is not a measurement. Every marked cell is
counted and explained at the bottom of the file.

To produce another:

```sh
./doc/bench/run.sh --smoke   # one short cell per protocol, writes nothing
./doc/bench/run.sh           # the full matrix, about 9 minutes
```
