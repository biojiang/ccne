package CCNE::SequenceOrigin;
use strict;
use warnings;
use Exporter qw(import);
use Cwd qw(abs_path);
use File::Basename qw(dirname);
use CCNE::GenomeDepth qw(read_genes);
our @EXPORT_OK = qw(predict_sequence_origin assembly_contigs contig_origin_columns gene_origin_columns);

# Read all original contig IDs, including sequences too short for MOB-recon.
sub assembly_contigs {
    my ($assembly) = @_;
    open my $fh, '<', $assembly or die "$assembly: $!\n";
    my (%contigs, @order);
    my ($id, $offset) = (undef, 0);
    while (my $line = <$fh>) {
        if ($line =~ /^>(\S+)/) {
            if (defined $id) {
                die "Empty contig $id\n" unless $contigs{$id}{length};
                $offset += $contigs{$id}{length};
            }
            $id = $1;
            die "Duplicate contig ID $id\n" if exists $contigs{$id};
            $contigs{$id} = {length => 0, start => $offset};
            push @order, $id;
        } else {
            $line =~ s/\s//g;
            next unless length $line;
            die "Sequence before FASTA header\n" unless defined $id;
            $contigs{$id}{length} += length $line;
        }
    }
    close $fh or die "Read assembly: $!\n";
    die "No complete contigs in assembly\n"
        unless @order && $contigs{$order[-1]}{length};
    return (\%contigs, \@order);
}

sub read_mob_report {
    my ($path, $contigs) = @_;
    open my $fh, '<', $path or die "MOB-recon report $path: $!\n";
    my $header = <$fh>;
    die "Empty MOB-recon report $path\n" unless defined $header;
    $header =~ s/\r?\n$//;
    my @headers = split /\t/, $header, -1;
    my %columns;
    @columns{@headers} = (0 .. $#headers);
    for my $field (qw(contig_id molecule_type size filtering_reason)) {
        die "MOB-recon report lacks $field\n" unless exists $columns{$field};
    }
    my %reported;
    while (my $line = <$fh>) {
        $line =~ s/\r?\n$//;
        next unless length $line;
        my @fields = split /\t/, $line, -1;
        die "Invalid MOB-recon report row\n" unless @fields == @headers;
        my ($id, $type, $length, $reason) = @fields[@columns{qw(contig_id molecule_type size filtering_reason)}];
        # MOB-recon restores the original FASTA header; GFF uses the first token.
        $id =~ s/\s.*$//;
        die "MOB-recon reported unknown or duplicate contig $id\n"
            unless exists $contigs->{$id} && !exists $reported{$id};
        die "MOB-recon contig length mismatch for $id\n"
            unless $length =~ /^\d+$/ && $length == $contigs->{$id}{length};
        $reported{$id} = {molecule_type => $type, filter => $reason};
    }
    close $fh or die "Read MOB-recon report: $!\n";
    return \%reported;
}

sub classify_origin {
    my ($contig, $record) = @_;
    my $raw_type = $record ? $record->{molecule_type} : 'NA';
    my $filter = $record ? $record->{filter} : '';
    return ('unknown', $raw_type, 'short_contig', $filter) if $contig->{length} < 1000;
    return ('unknown', $raw_type, 'not_reported', $filter) unless $record;
    return ('unknown', $raw_type, 'filtered', $filter)
        if length($filter) && $filter ne 'none' && $filter ne '-';
    return ('plasmid_predicted', $raw_type, 'mob_recon_assignment', $filter)
        if $raw_type eq 'plasmid';
    # MOB-recon chromosome calls can mean that no plasmid assignment was
    # supported; keep this weaker interpretation explicit.
    return ('chromosome_candidate', $raw_type, 'mob_recon_non_plasmid', $filter)
        if $raw_type eq 'chromosome';
    return ('unknown', $raw_type, 'unclassified', $filter);
}

sub contig_origin_columns {
    return qw(sample_id contig contig_length predicted_origin
        mob_recon_molecule_type prediction_status mob_recon_filtering_reason);
}

sub gene_origin_columns {
    return qw(sample_id gene_id contig start end strand feature_type
        predicted_origin mob_recon_molecule_type prediction_status mob_recon_filtering_reason);
}

sub write_origin_tables {
    my ($sample, $sample_dir, $contigs, $order, $genes, $reported) = @_;
    my %origins;
    open my $contig_out, '>', "$sample_dir/contig_origin.tsv" or die "Contig origin report: $!\n";
    print {$contig_out} join("\t", contig_origin_columns()), "\n";
    for my $id (@$order) {
        my @origin = classify_origin($contigs->{$id}, $reported->{$id});
        $origins{$id} = \@origin;
        print {$contig_out} join("\t", $sample, $id, $contigs->{$id}{length}, @origin), "\n";
    }
    close $contig_out or die "Write contig origin report: $!\n";

    open my $gene_out, '>', "$sample_dir/gene_origin.tsv" or die "Gene origin report: $!\n";
    print {$gene_out} join("\t", gene_origin_columns()), "\n";
    for my $gene (@$genes) {
        my $origin = $origins{$gene->{contig}};
        die "Missing origin for $gene->{contig}\n" unless $origin;
        print {$gene_out} join("\t", $sample, @{$gene}{qw(id contig start end strand type)}, @$origin), "\n";
    }
    close $gene_out or die "Write gene origin report: $!\n";
}

sub predict_sequence_origin {
    my (%args) = @_;
    my ($contigs, $order) = assembly_contigs($args{assembly});
    my $genes = read_genes($args{gff}, $contigs);
    my $out = "$args{sample_dir}/mob_recon";
    local $ENV{PATH} = dirname($args{mob_recon}) . ':' . $ENV{PATH};
    local $ENV{PYTHONNOUSERSITE} = 1;
    local $ENV{PYTHONHOME};
    local $ENV{PYTHONPATH};
    delete @ENV{qw(PYTHONHOME PYTHONPATH)};
    $args{run}->($args{mob_recon}, '-i', abs_path($args{assembly}), '-o', $out,
        '-d', $args{database}, '-n', $args{threads}, '-s', $args{sample}, '--min_length', 1000);
    my $reported = read_mob_report("$out/contig_report.txt", $contigs);
    write_origin_tables($args{sample}, $args{sample_dir}, $contigs, $order, $genes, $reported);
}

1;
