use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::OrthogroupMatrix;

my $dir = tempdir(CLEANUP => 1);
my @samples = (
    {id => 'A', internal => 'S000001', status => 'completed', cds_count => 8, assigned_count => 7},
    {id => 'B', internal => 'S000002', status => 'completed', cds_count => 2, assigned_count => 2},
    {id => 'F', internal => 'S000003', status => 'failed'},
    {id => 'N', internal => 'S000004', status => 'completed', cds_count => 0, assigned_count => 0},
    {id => 'U', internal => 'S000005', status => 'completed', cds_count => 1, assigned_count => 0},
);
my %features;
my $counter = 0;
sub add_gene {
    my ($sample, $group, $repeat, $estimate, $flags) = @_;
    my $id = sprintf('G%09d', ++$counter);
    $features{$id} = {sample => $sample, internal_sample => $sample eq 'A' ? 'S000001' : 'S000002',
        id => "gene$counter", normalized_id => $id, contig => 'c1', start => 1, end => 100, length => 100,
        strand => '+', repeat_group_id => $repeat, orthogroup => $group, estimate => $estimate,
        estimate_text => defined($estimate) ? $estimate : 'NA',
        status => defined($estimate) ? 'estimated' : 'repeat_group', panaroo_flags => $flags // ''};
}
add_gene('A','group_1','RG1',undef);
add_gene('A','group_1','RG1',undef);
add_gene('A','group_1','NA',0.9);
add_gene('A','group_2','RG2',undef);
add_gene('A','group_3','RG2',undef);
add_gene('A','group_4','RG3',undef);
add_gene('A',undef,'RG3',undef);
add_gene('A','group_5','NA',1.1,'_len');
add_gene('B','group_1','NA',undef);
add_gene('B','group_3','NA',1.2);

my %repeats = (A => {
    RG1 => {count => 2, estimate => 2.4},
    RG2 => {count => 2, estimate => 2.1},
    RG3 => {count => 2, estimate => 2.0},
});
open my $unassigned, '>', "$dir/unassigned_genes.tsv" or die $!;
print {$unassigned} "sample_id\tgene_id\tfeature_type\tpanaroo_gene_id\tstatus\n";
close $unassigned;

$features{G000000001}{annotation} = 'Test enzyme, alpha';
$features{G000000001}{end} = $features{G000000001}{length} = 135;
$features{G000000002}{end} = $features{G000000002}{length} = 90;
$features{G000000002}{annotation} = $features{G000000003}{annotation} = 'hypothetical protein';
CCNE::OrthogroupMatrix::write_matrices($dir, \@samples, \%features, \%repeats);

sub read_matrix {
    my ($file) = @_;
    open my $fh, '<', "$dir/$file" or die $!;
    chomp(my $header = <$fh>);
    my @cols = split /\t/, $header, -1;
    my %rows;
    while (my $line = <$fh>) {
        chomp $line;
        my %row;
        @row{@cols} = split /\t/, $line, -1;
        $rows{$row{orthogroup_id}} = \%row;
    }
    close $fh;
    return \%rows;
}
my $matrix = read_matrix('orthogroup_copy_number_matrix.tsv');
my $status = read_matrix('orthogroup_status_matrix.tsv');
is($matrix->{group_1}{annotation}, 'Test enzyme, alpha', 'informative original GFF annotation is preferred');
is_deeply([@{$matrix->{group_1}}{qw(present_samples annotated_cds avg_cds_per_present_sample
    min_cds_length_bp max_cds_length_bp avg_cds_length_bp)}],
    [2, 4, '2.00', 90, 135, '106.25'], 'length and counts summarize all assigned CDS');
is($matrix->{group_2}{annotation}, 'NA', 'missing original annotation is marked NA');
is($matrix->{group_1}{A}, '3.3000', 'exact repeat total counted once and unique estimate added');
is($status->{group_1}{A}, 'estimated', 'fully quantified orthogroup');
is($matrix->{group_1}{B}, 'NA', 'unresolved gene withholds orthogroup sum');
is($status->{group_1}{B}, 'unresolved_gene', 'gene uncertainty preserved');
is($matrix->{group_2}{A}, 'NA', 'repeat group split across orthogroups not allocated');
is($status->{group_3}{A}, 'unresolved_repeat_group', 'all affected orthogroups are unresolved');
is($matrix->{group_3}{B}, '1.2000', 'other sample keeps independent estimate');
is($matrix->{group_4}{A}, 'NA', 'missing repeat-group member prevents allocation');
is($status->{group_4}{A}, 'unresolved_repeat_group', 'unassigned repeat member identified');
is($matrix->{group_5}{A}, 'NA', 'Panaroo length/fragment flag prevents numeric estimate');
is($status->{group_5}{A}, 'unresolved_gene', 'Panaroo flag propagated');
is($matrix->{group_2}{B}, '0', 'no detected member represented as zero in completed sample');
is($status->{group_2}{B}, 'not_detected', 'not detected is separate from unresolved');
is($matrix->{group_1}{F}, 'NA', 'failed sample is not assigned zero');
is($status->{group_1}{F}, 'sample_failed', 'failed sample status preserved');
is($status->{group_1}{N}, 'no_cds', 'sample with no CDS remains unavailable');
is($status->{group_1}{U}, 'no_panaroo_assignments', 'sample with no retained CDS remains unavailable');

# Panaroo reports contain the original normalized identifiers, and the
# extended report adds suffixes for length/pseudogene flags.
my %parsed = (
    G000000001 => {normalized_id => 'G000000001', internal_sample => 'S000001'},
    G000000002 => {normalized_id => 'G000000002', internal_sample => 'S000002'},
);
my @active = @samples[0,1];
open my $roary, '>', "$dir/roary.csv" or die $!;
print {$roary} "Gene,Annotation,S000001,S000002\ngroup_1,,G000000001,G000000002\n";
close $roary;
open my $extended, '>', "$dir/extended.csv" or die $!;
print {$extended} "Gene,Annotation,S000001,S000002\ngroup_1,,G000000001,G000000002_len\n";
close $extended;
CCNE::OrthogroupMatrix::read_panaroo_report("$dir/roary.csv", \@active, \%parsed, 0);
CCNE::OrthogroupMatrix::read_panaroo_report("$dir/extended.csv", \@active, \%parsed, 1);
is($parsed{G000000001}{orthogroup}, 'group_1', 'Panaroo group assigned by normalized gene ID');
is($parsed{G000000002}{panaroo_flags}, '_len', 'Panaroo extended flag retained');

done_testing();
