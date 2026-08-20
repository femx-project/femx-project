# femx-project

The project owns two CUDA/ReSolve/PETSc runtimes on both the local PC and
balthasar210:

```text
.conda/       fixed releases built from repo/release/
.conda-dev/   current development sources built from repo/
```

Both environments install the CUDA compiler and required CUDA libraries from
`environment.yml`. Only the NVIDIA driver is provided by the host system.
ReSolve is built and installed into each Conda prefix, so neither profile uses
an external ReSolve prefix or the system CUDA Toolkit.

## Local development environment

Create or update the development environment from the local repositories under
`repo/`:

```bash
bash scripts/local/setup.sh --develop
conda activate ./.conda-dev
```

The development profile builds the `develop` branch at `repo/resolve`, includes
`femx-ml`, and installs the test tools. PyTorch is not part of the environment
yet. Update ReSolve explicitly when a newer development revision is wanted:

```bash
git -C repo/resolve pull --ff-only
bash scripts/local/setup.sh --develop
```

Local CFD commands select this environment with `--develop`:

```bash
bash scripts/local/verify.sh --develop CASE_YAML
bash scripts/local/run.sh --develop CASE_YAML
```

## Fixed local environment

The stable profile checks out the versions in `versions.env` below
`repo/release/` and builds them into `.conda`:

```bash
bash scripts/local/setup.sh
bash scripts/local/setup.sh --check
```

## balthasar210

The repository's `remote.env` contains the single server configuration. Remote
commands connect directly as `ku1104` using that one configuration. The
complete project is kept at
`/home/ku1104/dev/femx-project`, including `repo/`, `.conda`, and `.conda-dev`.

Build or verify the fixed runtime:

```bash
bash scripts/remote/setup.sh
bash scripts/remote/setup.sh --check
```

Build or verify the development runtime:

```bash
bash scripts/remote/setup.sh --develop
bash scripts/remote/setup.sh --develop --check
```

Submit calculations with the fixed or development runtime:

```bash
bash scripts/remote/submit.sh CASE_YAML [MPI_PROCESSES]
bash scripts/remote/submit.sh --develop CASE_YAML [MPI_PROCESSES]
```

The server build targets CUDA architecture 86 for its RTX A4500 GPUs. Local
builds continue to use the architecture in `versions.env`.
