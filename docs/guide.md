# CCNE User Guide and Three-Isolate Validation

This guide covers the Linux x86_64 development branch `codex/genome-workflow`. The software checks used revision `ef564037`. Paths are relative to the CCNE root unless otherwise stated. The example server uses `/data/codex/ccne`.

## 1. Choose a command

| Command | Purpose | Input and output |
|---|---|---|
| `ccne-fast` | Legacy rapid estimation | Reads a sample list and species information and writes a text report |
| `ccne-acc` | Legacy assembly-based estimation | Reads sample and assembly files and writes a text report |
| `ccne-genome` | Genome-wide workflow | Reads a paired FASTQ manifest and creates sample directories and batch reports |
| `ccne-matrix` | Compare isolates of one species | Reads a completed batch and produces orthogroup matrices |

The modular Linux package includes the last two commands. The legacy commands require the full source repository. The three-isolate example uses existing reports. This validation did not run the legacy target analyses or combine copy-number analysis with plasmid localization.

## 2. Installation and checks

Check the architecture and available Perl and Bash versions. Install the runtimes at their final paths because the installer relocates the interpreter paths.

```bash
uname -sm
perl -v
bash --version
```

### 2.1 Modular distribution

Start in the release directory containing a single core archive, selected runtime archives and the checksums for the same build.

```bash
release="$PWD"
sha256sum -c --ignore-missing SHA256SUMS
core=(ccne-linux-x86_64-*.tar.gz)
tar -xzf "${core[0]}"
cd "${core[0]%.tar.gz}"
```

The installer verifies the archive, extracts it and checks the executable version. No Conda activation is required.

| Component | Purpose | Requirements |
|---|---|---|
| Core | Read QC, SPAdes, Prodigal and reports | Python 3.8 or later for standalone SPAdes |
| `coverage` | Depth and GC correction | Required for copy-number reports |
| `bakta` | Default functional annotation | Compatible Bakta Light database |
| `panaroo` | Orthogroup matrix | Completed samples from one species |
| `mob-suite` | Optional origin reports | Initialized reference database |

Install the components needed for the default annotation and matrix tools.

```bash
scripts/install-runtime.sh coverage "$release"
scripts/install-runtime.sh bakta "$release"
scripts/install-runtime.sh panaroo "$release"
```

To move an installation, reinstall the components at the new path. The [English installation guide](../INSTALL.md) lists versions, download links and offline configuration details.

### 2.2 Add CCNE to PATH

