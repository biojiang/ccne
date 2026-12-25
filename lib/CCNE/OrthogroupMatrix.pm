package CCNE::OrthogroupMatrix;
use strict;
use warnings;
use Exporter qw(import);
use File::Basename qw(dirname);
use File::Path qw(make_path);
use File::Temp qw(tempdir);
use Cwd qw(abs_path);
use CCNE::HtmlReport qw(write_html_reports);
use CCNE::GenomeDepth qw(read_genes);
use CCNE::SequenceOrigin qw(assembly_contigs);
our @EXPORT_OK = qw(build_orthogroup_matrix matrix_metadata_columns);

sub read_tsv {
    my ($path, $required, $callback) = @_;
    open my $fh, '<', $path or die "$path: $!\n";
    my $header = <$fh>;
    die "Missing header in $path\n" unless defined $header;
    $header =~ s/\r?\n$//;
    my @columns = split /\t/, $header, -1;
    my %columns = map { $_ => 1 } @columns;
    die "Duplicate columns in $path\n" unless keys(%columns) == @columns;
    for my $name (@$required) {
        die "Missing column $name in $path\n" unless $columns{$name};
    }
    while (my $line = <$fh>) {
        $line =~ s/\r?\n$//;
        my @fields = split /\t/, $line, -1;
        die "Invalid report row in $path\n" unless @fields == @columns;
        my %row;
        @row{@columns} = @fields;
        $callback->(\%row);
    }
    close $fh or die "Read $path: $!\n";
}

sub load_samples {
    my ($batch) = @_;
    die "Copy-number batch summary not found in $batch/_summary\n"
        unless -r "$batch/_summary/gene_copy_number.tsv";
    my (@samples, %seen);
    read_tsv("$batch/_summary/sample_summary.tsv", [qw(sample_id run_status result_dir)],
        sub {
            my ($row) = @_;
            my $id = $row->{sample_id};
            die "Invalid or duplicate sample ID $id\n"
                unless $id =~ /^[A-Za-z0-9][A-Za-z0-9_.-]*$/ && !$seen{$id}++;
            die "Unexpected sample status for $id\n"
                unless $row->{run_status} eq 'completed' || $row->{run_status} eq 'failed';
            if ($row->{run_status} eq 'completed') {
                die "Unexpected completed sample directory for $id\n" unless $row->{result_dir} eq $id;
            }
            push @samples, {id => $id, status => $row->{run_status},
                directory => "$batch/$row->{result_dir}", internal => sprintf('S%06d', scalar(@samples)+1)};
        });
    die "Empty batch sample report\n" unless @samples;
    return \@samples;
}

sub number_or_na {
    my ($value) = @_;
    return undef if $value eq 'NA';
    die "Invalid copy number value: $value\n" unless $value =~ /^\d+(?:\.\d+)?$/;
    return 0 + $value;
}

