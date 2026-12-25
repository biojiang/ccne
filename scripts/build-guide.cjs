// Build a self-contained documentation site with Node.js, no external packages.
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const read = name => fs.readFileSync(path.join(root, name), 'utf8').replace(/\r\n/g, '\n');
const escape = s => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const inline = s => escape(s).replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/\[([^\]]+)\]\((?:docs\/)?examples\/ecoli-reports\.zip\)/g, '<a href="examples/ecoli-reports.zip" download>$1</a>')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g, '$1 <code>$2</code>');
const routes = ['gettingstarted/quickstart','commands','installation','legacy','examples/ecoli',
    'genome','reports/samples','reports/matrix','reports/html','validation'];

function markdown(source) {
    const lines = source.trim().split('\n');
    let html = '', section = 0;
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        if (!line.trim()) continue;
        if (line.startsWith('### ')) {
            html += '<h2 id="s' + (++section) + '">' + inline(line.slice(4)) + '</h2>';
        } else if (line.startsWith('```')) {
            const code = [];
            while (++i < lines.length && lines[i] !== '```') code.push(lines[i]);
            if (i === lines.length) throw Error('Unclosed code block');
            html += '<pre><code>' + escape(code.join('\n')) + '</code></pre>';
        } else if (line.startsWith('|')) {
            const rows = [];
            while (lines[i]?.startsWith('|')) rows.push(lines[i++].slice(1,-1).split('|').map(x=>x.trim()));
            i--;
            if (rows.some(row => row.length !== rows[0].length)) throw Error('Inconsistent table columns');
            const row = (cells,tag) => '<tr>'+cells.map(c=>'<'+tag+'>'+inline(c)+'</'+tag+'>').join('')+'</tr>';
            html += '<div class="wide"><table><thead>'+row(rows[0],'th')+'</thead><tbody>'+
                rows.slice(2).map(r=>row(r,'td')).join('')+'</tbody></table></div>';
        } else if (/^(?:- |\d+\. )/.test(line)) {
            const tag = line.startsWith('- ') ? 'ul' : 'ol';
            html += '<'+tag+'>';
            while (/^(?:- |\d+\. )/.test(lines[i] || '')) {
                html += '<li>'+inline(lines[i++].replace(/^(?:- |\d+\. )/,''))+'</li>';
            }
            i--;
            html += '</'+tag+'>';
        } else html += '<p>'+inline(line)+'</p>';
    }
    return html;
}

