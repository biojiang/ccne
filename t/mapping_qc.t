use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::MappingQC qw(find_repeat_groups add_group_depth group_histogram);
use CCNE::GenomeDepth;

my $dir = tempdir(CLEANUP => 1);
my $reference = "$dir/reference.fasta";
open my $fh, '>', $reference or die $!;
print {$fh} ">ccne_reference\nACGTTGCANNNNTGCAACGTNNNNTTTTTCCCNNNNCCCGGGAA\n";
close $fh;

my @genes;
for my $index (0 .. 3) {
    push @genes, {
        id => "gene$index", contig => "contig$index", type => 'CDS',
        start => 1, end => 8, strand => '+', length => 8,
        ref_start => $index * 12, ref_end => $index * 12 + 8,
        hist => {0 => 5, 10 => 3},
        raw_alignments => 20, confident_alignments => 20, mapq0_alignments => 0,
    };
}
my $groups = find_repeat_groups($reference, \@genes);
is(scalar @$groups, 1, 'repeat recognized across reverse-complement loci');
is($groups->[0]{exact_occurrences}, 2, 'both annotated exact occurrences counted');
is($groups->[0]{members}, 2, 'group contains two gene loci');
ok($genes[1]{repeat_reverse}, 'relative orientation recorded');
ok(!$genes[2]{repeat_group}, 'unique gene remains independent');

# On each member, three bases have coverage and five have none. Orienting
# their opposite coverage segments into the same sequence frame yields
# six covered bases, so the group median is ten, rather than zero.
for my $gene (@genes[0,1]) {
    add_group_depth($gene, $gene->{ref_start}, $gene->{ref_start}+3, 10);
    add_group_depth($gene, $gene->{ref_start}+3, $gene->{ref_end}, 0);
}
my $hist = group_histogram($groups->[0]);
is_deeply($hist, {0 => 2, 10 => 6}, 'group sums aligned position-specific depths across orientations');
is(CCNE::GenomeDepth::median_depth($hist, 8), 10, 'median of summed depth profile');

# A low-confidence unique locus is withheld, while a supported unique
# locus remains available as an independently estimated gene.
@{$genes[2]}{qw(confident_alignments mapq0_alignments)} = (7, 8);
my %contigs = map { $_->{contig} => {length => 8, hist => {10 => 8}} } @genes;
my ($reference_depth) = CCNE::GenomeDepth::report_copy_numbers('sample',
    "$dir/genes.tsv", \%contigs, \@genes, 20, 0.8);
CCNE::GenomeDepth::report_repeat_groups('sample', "$dir/groups.tsv", $groups, $reference_depth);

sub read_rows {
    my ($path, $id) = @_;
    open my $fh, '<', $path or die $!;
    chomp(my $header = <$fh>);
    my @columns = split /\t/, $header;
    my %rows;
    while (my $line = <$fh>) {
        chomp $line;
        my %row;
        @row{@columns} = split /\t/, $line;
        $rows{$row{$id}} = \%row;
    }
    close $fh;
    return \%rows;
}
my $rows = read_rows("$dir/genes.tsv", 'gene_id');
is($rows->{gene0}{status}, 'repeat_group', 'repeat locus status');
is($rows->{gene0}{copy_number_estimate}, 'NA', 'repeat locus independent estimate withheld');
is($rows->{gene0}{repeat_group_id}, $rows->{gene1}{repeat_group_id}, 'shared group link');
is($rows->{gene0}{observed_gene_depth_ratio}, '0.0000', 'observed depth ratio remains available');
is($rows->{gene2}{status}, 'low_mapping_confidence', 'low confidence unique locus flagged');
is($rows->{gene2}{copy_number_estimate}, 'NA', 'low confidence estimate withheld');
is($rows->{gene2}{mapq0_alignment_fraction}, '0.4000', 'MAPQ=0 fraction reported');
is($rows->{gene2}{low_or_unavailable_mapq_fraction}, '0.6500', 'low or unavailable MAPQ fraction reported');
is($rows->{gene3}{status}, 'estimated', 'confident unique locus receives estimate');
my $group_rows = read_rows("$dir/groups.tsv", 'repeat_group_id');
my $result = $group_rows->{$groups->[0]{id}};
is(scalar(keys %$group_rows), 1, 'one row per group');
is($result->{group_copy_number_estimate}, '1.0000', 'group sum normalized once');
is($result->{group_covered_fraction}, '0.7500', 'group coverage is calculated on the summed profile');

# An additional exact occurrence without an annotated interval must not be
# silently ignored when calculating a group-level estimate.
open $fh, '>>', $reference or die $!;
print {$fh} "NNNNACGTTGCA\n";
close $fh;
my @fresh = map { my %g = %$_; delete @g{qw(repeat_group repeat_reverse)}; \%g } @genes;
my $incomplete = find_repeat_groups($reference, \@fresh);
ok($incomplete->[0]{additional_matches}, 'unannotated exact occurrence detected');
is($incomplete->[0]{exact_occurrences}, 3, 'all exact occurrences counted');
CCNE::GenomeDepth::report_repeat_groups('sample', "$dir/incomplete.tsv", $incomplete, 10);
my $incomplete_rows = read_rows("$dir/incomplete.tsv", 'repeat_group_id');
is($incomplete_rows->{$incomplete->[0]{id}}{group_copy_number_estimate}, 'NA',
    'incomplete repeat group is not given a numerical estimate');
done_testing();
