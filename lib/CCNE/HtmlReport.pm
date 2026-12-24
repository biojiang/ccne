package CCNE::HtmlReport;
use strict;
use warnings;
use Exporter qw(import);
use File::Temp qw(tempfile);
use JSON::PP;
use Encode qw(decode encode);
use utf8;
our @EXPORT_OK = qw(write_html_reports);

my $json = JSON::PP->new->ascii;
sub json_data {
    my ($data) = @_;
    my $text = $json->encode($data);
    # A TSV value must never end the inert JSON script element.
    $text =~ s/</\\u003c/g;
    return $text;
}

sub write_html_reports {
    my ($dir) = @_;
    opendir my $dh, $dir or die "Read report directory $dir: $!\n";
    my @files = sort grep { /\A[a-zA-Z0-9_]+\.tsv\z/ && -f "$dir/$_" } readdir $dh;
    closedir $dh;
    for my $file (@files) {
        my $output = "$dir/$file";
        $output =~ s/\.tsv\z/.html/;
        open my $in, '<:raw', "$dir/$file" or die "Read $dir/$file: $!\n";
        my $header = <$in> // die "Empty report $dir/$file\n";
        $header =~ s/\r?\n\z//;
        my @columns = split /\t/, decode('UTF-8', $header), -1;
        my ($out, $tmp) = tempfile('.html-XXXXXX', DIR => $dir, UNLINK => 1);
        my $mode = (stat $in)[2] & 0666;
        chmod $mode, $tmp or die "Set permissions on $tmp: $!\n";
        binmode $out, ':raw';
        print {$out} encode('UTF-8', <<'HTML');
<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'">
<title>CCNE</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#f4f7f6;color:#16352e;font:14px/1.5 system-ui,"Microsoft YaHei",sans-serif}
main{max-width:1700px;margin:auto;padding:24px 3vw}
h1{font-size:clamp(20px,3vw,30px);margin:12px 0;overflow-wrap:anywhere}
nav,section{display:flex;gap:12px;align-items:center;flex-wrap:wrap}
a{color:#08695b;text-underline-offset:3px}
nav a[aria-current]{font-weight:700;color:#16352e}
section{margin:18px 0}
input,select,button{font:inherit;padding:8px 12px;border-radius:6px;border:1px solid #afc6be;background:white;color:inherit}
input{flex:1;min-width:180px}
button{cursor:pointer}button:disabled{cursor:default;opacity:.45}
#count{font-variant-numeric:tabular-nums}
.scroll{background:white;overflow:auto;max-height:72vh;border:1px solid #c8d9d3;border-radius:8px}
table{border-spacing:0;min-width:100%;font-variant-numeric:tabular-nums}
th,td{padding:9px 12px;text-align:left;border-bottom:1px solid #e1e9e6;white-space:nowrap}
th{position:sticky;top:0;background:#dcebe5;z-index:2}
th button{padding:0;border:0;background:transparent;font-weight:650}
td:first-child,th:first-child{position:sticky;left:0;background:#edf5f2}
th:first-child{z-index:3;background:#dcebe5}
tr:hover td{background:#eaf4f1}
td.long{white-space:normal;min-width:270px;max-width:440px;overflow-wrap:anywhere}
td.na{color:#607a72}
@media print{section,nav{display:none}.scroll{max-height:none;overflow:visible}th,td:first-child{position:static}}
</style>
<main>
<nav aria-label="同目录报告"></nav>
<h1></h1>
<section>
<input type="search" aria-label="搜索全部列" placeholder="搜索全部列">
<label>每页 <select><option>50</option><option>100</option><option>250</option></select> 行</label>
<button id="prev">上一页</button><button id="next">下一页</button>
<span id="count" aria-live="polite"></span>
</section>
<div class="scroll"><table><thead><tr></tr></thead><tbody></tbody></table></div>
<noscript>请启用 JavaScript 查看表格，或直接打开同名 TSV 文件。</noscript>
</main>
<script type="application/json" id="report">
HTML
        print {$out} '{"file":', json_data($file), ',"files":', json_data(\@files),
            ',"columns":', json_data(\@columns), ',"rows":[';
        my $count = 0;
        while (my $line = <$in>) {
            $line =~ s/\r?\n\z//;
            my @row = split /\t/, decode('UTF-8', $line), -1;
            die "Invalid report row in $dir/$file\n" unless @row == @columns;
            print {$out} ($count++ ? ",\n" : ''), json_data(\@row);
        }
        close $in or die "Read $dir/$file: $!\n";
        print {$out} encode('UTF-8', <<'HTML');
]}</script>
<script>
"use strict";
const report = JSON.parse(document.getElementById("report").textContent);
const find = selector => document.querySelector(selector);
const search = find("input"), size = find("select"), body = find("tbody");
const prev = find("#prev"), next = find("#next");
const title = "CCNE · " + report.file.replace(/\.tsv$/, "");
document.title = find("h1").textContent = title;
for (const file of report.files) {
  const link = document.createElement("a");
  link.href = file.replace(/\.tsv$/, ".html");
  link.textContent = file.replace(/\.tsv$/, "");
  if (file === report.file) link.setAttribute("aria-current", "page");
  find("nav").append(link);
}
let rows = report.rows, page = 0, column = -1, direction = 1;
const collator = new Intl.Collator(undefined, {numeric:true, sensitivity:"base"});
const headings = report.columns.map((name, index) => {
  const th = document.createElement("th"), button = document.createElement("button");
  button.textContent = name;
  button.onclick = () => {
    direction = column === index ? -direction : 1;
    column = index;
    refresh();
  };
  th.append(button);
  find("thead tr").append(th);
  return th;
});
function refresh() {
  const query = search.value.trim().toLowerCase();
  rows = report.rows.filter(row => !query || row.some(v => v.toLowerCase().includes(query)));
  if (column >= 0) {
    rows.sort((a, b) => {
      const x = a[column], y = b[column];
      const missing = v => v === "NA" || v === "";
      if (missing(x) || missing(y)) return Number(missing(x)) - Number(missing(y));
      const numeric = Number.isFinite(Number(x)) && Number.isFinite(Number(y));
      return direction * (numeric ? Number(x) - Number(y) : collator.compare(x, y));
    });
  }
  headings.forEach((th, i) => {
    th.setAttribute("aria-sort", i !== column ? "none" : direction === 1 ? "ascending" : "descending");
    th.firstChild.textContent = report.columns[i] + (i === column ? direction === 1 ? " ↑" : " ↓" : "");
  });
  page = 0;
  render();
}
function render() {
  const limit = Number(size.value), start = limit * page;
  const fragment = document.createDocumentFragment();
  for (const row of rows.slice(start, start + limit)) {
    const tr = document.createElement("tr");
    row.forEach((value, i) => {
      const td = document.createElement("td");
      if (value === "NA") td.classList.add("na");
      if (value.length > 48) td.classList.add("long");
      if (report.columns[i] === "plot_file" && /^[A-Za-z0-9_.-]+\.svg$/.test(value)) {
        const link = document.createElement("a");
        link.href = value;
        link.textContent = value;
        td.append(link);
      } else td.textContent = value;
      tr.append(td);
    });
    fragment.append(tr);
  }
  body.replaceChildren(fragment);
  prev.disabled = page === 0;
  next.disabled = start + limit >= rows.length;
  const range = rows.length ? (start + 1) + "–" + Math.min(start + limit, rows.length) : "0";
  find("#count").textContent = range + " / " + rows.length + " 行";
  find(".scroll").scrollTop = 0;
}
search.oninput = refresh;
size.onchange = () => { page = 0; render(); };
prev.onclick = () => { page--; render(); };
next.onclick = () => { page++; render(); };
render();
</script>
</html>
HTML
        close $out or die "Write $tmp: $!\n";
        rename $tmp, $output or die "Publish $output: $!\n";
    }
}

1;
