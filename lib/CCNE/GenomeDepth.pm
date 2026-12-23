package CCNE::GenomeDepth;
use strict;
use warnings;
use Exporter qw(import);
use Cwd qw(abs_path);
use File::Basename qw(dirname);
use CCNE::MappingPlots qw(write_mapping_plots);
use CCNE::MappingQC qw(find_repeat_groups collect_mapping_quality add_group_depth group_histogram);
our @EXPORT_OK = qw(estimate_copy_numbers read_genes gene_copy_number_columns repeat_group_columns);

# The combined reference keeps deepTools' GC sampling on a single sequence.
# Padding prevents alignments across artificial contig junctions.
my $padding = 300;

sub build_reference {
    my ($assembly, $dir) = @_;
    open my $in, '<', $assembly or die "$assembly: $!\n";
    open my $fasta, '>', "$dir/reference.fasta" or die "reference FASTA: $!\n";
    open my $blacklist, '>', "$dir/gc_exclude.bed" or die "GC blacklist: $!\n";
    print {$fasta} ">ccne_reference\n";
    my (%contigs, @order);
    my ($id, $sequence, $offset, $effective) = (undef, '', 0, 0);
    my $write_contig = sub {
        return unless defined $id;
        die "Empty or duplicate contig: $id\n" if !length($sequence) || exists $contigs{$id};
        if (@order) {
            print {$fasta} 'N' x $padding, "\n";
            print {$blacklist} join("\t", 'ccne_reference', $offset, $offset + $padding), "\n";
            $offset += $padding;
        }
        my $length = length($sequence);
        my $end = $offset + $length;
        $contigs{$id} = {start => $offset, end => $end, length => $length, hist => {}};
        push @order, $id;
        print {$fasta} "$sequence\n";
        # Discard the contig edges from GC model fitting, not depth reporting.
        if ($length <= 2 * $padding) {
            print {$blacklist} join("\t", 'ccne_reference', $offset, $end), "\n";
        } else {
            print {$blacklist} join("\t", 'ccne_reference', $offset, $offset + $padding), "\n";
            print {$blacklist} join("\t", 'ccne_reference', $end - $padding, $end), "\n";
            my $interior = substr($sequence, $padding, $length - 2 * $padding);
            $effective += $interior =~ tr/ACGTacgt/ACGTacgt/;
        }
        $offset = $end;
    };
    while (my $line = <$in>) {
        if ($line =~ /^>(\S+)/) {
            my $next_id = $1;
            $write_contig->();
            ($id, $sequence) = ($next_id, '');
        } else {
            $line =~ s/\s//g;
            die "Sequence before FASTA header\n" if !defined($id) && length($line);
            $sequence .= $line;
        }
    }
    $write_contig->();
    close $in or die "Read assembly: $!\n";
    close $fasta or die "Write reference: $!\n";
    close $blacklist or die "Write blacklist: $!\n";
    die "Assembly has insufficient interior sequence for GC correction\n" unless $effective > 0;
    open my $coords, '>', "$dir/reference_contigs.tsv" or die "Contig coordinates: $!\n";
    print {$coords} "contig\tcombined_start_0based\tcombined_end_exclusive\tlength\n";
    for my $contig (@order) {
        print {$coords} join("\t", $contig, @{$contigs{$contig}}{qw(start end length)}), "\n";
    }
    close $coords or die "Write contig coordinates: $!\n";
    return (\%contigs, \@order, $effective, $offset);
}

sub read_genes {
    my ($gff, $contigs) = @_;
    open my $in, '<', $gff or die "$gff: $!\n";
    my (@genes, %seen);
    while (my $line = <$in>) {
        last if $line =~ /^##FASTA/;
        next if $line =~ /^#/ || $line =~ /^\s*$/;
        chomp $line;
        my @fields = split /\t/, $line, -1;
        die "Invalid GFF record in $gff\n" unless @fields == 9;
        my ($contig, undef, $type, $start, $end, undef, $strand, $phase, $attributes) = @fields;
        next unless $type =~ /^(?:CDS|tRNA|rRNA|tmRNA|ncRNA|pseudogene)$/;
        my %attrs = map { split /=/, $_, 2 } grep { /=/ } split /;/, $attributes;
        my $id = $attrs{ID} // $attrs{locus_tag};
        die "Missing or duplicate GFF gene ID\n" unless defined($id) && length($id) && !$seen{$id}++;
        if (!exists $contigs->{$contig}) {
            $contig =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;
        }
        my $ref = $contigs->{$contig};
        die "GFF coordinates outside assembly: $id\n"
            unless $ref && $start =~ /^\d+$/ && $end =~ /^\d+$/
                && $start >= 1 && $end >= $start && $end <= $ref->{length};
        push @genes, {
            id => $id, contig => $contig, type => $type, start => $start, end => $end,
            strand => $strand, phase => $phase, length => $end - $start + 1,
            ref_start => $ref->{start} + $start - 1, ref_end => $ref->{start} + $end,
            hist => {},
        };
    }
    close $in or die "Read GFF: $!\n";
    return \@genes;
}

