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
        '查看帮助。清单最后一列为与该样本对应的未压缩 FASTA 组装文件。单端共三列，双端共四列。当前示例服务器缺少 Perl 模块 `Math::CDF`，此命令的帮助入口也会报错。',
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
        'Check the help page. The last column is the corresponding uncompressed assembly FASTA. Single-end rows have three columns and paired rows have four. The example server lacks the Perl module `Math::CDF`, so even the help command fails there.',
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
        archive, ...download
    ].join('\n');
    pages.unshift({title:zh?'快速开始':'Quick start',route:routes[0],html:markdown(intro)});
    return pages;
}
const data = {zh:chapters('GUIDE.zh-CN.md','zh'),en:chapters('docs/guide.en.md','en')};
const template = read('docs/template.html');
const html = template.replace('<!--CHAPTERS-->', () => JSON.stringify(data).replaceAll('<','\\u003c'));
fs.writeFileSync(path.join(root,'docs/index.html'),html);
