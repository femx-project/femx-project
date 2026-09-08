# Cases

Cases are organized first by physical problem and then by study topic:

```text
cases/<physical-problem>/
├── mesh/
├── studies/<topic>/*.yaml
└── runs/
```

Each study YAML is a complete `femx-cfd` case that can be validated and run on
its own.

Pass the exact YAML file to the project scripts, for example:

```bash
bash scripts/local/verify.sh \
  cases/2d-cavity/studies/forward/re1000-resolve-cuda.yaml
bash scripts/local/run.sh \
  cases/2d-cavity/studies/linear-solver/re100-collect.yaml 1
```

For CPU/GPU comparisons, use the studies under
[`2d-cavity/studies/solver-comparison/`](2d-cavity/studies/solver-comparison/)
and [`3d-vessel/studies/solver-comparison/`](3d-vessel/studies/solver-comparison/).
Run `resolve-cpu`, `resolve-cuda`, and `petsc-serial` with one MPI process;
record the process count explicitly for `petsc-mpi`.