sub load_sample_genes {
    my ($sample, $genes, $repeat_groups) = @_;
    my $id = $sample->{id};
    my $dir = $sample->{directory};
    my %by_id = map { $_->{id} => $_ } @$genes;
    read_tsv("$dir/repeat_gene_groups.tsv",
        [qw(sample_id repeat_group_id member_count group_copy_number_estimate status)],
        sub {
            my ($row) = @_;
            my $group_id = $row->{repeat_group_id};
            die "Invalid repeat group for $id\n" unless $row->{sample_id} eq $id
                && length($group_id) && !exists($repeat_groups->{$id}{$group_id})
                && $row->{member_count} =~ /^\d+$/ && $row->{member_count} >= 2;
            my $estimate = number_or_na($row->{group_copy_number_estimate});
            die "Inconsistent repeat group estimate for $id/$group_id\n"
                if defined($estimate) != ($row->{status} eq 'estimated_group');
            $repeat_groups->{$id}{$group_id} = {count => $row->{member_count}, estimate => $estimate,
                observed => 0};
        });
    my %seen;
    read_tsv("$dir/gene_copy_number.tsv",
        [qw(sample_id gene_id contig start end strand feature_type length repeat_group_id
            status copy_number_estimate)],
        sub {
            my ($row) = @_;
            my $gene = $by_id{$row->{gene_id}};
            die "Unexpected or duplicate gene in $id copy-number report\n"
                unless $row->{sample_id} eq $id && $gene && !$seen{$row->{gene_id}}++;
            die "Coordinate or feature mismatch for $id/$gene->{id}\n"
                unless $row->{contig} eq $gene->{contig} && $row->{start} == $gene->{start}
                    && $row->{end} == $gene->{end} && $row->{strand} eq $gene->{strand}
                    && $row->{length} == $gene->{length} && $row->{feature_type} eq $gene->{type};
            $gene->{sample} = $id;
            $gene->{repeat_group_id} = $row->{repeat_group_id};
            $gene->{estimate} = number_or_na($row->{copy_number_estimate});
            $gene->{estimate_text} = $row->{copy_number_estimate};
            $gene->{status} = $row->{status};
            die "Inconsistent gene estimate for $id/$gene->{id}\n"
                if defined($gene->{estimate}) != ($gene->{status} eq 'estimated');
            if ($gene->{repeat_group_id} ne 'NA') {
                my $group = $repeat_groups->{$id}{$gene->{repeat_group_id}};
                die "Unknown repeat group for $id/$gene->{id}\n" unless $group;
                ++$group->{observed};
            }
        });
    die "Incomplete gene report for $id\n" unless keys(%seen) == @$genes;
    for my $group (values %{$repeat_groups->{$id} // {}}) {
        die "Incomplete repeat group membership for $id\n" unless $group->{observed} == $group->{count};
    }
}

sub write_panaroo_gff {
    my ($path, $assembly, $contigs, $order, $features) = @_;
    my %contig_ids;
    for my $i (0 .. $#$order) {
        $contig_ids{$order->[$i]} = sprintf('C%06d', $i+1);
    }
    open my $out, '>', $path or die "$path: $!\n";
    print {$out} "##gff-version 3\n";
    for my $id (@$order) {
        print {$out} "##sequence-region $contig_ids{$id} 1 $contigs->{$id}{length}\n";
    }
    for my $gene (sort {
        $contig_ids{$a->{contig}} cmp $contig_ids{$b->{contig}}
            || $a->{start} <=> $b->{start} || $a->{end} <=> $b->{end}
            || $a->{normalized_id} cmp $b->{normalized_id}
    } @$features) {
        print {$out} join("\t", $contig_ids{$gene->{contig}}, 'CCNE', 'CDS',
            @{$gene}{qw(start end)}, '.', $gene->{strand}, $gene->{phase},
            "ID=$gene->{normalized_id};product=hypothetical protein"), "\n";
    }
    print {$out} "##FASTA\n";
    open my $in, '<', $assembly or die "$assembly: $!\n";
    while (my $line = <$in>) {
        if ($line =~ /^>(\S+)/) {
            die "Unknown assembly contig $1\n" unless exists $contig_ids{$1};
            print {$out} ">$contig_ids{$1}\n";
        } else {
            $line =~ s/\s//g;
            print {$out} "$line\n" if length $line;
        }
    }
    close $in or die "Read assembly: $!\n";
    close $out or die "Write Panaroo input: $!\n";
}

sub prepare_inputs {
    my ($samples, $stage) = @_;
    my (%features, %repeat_groups);
    my @inputs;
    my $counter = 0;
    mkdir "$stage/panaroo_input" or die "Create Panaroo input: $!\n";
    open my $excluded, '>', "$stage/unassigned_genes.tsv" or die "Unassigned genes: $!\n";
    print {$excluded} "sample_id\tgene_id\tfeature_type\tpanaroo_gene_id\tstatus\n";
    for my $sample (@$samples) {
        next unless $sample->{status} eq 'completed';
        my $dir = $sample->{directory};
        my ($contigs, $order) = assembly_contigs("$dir/assembly.fasta");
        my $genes = read_genes("$dir/genes.gff", $contigs);
        load_sample_genes($sample, $genes, \%repeat_groups);
        my @cds;
        for my $gene (@$genes) {
            if ($gene->{type} ne 'CDS') {
                print {$excluded} join("\t", $sample->{id}, $gene->{id}, $gene->{type}, 'NA', 'non_cds_feature'), "\n";
                next;
            }
            $gene->{normalized_id} = sprintf('G%09d', ++$counter);
            $gene->{internal_sample} = $sample->{internal};
            $features{$gene->{normalized_id}} = $gene;
            push @cds, $gene;
        }
        $sample->{cds_count} = scalar @cds;
        next unless @cds;
        my $path = "$stage/panaroo_input/$sample->{internal}.gff";
        write_panaroo_gff($path, "$dir/assembly.fasta", $contigs, $order, \@cds);
        push @inputs, $path;
    }
    close $excluded or die "Write unassigned genes: $!\n";
    die "Orthogroup inference requires at least two completed samples with CDS annotations\n"
        unless @inputs >= 2;
    return (\%features, \%repeat_groups, \@inputs);
}

# Panaroo's Roary-compatible report retains unmodified annotation IDs.
# All input IDs and free-text attributes were normalized, so commas can
# only be delimiters in the report generated by Panaroo.
sub read_panaroo_report {
    my ($path, $samples, $features, $extended) = @_;
    open my $fh, '<', $path or die "$path: $!\n";
    my $header = <$fh>;
    die "Missing Panaroo report header\n" unless defined $header;
    $header =~ s/\r?\n$//;
    my @columns = split /,/, $header, -1;
    my %col;
    @col{@columns} = (0 .. $#columns);
    die "Missing Panaroo Gene column\n" unless exists $col{Gene};
    my @active = grep { $_->{cds_count} // 0 } @$samples;
    for my $sample (@active) {
        die "Missing Panaroo sample column $sample->{internal}\n" unless exists $col{$sample->{internal}};
    }
    my (%groups, %seen);
    while (my $line = <$fh>) {
        $line =~ s/\r?\n$//;
        my @fields = split /,/, $line, -1;
        die "Unexpected Panaroo report columns in $path\n" unless @fields == @columns;
        my $group = $fields[$col{Gene}];
        die "Invalid or duplicate Panaroo group $group\n" unless length($group) && !$groups{$group}++;
        for my $sample (@active) {
            my $ids = $fields[$col{$sample->{internal}}];
            next unless length $ids;
            for my $member (split /;/, $ids) {
                my $flags = '';
                if ($extended) {
                    $flags = $1 if $member =~ s/((?:_len|_pseudo)+)$//;
                }
                my $gene = $features->{$member};
                die "Unknown or duplicate Panaroo member $member\n"
                    unless $gene && $gene->{internal_sample} eq $sample->{internal} && !$seen{$member}++;
                if ($extended) {
                    die "Panaroo membership reports disagree for $member\n"
                        unless ($gene->{orthogroup} // '') eq $group;
                    $gene->{panaroo_flags} = $flags;
                } else {
                    $gene->{orthogroup} = $group;
                }
            }
        }
    }
    close $fh or die "Read Panaroo report: $!\n";
    if ($extended) {
        for my $gene (values %$features) {
            die "Missing member in extended Panaroo report: $gene->{normalized_id}\n"
                if $gene->{orthogroup} && !$seen{$gene->{normalized_id}};
        }
    }
}

sub summarize_cells {
    my ($features, $repeat_groups) = @_;
    my (%cells, %used_groups, %repeat_assignments);
    # A repeat-group estimate can be allocated only if every member is
    # assigned to the same orthogroup (including all annotated feature types).
    for my $gene (values %$features) {
        next unless $gene->{orthogroup} && $gene->{repeat_group_id} ne 'NA';
        my $assignment = $repeat_assignments{$gene->{sample}}{$gene->{repeat_group_id}} //=
            {count => 0, orthogroups => {}};
        ++$assignment->{count};
        $assignment->{orthogroups}{$gene->{orthogroup}} = 1;
    }
    for my $gene (values %$features) {
        my $group = $gene->{orthogroup};
        next unless defined $group;
        my $sample = $gene->{sample};
        my $cell = $cells{$group}{$sample} //= {count => 0, estimate => 0};
        ++$cell->{count};
        $cell->{unresolved_gene} = 1 if length($gene->{panaroo_flags} // '');
        if ($gene->{repeat_group_id} eq 'NA') {
            if (defined $gene->{estimate}) { $cell->{estimate} += $gene->{estimate} }
            else { $cell->{unresolved_gene} = 1 }
        } else {
            my $id = $gene->{repeat_group_id};
            my $repeat = $repeat_groups->{$sample}{$id};
            my $assignment = $repeat_assignments{$sample}{$id};
            if ($assignment->{count} != $repeat->{count}
                || keys(%{$assignment->{orthogroups}}) != 1 || !defined($repeat->{estimate})) {
                $cell->{unresolved_repeat_group} = 1;
            } elsif (!$used_groups{$sample}{$id}++) {
                $cell->{estimate} += $repeat->{estimate};
            }
        }
    }
    return \%cells;
}

sub cell_value {
    my ($sample, $cell) = @_;
    return ('NA', 'sample_failed') if $sample->{status} eq 'failed';
    return ('NA', 'no_cds') unless $sample->{cds_count};
    return ('NA', 'no_panaroo_assignments') unless $sample->{assigned_count};
    return ('0', 'not_detected') unless $cell;
    return ('NA', 'unresolved_repeat_group') if $cell->{unresolved_repeat_group};
    return ('NA', 'unresolved_gene') if $cell->{unresolved_gene};
    return (sprintf('%.4f', $cell->{estimate}), 'estimated');
}

sub matrix_metadata_columns {
    return qw(annotation present_samples annotated_cds avg_cds_per_present_sample
        min_cds_length_bp max_cds_length_bp avg_cds_length_bp);
}

sub write_matrices {
    my ($stage, $samples, $features, $repeat_groups) = @_;
    my $cells = summarize_cells($features, $repeat_groups);
    open my $matrix, '>', "$stage/orthogroup_copy_number_matrix.tsv" or die "Matrix: $!\n";
    open my $status, '>', "$stage/orthogroup_status_matrix.tsv" or die "Status matrix: $!\n";
    open my $groups, '>', "$stage/orthogroup_summary.tsv" or die "Orthogroup summary: $!\n";
    open my $members, '>', "$stage/orthogroup_members.tsv" or die "Orthogroup membership: $!\n";
    open my $excluded, '>>', "$stage/unassigned_genes.tsv" or die "Unassigned features: $!\n";
    my @metadata_columns = matrix_metadata_columns();
    my %reserved = map { $_ => 1 } ('orthogroup_id', @metadata_columns);
    my @sample_columns = map { $reserved{$_->{id}} ? "sample:$_->{id}" : $_->{id} } @$samples;
    print {$matrix} join("\t", 'orthogroup_id', @metadata_columns, @sample_columns), "\n";
    print {$status} join("\t", 'orthogroup_id', @sample_columns), "\n";
    print {$groups} "orthogroup_id\tannotated_cds\tpresent_samples\testimated_samples\tunresolved_samples\n";
    print {$members} join("\t", qw(orthogroup_id sample_id gene_id panaroo_gene_id
        contig start end strand repeat_group_id gene_copy_number_estimate gene_status panaroo_flags cds_length_bp annotation)), "\n";
    my %metadata;
    for my $id (sort keys %$features) {
        my $gene = $features->{$id};
        if (defined $gene->{orthogroup}) {
            my $length = $gene->{length};
            my $annotation = $gene->{annotation} // 'NA';
            my $meta = $metadata{$gene->{orthogroup}} //= {min => $length, max => $length, total => 0};
            $meta->{min} = $length if $length < $meta->{min};
            $meta->{max} = $length if $length > $meta->{max};
            $meta->{total} += $length;
            ++$meta->{annotations}{$annotation} unless $annotation eq 'NA';
            print {$members} join("\t", @{$gene}{qw(orthogroup sample id normalized_id contig
                start end strand repeat_group_id estimate_text status)}, $gene->{panaroo_flags} // '', $length, $annotation), "\n";
        } else {
            print {$excluded} join("\t", $gene->{sample}, $gene->{id}, 'CDS', $gene->{normalized_id}, 'panaroo_unassigned'), "\n";
        }
    }
    for my $group (sort keys %$cells) {
        my (@values, @statuses);
        my ($genes, $present, $estimated, $unresolved) = (0, 0, 0, 0);
        for my $sample (@$samples) {
            my $cell = $cells->{$group}{$sample->{id}};
            my ($value, $label) = cell_value($sample, $cell);
            push @values, $value;
            push @statuses, $label;
            if ($cell) {
                $genes += $cell->{count};
                ++$present;
                if ($label eq 'estimated') { ++$estimated }
                else { ++$unresolved }
            }
        }
        my $meta = $metadata{$group};
        my $annotations = $meta->{annotations} // {};
        # Prefer informative descriptions, then frequency and a stable lexical tie-break.
        my ($annotation) = sort {
            (lc($a) eq 'hypothetical protein') <=> (lc($b) eq 'hypothetical protein')
                || $annotations->{$b} <=> $annotations->{$a} || $a cmp $b
        } keys %$annotations;
        print {$matrix} join("\t", $group, $annotation // 'NA', $present, $genes,
            sprintf('%.2f', $genes / $present), @{$meta}{qw(min max)},
            sprintf('%.2f', $meta->{total} / $genes), @values), "\n";
        print {$status} join("\t", $group, @statuses), "\n";
        print {$groups} join("\t", $group, $genes, $present, $estimated, $unresolved), "\n";
    }
    close $matrix or die "Write copy-number matrix: $!\n";
    close $status or die "Write status matrix: $!\n";
    close $groups or die "Write orthogroup summary: $!\n";
    close $members or die "Write orthogroup membership: $!\n";
    close $excluded or die "Write unassigned genes: $!\n";
}

sub build_orthogroup_matrix {
    my (%args) = @_;
    my $batch = abs_path($args{input_dir});
    die "Batch results directory not found\n" unless defined $batch && -d $batch;
    my $output = $args{output_dir};
    die "Orthogroup matrix directory already exists: $output\n" if -e $output || -l $output;
    make_path(dirname($output));
    my $stage = abs_path(tempdir('.orthogroups-XXXXXX', DIR => dirname($output)));
    my $samples = load_samples($batch);
    my ($features, $repeat_groups, $inputs) = prepare_inputs($samples, $stage);
    my $input_list = "$stage/panaroo_inputs.txt";
    open my $list, '>', $input_list or die "Panaroo input list: $!\n";
    print {$list} "$_\n" for @$inputs;
    close $list or die "Write Panaroo input list: $!\n";


    my $panaroo = $args{panaroo};
    my $result = "$stage/panaroo";
    local $ENV{PATH} = dirname($panaroo) . ':' . $ENV{PATH};
    local $ENV{PYTHONNOUSERSITE} = 1;
    local $ENV{PYTHONHOME};
    local $ENV{PYTHONPATH};
    delete @ENV{qw(PYTHONHOME PYTHONPATH)};
    # Panaroo's input-list parser splits on whitespace. Pass individual argv
    # entries when the enclosing result path contains spaces.
    my @input_args = grep(/\s/, @$inputs) ? @$inputs : ($input_list);
    my @command = ($panaroo, '-i', @input_args, '-o', $result, '-t', $args{threads},
        '--clean-mode', 'sensitive', '--remove-invalid-genes', '--refind-mode', 'off');
    system { $panaroo } @command;
    die "Panaroo failed (wait status $?)\n" if $? != 0;

    read_panaroo_report("$result/gene_presence_absence_roary.csv", $samples, $features, 0);
    read_panaroo_report("$result/gene_presence_absence.csv", $samples, $features, 1);
    my %assigned;
    ++$assigned{$_->{sample}} for grep { $_->{orthogroup} } values %$features;
    open my $sample_map, '>', "$stage/panaroo_samples.tsv" or die "Panaroo sample map: $!\n";
    print {$sample_map} "sample_id\tpanaroo_sample_id\tstatus\tcds_count\tassigned_cds\tunassigned_cds\n";
    for my $sample (@$samples) {
        my $count = $sample->{cds_count};
        $sample->{assigned_count} = $assigned{$sample->{id}} // 0;
        print {$sample_map} join("\t", @{$sample}{qw(id internal status)}, $count // 'NA',
            defined($count) ? $sample->{assigned_count} : 'NA',
            defined($count) ? $count - $sample->{assigned_count} : 'NA'), "\n";
    }
    close $sample_map or die "Write Panaroo sample map: $!\n";
    write_matrices($stage, $samples, $features, $repeat_groups);
    # Keep the normalized GFFs and a relocatable list for inspecting or
    # reproducing the Panaroo gene-cluster analysis.
    open $list, '>', $input_list or die "Panaroo input list: $!\n";
    for my $sample (@$samples) {
        print {$list} "panaroo_input/$sample->{internal}.gff\n" if $sample->{cds_count};
    }
    close $list or die "Write Panaroo input list: $!\n";
    write_html_reports($stage);
    rename $stage, $output or die "Publish orthogroup matrix: $!\n";
    return $output;
}

1;