sub median_depth {
    my ($hist, $length) = @_;
    die "Invalid depth interval length\n" unless $length > 0;
    my ($lower, $upper) = (int(($length + 1) / 2), int($length / 2) + 1);
    my ($left, $right, $count);
    $count = 0;
    for my $depth (sort { $a <=> $b } keys %$hist) {
        $count += $hist->{$depth};
        $left = $depth if !defined($left) && $count >= $lower;
        $right = $depth if !defined($right) && $count >= $upper;
    }
    die "Depth histogram length $count differs from interval length $length\n"
        unless $count == $length && defined($right);
    return ($left + $right) / 2;
}

sub depth_histograms {
    my ($tools, $dir, $contigs, $order, $genes, $reference_length) = @_;
    my @intervals = (
        map({ {begin => $_->{start}, end => $_->{end}, hist => $_->{hist}} }
            map { $contigs->{$_} } @$order),
        map({ {begin => $_->{ref_start}, end => $_->{ref_end}, hist => $_->{hist}, gene => $_} } @$genes)
    );
    @intervals = sort { $a->{begin} <=> $b->{begin} || $a->{end} <=> $b->{end} } @intervals;
    open my $depth, '-|', $tools->{bedtools}, 'genomecov', '-ibam',
        "$dir/corrected.bam", '-bga' or die "Start bedtools: $!\n";
    open my $bedgraph, '>', "$dir/corrected_depth.bedgraph" or die "Depth output: $!\n";
    my ($next, $previous_end) = (0, 0);
    my @active;
    while (my $line = <$depth>) {
        print {$bedgraph} $line;
        chomp $line;
        my ($chrom, $start, $end, $value) = split /\t/, $line;
        die "Invalid or discontinuous depth interval\n" unless $chrom eq 'ccne_reference'
            && $start == $previous_end && $end > $start && $end <= $reference_length
            && $value =~ /^\d+$/;
        $previous_end = $end;
        @active = grep { $_->{end} > $start } @active;
        while ($next < @intervals && $intervals[$next]{begin} < $end) {
            my $interval = $intervals[$next++];
            push @active, $interval if $interval->{end} > $start;
        }
        for my $interval (@active) {
            my $overlap_start = $start > $interval->{begin} ? $start : $interval->{begin};
            my $overlap_end = $end < $interval->{end} ? $end : $interval->{end};
            next unless $overlap_end > $overlap_start;
            $interval->{hist}{$value} += $overlap_end - $overlap_start;
            if ($interval->{gene} && $interval->{gene}{repeat_group}) {
                add_group_depth($interval->{gene}, $overlap_start, $overlap_end, $value);
            }
        }
    }
    close $depth or die "bedtools genomecov failed (status $?)\n";
    close $bedgraph or die "Write depth output: $!\n";
    die "Depth does not cover combined reference\n" unless $previous_end == $reference_length;
}

sub gene_copy_number_columns {
    return qw(sample_id gene_id contig start end strand feature_type
        length gene_median_depth contig_median_depth reference_median_depth copy_number_estimate
        contig_copy_number_estimate gene_to_contig_depth_ratio covered_fraction status
        observed_gene_depth_ratio repeat_group_id raw_alignments confident_alignments
        mapq0_alignments confident_alignment_fraction low_or_unavailable_mapq_fraction
        mapq0_alignment_fraction min_mapq min_confident_fraction);
}

