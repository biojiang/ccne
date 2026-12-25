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

function chapters(file, lang) {
    const source = read(file).split(/^## /m).slice(1);
    if (source.length !== routes.length - 1) throw Error('Check chapter routes');
    const pages = source.map((chapter,i) => {
        const index = chapter.indexOf('\n');
        const title = chapter.slice(0,index).replace(/^\d+\. /,'');
        return {title, route: routes[i+1], html: markdown(chapter.slice(index+1))};
    });
    const zh = lang === 'zh';
    const download = zh ? [
        '### 下载示例结果',
        '[下载三株示例报告与 TSV](examples/ecoli-reports.zip)（约 2.7 MiB）。解压后打开 `ecoli-reports/_summary/sample_summary.html`。完整步骤见“三株大肠杆菌示例”。'
    ] : [
        '### Download example results',
        '[Download the three-strain reports and TSV files](examples/ecoli-reports.zip) (about 2.7 MiB). Extract the archive and open `ecoli-reports/_summary/sample_summary.html`. See the E. coli example for details.'
    ];
    const commands = zh ? [
        '### 选择命令',
        '在 CCNE 根目录运行命令。原版工具使用完整源码仓库，精简包提供 ccne-genome 和 ccne-matrix。',
        '| 命令 | 常见用途 | 输入 | 输出 |',
        '|---|---|---|---|',
        '| ccne-fast | 使用物种参考的快速估计 | 单端或双端清单 | 文本文件 |',
        '| ccne-acc | 使用已有组装的估计 | 测序文件与组装清单 | 文本文件 |',
        '| ccne-genome | 检查样本清单和管理批次 | 双端清单，可附组装 | 样本及汇总目录 |',
        '| ccne-matrix | 汇总同种样本的同源基因簇 | 已完成的批次目录 | 矩阵目录 |',
        '前三个命令的清单均为无表头 TSV，每行一个样本，字段之间必须使用制表符。下方示例展示列顺序，路径需替换为实际文件。旧版两个命令按当前工作目录解释相对路径，ccne-genome 按清单所在目录解释。',
        '### ccne-fast',
        '查阅参数和已配置的物种。清单第一列为样本编号，第二列为单端 FASTQ 或双端 R1。双端样本在第三列填写 R2。以下两行分别展示两种格式。',
        '### ccne-acc',
        '查看帮助。清单最后一列为与该样本对应的未压缩 FASTA 组装文件。单端共三列，双端共四列。',
        '### ccne-genome',
        '双端 R1 和 R2 都是必填项。第四列可填写已有的未压缩 FASTA。下例假设清单与 reads 目录位于同一层。样本编号必须唯一，文件名可以是 `.fastq.gz`。',
        '只检查清单和文件是否存在、非空及可读。下方命令使用服务器上的三株清单，成功时显示 `3 valid sample(s)`。检查不会生成报告。',
        '### ccne-matrix',
        '查看输入参数。`--in` 指向批次根目录，例如 `results/`。该目录包含 `_summary/` 和独立样本目录。下方展示最小目录结构中的关键文件。默认输出位于 `_summary/orthogroup_matrix/`。',
        '示例下载包仅供浏览，缺少完整批次所需的组装和注释文件。'
    ] : [
        '### Choose a command',
        'Run commands from the CCNE root. The legacy tools require the full repository. The compact distribution includes ccne-genome and ccne-matrix.',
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
    const instructions = zh ? [
        '### 准备运行目录和输入',
        '以下 Linux 命令在 CCNE 根目录执行。先将自己的双端 FASTQ 放入 reads 目录。S02 和 S03 表示两个同种样本。R1 与 R2 必须来自同一样本的配对测序。下面用 printf 写入真正的制表符，生成无表头的 samples.tsv。',
        '### 运行 ccne-genome',
        '先检查输入，再执行完整批次。Bakta 数据库需要提前安装，并将 /path/to/bakta-db 替换为数据库实际目录。--cpus 4 指定四个线程。首次运行时 results 必须是新的输出目录。',
        '程序按样本依次处理，完成后在 results/S02 和 results/S03 下写入样本结果，在 results/_summary 下写入批次汇总。查看终端输出定位失败的样本和步骤。',
        '### 中断后继续',
        '保持样本清单、参数和输出目录一致，追加 --resume。程序检查已有结果，复用可用步骤并重新生成 HTML。输入文件或配置改变时，先查看日志中的复用决定。',
        '### 运行 ccne-matrix',
        '在完整批次完成后运行。--in 指向 results 根目录，--out 指向新的矩阵目录。矩阵需要至少两个同种样本及对应的组装、注释和逐基因结果。',
        '### 打开结果并核对',
        '1. 打开 results/_summary/sample_summary.html，核对样本运行状态。',
        '2. 打开 results/S02/gene_copy_number.html 查看逐基因结果，同目录 TSV 可导入 R、Python 或电子表格。',
        '3. 打开 results/_summary/orthogroup_matrix/orthogroup_copy_number_matrix.html。选择 All orthogroups 查看全部簇，按簇 ID 或注释搜索。',
        '4. 点击热图单元格可定位表格记录。结合 orthogroup_status_matrix.html 区分 estimated、not_detected 和无法估计的 NA。',
        '5. 展开 Panaroo summary statistics 查看原始统计。跨电脑查看时复制整个报告目录，保留同目录导航。',
        '### 常见输入问题',
        '清单必须为 UTF-8 文本，用制表符分列。Excel 导出时选择制表符分隔文本，并删除表头。文件扩展名不能代替正确的内容格式。',
        'FASTQ 保存序列和质量值，FASTA 以 > 开头的记录名和后续序列组成。可选组装必须为未压缩 FASTA。同一个样本的两列 Reads 不能指向同一文件。',
        '--check-input 检查清单和文件可读性。该步骤通过后，仍应核对原始数据的完整性和配对关系。若输入路径报错，按清单所在目录解析相对路径。',
        '若输出目录已存在，恢复原任务使用 --resume，新任务使用另一个输出目录。矩阵任务的 --out 也应指定新目录。'
    ] : [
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
    const run = 'bin/ccne-genome --in samples.tsv --out results --bakta-db /path/to/bakta-db --cpus 4';
    const workflow = [
        ...instructions.slice(0, 2),
        ...block("printf 'S02\\treads/S02_R1.fastq.gz\\treads/S02_R2.fastq.gz\\nS03\\treads/S03_R1.fastq.gz\\treads/S03_R2.fastq.gz\\n' > samples.tsv"),
        ...instructions.slice(2, 4),
        ...block('bin/ccne-genome --in samples.tsv --check-input', run),
        ...instructions.slice(4, 7), ...block(run + ' --resume'),
        ...instructions.slice(7, 9),
        ...block('bin/ccne-matrix --in results --out results/_summary/orthogroup_matrix --cpus 4'),
        ...instructions.slice(9)
    ];
    const intro = [
        ...overview,
        ...fast, ...block('bin/ccne-fast --help', 'bin/ccne-fast --listsp'),
        ...block(single, paired),
        ...acc, ...block('bin/ccne-acc --help'),
        ...block(single + '\tassemblies/S01.fasta', paired + '\tassemblies/S02.fasta'),
        ...genome, ...block(paired, 'S03\treads/S03_R1.fastq.gz\treads/S03_R2.fastq.gz\tassemblies/S03.fasta'),
        check, ...block('bin/ccne-genome --help', 'bin/ccne-genome --in validation/ecoli/samples.tsv --check-input'),
        ...matrix, ...block('bin/ccne-matrix --help'),
        ...block('results/', '  _summary/sample_summary.tsv', '  _summary/gene_copy_number.tsv',
            '  S02/assembly.fasta', '  S02/genes.gff', '  S02/gene_copy_number.tsv', '  S02/repeat_gene_groups.tsv',
            '  S03/ ...'),
        archive, ...workflow, ...download
    ].join('\n');
    pages.unshift({title:zh?'快速开始':'Quick start',route:routes[0],html:markdown(intro)});
    return pages;
}
const english = read('GUIDE.en.md');
fs.writeFileSync(path.join(root, 'docs/guide.en.md'), english
    .replaceAll('](GUIDE.zh-CN.md)', '](../GUIDE.zh-CN.md)')
    .replaceAll('](docs/examples/', '](examples/')
    .replaceAll('](INSTALL.en.md)', '](../INSTALL.en.md)'));
const data = {zh:chapters('GUIDE.zh-CN.md','zh'),en:chapters('GUIDE.en.md','en')};
const template = read('docs/template.html');
const html = template.replace('<!--CHAPTERS-->', () => JSON.stringify(data).replaceAll('<','\\u003c'));
fs.writeFileSync(path.join(root,'docs/index.html'),html);
