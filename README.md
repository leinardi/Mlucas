# AVX-512 evidence for the fixes listed in primesearch/Mlucas#224

This branch holds only a test script. It builds upstream `main` and `main` merged with each fix
PR set in AVX-512 mode, runs the cases those PRs fix, and checks every residue against references
computed on the AVX2 and NOSIMD builds of the same `main` (`avx512-references.tsv`).

| Tree (fork branch) | Contents |
| --- | --- |
| `avx512/main` | upstream `main` at a75ab56 |
| `avx512/pr211-214` | `main` + #211 + #214 |
| `avx512/pr364` | `main` + #364 |
| `avx512/pr319` | `main` + #319 |
| `avx512/pr1008` | `main` + #205 (which carries #175 and #204's change) + #207 |
| `avx512/all` | `main` + all of the above |

## Run

On an x86-64 machine with AVX-512 (F, CD, DQ, BW, VL), for example an AWS c7a or c7i instance:

```bash
cd ~
curl -fsSLO https://raw.githubusercontent.com/leinardi/Mlucas/avx512-evidence/avx512-evidence.sh
bash avx512-evidence.sh
```

It installs `gcc`, `make` and `git` with `dnf` if they are missing, detaches itself so that it
survives a closed session, and follows its own log. `bash avx512-evidence.sh --follow` follows it
again. The summary is printed at the end and kept in
`~/avx512-evidence/results/<cpu>-<time>/summary.md`, with the raw logs in a tarball next to it.
`--quick` skips the self-test ladders and `config-fermat.sh`. Every run uses 4 threads, as
upstream CI does, so 4 vCPUs are enough; it takes about 5 minutes on a 16-core Ryzen in AVX2 mode.