function chapters(file) {
    const source = read(file).split(/^## /m).slice(1);
    if (source.length !== routes.length - 1) throw Error('Check chapter routes');
    const pages = source.map((chapter,i) => {
        const index = chapter.indexOf('\n');
        const title = chapter.slice(0,index).replace(/^\d+\. /,'');
        return {title, route: routes[i+1], html: markdown(chapter.slice(index+1))};
    });
    const download = [
        '### Download example results',
        '[Download the three-strain reports and TSV files](examples/ecoli-reports.zip) (about 2.7 MiB). Extract the archive and open `ecoli-reports/_summary/sample_summary.html`. See the E. coli example for details.'
    ];
    const commands = [
        '### Choose a command',
        'The examples below use paths relative to the CCNE root. The legacy tools require the full repository. The compact distribution includes ccne-genome and ccne-matrix.',
        '| Command | Common use | Input | Output |',
        '|---|---|---|---|',
        '| ccne-fast | Estimate using a species reference | Single-end or paired manifest | Text file |',
        '| ccne-acc | Estimate with an existing assembly | Reads and assembly manifest | Text file |',
        '| ccne-genome | Check inputs and manage a batch | Paired manifest with optional assemblies | Sample and summary directories |',
        '| ccne-matrix | Summarize orthogroups across samples of one species | Completed batch directory | Matrix directory |',
        'The first three commands use headerless TSV manifests with one sample per line. Separate fields with tabs. Replace the example paths with your own. The legacy commands resolve relative paths from the working directory. ccne-genome resolves them from the manifest directory.',
        '### ccne-fast',
        'Inspect the options and configured species. Column one is the sample ID. Column two is the single-end FASTQ or paired R1. Add R2 in column three for paired reads. The two rows illustrate both layouts.',
        '### ccne-acc',
        'Check the help page. The last column is the corresponding uncompressed assembly FASTA. Single-end rows have three columns and paired rows have four.',
        '### ccne-genome',
        'Both R1 and R2 are required. An optional fourth column specifies an existing uncompressed FASTA. Here the manifest sits alongside the reads directory. Sample IDs must be unique. Files can use the `.fastq.gz` extension.',
        'Check the manifest and verify that files exist, are readable and contain data. The example server returns `3 valid sample(s)` for this command. This check generates no reports.',
        '### ccne-matrix',
        'Inspect the options. `--in` points to a batch root such as `results/` containing `_summary/` and per-sample directories. The tree shows the key input files. The default output is `_summary/orthogroup_matrix/`.',
        'The downloadable reports are for browsing. The archive lacks the assemblies and annotations needed for a complete batch.'
    ];
    const block = (...lines) => ['```text', ...lines, '```'];
    const single = 'S01\treads/S01.fastq.gz';
    const paired = 'S02\treads/S02_R1.fastq.gz\treads/S02_R2.fastq.gz';
    const [overview, fast, acc, genome, check, matrix, archive] = [
        commands.slice(0, 9), commands.slice(9, 11), commands.slice(11, 13),
        commands.slice(13, 15), commands[15], commands.slice(16, 18), commands[18]
    ];
    const instructions = [
        '### Prepare the working directory and inputs',
        'Run these Linux commands from the CCNE root. Place your paired FASTQ files in reads. S02 and S03 represent two samples of the same species. R1 and R2 must be corresponding mates. printf writes actual tab separators to the headerless samples.tsv.',
        '### Run ccne-genome',
        'Check the input, then run the complete batch. Install the Bakta database first and replace /path/to/bakta-db with its directory. --cpus 4 uses four threads. Use a new results directory for the first run.',
        'Samples run sequentially. Sample outputs go to results/S02 and results/S03, and batch reports go to results/_summary. Read terminal messages to identify a failed sample and step.',
        '### Resume an interrupted batch',
        'Keep the manifest, parameters and output directory consistent and add --resume. The program checks existing results, reuses valid steps and refreshes HTML. When inputs or configuration change, inspect the reuse decisions in the log.',
        '### Run ccne-matrix',
        'Run this after the complete batch finishes. --in points to the results root and --out selects a new matrix directory. At least two samples of the same species and their assemblies, annotations and gene reports are required.',
        '### Open and check results',
        '1. Open results/_summary/sample_summary.html and check each sample status.',
        '2. Open results/S02/gene_copy_number.html for per-gene results. Import its TSV counterpart into R, Python or a spreadsheet.',
        '3. Open results/_summary/orthogroup_matrix/orthogroup_copy_number_matrix.html. Select All orthogroups and search by group ID or annotation.',
        '4. Select a heatmap cell to locate its table record. Consult orthogroup_status_matrix.html to distinguish estimated, not_detected and unresolved NA values.',
        '5. Expand Panaroo summary statistics. Copy the entire report directory when moving reports between computers to preserve navigation.',
        '### Common input problems',
        'Use UTF-8 text with tabs between columns. Export tab-delimited text from spreadsheets and remove the header. A filename extension does not establish the content format.',
        'FASTQ stores sequences and quality scores. FASTA records have a name line starting with > followed by sequence. Optional assemblies must be uncompressed FASTA. R1 and R2 must point to distinct files.',
        '--check-input checks the manifest and file readability. Also verify data integrity and mate pairing. Resolve relative paths from the manifest directory when investigating missing files.',
        'Use --resume to continue an existing batch or select another output directory for a new batch. The matrix --out directory must also be new.'
    ];
    const run = 'ccne-genome --in samples.tsv --out results --bakta-db /path/to/bakta-db --cpus 4';
    const workflow = [
        ...instructions.slice(0, 2),
        ...block("printf 'S02\\treads/S02_R1.fastq.gz\\treads/S02_R2.fastq.gz\\nS03\\treads/S03_R1.fastq.gz\\treads/S03_R2.fastq.gz\\n' > samples.tsv"),
        ...instructions.slice(2, 4),
        ...block('ccne-genome --in samples.tsv --check-input', run),
        ...instructions.slice(4, 7), ...block(run + ' --resume'),
        ...instructions.slice(7, 9),
        ...block('ccne-matrix --in results --out results/_summary/orthogroup_matrix --cpus 4'),
        ...instructions.slice(9)
    ];
    const pathSetup = [
        '### Add CCNE to PATH',
        'Open Bash in the CCNE installation directory. The first command adds its bin directory to your search path for this terminal. Check that both commands resolve to the installation you selected.',
        ...block('export PATH="$PWD/bin:$PATH"', 'command -v ccne-genome', 'command -v ccne-matrix'),
        'To keep this setting in future interactive Bash sessions, run the following command once from the same directory. It records the absolute path in ~/.bashrc. You can then call CCNE by name from any directory.',
        ...block(`printf '\\nexport PATH=%q:"$PATH"\\n' "$PWD/bin" >> ~/.bashrc`)
    ];
    const intro = [
        ...pathSetup,
        ...overview,
        ...fast, ...block('ccne-fast --help', 'ccne-fast --listsp'),
        ...block(single, paired),
        ...acc, ...block('ccne-acc --help'),
        ...block(single + '\tassemblies/S01.fasta', paired + '\tassemblies/S02.fasta'),
        ...genome, ...block(paired, 'S03\treads/S03_R1.fastq.gz\treads/S03_R2.fastq.gz\tassemblies/S03.fasta'),
        check, ...block('ccne-genome --help', 'ccne-genome --in validation/ecoli/samples.tsv --check-input'),
        ...matrix, ...block('ccne-matrix --help'),
        ...block('results/', '  _summary/sample_summary.tsv', '  _summary/gene_copy_number.tsv',
            '  S02/assembly.fasta', '  S02/genes.gff', '  S02/gene_copy_number.tsv', '  S02/repeat_gene_groups.tsv',
            '  S03/ ...'),
        archive, ...workflow, ...download
    ].join('\n');
    pages.unshift({title:'Quick start',route:routes[0],html:markdown(intro)});
    return pages;
}
const english = read('GUIDE.en.md');
fs.writeFileSync(path.join(root, 'docs/guide.en.md'), english
    .replaceAll('](docs/examples/', '](examples/')
    .replaceAll('](INSTALL.en.md)', '](../INSTALL.en.md)'));
const data = chapters('GUIDE.en.md');
const template = read('docs/template.html');
const html = template.replace('<!--CHAPTERS-->', () => JSON.stringify(data).replaceAll('<','\\u003c'));
fs.writeFileSync(path.join(root,'docs/index.html'),html);
