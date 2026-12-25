package CCNE::MappingQC;
use strict;
use warnings;
use Exporter qw(import);
our @EXPORT_OK = qw(find_repeat_groups collect_mapping_quality add_group_depth group_histogram);

sub reverse_complement {
    my ($sequence) = @_;
    $sequence = reverse $sequence;
    $sequence =~ tr/ACGT/TGCA/;
    return $sequence;
}

sub find_repeat_groups {
    my ($reference, $genes) = @_;
    open my $fh, '<', $reference or die "$reference: $!\n";
    my $sequence = '';
    while (my $line = <$fh>) {
        next if $line =~ /^>/;
        $line =~ s/\s//g;
        $sequence .= uc($line);
    }
    close $fh or die "Read reference: $!\n";
    my %buckets;
    for my $gene (@$genes) {
        my $nt = substr($sequence, $gene->{ref_start}, $gene->{length});
        die "Gene interval outside combined reference: $gene->{id}\n" unless length($nt) == $gene->{length};
        if ($nt =~ /[^ACGT]/) {
            $gene->{ambiguous_sequence} = 1;
            next;
        }
        my $rc = reverse_complement($nt);
        my $reverse = $rc lt $nt;
        my $key = $reverse ? $rc : $nt;
        push @{$buckets{$key}}, [$gene, $reverse];
    }
    my @groups;
    # Number groups deterministically by their first genomic interval.
    for my $key (sort {
        $buckets{$a}[0][0]{ref_start} <=> $buckets{$b}[0][0]{ref_start}
            || $a cmp $b
    } grep { @{$buckets{$_}} > 1 } keys %buckets) {
        my @entries = @{$buckets{$key}};
        my @members = map { $_->[0] } @entries;
        my $group = {
            id => sprintf('RG%06d', scalar(@groups) + 1),
            length => length($key), members => scalar(@members), events => {},
        };
        my @sorted = sort { $a->{ref_start} <=> $b->{ref_start} } @members;
        for my $i (1 .. $#sorted) {
            $group->{overlapping_loci} = 1 if $sorted[$i]{ref_start} < $sorted[$i-1]{ref_end};
        }
        # Check exact occurrences beyond these annotated members, including
        # reverse complements. Such a group cannot account for all identical loci.
        my %positions;
        my $rc = reverse_complement($key);
        for my $query ($key, $rc eq $key ? () : $rc) {
            my $position = -1;
            while (($position = index($sequence, $query, $position + 1)) >= 0) {
                $positions{$position} = 1;
            }
        }
        $group->{exact_occurrences} = scalar keys %positions;
        my %member_positions = map { $_->{ref_start} => 1 } @members;
        $group->{additional_matches} = 1 if grep { !exists $member_positions{$_} } keys %positions;
        for my $entry (@entries) {
            my ($gene, $reverse) = @$entry;
            $gene->{repeat_group} = $group;
            $gene->{repeat_reverse} = $reverse;
        }
        push @groups, $group;
    }
    return \@groups;
}

sub add_group_depth {
    my ($gene, $start, $end, $value) = @_;
    my $group = $gene->{repeat_group};
    return unless $group;
    my ($left, $right) = ($start - $gene->{ref_start}, $end - $gene->{ref_start});
    if ($gene->{repeat_reverse}) {
        ($left, $right) = ($gene->{length} - $right, $gene->{length} - $left);
    }
    $group->{events}{$left} += $value;
    $group->{events}{$right} -= $value;
}

sub group_histogram {
    my ($group) = @_;
    my $length = $group->{length};
    my %events = %{$group->{events}};
    $events{0} //= 0;
    $events{$length} //= 0;
    my ($position, $depth) = (0, 0);
    my %hist;
    for my $next (sort { $a <=> $b } keys %events) {
        die "Repeat depth event outside sequence\n" if $next < 0 || $next > $length;
        $hist{$depth} += $next - $position if $next > $position;
        $depth += $events{$next};
        die "Negative repeat depth\n" if $depth < 0;
        $position = $next;
    }
    die "Unbalanced repeat depth events\n" unless $depth == 0;
    return \%hist;
}

sub read_alignment_counts {
    my ($genes, $field, @command) = @_;
    open my $fh, '-|', @command or die "Start mapping quality inspection: $!\n";
    my %seen;
    while (my $line = <$fh>) {
        chomp $line;
        my ($chrom, $start, $end, $index, $count) = split /\t/, $line;
        die "Invalid gene mapping count record\n"
            unless defined($count) && $chrom eq 'ccne_reference'
                && $index =~ /^\d+$/ && $index < @$genes && $count =~ /^\d+$/
                && !$seen{$index}++;
        my $gene = $genes->[$index];
        die "Mapping count interval mismatch\n"
            unless $start == $gene->{ref_start} && $end == $gene->{ref_end};
        $gene->{$field} = $count;
    }
    close $fh or die "Mapping quality inspection failed (status $?)\n";
    die "Missing mapping counts for genes\n" unless keys(%seen) == @$genes;
}

sub collect_mapping_quality {
    my ($tools, $dir, $genes, $mapq) = @_;
    return unless @$genes;
    my $bed = "$dir/gene_intervals.bed";
    open my $out, '>', $bed or die "$bed: $!\n";
    my @indices = sort {
        $genes->[$a]{ref_start} <=> $genes->[$b]{ref_start}
            || $genes->[$a]{ref_end} <=> $genes->[$b]{ref_end}
            || $a <=> $b
    } 0 .. $#$genes;
    for my $index (@indices) {
        my $gene = $genes->[$index];
        print {$out} join("\t", 'ccne_reference', @{$gene}{qw(ref_start ref_end)}, $index), "\n";
    }
    close $out or die "Write gene intervals: $!\n";
    my @coverage = ($tools->{bedtools}, 'coverage', '-a', $bed, '-sorted', '-counts', '-b');
    read_alignment_counts($genes, 'raw_alignments', @coverage, "$dir/raw.bam");
    # Count overlaps of primary alignment records, not read pairs. The same
    # mapped read may contribute to several overlapping annotated features.
    # MAPQ 255 means that the mapping quality is unavailable.
    read_alignment_counts($genes, 'confident_alignments', 'bash', '-o', 'pipefail', '-c',
        '"$1" view -u -e "$2" "$3" | "$4" coverage -a "$5" -sorted -counts -b stdin',
        'ccne-confident', $tools->{samtools}, "mapq >= $mapq && mapq < 255",
        "$dir/raw.bam", $tools->{bedtools}, $bed);
    read_alignment_counts($genes, 'mapq0_alignments', 'bash', '-o', 'pipefail', '-c',
        '"$1" view -u -e "$2" "$3" | "$4" coverage -a "$5" -sorted -counts -b stdin',
        'ccne-mapq0', $tools->{samtools}, 'mapq == 0',
        "$dir/raw.bam", $tools->{bedtools}, $bed);
    for my $gene (@$genes) {
        die "Filtered alignments exceed total: $gene->{id}\n"
            if $gene->{confident_alignments} > $gene->{raw_alignments}
                || $gene->{mapq0_alignments} > $gene->{raw_alignments};
    }
}

1;