sub repeat_group_columns {
    return qw(sample_id repeat_group_id member_count
        exact_sequence_occurrences sequence_length summed_median_depth reference_median_depth
        group_copy_number_estimate group_covered_fraction status);
}

sub report_copy_numbers {
    my ($sample, $output, $contigs, $genes, $min_mapq, $min_confident_fraction) = @_;
    my (%genome_hist, $length);
    $length = 0;
    for my $contig (values %$contigs) {
        $length += $contig->{length};
        $genome_hist{$_} += $contig->{hist}{$_} for keys %{$contig->{hist}};
    }
    my $reference_depth = median_depth(\%genome_hist, $length);
    open my $out, '>', $output or die "$output: $!\n";
    print {$out} join("\t", gene_copy_number_columns()), "\n";
    my %contig_depths = map { $_ => median_depth($contigs->{$_}{hist}, $contigs->{$_}{length}) }
        keys %$contigs;
    for my $gene (@$genes) {
        my $depth = median_depth($gene->{hist}, $gene->{length});
        $gene->{median_depth} = $depth;
        my $contig_depth = $contig_depths{$gene->{contig}};
        my $coverage = 1 - ($gene->{hist}{0} // 0) / $gene->{length};
        my $raw = $gene->{raw_alignments};
        my $confident = $gene->{confident_alignments};
        my $mapq0 = $gene->{mapq0_alignments};
        die "Missing mapping quality counts: $gene->{id}\n"
            unless defined($raw) && defined($confident) && defined($mapq0);
        my $fraction = $raw ? $confident / $raw : undef;
        my $status = !$reference_depth ? 'zero_reference_depth'
            : $gene->{ambiguous_sequence} ? 'ambiguous_sequence'
            : $gene->{repeat_group} ? 'repeat_group'
            : !$coverage ? 'no_coverage'
            : !$raw ? 'no_mapping_evidence'
            : $fraction < $min_confident_fraction ? 'low_mapping_confidence'
            : 'estimated';
        my $observed_ratio = $reference_depth ? sprintf('%.4f', $depth / $reference_depth) : 'NA';
        my $copy_number = $status eq 'estimated' ? $observed_ratio : 'NA';
        $gene->{copy_number_estimate} = $copy_number;
        $gene->{status} = $status;
        my $contig_copy = $reference_depth ? sprintf('%.4f', $contig_depth / $reference_depth) : 'NA';
        my $local_ratio = $contig_depth ? sprintf('%.4f', $depth / $contig_depth) : 'NA';
        print {$out} join("\t", $sample, @{$gene}{qw(id contig start end strand type length)},
            $depth, $contig_depth, $reference_depth, $copy_number,
            $contig_copy, $local_ratio, sprintf('%.4f', $coverage), $status,
            $observed_ratio, $gene->{repeat_group} ? $gene->{repeat_group}{id} : 'NA',
            $raw, $confident, $mapq0,
            defined($fraction) ? sprintf('%.4f', $fraction) : 'NA',
            defined($fraction) ? sprintf('%.4f', 1 - $fraction) : 'NA',
            $raw ? sprintf('%.4f', $mapq0 / $raw) : 'NA',
            $min_mapq, $min_confident_fraction), "\n";
    }
    close $out or die "Write copy numbers: $!\n";
    return ($reference_depth, \%contig_depths);
}

sub report_repeat_groups {
    my ($sample, $output, $groups, $reference_depth) = @_;
    open my $out, '>', $output or die "$output: $!\n";
    print {$out} join("\t", repeat_group_columns()), "\n";
    for my $group (@$groups) {
        my ($median, $coverage) = ('NA', 'NA');
        unless ($group->{overlapping_loci}) {
            my $hist = group_histogram($group);
            $median = median_depth($hist, $group->{length});
            $coverage = 1 - ($hist->{0} // 0) / $group->{length};
        }
        my $status = $group->{overlapping_loci} ? 'overlapping_annotations'
            : $group->{additional_matches} ? 'additional_exact_matches'
            : !$reference_depth ? 'zero_reference_depth'
            : !$coverage ? 'no_coverage' : 'estimated_group';
        my $ratio = $status eq 'estimated_group' ? sprintf('%.4f', $median / $reference_depth) : 'NA';
        print {$out} join("\t", $sample, @{$group}{qw(id members exact_occurrences length)},
            $median, $reference_depth, $ratio,
            $coverage eq 'NA' ? 'NA' : sprintf('%.4f', $coverage), $status), "\n";
    }
    close $out or die "Write repeat group report: $!\n";
}

sub estimate_copy_numbers {
    my (%args) = @_;
    my $tools = $args{tools};
    my $run = $args{run};
    my $dir = "$args{sample_dir}/coverage";
    mkdir $dir or die "Create coverage directory: $!\n";
    $dir = abs_path($dir);
    my ($contigs, $order, $effective, $reference_length) =
        build_reference($args{assembly}, $dir);
    my $genes = read_genes($args{gff}, $contigs);
    my $groups = find_repeat_groups("$dir/reference.fasta", $genes);
    my $threads = $args{threads};

    # Reuse ccne-acc's bundled read QC programs. Run the pipeline in the
    # sample directory because the tools create a fixed stats.log.
    $run->('bash', '-o', 'pipefail', '-c',
        'cd "$1" && "$2" -1 "$3" -2 "$4" -L dedup.log </dev/null | "$5" -p "$6" -L adapter.log | "$7" -L screen.log | "$8" -L polyat.log -f "$9"',
        'ccne-qc', $dir, $tools->{hts_SuperDeduper}, $args{r1}, $args{r2},
        $tools->{hts_AdapterTrimmer}, $threads, $tools->{hts_SeqScreener},
        $tools->{hts_PolyATTrim}, "$dir/clean");
    my @reads = map { "$dir/clean_R$_.fastq.gz" } (1, 2);
    die "Read QC did not produce paired FASTQ\n" if grep { !-s $_ } @reads;

    $run->($tools->{bwa}, 'index', "$dir/reference.fasta");
    $run->('bash', '-o', 'pipefail', '-c',
        '"$1" mem -t "$2" "$3" "$4" "$5" | "$6" view -u -F 2308 - | "$6" sort -o "$7" -',
        'ccne-map', $tools->{bwa}, $threads, "$dir/reference.fasta", @reads,
        $tools->{samtools}, "$dir/raw.bam");
    $run->($tools->{samtools}, 'index', "$dir/raw.bam");
    collect_mapping_quality($tools, $dir, $genes, $args{min_mapq});
    $run->($tools->{faToTwoBit}, "$dir/reference.fasta", "$dir/reference.2bit");

    # Use the original ccne-acc GC correction method, with padded junctions
    # excluded from its frequency model. Original contig bases are retained
    # for the whole-genome median, including those with zero coverage.
    local $ENV{PATH} = dirname($tools->{computeGCBias}) . ':' . $ENV{PATH};
    local $ENV{PYTHONNOUSERSITE} = 1;
    local $ENV{PYTHONHOME};
    local $ENV{PYTHONPATH};
    delete @ENV{qw(PYTHONHOME PYTHONPATH)};
    $run->($tools->{computeGCBias}, '-b', "$dir/raw.bam",
        '--effectiveGenomeSize', $effective, '-g', "$dir/reference.2bit",
        '--GCbiasFrequenciesFile', "$dir/gc_frequencies.tsv",
        '-bl', "$dir/gc_exclude.bed", '-p', $threads);
    $run->($tools->{correctGCBias}, '-b', "$dir/raw.bam",
        '--effectiveGenomeSize', $effective, '-g', "$dir/reference.2bit",
        '--GCbiasFrequenciesFile', "$dir/gc_frequencies.tsv", '-p', $threads,
        '-o', "$dir/corrected.bam");
    depth_histograms($tools, $dir, $contigs, $order, $genes, $reference_length);
    my ($reference_depth, $contig_depths) =
        report_copy_numbers($args{sample}, "$args{sample_dir}/gene_copy_number.tsv",
            $contigs, $genes, $args{min_mapq}, $args{min_confident_fraction});
    report_repeat_groups($args{sample}, "$args{sample_dir}/repeat_gene_groups.tsv",
        $groups, $reference_depth);
    if ($args{plot_mapping}) {
        write_mapping_plots(sample => $args{sample}, sample_dir => $args{sample_dir},
            coverage_dir => $dir, bedtools => $tools->{bedtools}, contigs => $contigs,
            order => $order, genes => $genes, reference_length => $reference_length,
            reference_depth => $reference_depth, contig_depths => $contig_depths);
    }
}

1;
