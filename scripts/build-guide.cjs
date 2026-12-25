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
    const quick = zh ? [
        '### 检查三株样本清单',
        '在 Linux 服务器的 CCNE 根目录执行以下命令。示例使用 MG1655、W3110 和 BW25113 的双端 FASTQ。',
        '### 打开已有报告',
        '先查看批次汇总，再按样本和同源基因簇查看结果。报告在服务器上，下载 HTML 后可离线查看。',
        '### 验证范围',
        '三株的历史核心流程已完成。此次检查通过了 186 项自动化测试，并核对了 23 份 HTML。ccne-acc 因缺少 Math::CDF 未能启动。'
    ] : [
        '### Check the three-isolate manifest',
        'Run this command from the CCNE root on the Linux server. The example uses paired FASTQ files for MG1655, W3110 and BW25113.',
        '### Open existing reports',
        'Start with the batch summary, then inspect sample and orthogroup reports. Download the HTML files from the server to read them offline.',
        '### Validation scope',
        'The historical core workflow completed for all three strains. The current checks passed 186 automated tests and verified 23 HTML reports. ccne-acc could not start because Math::CDF was missing.'
    ];
    const download = zh ? [
        '### 下载示例结果',
        '[下载三株示例报告与 TSV](examples/ecoli-reports.zip)（约 2.7 MiB）。解压后打开 `ecoli-reports/_summary/sample_summary.html`。完整步骤见“三株大肠杆菌示例”。'
    ] : [
        '### Download example results',
        '[Download the three-strain reports and TSV files](examples/ecoli-reports.zip) (about 2.7 MiB). Extract the archive and open `ecoli-reports/_summary/sample_summary.html`. See the E. coli example for details.'
    ];
    const intro = [...download,quick[0],quick[1],'```bash',
        'bin/ccne-genome --in validation/ecoli/samples.tsv --check-input','```',
        '`3 valid sample(s)`',quick[2],quick[3],
        '- `validation/ecoli/results/_summary/sample_summary.html`',
        '- `validation/ecoli/report-check.n1AKMM/_summary/gene_copy_number.html`',
        '- `validation/ecoli/results/_summary/orthogroup_matrix_annotated/orthogroup_copy_number_matrix.html`',
        quick[4],quick[5]].join('\n');
    pages.unshift({title:zh?'快速开始':'Quick start',route:routes[0],html:markdown(intro)});
    return pages;
}
const data = {zh:chapters('GUIDE.zh-CN.md','zh'),en:chapters('docs/guide.en.md','en')};
const template = read('docs/template.html');
const html = template.replace('<!--CHAPTERS-->', () => JSON.stringify(data).replaceAll('<','\\u003c'));
fs.writeFileSync(path.join(root,'docs/index.html'),html);
