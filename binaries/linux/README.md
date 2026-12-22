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
