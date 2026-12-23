# Bundled CCNE genome tools (Linux x86_64)

- `spades.py`: launcher for SPAdes 4.2.0 (Bioconda build
  `spades-4.2.0-haf24da9_0`), with executables, Python modules, and settings
  in `spades/`. Requires system Python 3.8+ and a compatible Linux runtime.
  Package and source: https://anaconda.org/bioconda/spades and
  https://github.com/ablab/spades/tree/v4.2.0.
  See `spades/share/spades/LICENSE` and `GPLv2.txt`.
- `prodigal`: Prodigal 2.6.3 from Ubuntu 22.04 package
  `prodigal_1:2.6.3-5_amd64`.
  Source: https://github.com/hyattpd/Prodigal/tree/v2.6.3.
  Package copyright: `licenses/prodigal.txt`.
- `spades/lib/`: GCC 16.2 runtime shared libraries from conda-forge
  (`libstdcxx-16.2.0-h934c35e_4`, `libgcc-16.2.0-ha9f2e26_4`,
  `libgomp-16.2.0-he0feb66_4`). Source: https://github.com/conda-forge/ctng-compilers-feedstock
  and https://gcc.gnu.org/releases.html. License and runtime exception:
  `licenses/GPL-3.txt` and `licenses/gcc-runtime-exception.txt`.

CCNE searches the platform's bundled executables before searching PATH.

## Bakta runtime

Bakta 1.11.4 uses a packaged Linux x86_64 Python environment installed at
`binaries/linux/bakta/`. The explicit package specification
`bakta-runtime-linux-64.txt` records the pinned packages for rebuilding the
runtime with micromamba (the package manager is only needed to rebuild the runtime):

```sh
micromamba create -p "$PWD/binaries/linux/bakta" --file binaries/linux/bakta-runtime-linux-64.txt
```

The specification is an explicit Linux x86_64 package list, not a list
of dependencies to resolve dynamically. The packed runtime archive can be extracted and
relocated as described in the main README. Only build and setup require a
package manager; the installed runtime executes directly. Bakta 1.11.4
uses PyHMMER 0.11.4; PyHMMER 0.12 changes the name/accession attributes
to strings and is incompatible with its byte-decoding code.

## Coverage runtime

The GC correction and BAM processing use deepTools 3.5.6 and samtools 1.21
from `coverage/` (Linux x86_64). The separate relocatable runtime archive is
`coverage-runtime-linux-x86_64.tar.gz`; recreate the exact package set with:

```sh
micromamba create -p "$PWD/binaries/linux/coverage" --file binaries/linux/coverage-runtime-linux-64.txt
```

See the main README for unpacking and relocation. No activation is required
during analysis.

## Optional MOB-suite runtime

MOB-recon (MOB-suite 3.1.9) provides contig-level source predictions when
CCNE is run with `--predict-origin`. Install or extract the Linux x86_64
runtime into `binaries/linux/mob-suite/`. A compatible initialized MOB-suite
database is managed separately in `db/mob-suite/`.

For the prebuilt relocatable runtime
`mob-suite-runtime-3.1.9-linux-x86_64.tar.gz`:

```sh
mkdir binaries/linux/mob-suite
tar -xzf binaries/linux/mob-suite-runtime-3.1.9-linux-x86_64.tar.gz -C binaries/linux/mob-suite
binaries/linux/mob-suite/bin/python binaries/linux/mob-suite/bin/conda-unpack
```

To recreate the runtime from the pinned package specification:

```sh
micromamba create -p "$PWD/binaries/linux/mob-suite" --file binaries/linux/mob-suite-runtime-linux-64.txt
```

MOB-suite's package installation may initialize the default database
within its runtime. Use an initialized database directory of your choice
with CCNE's `--origin-db`, or initialize your own database directory once
with the bundled executable:

```sh
mkdir -p db/mob-suite
PATH="$PWD/binaries/linux/mob-suite/bin:$PATH" binaries/linux/mob-suite/bin/mob_init -d "$PWD/db/mob-suite"
```

Routine CCNE analyses use the bundled runtime directly and do not require
Conda activation. The official MOB-suite database archive is hosted at
https://zenodo.org/records/10304948.

## Optional Panaroo runtime

Panaroo 1.8.1 clusters CDS annotations across isolates of the same species
for `ccne-genome --orthogroup-matrix` and `ccne-matrix`. The Linux x86_64
runtime is installed in `binaries/linux/panaroo/`.

To install the relocatable package:

```sh
mkdir binaries/linux/panaroo
tar -xzf binaries/linux/panaroo-runtime-1.8.1-linux-x86_64.tar.gz -C binaries/linux/panaroo
binaries/linux/panaroo/bin/python binaries/linux/panaroo/bin/conda-unpack
```

Or rebuild from the explicit package list:

```sh
micromamba create -p "$PWD/binaries/linux/panaroo" --file binaries/linux/panaroo-runtime-linux-64.txt
```

CCNE sets the executable search path for Panaroo and its bundled dependencies
during the run. It requires no separate reference database or activated Conda
environment.
