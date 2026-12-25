package CCNE::HtmlReport;
use strict;
use warnings;
use utf8;
use Exporter qw(import);
use File::Temp qw(tempfile);
use JSON::PP;
use Encode qw(decode encode);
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

sub panaroo_statistics {
    my ($dir) = @_;
    my $path = "$dir/panaroo/summary_statistics.txt";
    return '' unless -f $path;
    open my $in, '<:raw', $path or die "Read $path: $!\n";
    my $text = do { local $/; <$in> };
    close $in or die "Close $path: $!\n";
    return '' unless defined $text && length $text;
    $text = decode('UTF-8', $text);
    $text =~ s/&/&amp;/g;
    $text =~ s/</&lt;/g;
    $text =~ s/>/&gt;/g;
    return encode('UTF-8', '<details class="statistics"><summary>Panaroo summary statistics</summary>'
        . '<pre>' . $text . '</pre></details>');
}

sub write_html_reports {
    my ($dir) = @_;
    opendir my $dh, $dir or die "Read report directory $dir: $!\n";
    my @files = sort grep { /\A[a-zA-Z0-9_]+\.tsv\z/ && -f "$dir/$_" } readdir $dh;
    closedir $dh;
    my $statistics = panaroo_statistics($dir);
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
<html lang="en">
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
.statistics{background:white;border:1px solid #c8d9d3;border-radius:8px;padding:10px 12px}
.statistics summary{cursor:pointer;font-weight:650;color:#08695b}
.statistics pre{overflow:auto;tab-size:24;line-height:1.8;margin-bottom:0}
header{justify-content:space-between}
header h1{flex:1;min-width:220px}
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
<nav aria-label="Related reports"></nav>
<header>
<h1></h1>
</header>
HTML
        print {$out} $statistics;
        print {$out} encode('UTF-8', <<'HTML');
<section id="views" hidden>
<button id="heat" aria-pressed="true">Status heatmap</button>
<button id="table" aria-pressed="false">Table</button>
<label><span>Filter</span> <select id="filter">
<option value="different">Different statuses</option>
<option value="all">All orthogroups</option>
<option value="unresolved">Any unresolved</option>
<option value="absent">Any not detected</option>
<option value="estimated">All estimated</option>
</select></label>
</section>
<div id="legend" hidden>
<span><i class="swatch estimated"></i><span>Estimated</span></span>
<span><i class="swatch absent"></i><span>Not detected (0)</span></span>
<span><i class="swatch unresolved"></i><span>Unresolved (NA)</span></span>
</div>
<div id="detail" hidden aria-live="polite"></div>
<section>
<input type="search" aria-label="Search all columns" placeholder="Search all columns">
<label><span>Rows per page</span> <select id="page-size"><option>50</option><option>100</option><option>250</option></select></label>
<button id="prev">Previous</button>
<button id="next">Next</button>
<span id="count" aria-live="polite"></span>
</section>
<div class="scroll"><table><thead><tr></tr></thead><tbody></tbody></table></div>
<noscript>Enable JavaScript or open the matching TSV file.</noscript>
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
function reportLabel(file) {
  const name = file.replace(/\.tsv$/, "").replaceAll("_", " ");
  return name.charAt(0).toUpperCase() + name.slice(1);
}
function setupReport() {
  document.title = find("h1").textContent = "CCNE · " + reportLabel(report.file);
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
  estimated:"Estimated", not_detected:"Not detected",
  unresolved_gene:"Unresolved member",
  unresolved_repeat_group:"Unresolved repeat group",
  sample_failed:"Sample failed", no_cds:"No CDS",
  no_panaroo_assignments:"No Panaroo assignments",
  completed:"Completed", failed:"Failed", repeat_group:"Repeat group",
  estimated_group:"Estimated repeat group", zero_reference_depth:"Zero reference depth",
  ambiguous_sequence:"Ambiguous sequence", no_coverage:"No coverage",
  no_mapping_evidence:"No mapping evidence", low_mapping_confidence:"Low mapping confidence",
  overlapping_annotations:"Overlapping annotations", additional_exact_matches:"Additional exact matches",
  non_cds_feature:"Non-CDS feature", panaroo_unassigned:"Unassigned",
  unknown:"Unknown", short_contig:"Short contig", not_reported:"Not reported",
  filtered:"Filtered", unclassified:"Unclassified",
  mob_recon_assignment:"MOB-recon assignment",
  mob_recon_non_plasmid:"MOB-recon non-plasmid call",
  chromosome_candidate:"Chromosome candidate", plasmid_predicted:"Predicted plasmid",
  contig:"Contig", gene:"Gene"
};
const describe = state => Object.hasOwn(reasons, state) ? reasons[state] : state;
const heatHint = () => "Hover for status. Select a cell to locate it in the table.";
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
    const arrow = i === column ? direction === 1 ? " ↑" : " ↓" : "";
    button.title = name;
    button.textContent = name + arrow;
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
  find("#count").textContent = range + " / " + rows.length + " " + "rows";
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
setupReport();
</script>
</html>
HTML
        close $out or die "Write $tmp: $!\n";
        rename $tmp, $output or die "Publish $output: $!\n";
    }
}

1;
