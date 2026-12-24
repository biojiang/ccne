package CCNE::BatchSummary;
use strict;
use warnings;
use Exporter qw(import);
use File::Temp qw(tempdir);
use CCNE::HtmlReport qw(write_html_reports);
use CCNE::GenomeDepth qw(read_genes read_contig_origins gene_copy_number_columns repeat_group_columns);
use CCNE::SequenceOrigin qw(assembly_contigs contig_origin_columns gene_origin_columns);
our @EXPORT_OK = qw(write_batch_summary);

sub open_table {
    my ($dir, $name, $key, @columns) = @_;
    my $path = "$dir/$name.tsv";
    open my $fh, '>', $path or die "$path: $!\n";
    my $header = join "\t", @columns;
    print {$fh} "$header\n";
    return {fh => $fh, path => $path, key => $key, columns => \@columns};
}

# Append one complete sample report, checking the sample-local identifier,
# the expected feature set and the shared output schema.
sub append_report {
    my ($table, $source, $sample, $expected, $fallback) = @_;
    open my $in, '<', $source or die "$source: $!\n";
    my $header = <$in>;
    die "Missing header in $source\n" unless defined $header;
    $header =~ s/\r?\n$//;
    my @columns = @{$table->{columns}};
    # Only trailing fields added to the report may be backfilled.
    my @missing;
    my $source_count = scalar split /\t/, $header, -1;
    if ($fallback && $source_count < @columns) {
        @missing = splice @columns, $source_count;
    }
    die "Unexpected report columns in $source\n"
        if $header ne join("\t", @columns) || grep { !exists $fallback->{$_} } @missing;
    my (%seen, %status, %origin, %group_members, %reported_members);
    my ($count, $reference_depth) = (0, undef);
    while (my $line = <$in>) {
        $line =~ s/\r?\n$//;
        die "Empty report row in $source\n" unless length $line;
        my @values = split /\t/, $line, -1;
        die "Invalid row in $source\n" unless @values == @columns;
        my %row;
        @row{@columns} = @values;
        die "Unexpected sample ID in $source\n" unless $row{sample_id} eq $sample;
        my $key = $row{$table->{key}};
        die "Unexpected or duplicate identifier $key in $source\n"
            unless length($key) && exists($expected->{$key}) && !$seen{$key}++;
        ++$status{$row{status}} if exists $row{status};
        ++$origin{$row{predicted_origin}} if exists $row{predicted_origin};
        if (exists $row{reference_median_depth}) {
            $reference_depth //= $row{reference_median_depth};
            die "Inconsistent reference depth in $source\n"
                unless $reference_depth eq $row{reference_median_depth};
        }
        if ($table->{key} eq 'gene_id' && exists $row{repeat_group_id} && $row{repeat_group_id} ne 'NA') {
            ++$group_members{$row{repeat_group_id}};
        }
        if ($table->{key} eq 'repeat_group_id') {
            $reported_members{$key} = $row{member_count};
        }
        $line .= "\t" . join("\t", map { $fallback->{$_}{$key} } @missing) if @missing;
        print {$table->{fh}} "$line\n" or die "Write $table->{path}: $!\n";
        ++$count;
    }
    close $in or die "Read $source: $!\n";
    die "Incomplete identifier set in $source: expected ".scalar(keys %$expected).", read $count\n"
        unless $count == keys %$expected;
    return {
        count => $count, status => \%status, origin => \%origin,
        reference_depth => $reference_depth, group_members => \%group_members,
        reported_members => \%reported_members,
    };
}

sub assembly_stats {
    my ($contigs) = @_;
    my @lengths = sort { $b <=> $a } map { $_->{length} } values %$contigs;
    my $total = 0;
    $total += $_ for @lengths;
    my ($cumulative, $n50) = (0, 0);
    for my $length (@lengths) {
        $cumulative += $length;
        if (2 * $cumulative >= $total) {
            $n50 = $length;
            last;
        }
    }
    return (scalar @lengths, $total, $n50);
}

sub summary_columns {
    return qw(sample_id run_status result_dir assembly_method annotator elapsed_seconds
        contig_count assembly_length_bp assembly_n50_bp predicted_genes
        reference_median_depth estimated_genes unresolved_genes repeat_group_genes
        low_mapping_confidence_genes repeat_groups estimated_repeat_groups
        plasmid_predicted_contigs chromosome_candidate_contigs unknown_origin_contigs error);
}

