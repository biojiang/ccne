use strict;
use warnings;
use Test::More;
use Cwd qw(getcwd);
use File::Path qw(make_path);
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use CCNE::Databases qw(database_path download_database);

my $root = tempdir(CLEANUP => 1);
my $cwd = getcwd();

sub put_file {
    my ($path, $content) = @_;
    open my $fh, '>', $path or die "$path: $!";
    print {$fh} $content or die $!;
    close $fh or die $!;
}

my ($bakta, $installed) = download_database(name => 'bakta', root => $root,
    resolve => sub {
        is_deeply([@_], ['bakta_db', 'bakta'], 'Bakta installer resolved from its component');
        return '/fixture/bakta/bin/bakta_db';
    },
    run => sub {
        my ($exe, @args) = @_;
        my $dir = pop @args;
        is_deeply(\@args, [qw(download --type light --output)], 'official Light setup arguments');
        is(getcwd(), $dir, 'installer runs inside its staging directory');
        my $db = "$dir/db-light";
        make_path("$db/amrfinderplus-db/latest");
        put_file("$db/version.json", '{"major":6,"minor":0,"type":"light"}');
        put_file("$db/bakta.db", "placeholder\n");
        put_file("$db/pscc.dmnd", "placeholder\n");
    });
is($bakta, database_path($root, 'bakta'), 'database published at path used by analysis');
ok($installed && -f "$bakta/version.json", 'initialized database is available');
is(getcwd(), $cwd, 'installation restores working directory');

my (undef, $reinstalled) = download_database(name => 'bakta', root => $root,
    resolve => sub { die "Unexpected resolution" }, run => sub { die "Unexpected download" });
ok(!$reinstalled, 'existing initialized database is reused');

my %mob_args = (name => 'mob-suite', root => $root,
    resolve => sub {
        is_deeply([@_], ['mob_init', 'mob-suite'], 'MOB-suite installer resolved from its component');
        return '/fixture/mob-suite/bin/mob_init';
    });
eval {
    download_database(%mob_args, run => sub { make_path($_[-1]); die "Mock network error\n"; });
};
like($@, qr/Mock network error/, 'network error is reported');
my $mob_path = database_path($root, 'mob-suite');
ok(!-e $mob_path, 'failed staged download is not published');
eval {
    download_database(%mob_args, run => sub { make_path($_[-1]); put_file("$_[-1]/status.txt", "done\n"); });
};
like($@, qr/MOB-suite database not initialized/, 'incomplete output is rejected after a zero exit');
ok(!-e $mob_path, 'incomplete output is not published');

my ($mob, $mob_installed) = download_database(%mob_args, run => sub {
    my ($exe, $flag, $dir) = @_;
    is($flag, '-d', 'MOB-suite database directory supplied to official command');
    make_path($dir);
    for my $file (qw(status.txt ncbi_plasmid_full_seqs.fas ncbi_plasmid_full_seqs.fas.msh
        clusters.txt rep.dna.fas repetitive.dna.fas mob.proteins.faa mpf.proteins.faa
        orit.fas taxa.sqlite host_range_literature_plasmidDB.txt)) {
        put_file("$dir/$file", "placeholder\n");
    }
});
ok($mob_installed && $mob eq $mob_path, 'retry publishes initialized database');

my $uninitialized = tempdir(CLEANUP => 1);
make_path("$uninitialized/mob-suite");
put_file("$uninitialized/mob-suite/existing", "keep\n");
eval {
    download_database(%mob_args, root => $uninitialized,
        run => sub { die "Existing directory must not be overwritten" });
};
like($@, qr/Use a different --db-root/, 'existing incomplete database has recovery instructions');
ok(-f "$uninitialized/mob-suite/existing", 'pre-existing files are preserved');
done_testing();
