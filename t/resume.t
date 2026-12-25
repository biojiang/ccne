use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::Resume qw(signature file_signature open_run run_stage verify_stage
    completed_sample mark_complete read_state archive_path);

my $parent = tempdir(CLEANUP => 1);
my $out = "$parent/results";
my ($lock, $config_id) = open_run($out, 0, {mode => 'test'}, ['sample']);
ok(-f "$out/_ccne/run.json", 'initial configuration persisted');
eval { open_run($out, 1, {mode => 'test'}, ['sample']) };
like($@, qr/already using/, 'another run cannot acquire the active batch lock');
my $work = "$out/.sample-ccne-work";
make_path($work);
my $attempts = 0;
my $action = sub {
    my ($attempt) = @_;
    ++$attempts;
    open my $fh, '>', "$attempt/assembly.fasta" or die $!;
    print {$fh} ">s\nACGT\n";
    close $fh;
};
my %stage = (root => $work, sample => 'sample', name => 'assembly',
    input_id => 'original-input', outputs => ['assembly.fasta'],
    checks => ['assembly.fasta'], action => $action);
my $first = run_stage(%stage);
ok(-s "$work/assembly.fasta", 'stage output published');
is($attempts, 1, 'stage executed once');
is(run_stage(%stage), $first, 'valid completed stage reused');
is($attempts, 1, 'reuse avoids calling stage action');

# A failing attempt may leave outputs in its private attempt directory.
# Such files cannot become a valid checkpoint.
my %later = (root => $work, sample => 'sample', name => 'annotation',
    input_id => $first, outputs => ['genes.gff'], checks => ['genes.gff']);
eval {
    run_stage(%later, action => sub {
        my ($attempt) = @_;
        open my $fh, '>', "$attempt/genes.gff" or die $!;
        print {$fh} "partial\n";
        close $fh;
        die "interrupted\n";
    });
};
like($@, qr/interrupted/, 'interrupted stage returns error');
ok(!-e "$work/genes.gff", 'partial output is not published');
ok(!defined verify_stage($work, 'annotation', $first), 'partial output never becomes reusable');
my $second = run_stage(%later, action => sub {
    my ($attempt) = @_;
    open my $fh, '>', "$attempt/genes.gff" or die $!;
    print {$fh} "##gff-version 3\n";
    close $fh;
});
ok(defined $second, 'unfinished stage can be retried');
my @attempt_dirs = glob "$work/.ccne-checkpoints/attempts/annotation-*";
is(scalar @attempt_dirs, 2, 'previous interrupted attempt retained');
my $complete = mark_complete($work, 'reads-1', $config_id,
    {assembly => $first, annotation => $second}, 3);
ok(completed_sample($work, 'reads-1', $config_id), 'complete sample recognized');
ok(!completed_sample($work, 'reads-2', $config_id), 'changed sample input invalidates whole-sample reuse');

open my $damage, '>', "$work/assembly.fasta" or die $!;
print {$damage} "damaged\n";
close $damage;
ok(!completed_sample($work, 'reads-1', $config_id), 'changed output invalidates completion');
my $repaired = run_stage(%stage);
is($repaired, $first, 'same recovered content has same checkpoint signature');
is($attempts, 2, 'damaged stage rerun');
my @retired = glob "$work/.ccne-checkpoints/retired/assembly-*/assembly.fasta";
is(scalar @retired, 1, 'replaced artifact preserved');
ok(completed_sample($work, 'reads-1', $config_id), 'restored outputs validate');

my $new = run_stage(%stage, input_id => 'changed-input');
isnt($new, $first, 'different dependency has different stage signature');
is($attempts, 3, 'changed dependency reruns stage');
ok(!completed_sample($work, 'reads-1', $config_id), 'stale completion rejected');

close $lock;
my ($new_lock, $same_config) = open_run($out, 1, {mode => 'test'}, ['sample']);
is($same_config, $config_id, 'checkpoint batch reopened');
close $new_lock;
eval { open_run($out, 1, {mode => 'different'}, ['sample']) };
like($@, qr/Analysis options/, 'changed batch analysis options are identified');
eval { open_run($out, 0, {mode => 'test'}, ['sample']) };
like($@, qr/use --resume/, 'existing result directory protected without explicit resume');
my $old = "$parent/legacy";
mkdir $old or die $!;
eval { open_run($old, 1, {mode => 'test'}, ['sample']) };
like($@, qr/No CCNE checkpoint metadata/, 'unverified legacy result not silently adopted');
done_testing();
