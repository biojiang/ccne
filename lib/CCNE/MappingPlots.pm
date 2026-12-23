package CCNE::MappingPlots;
use strict;
use warnings;
use Exporter qw(import);
use POSIX qw(ceil);
use File::Path qw(make_path);
use List::Util qw(min max);
our @EXPORT_OK = qw(write_mapping_plots);

# Bound the number of plotted positions without discarding the minimum and
# maximum depth in each bin. The original bedGraph files retain exact depths.
my $max_bins = 900;

sub next_run {
    my ($reader) = @_;
    my $line = readline($reader->{fh});
    if (!defined $line) {
        die "Incomplete depth file $reader->{path}\n"
            unless $reader->{end} == $reader->{length};
        return;
    }
    chomp $line;
    my ($chrom, $start, $end, $depth) = split /\t/, $line;
    die "Invalid depth record in $reader->{path}\n"
        unless defined($depth) && $chrom eq 'ccne_reference'
            && $start =~ /^\d+$/ && $end =~ /^\d+$/ && $depth =~ /^\d+$/
            && $start == $reader->{end} && $end > $start && $end <= $reader->{length};
    $reader->{end} = $end;
    return [$start, $end, $depth];
}

sub depth_reader {
    my ($path, $length) = @_;
    open my $fh, '<', $path or die "$path: $!\n";
    my $reader = {fh => $fh, path => $path, length => $length, end => 0};
    $reader->{run} = next_run($reader);
    return $reader;
}

sub contig_runs {
    my ($reader, $begin, $end) = @_;
    my @runs;
    while (my $run = $reader->{run}) {
        last if $run->[0] >= $end;
        my ($left, $right) = (max($begin, $run->[0]), min($end, $run->[1]));
        push @runs, [$left, $right, $run->[2]] if $right > $left;
        last if $run->[1] > $end;
        $reader->{run} = next_run($reader);
    }
    die "Missing contig depth in $reader->{path}\n"
        unless @runs && $runs[0][0] == $begin && $runs[-1][1] == $end;
    return \@runs;
}