From the CCNE installation directory, add its \`bin/\` directory to the front of your Bash search path. For example, if CCNE is installed at \`/data/codex/ccne\`, the first command adds \`/data/codex/ccne/bin\` for the current terminal.

\`\`\`bash
export PATH="$PWD/bin:$PATH"
command -v ccne-genome
command -v ccne-matrix
\`\`\`

Check that both paths point to this installation. To keep the setting for future interactive Bash sessions, run the following command once from the same directory. It saves the absolute path and preserves the existing search path when Bash starts.

\`\`\`bash
printf '\nexport PATH=%q:"$PATH"\n' "$PWD/bin" >> ~/.bashrc
\`\`\`

You can now invoke CCNE by name from any directory. Relative input and output paths still depend on the working directory or the manifest location, as described below.

### 2.3 External databases

The default database root is `db/`. The `--db-root DIR` option changes the parent of `bakta/db-light/` and `mob-suite/`. Explicit database paths take priority. For Bakta the precedence is `--bakta-db`, then `BAKTA_DB`, then the root layout.

The standalone installer reuses an initialized database. A failed installation leaves the existing destination intact and does not publish incomplete files.

```bash
ccne-genome --download-db bakta --db-root /data/db/ccne
```

For a shared installation, verify that `/data/db/ccne/bakta/db-light/version.json` exists. For an offline installation, copy the entire initialized directory and retain its internal paths. The [installation guide](../INSTALL.md) covers archive verification and database layouts.

### 2.4 Check the four commands

```bash
ccne-fast --help
ccne-acc --help
ccne-genome --version
ccne-matrix --version
ccne-genome --help
ccne-matrix --help
```

Run the first two checks only in the full source checkout. A help page confirms that the program starts. It does not check the input files or verify the external database.

## 3. Legacy ccne-fast and ccne-acc

The original manifest and text report formats are retained. The repository README contains the original Usage and Running sections.

| Field | ccne-fast | ccne-acc |
|---|---|---|
| Sample information | Sample ID and FASTQ paths | Sample ID, FASTQ paths and assembly |
| Reference | Species-specific housekeeping gene | Assembly reference |
| Report | Sample ID, reference and target coverage, standard deviations and estimate | Sample ID, reference and target coverage and estimate |

The legacy commands write a user-named text file. Their text files do not have the batch directory structure required for the new matrix command.

## 4. Three E. coli isolates

### 4.1 Download the example results

[Download the three-strain E. coli example](examples/ecoli-reports.zip) (about 2.7 MiB). The archive includes 14 English HTML reports, their 14 TSV files and the original Panaroo statistics. A browser is sufficient. The archive excludes raw FASTQ files, assemblies and databases.

1. Click the download link in the online guide and save `ecoli-reports.zip`. The offline guide includes the archive in `docs/examples/`. Keep the `examples` directory alongside the guide when copying it.
2. Verify the file in your download directory. Use `Get-FileHash .\ecoli-reports.zip -Algorithm SHA256` in Windows PowerShell or `sha256sum ecoli-reports.zip` on Linux. Compare the result with the digest below, ignoring case.
3. On Windows, right-click the ZIP and choose Extract All. On Linux, run `unzip ecoli-reports.zip`. Keep the folder structure intact so the navigation links work.
4. Open `ecoli-reports/_summary/sample_summary.html` in a browser with JavaScript enabled. If only the headers appear, check that you extracted the entire archive and allowed local scripts.

`3069959f38f5c9e0bc8333a16036246720f3f70857314b4843b78840bbdd612a`

### 4.2 Trace a record from the summary to the matrix

1. Search for `MG1655` in the sample summary. Its `run_status` is `completed` and `predicted_genes` is 4,975. Clear the search to see all three rows.
2. Open `MG1655/gene_copy_number.html` for the sample table. Use the top navigation to open the repeat group table. These historical reports use an earlier column layout.
3. Open `orthogroup_copy_number_matrix.html` in `_summary/orthogroup_matrix_annotated/`. Expand **Panaroo summary statistics** and check that Total genes is 4,724. The default **Different statuses** filter shows 557 groups.
4. Select **All orthogroups** and search for `group_0`. In Table view, check the row for MG1655, W3110 and BW25113. The values are 1.0000, 1.1169 and 1.0938 respectively. Match the full group ID because search also matches substrings.
5. Search for `group_2885` and select a hatched cell to locate it in the table. The status matrix shows `unresolved_gene` for MG1655 and BW25113, both with `NA` in the numeric table. W3110 has `estimated` and 1.7143.
6. Check the TSV in the same directory using the group ID and sample name. Search and pagination affect only the display. Select UTF-8 and tab separation when importing a TSV into a spreadsheet.

### 4.3 Samples and manifest

The example includes three E. coli K-12 laboratory strains. The manifest is `validation/ecoli/samples.tsv`.

| Sample | Run | Assembly length (bp) | Feature rows |
|---|---|---:|---:|
| MG1655 | DRR171212 | 5,062,502 | 4,975 |
| W3110 | SRR306102 | 4,549,274 | 4,454 |
| BW25113 | ERR10183273 | 4,848,595 | 4,661 |

The manifest is a tab-separated file without a header. Its first three columns are the unique sample ID, R1 and R2. An optional fourth column specifies an uncompressed assembly FASTA. Relative paths start at the manifest directory.

```text
MG1655	reads/DRR171212_1.fastq.gz	reads/DRR171212_2.fastq.gz
W3110	reads/SRR306102_1.fastq.gz	reads/SRR306102_2.fastq.gz
BW25113	reads/ERR10183273_1.fastq.gz	reads/ERR10183273_2.fastq.gz
```

Start IDs with a letter or digit. Subsequent characters can include letters, digits, underscores, periods and hyphens. Blank lines and comments starting with `#` are ignored. R1 and R2 must be different files.

### 4.4 Check the input

```bash
cd /data/codex/ccne
ccne-genome --in validation/ecoli/samples.tsv --check-input
```

The example returns `3 valid sample(s)`. This checks the manifest and whether each input is readable and nonempty. FASTQ integrity, pair order, databases and executable versions require separate checks.

### 4.5 Open existing reports

Open `validation/ecoli/results/_summary/sample_summary.html` in a browser. Keep related reports in the same directory when copying them to another computer so that the navigation links work.

The updated gene report is at `validation/ecoli/report-check.n1AKMM/_summary/gene_copy_number.html`. It adds `annotation` to the original 26 fields. The original per-sample reports still use the earlier layout.

## 5. ccne-genome options and execution

The program processes samples in manifest order. SPAdes and Bakta are the default assembly and annotation tools. If the manifest supplies an assembly, CCNE uses it directly. Assembly and mapping share the cleaned paired reads.

