use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::MappingPlots qw(write_mapping_plots);

my ($bins, $width) = CCNE::MappingPlots::bin_depths(
    [[0, 1, 0], [1, 1801, 20]], 0, 1801);
is($width, 3, 'long intervals are binned');
cmp_ok(scalar @$bins, '<=', 900, 'number of bins is bounded');
is($bins->[0]{min}, 0, 'min-max envelope retains uncovered bases');
is($bins->[0]{max}, 20, 'min-max envelope retains peaks');
cmp_ok(abs($bins->[0]{mean} - 40/3), '<', 1e-8, 'mean is weighted by bases');

my $dir = tempdir(CLEANUP => 1);
mkdir "$dir/coverage" or die $!;
my $coverage = "$dir/coverage";
# One depth interval crosses the artificial junction into the second contig.
my $depth_rows = "ccne_reference\t0\t10\t10\n"
    . "ccne_reference\t10\t312\t0\n"
    . "ccne_reference\t312\t320\t20\n";
open my $corrected, '>', "$coverage/corrected_depth.bedgraph" or die $!;
print {$corrected} $depth_rows;
close $corrected;
open my $bedtools, '>', "$dir/bedtools" or die $!;
print {$bedtools} "#!/bin/sh\ncat '$coverage/corrected_depth.bedgraph'\n";
close $bedtools;
chmod 0755, "$dir/bedtools" or die $!;

write_mapping_plots(
    sample => 'test', sample_dir => $dir, coverage_dir => $coverage,
    bedtools => "$dir/bedtools", reference_length => 320,
    order => [qw(contig1 contig2)],
    contigs => {
        contig1 => {start => 0, end => 10, length => 10},
        contig2 => {start => 310, end => 320, length => 10},
    },
    genes => [
        {id => 'gene&1', contig => 'contig1', start => 1, end => 1,
            ref_start => 0, ref_end => 1, strand => '+', median_depth => 10},
        {id => 'gene/2', contig => 'contig2', start => 1, end => 4,
            ref_start => 310, ref_end => 314, strand => '-', median_depth => 10},
    ],
    reference_depth => 10, contig_depths => {contig1 => 10, contig2 => 20},
);

my $plots = "$dir/mapping_plots";
my @genes = glob "$plots/genes/*.svg";
my @contigs = glob "$plots/contigs/*.svg";
is(scalar @genes, 2, 'one SVG per gene');
is(scalar @contigs, 2, 'one SVG per contig');
my $svg;
{
    open my $fh, '<', $genes[0] or die $!;
    local $/;
    $svg = <$fh>;
}
like($svg, qr/gene&amp;1/, 'SVG escapes label text');
like($svg, qr/Raw mapping depth/, 'raw mapping panel included');
like($svg, qr/GC-corrected mapping depth/, 'corrected mapping panel included');
open my $index, '<', "$plots/index.tsv" or die $!;
my @rows = <$index>;
close $index;
is(scalar @rows, 5, 'index has one row for each individual plot');
like(join('', @rows), qr/gene\/2\tcontig2\t1\t4/, 'original gene ID and coordinates retained');
done_testing();