sub write_batch_summary {
    my (%args) = @_;
    my $output = $args{output_dir};
    my $final = "$output/_summary";
    die "Summary directory already exists: $final\n" if -e $final || -l $final;
    # Sample identifiers must begin with an alphanumeric character; _summary
    # cannot collide with a sample directory.
    my $stage = tempdir('.summary-XXXXXX', DIR => $output);
    my $summary = open_table($stage, 'sample_summary', 'sample_id', summary_columns());
    my %tables;
    if ($args{copy_numbers}) {
        $tables{genes} = open_table($stage, 'gene_copy_number', 'gene_id', gene_copy_number_columns($args{predict_origin}));
        $tables{groups} = open_table($stage, 'repeat_gene_groups', 'repeat_group_id', repeat_group_columns());
    } else {
        $tables{features} = open_table($stage, 'gene_features', 'gene_id',
            qw(sample_id gene_id contig start end strand feature_type length));
    }
    if ($args{predict_origin}) {
        $tables{contig_origin} = open_table($stage, 'contig_origin', 'contig', contig_origin_columns());
        $tables{gene_origin} = open_table($stage, 'gene_origin', 'gene_id', gene_origin_columns());
    }

    for my $record (@{$args{samples}}) {
        my $sample = $record->{sample_id};
        my %row = map { $_ => 'NA' } summary_columns();
        @row{qw(sample_id run_status result_dir assembly_method elapsed_seconds)}
            = @{$record}{qw(sample_id run_status result_dir assembly_method elapsed_seconds)};
        $row{annotator} = $args{annotator};
        if ($record->{run_status} eq 'completed') {
            my $dir = "$output/$record->{result_dir}";
            my ($contigs) = assembly_contigs("$dir/assembly.fasta");
            my $genes = read_genes("$dir/genes.gff", $contigs);
            my %gene_ids = map { $_->{id} => 1 } @$genes;
            @row{qw(contig_count assembly_length_bp assembly_n50_bp)} = assembly_stats($contigs);
            $row{predicted_genes} = scalar @$genes;
            if ($args{copy_numbers}) {
                my %fallback = (annotation => {map { $_->{id} => $_->{annotation} } @$genes});
                if ($args{predict_origin}) {
                    my $origins = read_contig_origins("$dir/contig_origin.tsv", $sample, $contigs);
                    $fallback{predicted_origin} = {map { $_->{id} => $origins->{$_->{contig}} } @$genes};
                }
                my $gene_stats = append_report($tables{genes}, "$dir/gene_copy_number.tsv",
                    $sample, \%gene_ids, \%fallback);
                my $members = $gene_stats->{group_members};
                my $group_stats = append_report($tables{groups}, "$dir/repeat_gene_groups.tsv", $sample, $members);
                for my $group (keys %$members) {
                    die "Repeat group membership mismatch for $sample/$group\n"
                        unless $members->{$group} == $group_stats->{reported_members}{$group};
                }
                if (defined($gene_stats->{reference_depth}) && defined($group_stats->{reference_depth})) {
                    die "Gene and repeat-group reference depths differ for $sample\n"
                        unless $gene_stats->{reference_depth} eq $group_stats->{reference_depth};
                }
                $row{reference_median_depth} = $gene_stats->{reference_depth} // 'NA';
                $row{estimated_genes} = $gene_stats->{status}{estimated} // 0;
                $row{unresolved_genes} = $gene_stats->{count} - $row{estimated_genes};
                $row{repeat_group_genes} = 0;
                $row{repeat_group_genes} += $_ for values %$members;
                $row{low_mapping_confidence_genes} = $gene_stats->{status}{low_mapping_confidence} // 0;
                $row{repeat_groups} = $group_stats->{count};
                $row{estimated_repeat_groups} = $group_stats->{status}{estimated_group} // 0;
            } else {
                for my $gene (@$genes) {
                    print {$tables{features}{fh}} join("\t", $sample,
                        @{$gene}{qw(id contig start end strand type length)}), "\n"
                        or die "Write $tables{features}{path}: $!\n";
                }
            }
            if ($args{predict_origin}) {
                my $origins = append_report($tables{contig_origin}, "$dir/contig_origin.tsv", $sample, $contigs);
                append_report($tables{gene_origin}, "$dir/gene_origin.tsv", $sample, \%gene_ids);
                $row{plasmid_predicted_contigs} = $origins->{origin}{plasmid_predicted} // 0;
                $row{chromosome_candidate_contigs} = $origins->{origin}{chromosome_candidate} // 0;
                $row{unknown_origin_contigs} = $origins->{origin}{unknown} // 0;
            }
        } else {
            my $message = $record->{error} // 'Sample failed';
            $message =~ s/[\r\n\t]+/ /g;
            $message =~ s/^\s+|\s+$//g;
            $row{error} = $message;
        }
        print {$summary->{fh}} join("\t", @row{summary_columns()}), "\n"
            or die "Write sample summary: $!\n";
    }
    for my $table ($summary, values %tables) {
        close $table->{fh} or die "Write $table->{path}: $!\n";
    }
    write_html_reports($stage);
    rename $stage, $final or die "Publish batch summary: $!\n";
    return $final;
}

1;
