# Install CCNE 2.0 on Linux

This guide covers Bash on Linux x86_64. The [GitHub repository](https://github.com/biojiang/ccne) includes the four commands, core executables and pinned software lists. The [Releases page](https://github.com/biojiang/ccne/releases) currently lists v1.1.0. To install CCNE 2.0, use the source checkout below. If you already have the prebuilt archives, see [Offline installation](#5-offline-installation).

## 1. Download CCNE from GitHub

Check your platform and prerequisites.

```bash
uname -sm
command -v git bash perl curl tar bzip2
```

Expect `Linux x86_64`. On Debian or Ubuntu, an administrator can install missing tools as follows. SPAdes needs Python 3.8 or later and can use the interpreter supplied by the Bakta runtime.

```bash
sudo apt-get update
sudo apt-get install git perl curl ca-certificates tar bzip2 python3
```

Choose a permanent directory with space for the software and databases. If `$HOME/ccne` already exists, choose a new path.

```bash
git clone https://github.com/biojiang/ccne.git "$HOME/ccne"
cd "$HOME/ccne"
git rev-parse --short HEAD
ls bin config/runtime-archives.tsv
```

Record the commit ID. Git preserves executable permissions and symbolic links for the bundled programs. If you use **Code** → **Download ZIP** on GitHub, extract the archive on Linux and verify those permissions and links.

## 2. Install the required software

The repository includes SPAdes, Prodigal, BWA, BEDTools and HTStream under `binaries/linux/`. Select the additional components you need.

| Feature | Components | External database |
|---|---|---|
| Read quality control, SPAdes assembly and Prodigal CDS prediction | Core | None |
| Per-gene copy numbers and optional mapping plots | Core + `coverage` | None |
| Bakta annotation (default) | Previous components + `bakta` | Bakta 6.0 Light |
| Chromosome or plasmid origin prediction | Analysis components + `mob-suite` | Initialized MOB-suite 3.1.9 database |
| Orthogroup copy-number matrix for isolates of one species | Analysis components + `panaroo` | None |

### Install Micromamba

Skip this step if `micromamba --version` already works. From the CCNE directory, download the Linux executable using the [official Micromamba instructions](https://mamba.readthedocs.io/en/latest/installation/micromamba-installation.html).

```bash
mkdir -p "$HOME/.local"
curl -fL https://micro.mamba.pm/api/micromamba/linux-64/latest -o micromamba.tar.bz2
tar -xjf micromamba.tar.bz2 -C "$HOME/.local" bin/micromamba
export PATH="$HOME/.local/bin:$PATH"
micromamba --version
```

### Install runtime components

Run the commands for your selected components from the CCNE root. Micromamba downloads the exact packages listed in each `--file` and installs them under the corresponding `-p` path. Use an empty destination for each component.

```bash
micromamba create -y -p "$PWD/binaries/linux/coverage" --file binaries/linux/coverage-runtime-linux-64.txt
micromamba create -y -p "$PWD/binaries/linux/bakta" --file binaries/linux/bakta-runtime-linux-64.txt
micromamba create -y -p "$PWD/binaries/linux/panaroo" --file binaries/linux/panaroo-runtime-linux-64.txt
micromamba create -y -p "$PWD/binaries/linux/mob-suite" --file binaries/linux/mob-suite-runtime-linux-64.txt
```

CCNE finds these runtimes directly. Check the installed components without activating an environment.

```bash
binaries/linux/coverage/bin/samtools --version
binaries/linux/coverage/bin/computeGCBias --version
binaries/linux/coverage/bin/correctGCBias --version
binaries/linux/bakta/bin/bakta --version
binaries/linux/panaroo/bin/panaroo --version
binaries/linux/mob-suite/bin/mob_recon --version
```

The original `ccne-fast` and `ccne-acc` commands use the reference files in `db/` and configuration tables in `config/`. Keep these directories alongside `bin/`. To make the coverage tools available to the legacy commands, add their directory to the current shell.

```bash
export PATH="$PWD/binaries/linux/coverage/bin:$PATH"
```

### Add CCNE to PATH

From the CCNE installation directory, add its `bin/` directory to the front of your Bash search path. For example, if CCNE is installed at `/data/codex/ccne`, the first command adds `/data/codex/ccne/bin` for the current terminal.

```bash
export PATH="$PWD/bin:$PATH"
command -v ccne-genome
command -v ccne-matrix
```

Check that both paths point to this installation. To keep the setting for future interactive Bash sessions, run the following command once from the same directory. It saves the absolute path and preserves the existing search path when Bash starts.

```bash
printf '\nexport PATH=%q:"$PATH"\n' "$PWD/bin" >> ~/.bashrc
```

You can now invoke CCNE by name from any directory. Relative input and output paths still depend on the working directory or the manifest location, as described below.

### Verify the installation location

Run these checks from the CCNE root. The runtime manifest lists the filenames used for offline installations.

```bash
uname -sm
command -v perl bash
ccne-genome --version
ccne-matrix --version
ccne-genome --help
ccne-matrix --help
cat config/runtime-archives.tsv
```

Expect `Linux x86_64` and paths to Perl and Bash. The runtime manifest lists the component name, archive filename and executable used for the version check. If the installer reports a missing archive, compare the filename with the manifest and check the release directory passed as the second argument. If a checksum fails, obtain the matching archive and checksum list from the same release before retrying.

## 3. Configure external databases

| Database | Official download | Default directory | Existing database |
|---|---|---|---|
| Bakta 6.0 Light for Bakta 1.11.4 | [db-light.tar.xz](https://zenodo.org/records/14916843/files/db-light.tar.xz?download=1) | `db/bakta/db-light/` | `--bakta-db /data/db/ccne/bakta/db-light` or `BAKTA_DB` |
| MOB-suite 3.1.9 reference data | [data.tar.gz](https://zenodo.org/records/10304948/files/data.tar.gz?download=1) | `db/mob-suite/` | `--origin-db /data/db/ccne/mob-suite` |

The full checkout includes the legacy reference directories `db/AMR/` and `db/Housekeeping/`. The external databases below require separate installation.

### Download and initialize databases

Install the corresponding runtime first. Select a writable directory with enough space for both the downloaded archive and the extracted database. The example uses `/data/db/ccne`. Replace it with an absolute path you can write to. Choose the download commands for the components you installed.

```bash
mkdir -p /data/db/ccne
ccne-genome --download-db bakta --db-root /data/db/ccne
ccne-genome --download-db mob-suite --db-root /data/db/ccne
```

Database setup runs independently of sample processing. Without `--db-root`, CCNE uses `db/` under the installation directory. A custom root contains the same `bakta/db-light/` and `mob-suite/` subdirectories. Pass the same root when running CCNE. Explicit `--bakta-db` and `--origin-db` paths take precedence. The `BAKTA_DB` environment variable can also override the Bakta path derived from the root. CCNE reuses a complete database and publishes new files only after successful download and initialization.

### Verify the database paths

Check the files for the databases you installed. The downloader also checks the remaining required files and indexes. If it reports an incomplete installation, restore a complete copy or choose a new database root.

```bash
db_root=/data/db/ccne
ls -lh "$db_root/bakta/db-light/"{version.json,bakta.db,pscc.dmnd}
ls -ld "$db_root/bakta/db-light/amrfinderplus-db/latest"
ls -lh "$db_root/mob-suite/"{status.txt,clusters.txt,taxa.sqlite}
```

To use an existing Bakta installation in the current shell, set `BAKTA_DB` to the directory containing `version.json`.

```bash
export BAKTA_DB=/data/db/ccne/bakta/db-light
```

### Offline database setup

**Bakta** uses `bakta_db` to obtain the compatible Light database. To extract a manual download, create `db/bakta` and run `tar -xJf db-light.tar.xz -C db/bakta`. Select the directory containing `version.json`. For offline use, copy the complete initialized directory from a connected machine. [Bakta database documentation](https://github.com/oschwengers/bakta#database)

**MOB-suite** uses `mob_init` to download the reference database and build local indexes. For offline use, copy the complete initialized directory containing `status.txt`, `clusters.txt` and `taxa.sqlite`. [MOB-suite database documentation](https://github.com/phac-nml/mob-suite#databases)

## 4. Check the installation

The headerless TSV manifest has three columns in order, sample ID, R1 and R2. An optional fourth column gives an existing assembly FASTA. Resolve relative paths from the manifest directory.

```text
sampleA	reads/sampleA_R1.fastq.gz	reads/sampleA_R2.fastq.gz
```

```bash
ccne-genome --help
ccne-genome --in samples.tsv --check-input
ccne-matrix --help
```

The input check validates the manifest and file accessibility. The Prodigal mode uses the core and `coverage` without an external database. Assembly and CDS prediction alone require only the core. The matrix requires at least two isolates of the same species. See the [user guide](GUIDE.md) for output formats and restarting a batch.

Each final TSV report has a corresponding HTML file. Open it in a browser to search, sort and browse pages offline. The optional plot index links to SVG files in its directory.

### Check a local manifest without starting a batch

Save the sample row above as `samples.tsv` and replace the two example paths with real files. The check prints the number of valid samples. It reads the manifest and checks file availability. It does not test the contents of the FASTQ files.

If the shell reports a missing command, run `command -v ccne-genome` and check that your Bash PATH includes the installation directory’s `bin/` folder. If a file is missing, inspect the directory containing `samples.tsv` and check whether the relative path begins there. When a database is shared between installations, use an absolute directory path and confirm that the account running CCNE can read the files.

## 5. Offline installation

The compact core includes `ccne-genome` and `ccne-matrix`. Use the following steps if you have received the runtime archives and checksums from the same build. Check that the selected archives show `OK` before extracting them.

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

Return to [Add CCNE to PATH](#add-ccne-to-path) and then [Configure external databases](#3-configure-external-databases).

## 6. Rebuild the distribution

Maintainers can run `scripts/build-linux-release.sh /path/to/new-release` from a source checkout containing the runtime archives. The script builds the compact core from the Git commit and collects the runtime archives and checksums in one release directory. See `binaries/linux/` for upstream versions and reproducible environment lists.
