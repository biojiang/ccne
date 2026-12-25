use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::BatchSummary qw(write_batch_summary);
use CCNE::GenomeDepth qw(gene_copy_number_columns repeat_group_columns);

sub fixture {
    my ($batch, $sample, $duplicates, $legacy) = @_;
    my $dir = "$batch/$sample";
    mkdir $dir or die $!;
    open my $assembly, '>', "$dir/assembly.fasta" or die $!;
    print {$assembly} ">contig1\n", 'A' x 1000, "\n>contig2\n", 'C' x 500, "\n";
    close $assembly;
    open my $gff, '>', "$dir/genes.gff" or die $!;
    print {$gff} "contig1\ttest\tCDS\t1\t100\t.\t+\t0\tID=g1;product=from%20GFF\n";
    print {$gff} "contig2\ttest\tCDS\t1\t100\t.\t-\t0\tID=g2\n";
    close $gff;

    my @columns = gene_copy_number_columns();
    pop @columns if $legacy;
    open my $cn, '>', "$dir/gene_copy_number.tsv" or die $!;
    print {$cn} join("\t", @columns), "\n";
    for my $i (1, 2) {
        my %row = map { $_ => 'NA' } @columns;
        @row{qw(sample_id gene_id contig start end strand feature_type length
            reference_median_depth status repeat_group_id copy_number_estimate)}
            = ($sample, "g$i", "contig$i", 1, 100, $i == 1 ? '+' : '-', 'CDS', 100,
                20, $duplicates ? 'repeat_group' : 'estimated',
                $duplicates ? 'RG000001' : 'NA', $duplicates ? 'NA' : '1.0000');
        $row{annotation} = 'from report' if $i == 1;
        print {$cn} join("\t", @row{@columns}), "\n";
    }
    close $cn;

    @columns = repeat_group_columns();
    open my $groups, '>', "$dir/repeat_gene_groups.tsv" or die $!;
    print {$groups} join("\t", @columns), "\n";
    if ($duplicates) {
        print {$groups} join("\t", $sample, 'RG000001', 2, 2, 100, 40, 20,
            '2.0000', '1.0000', 'estimated_group'), "\n";
    }
    close $groups;
}

sub record {
    my ($sample, $status) = @_;
    return {
        sample_id => $sample, run_status => $status,
        result_dir => $status eq 'completed' ? $sample : ".$sample-partial",
        annotator => 'prodigal', assembly_method => 'provided', elapsed_seconds => 2,
        error => $status eq 'completed' ? '' : "fixture error\nwith detail\ttext",
    };
}

sub read_table {
    my ($file) = @_;
    open my $fh, '<', $file or die "$file: $!";
    chomp(my $header = <$fh>);
    my @cols = split /\t/, $header, -1;
    my @rows;
    while (my $line = <$fh>) {
        chomp $line;
        my %row;
        @row{@cols} = split /\t/, $line, -1;
        push @rows, \%row;
    }
    close $fh;
    return \@rows;
}

my $batch = tempdir(CLEANUP => 1);
fixture($batch, 'A', 1);
fixture($batch, 'B', 1, 1);
my $summary = write_batch_summary(output_dir => $batch,
    samples => [record('A','completed'), record('broken','failed'), record('B','completed')],
    annotator => 'prodigal', copy_numbers => 1, predict_origin => 0);
is($summary, "$batch/_summary", 'summary directory published');
my $samples = read_table("$summary/sample_summary.tsv");
is_deeply([map { $_->{sample_id} } @$samples], [qw(A broken B)], 'manifest order preserved');
is($samples->[0]{assembly_length_bp}, 1500, 'assembly length aggregated');
is($samples->[0]{assembly_n50_bp}, 1000, 'assembly N50 calculated');
is($samples->[0]{predicted_genes}, 2, 'predicted feature count');
is($samples->[0]{estimated_genes}, 0, 'repeat members are not independent estimates');
is($samples->[0]{unresolved_genes}, 2, 'unresolved features counted');
is($samples->[0]{repeat_group_genes}, 2, 'repeat members counted');
is($samples->[0]{repeat_groups}, 1, 'group count');
is($samples->[0]{estimated_repeat_groups}, 1, 'one numerical group estimate');
is($samples->[0]{reference_median_depth}, 20, 'single sample reference depth retained');
is($samples->[1]{run_status}, 'failed', 'failed sample included');
is($samples->[1]{predicted_genes}, 'NA', 'failed sample has unavailable metrics');
is($samples->[1]{error}, 'fixture error with detail text', 'failure details sanitized for TSV');
is($samples->[2]{plasmid_predicted_contigs}, 'NA', 'optional origin method not run');
my $genes = read_table("$summary/gene_copy_number.tsv");
is_deeply([map { $_->{sample_id}.'/'.$_->{gene_id} } @$genes],
    [qw(A/g1 A/g2 B/g1 B/g2)], 'sample-local duplicate IDs retained across samples');
is($genes->[0]{copy_number_estimate}, 'NA', 'unresolved estimates are preserved');
is_deeply([map { $_->{annotation} } @$genes], ['from report', 'NA', 'from GFF', 'NA'],
    'batch preserves current annotations and backfills legacy reports from GFF');
my $groups = read_table("$summary/repeat_gene_groups.tsv");
is_deeply([map { $_->{sample_id}.'/'.$_->{repeat_group_id} } @$groups],
    [qw(A/RG000001 B/RG000001)], 'repeat group totals remain one row per sample-local group');
ok(!-e "$summary/gene_origin.tsv", 'optional origin table omitted');

my $annotation = tempdir(CLEANUP => 1);
fixture($annotation, 'C', 0);
my $ann = write_batch_summary(output_dir => $annotation, samples => [record('C','completed')],
    annotator => 'prodigal', copy_numbers => 0, predict_origin => 0);
my $features = read_table("$ann/gene_features.tsv");
is(scalar @$features, 2, 'annotation-only features aggregated');
ok(!-e "$ann/gene_copy_number.tsv", 'annotation-only copy number report omitted');
my $ann_samples = read_table("$ann/sample_summary.tsv");
is($ann_samples->[0]{estimated_genes}, 'NA', 'copy numbers disabled rather than zero');

my $failed = tempdir(CLEANUP => 1);
my $failed_summary = write_batch_summary(output_dir => $failed,
    samples => [record('X','failed')], annotator => 'prodigal', copy_numbers => 1, predict_origin => 0);
is(scalar @{read_table("$failed_summary/gene_copy_number.tsv")}, 0, 'all-failed batch retains headers without bogus rows');
is(scalar @{read_table("$failed_summary/sample_summary.tsv")}, 1, 'all-failed batch retains status');

my $corrupt = tempdir(CLEANUP => 1);
fixture($corrupt, 'D', 0);
open my $cn, '>>', "$corrupt/D/gene_copy_number.tsv" or die $!;
my @columns = gene_copy_number_columns();
my %duplicate = map { $_ => 'NA' } @columns;
@duplicate{qw(sample_id gene_id)} = ('D', 'g1');
print {$cn} join("\t", @duplicate{@columns}), "\n";
close $cn;
eval { write_batch_summary(output_dir => $corrupt, samples => [record('D','completed')],
    annotator => 'prodigal', copy_numbers => 1, predict_origin => 0) };
like($@, qr/duplicate identifier/, 'duplicate sample-local identifier is rejected');
ok(!-e "$corrupt/_summary", 'inconsistent summary is never published');
done_testing();