| Option | Meaning |
|---|---|
| `--in` | Manifest |
| `--out` | New output directory |
| `--cpus` | Threads, default 1 |
| `--check-input` | Validate input paths and exit |
| `--annotator` | Default `bakta` or CDS-only `prodigal` |
| `--annotation-only` | Stop after assembly and annotation |
| `--min-mapq` | Mapping quality cutoff, default 20 |
| `--min-confident-fraction` | Confident alignment fraction, default 0.8 |
| `--plot-mapping` | Per-feature and per-contig SVGs and index |
| `--predict-origin` | Optional origin report |
| `--orthogroup-matrix` | Orthogroup matrix for one species |
| `--resume` | Validate and reuse existing checkpoints |
| `--db-root`, `--bakta-db`, `--origin-db` | Database paths |

The annotation-only mode is incompatible with mapping plots and the matrix option. Matrix generation requires at least two samples of one species.

### 5.1 Interface example

Use a local test manifest with a fourth column pointing to an existing uncompressed assembly for each sample. The example checks the annotation-only interface and the behavior of a second run. Create the parent directory and choose an unused output name.

```bash
demo=tests/samples.tsv
mkdir -p tmp
out=tmp/guide-demo
ccne-genome --in "$demo" --out "$out" --annotation-only --annotator prodigal --cpus 2
ccne-genome --in "$demo" --out "$out" --annotation-only --annotator prodigal --cpus 2 --resume
```

Use a new output directory on the first run. Check `_summary/gene_features.html` and `_summary/sample_summary.html`. On a second run, the log should show `Reuse completed sample` and `Reuse batch summary`.

### 5.2 Resume a batch

The batch configuration is stored in `_ccne/run.json`. Each sample's `.ccne-checkpoints/` directory records stage state. Retain the sample IDs, order, analysis options and tool environment. Thread count may change. Input file signatures identify stages affected by changed inputs.

If a sample fails, the batch continues with the remaining samples and exits with a nonzero code. Check `run_status` and `error` in the batch summary, then inspect the hidden working directory for that sample. Use a fresh output directory when changing sample membership or analysis settings.

### 5.3 Diagnose a failed batch

Start with the batch summary and find the row with `run_status` set to `failed`. The `error` field identifies the failed step. If the summary is missing, inspect the terminal output and the sample working directory. Check that the output parent is writable and has free space. Keep the original directory intact while investigating.

| Symptom | What to check |
|---|---|
| Manifest rejected | Use tabs, omit the header and check that every ID is unique. |
| File missing | Resolve the path from the manifest directory. Check the exact spelling and case. |
| Assembly rejected | Confirm that the optional fourth column points to plain FASTA. |
| Existing output directory | Resume the original batch or choose a new path for a different batch. |
| Missing matrix input | Use the batch root containing both the sample directories and the summary. |

## 6. Single-sample reports

| File | Contents |
|---|---|
| `assembly.fasta` | Assembly sequences |
| `genes.gff` | Feature IDs, coordinates, strand and annotation |
| `genes.fna`, `proteins.faa` | Nucleotide and protein sequences |
| `gene_copy_number.tsv` | Gene-level report |
| `repeat_gene_groups.tsv` | Group-level repeat results |
| `coverage/` | QC, alignment, depth and GC correction files |
| `mapping_plots/index.html` | Optional SVG index |
| `contig_origin.tsv`, `gene_origin.tsv` | Optional origin reports |

### 6.1 Gene table

- Together `sample_id` and `gene_id` identify a record. Gene IDs can recur across samples.
- `contig`, `start`, `end` and `strand` locate a feature within the assembly. Coordinates are one-based and inclusive.
- `annotation` uses the GFF3 `product` or falls back to `Name`. Missing descriptions are `NA`.
- `gene_median_depth`, `contig_median_depth` and `reference_median_depth` describe corrected depth at three scales.
- `copy_number_estimate` is relative to the whole assembly and may be fractional. `gene_to_contig_depth_ratio` reports the local ratio.
- `status` records whether the estimate is available. Low-confidence alignments, missing coverage and repeat membership can lead to `NA`. A numerical zero has a different meaning.

For example, the archived MG1655 summary lists 4,975 predicted features, 4,867 estimates and 108 unresolved features. The last two counts sum to the predicted total. The repeat and low-confidence columns describe subsets of the unresolved features. Use the feature status to interpret an individual row.

### 6.2 Repeats and plots

Repeat IDs are sample-specific. A member may have an independent estimate of `NA` while a group result appears in `repeat_gene_groups.tsv`. Plots use original contig coordinates and show depth before and after correction. A red frame marks the feature interval.

### 6.3 Origin labels

The origin report distinguishes `plasmid_predicted`, `chromosome_candidate` and `unknown`. The label is inherited from the contig prediction. It does not establish physical location. The historical three-isolate run did not use this option.

## 7. Batch reports and ccne-matrix

The sample summary has one row per sample. The gene summary concatenates all sample rows. The orthogroup matrix has one row per cluster and one value column per sample.

