package CCNE::Databases;
use strict;
use warnings;
use Exporter qw(import);
use Cwd qw(abs_path getcwd);
use Fcntl qw(:flock);
use File::Basename qw(dirname basename);
use File::Path qw(make_path);
use File::Spec;
use File::Temp qw(tempdir);
use CCNE::Resume qw(read_state);
our @EXPORT_OK = qw(database_path check_mob_database download_database);

sub database_path {
    my ($root, $name) = @_;
    return File::Spec->catdir($root, 'bakta', 'db-light') if $name eq 'bakta';
    return File::Spec->catdir($root, 'mob-suite') if $name eq 'mob-suite';
    die "Unknown database: $name (choose bakta or mob-suite)\n";
}

sub check_mob_database {
    my ($path) = @_;
    for my $file (qw(status.txt ncbi_plasmid_full_seqs.fas ncbi_plasmid_full_seqs.fas.msh
        clusters.txt rep.dna.fas repetitive.dna.fas mob.proteins.faa mpf.proteins.faa
        orit.fas taxa.sqlite host_range_literature_plasmidDB.txt)) {
        die "MOB-suite database not initialized: $path/$file (use --download-db mob-suite or --origin-db PATH)\n"
            unless -f "$path/$file" && -r _ && -s _;
    }
}

sub check_downloaded_database {
    my ($name, $path) = @_;
    if ($name eq 'mob-suite') {
        check_mob_database($path);
    } else {
        for my $file (qw(version.json bakta.db pscc.dmnd)) {
            die "Bakta Light database incomplete: $path/$file\n"
                unless -f "$path/$file" && -r _ && -s _;
        }
        my $version = read_state("$path/version.json");
        die "Expected Bakta Light database metadata in $path/version.json\n"
            unless ref($version) eq 'HASH' && ($version->{type} // '') eq 'light'
                && ($version->{major} // '') =~ /^\d+$/ && ($version->{minor} // '') =~ /^\d+$/;
        die "Bakta database dependency initialization missing in $path\n"
            unless -d "$path/amrfinderplus-db/latest";
    }
}

sub download_database {
    my (%args) = @_;
    my $name = $args{name};
    my $target = database_path(File::Spec->rel2abs($args{root}), $name);
    my $parent = dirname($target);
    make_path($parent);
    $parent = abs_path($parent) or die "Resolve database parent for $target: $!\n";
    $target = File::Spec->catdir($parent, basename($target));
    open my $lock, '>>', "$parent/." . basename($target) . ".download.lock" or die "Open database lock: $!\n";
    flock $lock, LOCK_EX | LOCK_NB or die "A CCNE process is already downloading $target\n";
    if (-e $target || -l $target) {
        my $ok = eval { check_downloaded_database($name, $target); 1 };
        die "$@Use a different --db-root or restore a complete database at $target.\n" unless $ok;
        return ($target, 0);
    }

    my $tool = eval { $args{resolve}->($name eq 'bakta' ? 'bakta_db' : 'mob_init', $name) };
    die "$@Install the $name runtime as described in INSTALL.zh-CN.md.\n" unless defined $tool;
    my $stage = abs_path(tempdir('.ccne-db-XXXXXX', DIR => $parent, CLEANUP => 1));
    my $staged = File::Spec->catdir($stage, basename($target));
    my @command = $name eq 'bakta'
        ? ($tool, 'download', '--type', 'light', '--output', $stage)
        : ($tool, '-d', $staged);
    local $ENV{PATH} = dirname($tool) . ':' . $ENV{PATH};
    local $ENV{PYTHONNOUSERSITE} = 1;
    local $ENV{PYTHONHOME};
    local $ENV{PYTHONPATH};
    delete @ENV{qw(PYTHONHOME PYTHONPATH)};

    # MOB-suite may create temporary taxonomy files in its working directory.
    my $cwd = getcwd() or die "Read working directory: $!\n";
    chdir $stage or die "Enter database staging directory $stage: $!\n";
    my $ok = eval { $args{run}->(@command); 1 };
    my $error = $@;
    chdir $cwd or die "Restore working directory $cwd: $!\n";
    die "Database installation failed for $name: $error"
        . "See INSTALL.zh-CN.md for official downloads and offline setup.\n" unless $ok;
    check_downloaded_database($name, $staged);
    die "Database path appeared during setup: $target\n" if -e $target || -l $target;
    rename $staged, $target or die "Publish database $target: $!\n";
    return ($target, 1);
}

1;
