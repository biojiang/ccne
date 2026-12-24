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

# Match samples by header and groups by ID, including matrices with extra
# metadata columns or a different row order in the status report.
sub matrix_status {
    my ($dir, $file, $columns) = @_;
    return unless $file =~ /\Aorthogroup_(?:copy_number|status)_matrix\.tsv\z/;
    my $path = "$dir/orthogroup_status_matrix.tsv";
    return unless -f $path;
    open my $fh, '<:raw', $path or die "Read $path: $!\n";
    my $header = <$fh> // die "Empty matrix $path\n";
    $header =~ s/\r?\n\z//;
    my ($key, @samples) = split /\t/, decode('UTF-8', $header), -1;
    die "Invalid status matrix header in $path\n" unless $key eq 'orthogroup_id' && @samples;
    my %indices;
    for my $i (0 .. $#$columns) {
        die "Duplicate matrix column in $file\n" if exists $indices{$columns->[$i]};
        $indices{$columns->[$i]} = $i;
    }
    my %seen;
    die "Mismatched matrix headers in $file\n" unless $columns->[0] eq $key
        && !(grep { !length || $_ eq $key || !exists($indices{$_}) || $seen{$_}++ } @samples);
    my %states;
    while (my $line = <$fh>) {
        $line =~ s/\r?\n\z//;
        my ($id, @values) = split /\t/, decode('UTF-8', $line), -1;
        die "Invalid or duplicate status row in $path\n"
            unless defined($id) && length($id) && !exists($states{$id}) && @values == @samples;
        $states{$id} = \@values;
    }
    close $fh or die "Read $path: $!\n";
    return {indices => [@indices{@samples}], states => \%states};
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
        my $heatmap = matrix_status($dir, $file, \@columns);
        my %groups;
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
header,nav,section{display:flex;gap:12px;align-items:center;flex-wrap:wrap}
a{color:#08695b;text-underline-offset:3px}
nav a[aria-current]{font-weight:700;color:#16352e}
section{margin:18px 0}
header{justify-content:space-between}
header h1{flex:1;min-width:220px}
#language{font-size:13px}
th button{white-space:normal;min-width:100px;text-align:left}
th button small{display:block;font-weight:400;color:#3c5d54}
.heat th:not(:first-child) button{display:block;margin:auto;text-align:center}
td small{display:block;font-size:12px;color:#466b60}
#legend span{white-space:normal}
@media(max-width:600px){main{padding:12px}header h1{min-width:100%}section{gap:8px}}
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
[hidden]{display:none!important}
#views{gap:10px;margin:16px 0 0}
#views button[aria-pressed=true]{color:white;background:#12695b;border-color:#12695b}
#legend{display:flex;gap:18px;align-items:center;flex-wrap:wrap;margin:12px 0}
#legend span{display:flex;gap:7px;align-items:center}
.swatch{display:inline-block;width:21px;height:17px;border:1px solid #b6c8bf;border-radius:3px}
.estimated{background:#a5dcd0;color:#0c463b}
.absent{background:#e5eaed;color:#415563}
.unresolved{background:repeating-linear-gradient(135deg,#faf3dc 0 5px,#e5d29b 5px 8px);color:#614410}
#detail{min-height:26px;color:#31594c;overflow-wrap:anywhere}
.heat td{padding:3px;text-align:center}
.heat td:first-child{text-align:left;padding:7px 12px}
.heat td button{width:100%;min-width:104px;border:1px solid transparent;border-radius:4px;font-size:13px;padding:5px 8px;font-variant-numeric:tabular-nums}
.heat td button:hover,.heat td button:focus-visible{outline:2px solid #12695b;outline-offset:-2px}
td.selected{outline:2px solid #12695b;outline-offset:-3px;background:#ddf2eb}
@media print{section,nav{display:none}.scroll{max-height:none;overflow:visible}th,td:first-child{position:static}}
</style>
<main>
<nav aria-label="同目录报告 / Related reports"></nav>
<header>
<h1></h1>
<select id="language" aria-label="语言 / Language">
<option value="both">中文 / English</option>
<option value="zh">中文</option>
<option value="en">English</option>
</select>
</header>
<section id="views" hidden>
<button id="heat" aria-pressed="true" data-zh="状态热图" data-en="Status heatmap"></button>
<button id="table" aria-pressed="false" data-zh="原始表格" data-en="Table"></button>
<label><span data-zh="筛选" data-en="Filter"></span> <select id="filter">
<option value="different" data-zh="状态有差异" data-en="Different statuses"></option>
<option value="all" data-zh="全部同源基因簇" data-en="All orthogroups"></option>
<option value="unresolved" data-zh="含无法估计" data-en="Any unresolved"></option>
<option value="absent" data-zh="含未检出" data-en="Any not detected"></option>
<option value="estimated" data-zh="全部已估计" data-en="All estimated"></option>
</select></label>
</section>
<div id="legend" hidden>
<span><i class="swatch estimated"></i><span data-zh="已估计" data-en="Estimated"></span></span>
<span><i class="swatch absent"></i><span data-zh="未检出（0）" data-en="Not detected (0)"></span></span>
<span><i class="swatch unresolved"></i><span data-zh="无法估计（NA）" data-en="Unresolved (NA)"></span></span>
</div>
<div id="detail" hidden aria-live="polite"></div>
<section>
<input type="search" aria-label="搜索全部列 / Search all columns" placeholder="搜索全部列 / Search all columns">
<label><span data-zh="每页" data-en="Rows per page"></span> <select id="page-size"><option>50</option><option>100</option><option>250</option></select></label>
<button id="prev" data-zh="上一页" data-en="Previous"></button>
<button id="next" data-zh="下一页" data-en="Next"></button>
<span id="count" aria-live="polite"></span>
</section>
<div class="scroll"><table><thead><tr></tr></thead><tbody></tbody></table></div>
<noscript>请启用 JavaScript 查看表格，或直接打开同名 TSV 文件。 Enable JavaScript or open the matching TSV file.</noscript>
</main>
<script type="application/json" id="report">
HTML
        print {$out} '{"file":', json_data($file), ',"files":', json_data(\@files),
            ',"columns":', json_data(\@columns), ',"heatmap":', json_data($heatmap), ',"rows":[';
        my $count = 0;
        while (my $line = <$in>) {
            $line =~ s/\r?\n\z//;
            my @row = split /\t/, decode('UTF-8', $line), -1;
            die "Invalid report row in $dir/$file\n" unless @row == @columns;
            if ($heatmap) {
                die "Mismatched matrix group in $file\n"
                    unless exists($heatmap->{states}{$row[0]}) && !$groups{$row[0]}++;
            }
            print {$out} ($count++ ? ",\n" : ''), json_data(\@row);
        }
        close $in or die "Read $dir/$file: $!\n";
        die "Incomplete matrix groups in $file\n" if $heatmap && $count != keys %{$heatmap->{states}};
        print {$out} encode('UTF-8', <<'HTML');
]}</script>
<script>
"use strict";
const report = JSON.parse(document.getElementById("report").textContent);
const find = selector => document.querySelector(selector);
const search = find("input"), size = find("#page-size"), body = find("tbody");
const prev = find("#prev"), next = find("#next");
const language = find("#language");
const text = (zh, en) => language.value === "zh" ? zh : language.value === "en" ? en : zh + " / " + en;
const reportNames = {
  sample_summary:"样本汇总", gene_features:"基因特征", gene_copy_number:"逐基因拷贝数",
  repeat_gene_groups:"重复基因组", contig_origin:"序列来源", gene_origin:"基因来源",
  index:"比对图索引", orthogroup_copy_number_matrix:"同源基因簇拷贝数矩阵",
  orthogroup_status_matrix:"同源基因簇状态矩阵", orthogroup_members:"同源基因簇成员",
  orthogroup_summary:"同源基因簇汇总", unassigned_genes:"未归组特征", panaroo_samples:"Panaroo 样本"
};
const columnsZh = {
  sample_id:"样本编号", gene_id:"基因编号", contig:"组装序列", start:"起点", end:"终点", strand:"链方向",
  feature_type:"特征类型", length:"长度", annotation:"功能注释", gene_median_depth:"基因中位深度",
  contig_median_depth:"序列中位深度", reference_median_depth:"全组装中位深度",
  copy_number_estimate:"拷贝数估计", contig_copy_number_estimate:"序列拷贝数估计",
  gene_to_contig_depth_ratio:"基因与序列深度比", covered_fraction:"覆盖比例", status:"状态",
  observed_gene_depth_ratio:"实测基因深度比", repeat_group_id:"重复组编号", raw_alignments:"原始比对数",
  confident_alignments:"高置信比对数", mapq0_alignments:"MAPQ 为零的比对数",
  confident_alignment_fraction:"高置信比对比例", low_or_unavailable_mapq_fraction:"低或缺失 MAPQ 比例",
  mapq0_alignment_fraction:"MAPQ 为零的比例", min_mapq:"最低 MAPQ", min_confident_fraction:"最低置信比例",
  member_count:"成员数", exact_sequence_occurrences:"完全匹配次数", sequence_length:"序列长度",
  summed_median_depth:"合并中位深度", group_copy_number_estimate:"组级拷贝数估计",
  group_covered_fraction:"组级覆盖比例", run_status:"运行状态", result_dir:"结果目录",
  assembly_method:"组装方法", annotator:"注释工具", elapsed_seconds:"耗时（秒）", contig_count:"序列数",
  assembly_length_bp:"组装长度（bp）", assembly_n50_bp:"组装 N50（bp）", predicted_genes:"预测特征数",
  estimated_genes:"已估计基因数", unresolved_genes:"未解决基因数", repeat_group_genes:"重复组成员数",
  low_mapping_confidence_genes:"低置信基因数", repeat_groups:"重复组数", estimated_repeat_groups:"已估计重复组数",
  plasmid_predicted_contigs:"预测为质粒的序列数", chromosome_candidate_contigs:"候选染色体序列数",
  unknown_origin_contigs:"来源未知序列数", error:"错误信息", orthogroup_id:"同源基因簇编号",
  present_samples:"检出样本数", annotated_cds:"CDS 成员数", avg_cds_per_present_sample:"每个检出样本的平均 CDS 数",
  min_cds_length_bp:"最短 CDS（bp）", max_cds_length_bp:"最长 CDS（bp）", avg_cds_length_bp:"平均 CDS（bp）",
  estimated_samples:"已估计样本数", unresolved_samples:"未解决样本数", panaroo_gene_id:"Panaroo 基因编号",
  gene_copy_number_estimate:"基因拷贝数估计", gene_status:"基因状态", panaroo_flags:"Panaroo 标记",
  cds_length_bp:"CDS 长度（bp）", panaroo_sample_id:"Panaroo 样本编号", cds_count:"CDS 数",
  assigned_cds:"已归组 CDS", unassigned_cds:"未归组 CDS", contig_length:"序列长度",
  predicted_origin:"预测来源", mob_recon_molecule_type:"原始分子类型", prediction_status:"预测状态",
  mob_recon_filtering_reason:"筛除原因", type:"类型", id:"编号", plot_file:"图形文件"
};
function reportLabel(file) {
  const name = file.replace(/\.tsv$/, "");
  const english = name.replaceAll("_", " ");
  return Object.hasOwn(reportNames, name) ? text(reportNames[name], english) : name;
}
function localize() {
  document.documentElement.lang = language.value === "en" ? "en" : "zh-CN";
  document.title = find("h1").textContent = "CCNE · " + reportLabel(report.file);
  for (const element of document.querySelectorAll("[data-zh]")) {
    element.textContent = text(element.dataset.zh, element.dataset.en);
  }
  search.placeholder = text("搜索全部列", "Search all columns");
  search.setAttribute("aria-label", search.placeholder);
  find("nav").setAttribute("aria-label", text("同目录报告", "Related reports"));
  find("nav").replaceChildren();
  for (const file of report.files) {
    const link = document.createElement("a");
    link.href = file.replace(/\.tsv$/, ".html");
    link.textContent = reportLabel(file);
    if (file === report.file) link.setAttribute("aria-current", "page");
    find("nav").append(link);
  }
  updateHeadings();
  if (heat) detail.textContent = heatHint();
  render();
}
const matrix = report.heatmap;
const filter = find("#filter"), detail = find("#detail");
let heat = Boolean(matrix), selected = null;
let rows = report.rows, page = 0, column = -1, direction = 1;
const category = status => status === "estimated" ? "estimated" :
  status === "not_detected" ? "absent" : "unresolved";
const reasons = {
  estimated:["已估计","Estimated"], not_detected:["未检出","Not detected"],
  unresolved_gene:["成员估计不确定","Unresolved member"],
  unresolved_repeat_group:["重复组无法分配","Unresolved repeat group"],
  sample_failed:["样本运行失败","Sample failed"], no_cds:["无 CDS","No CDS"],
  no_panaroo_assignments:["无归组结果","No Panaroo assignments"],
  completed:["已完成","Completed"], failed:["失败","Failed"], repeat_group:["重复组","Repeat group"],
  estimated_group:["已估计重复组","Estimated repeat group"], zero_reference_depth:["参考深度为零","Zero reference depth"],
  ambiguous_sequence:["序列不明确","Ambiguous sequence"], no_coverage:["无覆盖","No coverage"],
  no_mapping_evidence:["无比对证据","No mapping evidence"], low_mapping_confidence:["比对置信度低","Low mapping confidence"],
  overlapping_annotations:["注释重叠","Overlapping annotations"], additional_exact_matches:["额外完全匹配","Additional exact matches"],
  non_cds_feature:["非 CDS 特征","Non-CDS feature"], panaroo_unassigned:["未归组","Unassigned"],
  unknown:["未知","Unknown"], short_contig:["短序列","Short contig"], not_reported:["未报告","Not reported"],
  filtered:["已筛除","Filtered"], unclassified:["未分类","Unclassified"],
  mob_recon_assignment:["MOB-recon 归属","MOB-recon assignment"],
  mob_recon_non_plasmid:["MOB-recon 非质粒分类","MOB-recon non-plasmid call"],
  chromosome_candidate:["候选染色体","Chromosome candidate"], plasmid_predicted:["预测为质粒","Predicted plasmid"],
  contig:["组装序列","Contig"], gene:["基因","Gene"]
};
const describe = state => Object.hasOwn(reasons, state) ? text(...reasons[state]) : state;
const heatHint = () => text("悬停查看状态，点击定位原表。", "Hover for status. Select a cell to locate it in the table.");
function matchesStatus(row) {
  if (!matrix || filter.value === "all") return true;
  const states = matrix.states[row[0]];
  if (filter.value === "different") return new Set(states).size > 1;
  if (filter.value === "estimated") return states.every(s => s === "estimated");
  return states.some(s => category(s) === filter.value);
}
function showView(enabled) {
  heat = enabled;
  find("#heat").setAttribute("aria-pressed", String(heat));
  find("#table").setAttribute("aria-pressed", String(!heat));
  find("#legend").hidden = detail.hidden = !heat;
  detail.textContent = heatHint();
  find("table").classList.toggle("heat", heat);
  headings.forEach((th, i) => { th.hidden = heat && i !== 0 && !matrix.indices.includes(i); });
  render();
}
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
  rows = report.rows.filter(row => matchesStatus(row)
    && (!query || row.some(v => v.toLowerCase().includes(query))));
  if (column >= 0) {
    rows.sort((a, b) => {
      const x = a[column], y = b[column];
      const missing = v => v === "NA" || v === "";
      if (missing(x) || missing(y)) return Number(missing(x)) - Number(missing(y));
      const numeric = Number.isFinite(Number(x)) && Number.isFinite(Number(y));
      return direction * (numeric ? Number(x) - Number(y) : collator.compare(x, y));
    });
  }
  updateHeadings();
  page = 0;
  render();
}
function updateHeadings() {
  headings.forEach((th, i) => {
    th.setAttribute("aria-sort", i !== column ? "none" : direction === 1 ? "ascending" : "descending");
    const name = report.columns[i];
    const button = th.firstChild;
    const sample = matrix && matrix.indices.includes(i);
    const zh = !sample && Object.hasOwn(columnsZh,name) ? columnsZh[name] : "";
    const arrow = i === column ? direction === 1 ? " ↑" : " ↓" : "";
    button.title = name;
    button.textContent = (zh && language.value !== "en" ? zh : name) + arrow;
    if (zh && language.value === "both") {
      const small = document.createElement("small");
      small.lang = "en";
      small.textContent = name;
      button.append(small);
    }
  });
}
function heatCell(row, index, sampleIndex) {
  const state = matrix.states[row[0]][sampleIndex];
  const button = document.createElement("button");
  button.className = category(state);
  const label = describe(state);
  const value = report.file === "orthogroup_status_matrix.tsv" ? label : row[index];
  button.textContent = value;
  button.title = [...new Set([row[0], report.columns[index], value, label, state])].join(" · ");
  button.setAttribute("aria-label", button.title);
  button.onmouseenter = button.onfocus = () => { detail.textContent = button.title; };
  button.onclick = () => {
    selected = {row, index};
    showView(false);
  };
  return button;
}
function render() {
  const limit = Number(size.value), start = limit * page;
  const fragment = document.createDocumentFragment();
  let target;
  const visible = heat ? [0, ...matrix.indices].sort((a,b) => a-b) : report.columns.map((_,i) => i);
  const sampleIndices = heat ? new Map(matrix.indices.map((id, i) => [id, i])) : null;
  for (const row of rows.slice(start, start + limit)) {
    const tr = document.createElement("tr");
    visible.forEach(i => {
      const value = row[i];
      const td = document.createElement("td");
      if (value === "NA") td.classList.add("na");
      if (value.length > 48) td.classList.add("long");
      if (heat && i !== 0) {
        td.append(heatCell(row, i, sampleIndices.get(i)));
      } else if (report.columns[i] === "plot_file" && /^[A-Za-z0-9_.-]+\.svg$/.test(value)) {
        const link = document.createElement("a");
        link.href = value;
        link.textContent = value;
        td.append(link);
      } else {
        td.textContent = value;
        if (/^(?:status|gene_status|run_status|prediction_status|predicted_origin|type)$/.test(report.columns[i])
            && Object.hasOwn(reasons, value)) {
          const note = document.createElement("small");
          note.textContent = describe(value);
          td.append(note);
        }
      }
      if (!heat && selected && row === selected.row && i === selected.index) {
        td.classList.add("selected");
        td.tabIndex = -1;
        target = td;
      }
      tr.append(td);
    });
    fragment.append(tr);
  }
  body.replaceChildren(fragment);
  prev.disabled = page === 0;
  next.disabled = start + limit >= rows.length;
  const range = rows.length ? (start + 1) + "–" + Math.min(start + limit, rows.length) : "0";
  find("#count").textContent = range + " / " + rows.length + " " + text("行", "rows");
  find(".scroll").scrollTop = 0;
  if (target) {
    target.focus({preventScroll:true});
    target.scrollIntoView({block:"center",inline:"center"});
    selected = null;
  }
}
search.oninput = refresh;
size.onchange = () => { page = 0; render(); };
prev.onclick = () => { page--; render(); };
next.onclick = () => { page++; render(); };
if (matrix) {
  find("#views").hidden = false;
  find("#heat").onclick = () => showView(true);
  find("#table").onclick = () => showView(false);
  filter.onchange = refresh;
  showView(true);
  refresh();
}
language.onchange = localize;
localize();
</script>
</html>
HTML
        close $out or die "Write $tmp: $!\n";
        rename $tmp, $output or die "Publish $output: $!\n";
    }
}

1;