The standalone `ccne-matrix` command reads a completed batch root containing sample directories and `_summary/`. The default destination is `_summary/orthogroup_matrix/`. Choose a new destination if the directory exists. Use `ccne-matrix --help` to see available options.

Open `validation/ecoli/results/_summary/orthogroup_matrix_annotated/orthogroup_copy_number_matrix.html` to view the example.

| File | Contents |
|---|---|
| `orthogroup_copy_number_matrix.tsv` | Group ID, annotation, member counts, length statistics and estimates |
| `orthogroup_status_matrix.tsv` | Status for each group and sample |
| `orthogroup_members.tsv` | Original IDs, coordinates, lengths and descriptions |
| `orthogroup_summary.tsv` | Member counts, detection and estimation totals |
| `unassigned_genes.tsv` | Unassigned CDS and non-CDS features |
| `panaroo_samples.tsv` | Sample mapping and assignment counts in a complete run |

The updated matrix adds seven metadata columns before sample values. They cover representative annotation, present samples, CDS count, average CDS count per present sample and minimum, maximum and mean CDS lengths in bp. Match the two matrices by group ID and column name. Conflicting sample names have a `sample:` prefix.

An undetected cluster in a processed sample has status `not_detected` and value 0. Unresolved estimates are `NA`. The `unresolved_gene` state indicates an unavailable independent estimate or a flagged member.

## 8. Using the HTML reports

Each final TSV has a matching HTML page with embedded data. Enable JavaScript in the browser.

1. Search by sample ID, gene ID, annotation or status across all columns.
2. Select a column heading to sort and select again to reverse the order. Empty and `NA` values appear last.
3. Choose 50, 100 or 250 rows per page and use the page controls.
4. Use the navigation to switch reports. A plot index links to the corresponding SVG files.
5. Use the original TSV for R or Python. Pagination affects display only.

### 8.1 Matrix status heatmap

If the matrix directory contains panaroo/summary_statistics.txt, expand **Panaroo summary statistics** below the title of any matrix report to see the original counts and thresholds.

All reports use English. CCNE-genome generates HTML when each sample and the batch summary finish. Resume refreshes reports for reused results. CCNE-matrix generates HTML when the matrix finishes. CCNE-fast and CCNE-acc retain their original output formats.

The HTML copy-number and status matrices initially show groups with differing sample statuses. Switch to all groups, or filter for undetected, unresolved or fully estimated groups. Green means estimated, gray means undetected and hatching means unresolved. Hover over or focus a cell to see its status. Select the cell to locate its source in the table. Search and filter settings persist when switching views.

### 8.2 Verify a report against its TSV

Open the HTML and TSV files with the same base name. Use the group ID and sample name to identify a matrix cell. A sorted HTML page can place a row at a different position from its TSV counterpart. For the downloadable example, the following read-only command prints the header and the matching row from the numeric matrix. Run it from the directory containing the extracted `ecoli-reports/` folder.

```bash
matrix=ecoli-reports/_summary/orthogroup_matrix_annotated
awk -F '	' 'NR == 1 || $1 == "group_2885"' "$matrix/orthogroup_copy_number_matrix.tsv"
```

The row contains `NA` for MG1655 and BW25113 and `1.7143` for W3110. The status table explains the missing estimates. In a spreadsheet, import the TSV as UTF-8 with tab separators and preserve identifiers as text.

## 9. Validation record

The current checks covered command loading, manifest validation, regression tests and existing report consistency. The historical biological runs are recorded separately.

| Check | Result |
|---|---|
| Regression suite | 186 checks passed across 9 test files |
| Command help | `ccne-fast`, `ccne-genome` and `ccne-matrix` loaded |
| `ccne-acc` | Missing `Math::CDF`, exit code 2 |
| Three-isolate manifest | Basic and matrix-mode checks passed |
| Invalid input | Incompatible options and missing matrix batch summaries were rejected |
| Synthetic fixture | Annotation-only mode, resume and HTML summary passed |
| Existing HTML | Headers and every cell match the TSV in 23 reports |
| Historical data | Three completed samples, 4,724 clusters and 13,146 assigned CDS |
| Origin and mapping plots | Synthetic tests only for these features |
| Legacy quantification and combined localization | Not executed in this validation |

The matrix contains 14,172 sample cells. Of these, 13,121 are `estimated`, 1,032 are `not_detected` and 19 are `unresolved_gene`. These counts describe report completeness. Accuracy requires independent reference data.

Run the regression suite from the source repository root.

```bash
TMPDIR="$PWD/tmp" prove -l t/*.t
```

The server's synthetic run logs are in `tmp/guide-check.1COPRk/`. The updated example summary is in `validation/ecoli/report-check.n1AKMM/_summary/`.
