# femx-project

Research workspace for integrating and evaluating the femx software stack in
reproducible numerical experiments.

## Software stack

- **ReSolve** is the linear-solver backend. It provides iterative and direct
  solvers for CPUs and NVIDIA GPUs.
- **femx** is the C++ finite-element core for forward and inverse analysis. It
  provides mesh and assembly utilities, Navier–Stokes models, PETSc and
  ReSolve execution paths, Python bindings, and HDF5/XDMF output.
- **femx-cfd** provides the CFD applications built on femx, including forward
  simulation and data-assimilation workflows driven by portable case files.
- **femx-studio** is the desktop GUI for vascular-surface preprocessing,
  volume-mesh generation, CFD setup, and forward execution with femx-cfd.
- **femx-ml** provides training, model export, C++ inference, and adapters for
  ML-assisted numerical computation with femx and ReSolve.

## Source profiles

`repo/dev/` contains the active development checkouts. `repo/release/`
contains tagged source checkouts used for fixed-version analyses. Each profile
is built into its corresponding repository-local Conda environment:

```text
repo/release/  ->  .conda/      fixed analysis environment
repo/dev/      ->  .conda-dev/  development and testing environment
```
