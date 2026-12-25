use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::GenomeDepth;

my $dir = tempdir(CLEANUP => 1);
open my $assembly, '>', "$dir/assembly.fasta" or die $!;
print {$assembly} ">contig1\n", 'A' x 1000, "\n>contig2 description\n", 'C' x 1000, "\n";
close $assembly;

open my $gff, '>', "$dir/genes.gff" or die $!;
print {$gff} "contig1\ttest\tCDS\t1\t100\t.\t+\t0\tID=gene1;Name=alias;product=example%3B%09protein%0Acomplex\n";
print {$gff} "contig2\ttest\tCDS\t1\t100\t.\t-\t0\tID=gene2;Name=example%20feature\n";
print {$gff} "contig1\ttest\tCDS\t51\t150\t.\t+\t0\tID=gene3\n";
close $gff;

# The fixture includes a zero-depth junction, two different contig depths,
# and a gene that crosses two depth runs. No biological inputs are needed.
open my $bedtools, '>', "$dir/bedtools" or die $!;
print {$bedtools} <<'SH';
#!/bin/sh
printf 'ccne_reference\t0\t100\t20\nccne_reference\t100\t1000\t10\nccne_reference\t1000\t1300\t0\nccne_reference\t1300\t1400\t40\nccne_reference\t1400\t2300\t30\n'
SH
close $bedtools;
chmod 0755, "$dir/bedtools" or die $!;

my ($contigs, $order, $effective, $length) =
    CCNE::GenomeDepth::build_reference("$dir/assembly.fasta", $dir);
is($length, 2300, 'combined reference includes 300-base spacer');
is($effective, 800, 'GC model excludes contig edges and spacer');
is($contigs->{contig2}{start}, 1300, 'second contig offset is correct');
my $genes = CCNE::GenomeDepth::read_genes("$dir/genes.gff", $contigs);
is(scalar @$genes, 3, 'all predicted features are retained');

CCNE::GenomeDepth::depth_histograms({bedtools => "$dir/bedtools"},
    $dir, $contigs, $order, $genes, $length);
for my $gene (@$genes) {
    @{$gene}{qw(raw_alignments confident_alignments mapq0_alignments)} = (10, 10, 0);
}
CCNE::GenomeDepth::report_copy_numbers('demo', "$dir/report.tsv", $contigs, $genes, 20, 0.8);
open my $report, '<', "$dir/report.tsv" or die $!;
chomp(my $header = <$report>);
my @columns = split /\t/, $header;
my %rows;
while (my $line = <$report>) {
    chomp $line;
    my %row;
    @row{@columns} = split /\t/, $line;
    $rows{$row{gene_id}} = \%row;
}
close $report;
is($rows{gene1}{annotation}, 'example; protein complex', 'product is decoded and kept in one TSV cell');
is($rows{gene2}{annotation}, 'example feature', 'Name is used when product is missing');
is($rows{gene3}{annotation}, 'NA', 'missing annotation is reported as NA');
is($rows{gene1}{reference_median_depth}, 25, 'whole-assembly median excludes padding');
is($rows{gene1}{gene_median_depth}, 20, 'gene1 median is calculated by its coordinates');
is($rows{gene1}{contig_median_depth}, 10, 'contig1 median is independent of gene1');
is($rows{gene1}{copy_number_estimate}, '0.8000', 'gene1 genome-normalized ratio');
is($rows{gene1}{contig_copy_number_estimate}, '0.4000', 'contig1 genome-normalized ratio');
is($rows{gene2}{gene_median_depth}, 40, 'gene2 uses the correct contig offset');
is($rows{gene2}{contig_median_depth}, 30, 'contig2 median');
is($rows{gene2}{gene_to_contig_depth_ratio}, '1.3333', 'local ratio uses contig2 depth');
is($rows{gene3}{gene_median_depth}, 15, 'even-length gene median averages the middle depths');
is(CCNE::GenomeDepth::median_depth({0 => 10}, 10), 0, 'zero coverage is included in median');
done_testing();
