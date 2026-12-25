use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::GenomeDepth qw(read_contig_origins gene_copy_number_columns);
use CCNE::SequenceOrigin qw(predict_sequence_origin assembly_contigs);

my $dir = tempdir(CLEANUP => 1);
open my $assembly, '>', "$dir/assembly.fasta" or die $!;
my @contigs = (['contigA', 1500], ['contigB', 2000], ['short', 500],
    ['filtered', 1600], ['unreported', 1700]);
for my $contig (@contigs) {
    print {$assembly} ">$contig->[0] original description\n", 'A' x $contig->[1], "\n";
}
close $assembly;
open my $gff, '>', "$dir/genes.gff" or die $!;
for my $contig (@contigs) {
    my $id = $contig->[0];
    print {$gff} "$id\ttest\tCDS\t10\t100\t.\t+\t0\tID=gene_$id\n";
}
close $gff;

# Fixture report exercises the interface only, with invented classifications.
predict_sequence_origin(sample => 'demo', sample_dir => $dir,
    assembly => "$dir/assembly.fasta", gff => "$dir/genes.gff",
    mob_recon => '/example/mob_recon', database => '/example/db', threads => 2,
    run => sub {
        my ($program, @args) = @_;
        is($program, '/example/mob_recon', 'configured program invoked');
        my %options = @args;
        is($options{'-d'}, '/example/db', 'database passed explicitly');
        is($options{'-n'}, 2, 'thread count forwarded');
        is($options{'--min_length'}, 1000, 'classification length cutoff passed');
        mkdir $options{'-o'} or die $!;
        open my $report, '>', "$options{'-o'}/contig_report.txt" or die $!;
        print {$report} "sample_id\tmolecule_type\tcontig_id\tsize\tfiltering_reason\n";
        print {$report} "demo\tplasmid\tcontigA original description\t1500\t-\n";
        print {$report} "demo\tchromosome\tcontigB\t2000\t-\n";
        print {$report} "demo\tchromosome\tshort\t500\t-\n";
        print {$report} "demo\tchromosome\tfiltered\t1600\trepetitive\n";
        close $report;
    });

sub read_report {
    my ($file, $key) = @_;
    open my $fh, '<', $file or die $!;
    chomp(my $header = <$fh>);
    my @columns = split /\t/, $header, -1;
    my %rows;
    while (my $line = <$fh>) {
        chomp $line;
        my %row;
        @row{@columns} = split /\t/, $line, -1;
        $rows{$row{$key}} = \%row;
    }
    close $fh;
    return \%rows;
}
my $c = read_report("$dir/contig_origin.tsv", 'contig');
my $g = read_report("$dir/gene_origin.tsv", 'gene_id');
is(scalar keys %$c, 5, 'every contig gets an origin row');
is(scalar keys %$g, 5, 'every gene gets an origin row');
is($c->{contigA}{predicted_origin}, 'plasmid_predicted', 'plasmid assignment linked by original ID');
is($c->{contigB}{predicted_origin}, 'chromosome_candidate', 'non-plasmid assignment remains a candidate');
is($c->{contigB}{mob_recon_filtering_reason}, '-', 'MOB-recon missing-value marker is preserved');
is($c->{short}{prediction_status}, 'short_contig', 'short contig identified');
is($c->{filtered}{predicted_origin}, 'unknown', 'filtered contig remains uncertain');
is($c->{unreported}{prediction_status}, 'not_reported', 'unreported contig remains uncertain');
is($c->{filtered}{mob_recon_filtering_reason}, 'repetitive', 'tool filtering reason preserved');
is($g->{gene_contigA}{predicted_origin}, $c->{contigA}{predicted_origin},
    'gene inherits contig label');
is($g->{gene_contigB}{start}, 10, 'gene coordinates preserved');
is($g->{gene_short}{predicted_origin}, 'unknown', 'gene on short contig remains unknown');
is($g->{gene_unreported}{prediction_status}, 'not_reported', 'gene on missing contig remains traceable');
my ($reference) = assembly_contigs("$dir/assembly.fasta");
my $origin_file = "$dir/contig_origin.tsv";
is_deeply(read_contig_origins($origin_file, 'demo', $reference),
    {map { $_ => $c->{$_}{predicted_origin} } keys %$c},
    'copy-number report lookup preserves all origin labels');
eval { read_contig_origins($origin_file, 'other_sample', $reference) };
like($@, qr/Invalid or duplicate contig origin/, 'origin rows from another sample are rejected');
is_deeply([gene_copy_number_columns(1)], [gene_copy_number_columns(), 'predicted_origin'],
    'prediction adds a trailing origin column only when enabled');
done_testing();