sub bin_depths {
    my ($runs, $begin, $end) = @_;
    my $width = max(1, ceil(($end - $begin) / $max_bins));
    my (@sum, @minimum, @maximum, @count);
    # Locate the first depth run intersecting the requested interval.
    my ($left, $right) = (0, scalar @$runs);
    while ($left < $right) {
        my $mid = int(($left + $right) / 2);
        if ($runs->[$mid][1] <= $begin) { $left = $mid + 1 }
        else { $right = $mid }
    }
    for (my $i = $left; $i < @$runs && $runs->[$i][0] < $end; ++$i) {
        my ($start, $stop, $value) = @{$runs->[$i]};
        $start = max($start, $begin);
        $stop = min($stop, $end);
        while ($start < $stop) {
            my $bin = int(($start - $begin) / $width);
            my $next = min($stop, $begin + ($bin + 1) * $width);
            my $n = $next - $start;
            $sum[$bin] += $value * $n;
            $count[$bin] += $n;
            $minimum[$bin] = defined($minimum[$bin]) ? min($minimum[$bin], $value) : $value;
            $maximum[$bin] = defined($maximum[$bin]) ? max($maximum[$bin], $value) : $value;
            $start = $next;
        }
    }
    my @bins;
    for my $bin (0 .. ceil(($end - $begin) / $width) - 1) {
        my $expected = min($width, $end - $begin - $bin * $width);
        die "Incomplete plot depth interval\n" unless ($count[$bin] // 0) == $expected;
        push @bins, {
            start => $bin * $width, end => $bin * $width + $expected,
            mean => $sum[$bin] / $count[$bin], min => $minimum[$bin], max => $maximum[$bin],
        };
    }
    return (\@bins, $width);
}

sub xml_text {
    my ($value) = @_;
    $value =~ s/&/&amp;/g;
    $value =~ s/</&lt;/g;
    $value =~ s/>/&gt;/g;
    $value =~ s/"/&quot;/g;
    return $value;
}

sub numeric {
    my ($value) = @_;
    return sprintf('%.2f', $value);
}

sub draw_panel {
    my ($fh, $bins, $length, $top, $scale, $color, $name, $levels) = @_;
    my ($x, $width, $height) = (105, 1015, 158);
    my $bottom = $top + $height;
    my $y = sub { $bottom - $_[0] / $scale * $height };
    print {$fh} qq{<text x="$x" y="}.($top - 12).qq{" class="panel">$name</text>\n};
    for my $tick (0 .. 4) {
        my $value = $scale * $tick / 4;
        my $position = numeric($y->($value));
        my $label = sprintf('%.1f', $value);
        print {$fh} qq{<line x1="$x" y1="$position" x2="1120" y2="$position" class="grid"/>\n};
        print {$fh} qq{<text x="93" y="}.($position + 4).qq{" class="axis" text-anchor="end">$label</text>\n};
    }

    # Plot a mean-depth staircase and a min/max envelope for binned data.
    # Bins of one base have identical minimum, mean and maximum.
    my (@upper, @lower, @mean);
    for my $bin (@$bins) {
        my $a = numeric($x + $bin->{start} / $length * $width);
        my $b = numeric($x + $bin->{end} / $length * $width);
        for my $series ([\@upper, 'max'], [\@lower, 'min'], [\@mean, 'mean']) {
            my $point = numeric($y->($bin->{$series->[1]}));
            push @{$series->[0]}, "$a,$point", "$b,$point";
        }
    }
    print {$fh} '<polygon points="', join(' ', @upper, reverse @lower),
        qq{" fill="$color" opacity="0.20"/>\n};
    print {$fh} '<polyline points="', join(' ', @mean),
        qq{" fill="none" stroke="$color" stroke-width="1.6" stroke-linejoin="round"/>\n};

    for my $level (@$levels) {
        my ($value, $stroke, $dash) = @$level;
        my $position = numeric($y->($value));
        print {$fh} qq{<line x1="$x" y1="$position" x2="1120" y2="$position" stroke="$stroke" stroke-width="1.5" stroke-dasharray="$dash"/>\n};
    }
    print {$fh} qq{<line x1="$x" y1="$bottom" x2="1120" y2="$bottom" class="frame"/>\n};
    print {$fh} qq{<line x1="$x" y1="$top" x2="$x" y2="$bottom" class="frame"/>\n};
}

sub write_svg {
    my ($path, $raw, $corrected, $title, $subtitle, $first, $last, $reference, $contig, $gene) = @_;
    my ($raw_bins, $raw_width) = @$raw;
    my ($corrected_bins, $corrected_width) = @$corrected;
    my $length = $last - $first + 1;
    my $highest = max(1, $reference, $contig,
        map { $_->{max} } (@$raw_bins, @$corrected_bins));
    my $scale = max(4, ceil($highest * 1.10 / 4) * 4);
    my $bin_width = max($raw_width, $corrected_width);
    $title = xml_text($title);
    $subtitle = xml_text($subtitle);
    open my $fh, '>', $path or die "$path: $!\n";
    print {$fh} <<"SVG";
<svg xmlns="http://www.w3.org/2000/svg" width="1160" height="560" viewBox="0 0 1160 560" role="img">
<title>$title</title>
<desc>$subtitle. Read coverage before and after GC correction, with a shared vertical scale.</desc>
<style>
text { font-family: Arial, sans-serif; fill: #263746; }
.title { font-size: 22px; font-weight: bold; }
.subtitle { font-size: 13px; }
.panel { font-size: 15px; font-weight: bold; }
.axis { font-size: 12px; }
.grid { stroke: #e1e6eb; stroke-width: 1; }
.frame { stroke: #9caab5; stroke-width: 1; }
.gene-highlight { fill: #dc2626; fill-opacity: 0.06; stroke: #dc2626; stroke-width: 2; }
</style>
<rect width="1160" height="560" fill="#fff"/>
<text x="105" y="32" class="title">$title</text>
<text x="105" y="53" class="subtitle">$subtitle</text>
<text x="20" y="260" class="axis" transform="rotate(-90 20 260)" text-anchor="middle">Read depth</text>
SVG
    draw_panel($fh, $raw_bins, $length, 92, $scale, '#467aab', 'Raw mapping depth', []);
    draw_panel($fh, $corrected_bins, $length, 298, $scale, '#22867a', 'GC-corrected mapping depth',
        [[$reference, '#152e52', '6 4'], [$contig, '#b76d24', '2 4']]);
    if ($gene) {
        # GFF uses inclusive 1-based coordinates. Map both ends to the
        # corresponding half-open base interval on the full-contig display.
        die "Gene highlight outside plot interval\n"
            unless $gene->{start} >= $first && $gene->{end} <= $last
                && $gene->{end} >= $gene->{start};
        my $left = sprintf('%.6f', 105 + ($gene->{start} - $first) / $length * 1015);
        my $width = sprintf('%.6f', ($gene->{end} - $gene->{start} + 1) / $length * 1015);
        for my $top (92, 298) {
            print {$fh} qq{<rect class="gene-highlight" x="$left" y="$top" width="$width" height="158" data-gene-start="$gene->{start}" data-gene-end="$gene->{end}"/>\n};
        }
    }
    for my $tick (0 .. min(5, $length - 1)) {
        my $ticks = min(5, $length - 1);
        my $fraction = $ticks ? $tick / $ticks : 0;
        my $x = numeric(105 + $fraction * 1015);
        my $label = $first + int($fraction * ($length - 1));
        print {$fh} qq{<line x1="$x" y1="456" x2="$x" y2="461" class="frame"/>\n};
        print {$fh} qq{<text x="$x" y="477" class="axis" text-anchor="middle">$label</text>\n};
    }
    print {$fh} qq{<text x="612" y="497" class="axis" text-anchor="middle">Position on original contig (bp)</text>\n};
    print {$fh} qq{<line x1="105" y1="521" x2="130" y2="521" stroke="#152e52" stroke-width="1.5" stroke-dasharray="6 4"/><text x="137" y="525" class="axis">Genome median: $reference</text>\n};
    print {$fh} qq{<line x1="385" y1="521" x2="410" y2="521" stroke="#b76d24" stroke-width="1.5" stroke-dasharray="2 4"/><text x="417" y="525" class="axis">Contig median: $contig</text>\n};
    if ($gene) {
        print {$fh} qq{<rect x="690" y="514" width="19" height="13" class="gene-highlight"/><text x="716" y="525" class="axis">Gene interval: $gene->{start}-$gene->{end} bp</text>\n};
    }
    print {$fh} qq{<text x="105" y="546" class="axis">Display bin: $bin_width bp; shading shows within-bin min/max depth.</text>\n};
    print {$fh} "</svg>\n";
    close $fh or die "Write plot $path: $!\n";
}

sub plot_filename {
    my ($index, $id) = @_;
    $id =~ s/[^A-Za-z0-9_.-]/_/g;
    return sprintf('%06d_%s.svg', $index, substr($id, 0, 80));
}

sub write_mapping_plots {
    my (%args) = @_;
    my $dir = "$args{sample_dir}/mapping_plots";
    make_path("$dir/genes", "$dir/contigs");
    my $coverage = $args{coverage_dir};
    my $raw_path = "$coverage/raw_depth.bedgraph";
    open my $input, '-|', $args{bedtools}, 'genomecov', '-ibam',
        "$coverage/raw.bam", '-bga' or die "Start bedtools for raw depth: $!\n";
    open my $raw_file, '>', $raw_path or die "$raw_path: $!\n";
    while (my $line = <$input>) {
        print {$raw_file} $line;
    }
    close $input or die "bedtools raw genomecov failed (status $?)\n";
    close $raw_file or die "Write raw depth: $!\n";

    my $raw = depth_reader($raw_path, $args{reference_length});
    my $corrected = depth_reader("$coverage/corrected_depth.bedgraph", $args{reference_length});
    open my $index, '>', "$dir/index.tsv" or die "Plot index: $!\n";
    print {$index} join("\t", qw(type id contig start end plot_file)), "\n";
    my %genes_by_contig;
    push @{$genes_by_contig{$_->{contig}}}, $_ for @{$args{genes}};
    my ($contig_index, $gene_index) = (0, 0);
    for my $contig_id (@{$args{order}}) {
        my $contig = $args{contigs}{$contig_id};
        my ($begin, $end) = @{$contig}{qw(start end)};
        my $raw_runs = contig_runs($raw, $begin, $end);
        my $corrected_runs = contig_runs($corrected, $begin, $end);
        my $contig_depth = $args{contig_depths}{$contig_id};
        my $ref_depth = $args{reference_depth};
        # Reuse the full-contig depth profiles for both the context plot and
        # every gene plot. Only the highlighted GFF interval is different.
        my @raw_profile = bin_depths($raw_runs, $begin, $end);
        my @corrected_profile = bin_depths($corrected_runs, $begin, $end);
        my $filename = 'contigs/' . plot_filename(++$contig_index, $contig_id);
        write_svg("$dir/$filename", \@raw_profile, \@corrected_profile,
            "$args{sample} / contig $contig_id", "Length $contig->{length} bp",
            1, $contig->{length}, $ref_depth, $contig_depth, undef);
        print {$index} join("\t", 'contig', $contig_id, $contig_id, 1, $contig->{length}, $filename), "\n";

        for my $gene (@{$genes_by_contig{$contig_id} // []}) {
            my $filename = 'genes/' . plot_filename(++$gene_index, $gene->{id});
            my $ratio = $gene->{copy_number_estimate}
                // ($ref_depth ? sprintf('%.4f', $gene->{median_depth} / $ref_depth) : 'NA');
            my $subtitle = "$contig_id: $gene->{start}-$gene->{end} ($gene->{strand}); gene median: $gene->{median_depth}; copy number: $ratio";
            $subtitle .= "; status: $gene->{status}" if defined $gene->{status};
            $subtitle .= " ($gene->{repeat_group}{id})" if $gene->{repeat_group};
            write_svg("$dir/$filename", \@raw_profile, \@corrected_profile, "$args{sample} / gene $gene->{id}",
                $subtitle, 1, $contig->{length}, $ref_depth, $contig_depth, $gene);
            print {$index} join("\t", 'gene', $gene->{id}, $contig_id,
                $gene->{start}, $gene->{end}, $filename), "\n";
        }
    }
    die "Unexpected trailing depth runs\n" if $raw->{run} || $corrected->{run};
    close $raw->{fh} or die "Read raw depth: $!\n";
    close $corrected->{fh} or die "Read corrected depth: $!\n";
    close $index or die "Write plot index: $!\n";
}

1;
