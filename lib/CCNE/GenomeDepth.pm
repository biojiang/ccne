package CCNE::GenomeDepth;
use strict;
use warnings;
use Exporter qw(import);
use Cwd qw(abs_path);
use File::Path qw(make_path);
use File::Basename qw(dirname);
use CCNE::MappingPlots qw(write_mapping_plots);
use CCNE::MappingQC qw(find_repeat_groups collect_mapping_quality add_group_depth group_histogram);
use CCNE::Resume qw(signature run_stage);
our @EXPORT_OK = qw(prepare_reads estimate_copy_numbers read_genes read_contig_origins
    gene_copy_number_columns repeat_group_columns);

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
        my $annotation = $attrs{product} || $attrs{Name} || 'NA';
        $annotation =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;
        $annotation =~ s/[\t\r\n]+/ /g;
        $annotation =~ s/^\s+|\s+$//g;
        push @genes, {
            id => $id, annotation => $annotation || 'NA', contig => $contig, type => $type, start => $start, end => $end,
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

sub read_contig_origins {
    my ($path, $sample, $contigs) = @_;
    open my $in, '<', $path or die "$path: $!\n";
    my $header = <$in> // '';
    die "Invalid contig origin header in $path\n"
        unless $header =~ /^sample_id\tcontig\tcontig_length\tpredicted_origin\t/;
    my $column_count = scalar split /\t/, $header, -1;
    my %origins;
    while (my $line = <$in>) {
        $line =~ s/\r?\n$//;
        my @values = split /\t/, $line, -1;
        my ($id, $contig, $length, $origin) = @values;
        die "Invalid or duplicate contig origin in $path\n"
            unless @values == $column_count && $id eq $sample
                && exists($contigs->{$contig}) && !exists($origins{$contig})
                && $length eq $contigs->{$contig}{length}
                && $origin =~ /\A(?:plasmid_predicted|chromosome_candidate|unknown)\z/;
        $origins{$contig} = $origin;
    }
    close $in or die "Read $path: $!\n";
    die "Incomplete contig origin report in $path\n" unless keys(%origins) == keys(%$contigs);
    return \%origins;
}

sub gene_copy_number_columns {
    my ($include_origin) = @_;
    my @columns = qw(sample_id gene_id contig start end strand feature_type
        length gene_median_depth contig_median_depth reference_median_depth copy_number_estimate
        contig_copy_number_estimate gene_to_contig_depth_ratio covered_fraction status
        observed_gene_depth_ratio repeat_group_id raw_alignments confident_alignments
        mapq0_alignments confident_alignment_fraction low_or_unavailable_mapq_fraction
        mapq0_alignment_fraction min_mapq min_confident_fraction annotation);
    push @columns, 'predicted_origin' if $include_origin;
    return @columns;
}

sub repeat_group_columns {
    return qw(sample_id repeat_group_id member_count
        exact_sequence_occurrences sequence_length summed_median_depth reference_median_depth
        group_copy_number_estimate group_covered_fraction status);
}

sub report_copy_numbers {
    my ($sample, $output, $contigs, $genes, $min_mapq, $min_confident_fraction, $origins) = @_;
    my (%genome_hist, $length);
    $length = 0;
    for my $contig (values %$contigs) {
        $length += $contig->{length};
        $genome_hist{$_} += $contig->{hist}{$_} for keys %{$contig->{hist}};
    }
    my $reference_depth = median_depth(\%genome_hist, $length);
    open my $out, '>', $output or die "$output: $!\n";
    print {$out} join("\t", gene_copy_number_columns($origins)), "\n";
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
            $min_mapq, $min_confident_fraction, $gene->{annotation} // 'NA',
            $origins ? ($origins->{$gene->{contig}}) : ()), "\n";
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

sub load_reference_state {
    my ($dir) = @_;
    open my $stats, '<', "$dir/reference_stats.tsv" or die "Reference statistics: $!\n";
    chomp(my $line = <$stats> // '');
    close $stats;
    my ($effective, $reference_length) = split /\t/, $line;
    die "Invalid reference statistics\n" unless defined($reference_length)
        && $effective =~ /^\d+$/ && $effective > 0 && $reference_length =~ /^\d+$/;
    open my $coords, '<', "$dir/reference_contigs.tsv" or die "Reference coordinates: $!\n";
    <$coords>;
    my (%contigs, @order);
    while (my $row = <$coords>) {
        chomp $row;
        my ($id, $start, $end, $length) = split /\t/, $row;
        die "Invalid saved contig coordinates\n" unless defined($length) && $start =~ /^\d+$/
            && $end =~ /^\d+$/ && $length =~ /^\d+$/ && $length == $end - $start
            && $length > 0 && !exists $contigs{$id};
        $contigs{$id} = {start => $start, end => $end, length => $length, hist => {}};
        push @order, $id;
    }
    close $coords;
    die "Invalid saved reference length\n" unless @order && $contigs{$order[-1]}{end} == $reference_length;
    return (\%contigs, \@order, $effective, $reference_length);
}

sub prepare_reads {
    my (%args) = @_;
    my $tools = $args{tools};
    my $run = $args{run};
    my $threads = $args{threads};
    my @read_files = qw(coverage/clean_R1.fastq.gz coverage/clean_R2.fastq.gz);
    return run_stage(root => $args{sample_dir}, sample => $args{sample}, name => 'read_qc',
        input_id => signature($args{config_id}, 'read_qc', $args{reads_id}),
        outputs => \@read_files, checks => \@read_files,
        optional_outputs => [qw(coverage/dedup.log coverage/adapter.log coverage/screen.log
            coverage/polyat.log coverage/clean_SE.fastq.gz)],
        action => sub {
            my ($attempt) = @_;
            make_path("$attempt/coverage");
            my $qc = abs_path("$attempt/coverage");
            $run->('bash', '-o', 'pipefail', '-c',
                'cd "$1" && "$2" -1 "$3" -2 "$4" -L dedup.log </dev/null | "$5" -p "$6" -L adapter.log | "$7" -L screen.log | "$8" -L polyat.log -f "$9"',
                'ccne-qc', $qc, $tools->{hts_SuperDeduper}, $args{r1}, $args{r2},
                $tools->{hts_AdapterTrimmer}, $threads, $tools->{hts_SeqScreener},
                $tools->{hts_PolyATTrim}, "$qc/clean");
            die "Read QC did not produce paired FASTQ\n"
                if grep { !-s "$attempt/$_" } @read_files;
        });
}

sub estimate_copy_numbers {
    my (%args) = @_;
    my $tools = $args{tools};
    my $run = $args{run};
    my $root = abs_path($args{sample_dir});
    my $dir = "$root/coverage";
    make_path($dir);
    my $threads = $args{threads};
    my %tokens;
    my %common = (root => $root, sample => $args{sample});

    my @reference_files = qw(coverage/reference.fasta coverage/gc_exclude.bed
        coverage/reference_contigs.tsv coverage/reference_stats.tsv);
    $tokens{coverage_reference} = run_stage(%common, name => 'coverage_reference',
        input_id => signature($args{config_id}, 'reference', $args{assembly_token}),
        outputs => \@reference_files, checks => \@reference_files,
        action => sub {
            my ($attempt) = @_;
            make_path("$attempt/coverage");
            my (undef, undef, $effective, $length) = build_reference($args{assembly}, "$attempt/coverage");
            open my $fh, '>', "$attempt/coverage/reference_stats.tsv" or die "Reference statistics: $!\n";
            print {$fh} "$effective\t$length\n";
            close $fh or die "Write reference statistics: $!\n";
        });
    my ($contigs, $order, $effective, $reference_length) = load_reference_state($dir);

    my @read_files = qw(coverage/clean_R1.fastq.gz coverage/clean_R2.fastq.gz);
    my @mapping_files = qw(coverage/raw.bam coverage/raw.bam.bai);
    my @indexes = map { "coverage/reference.fasta.$_" } qw(amb ann bwt pac sa);
    $tokens{mapping} = run_stage(%common, name => 'mapping',
        input_id => signature($args{config_id}, 'mapping', $tokens{coverage_reference}, $args{read_qc_token}),
        outputs => [@mapping_files, @indexes], checks => [@mapping_files, @indexes],
        action => sub {
            my ($attempt) = @_;
            make_path("$attempt/coverage");
            my $mapping = abs_path("$attempt/coverage");
            $run->($tools->{bwa}, 'index', '-p', "$mapping/reference.fasta", "$dir/reference.fasta");
            $run->('bash', '-o', 'pipefail', '-c',
                '"$1" mem -t "$2" "$3" "$4" "$5" | "$6" view -u -F 2308 - | "$6" sort -o "$7" -',
                'ccne-map', $tools->{bwa}, $threads, "$mapping/reference.fasta",
                "$root/$read_files[0]", "$root/$read_files[1]", $tools->{samtools}, "$mapping/raw.bam");
            $run->($tools->{samtools}, 'index', "$mapping/raw.bam");
        });

    my @gc_files = qw(coverage/reference.2bit coverage/gc_frequencies.tsv coverage/corrected.bam);
    $tokens{gc_correction} = run_stage(%common, name => 'gc_correction',
        input_id => signature($args{config_id}, 'gc_correction', @tokens{qw(coverage_reference mapping)}),
        outputs => \@gc_files, checks => \@gc_files,
        optional_outputs => ['coverage/corrected.bam.bai'],
        action => sub {
            my ($attempt) = @_;
            make_path("$attempt/coverage");
            my $gc = abs_path("$attempt/coverage");
            local $ENV{PATH} = dirname($tools->{computeGCBias}) . ':' . $ENV{PATH};
            local $ENV{PYTHONNOUSERSITE} = 1;
            local $ENV{PYTHONHOME};
            local $ENV{PYTHONPATH};
            delete @ENV{qw(PYTHONHOME PYTHONPATH)};
            $run->($tools->{faToTwoBit}, "$dir/reference.fasta", "$gc/reference.2bit");
            $run->($tools->{computeGCBias}, '-b', "$dir/raw.bam",
                '--effectiveGenomeSize', $effective, '-g', "$gc/reference.2bit",
                '--GCbiasFrequenciesFile', "$gc/gc_frequencies.tsv",
                '-bl', "$dir/gc_exclude.bed", '-p', $threads);
            $run->($tools->{correctGCBias}, '-b', "$dir/raw.bam",
                '--effectiveGenomeSize', $effective, '-g', "$gc/reference.2bit",
                '--GCbiasFrequenciesFile', "$gc/gc_frequencies.tsv", '-p', $threads,
                '-o', "$gc/corrected.bam");
        });

    my @report_files = qw(gene_copy_number.tsv repeat_gene_groups.tsv coverage/corrected_depth.bedgraph);
    my @checks = @report_files;
    if ($args{plot_mapping}) {
        push @report_files, 'mapping_plots', 'coverage/raw_depth.bedgraph';
        push @checks, 'mapping_plots/index.tsv', 'coverage/raw_depth.bedgraph';
    }
    my $include_origin = defined $args{origin_token};
    $tokens{copy_number_report} = run_stage(%common, name => 'copy_number_report',
        input_id => signature($args{config_id}, 'copy_number_report', $args{annotation_token},
            @tokens{qw(coverage_reference mapping gc_correction)}, [gene_copy_number_columns($include_origin)],
            $include_origin ? ($args{origin_token}) : ()),
        outputs => \@report_files, checks => \@checks,
        optional_outputs => ['coverage/gene_intervals.bed'],
        action => sub {
            my ($attempt) = @_;
            make_path("$attempt/coverage");
            my $report_dir = abs_path("$attempt/coverage");
            for my $file (qw(raw.bam corrected.bam)) {
                symlink "$dir/$file", "$report_dir/$file" or die "Link $file: $!\n";
            }
            my $genes = read_genes($args{gff}, $contigs);
            my $groups = find_repeat_groups("$dir/reference.fasta", $genes);
            collect_mapping_quality($tools, $report_dir, $genes, $args{min_mapq});
            depth_histograms($tools, $report_dir, $contigs, $order, $genes, $reference_length);
            my $origins = $include_origin
                ? read_contig_origins("$root/contig_origin.tsv", $args{sample}, $contigs) : undef;
            my ($reference_depth, $contig_depths) =
                report_copy_numbers($args{sample}, "$attempt/gene_copy_number.tsv",
                    $contigs, $genes, $args{min_mapq}, $args{min_confident_fraction}, $origins);
            report_repeat_groups($args{sample}, "$attempt/repeat_gene_groups.tsv", $groups, $reference_depth);
            if ($args{plot_mapping}) {
                write_mapping_plots(sample => $args{sample}, sample_dir => $attempt,
                    coverage_dir => $report_dir, bedtools => $tools->{bedtools}, contigs => $contigs,
                    order => $order, genes => $genes, reference_length => $reference_length,
                    reference_depth => $reference_depth, contig_depths => $contig_depths);
                open my $index, '<', "$attempt/mapping_plots/index.tsv" or die "Mapping plot index: $!\n";
                <$index>;
                while (my $row = <$index>) {
                    chomp $row;
                    my @fields = split /\t/, $row;
                    push @checks, "mapping_plots/$fields[-1]";
                }
                close $index;
            }
            unlink "$report_dir/raw.bam", "$report_dir/corrected.bam";
        });
    return \%tokens;
}

1;
