# CCNE 2.0 installation and configuration on Linux

The compact Linux x86_64 distribution includes `ccne-genome`, `ccne-matrix` and the core executables. Extract it at its permanent location. Install runtime components as needed. Multiple installations can share databases on a separate disk.

## 1. Choose components

| Feature | Components | External database |
|---|---|---|
| Read quality control, SPAdes assembly and Prodigal CDS prediction | Core | None |
| Per-gene copy numbers and optional mapping plots | Core + `coverage` | None |
| Bakta annotation (default) | Previous components + `bakta` | Bakta 6.0 Light |
| Chromosome or plasmid origin prediction | Analysis components + `mob-suite` | Initialized MOB-suite 3.1.9 database |
| Orthogroup copy-number matrix for isolates of one species | Analysis components + `panaroo` | None |

Linux requires Perl and Bash. SPAdes needs Python 3.8 or later with the core package alone. It can use the Python interpreter supplied by the Bakta component. The installed runtimes work without Conda activation. For the original `ccne-acc` and `ccne-fast` programs, see the [full repository README](README.md).

## 2. Install the core and runtimes

Keep the required archives and the matching `SHA256SUMS` file together. Run these commands in the release directory using Bash.

```bash
release="$PWD"
sha256sum -c --ignore-missing SHA256SUMS
core=(ccne-linux-x86_64-*.tar.gz)
tar -xzf "${core[0]}"
cd "${core[0]%.tar.gz}"
scripts/install-runtime.sh coverage "$release"
```

Keep only one core archive in this directory. Check that each selected archive passes verification before extracting it. The installer selects the component archive, verifies its SHA-256 digest, extracts it under `binaries/linux/`, relocates the runtime and checks program versions. Install the components you need.

```bash
scripts/install-runtime.sh bakta "$release"
scripts/install-runtime.sh mob-suite "$release"
scripts/install-runtime.sh panaroo "$release"
```

Relocation usually runs once. To move CCNE, extract the core archive in the new location and reinstall the required components there. Existing database directories remain accessible through absolute paths.

### Verify the installation location

Run the following checks from the extracted core directory. The release directory and the extracted installation directory serve different purposes. The installer reads archives from the former and writes runtime files into the latter.

```bash
uname -sm
command -v perl bash
test -x bin/ccne-genome
test -x bin/ccne-matrix
cat config/runtime-archives.tsv
```

Expect `Linux x86_64` and paths to Perl and Bash. The runtime manifest lists the component name, archive filename and executable used for the version check. If the installer reports a missing archive, compare the filename with the manifest and check the release directory passed as the second argument. If a checksum fails, obtain the matching archive and checksum list from the same release before retrying.

## 3. Configure external databases

| Database | Official download | Default directory | Existing database |
|---|---|---|---|
| Bakta 6.0 Light for Bakta 1.11.4 | [db-light.tar.xz](https://zenodo.org/records/14916843/files/db-light.tar.xz?download=1) | `db/bakta/db-light/` | `--bakta-db /data/db/bakta/db-light` or `BAKTA_DB` |
| MOB-suite 3.1.9 reference data | [data.tar.gz](https://zenodo.org/records/10304948/files/data.tar.gz?download=1) | `db/mob-suite/` | `--origin-db /data/db/mob-suite` |

After installing the corresponding runtime, use the database downloader to prepare a shared directory.

```bash
bin/ccne-genome --download-db bakta --db-root /data/db/ccne
bin/ccne-genome --download-db mob-suite --db-root /data/db/ccne
```

Database setup runs independently of sample processing. Without `--db-root`, CCNE uses `db/` under the installation directory. A custom root contains the same `bakta/db-light/` and `mob-suite/` subdirectories. Pass the same root when running CCNE. Explicit `--bakta-db` and `--origin-db` paths take precedence. The `BAKTA_DB` environment variable can also override the Bakta path derived from the root. CCNE reuses a complete database and publishes new files only after successful download and initialization.

**Bakta** uses `bakta_db` to obtain the compatible Light database. To extract a manual download, create `db/bakta` and run `tar -xJf db-light.tar.xz -C db/bakta`. Select the directory containing `version.json`. For offline use, copy the complete initialized directory from a connected machine. [Bakta database documentation](https://github.com/oschwengers/bakta#database)

**MOB-suite** uses `mob_init` to download the reference database and build local indexes. For offline use, copy the complete initialized directory containing `status.txt`, `clusters.txt` and `taxa.sqlite`. [MOB-suite database documentation](https://github.com/phac-nml/mob-suite#databases)

## 4. Check the installation

The headerless TSV manifest has three columns in order, sample ID, R1 and R2. An optional fourth column gives an existing assembly FASTA. Resolve relative paths from the manifest directory.

```text
sampleA	reads/sampleA_R1.fastq.gz	reads/sampleA_R2.fastq.gz
```

```bash
bin/ccne-genome --help
bin/ccne-genome --in samples.tsv --check-input
bin/ccne-matrix --help
```

The input check validates the manifest and file accessibility. The Prodigal mode uses the core and `coverage` without an external database. Assembly and CDS prediction alone require only the core. The matrix requires at least two isolates of the same species. See the [user guide](GUIDE.en.md) for output formats and restarting a batch.

Each final TSV report has a corresponding HTML file. Open it in a browser to search, sort and browse pages offline. The optional plot index links to SVG files in its directory.

### Check a local manifest without starting a batch

Save the sample row above as `samples.tsv` and replace the two example paths with real files. The check prints the number of valid samples. It reads the manifest and checks file availability. It does not test the contents of the FASTQ files.

If the shell reports a missing command, confirm that you are in the extracted CCNE directory. If a file is missing, inspect the directory containing `samples.tsv` and check whether the relative path begins there. When a database is shared between installations, use an absolute directory path and confirm that the account running CCNE can read the files.

## 5. Rebuild the distribution

Maintainers can run `scripts/build-linux-release.sh /path/to/new-release` from a source checkout containing the runtime archives. The script builds the compact core from the Git commit and collects the runtime archives and checksums in one release directory. See `binaries/linux/` for upstream versions and reproducible environment lists.
