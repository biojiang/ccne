package CCNE::Resume;
use strict;
use warnings;
use Exporter qw(import);
use JSON::PP;
use Digest::SHA qw(sha256_hex);
use File::Basename qw(dirname basename);
use File::Path qw(make_path);
use File::Temp qw(tempdir tempfile);
use Fcntl qw(:flock);
use File::Spec;
our @EXPORT_OK = qw(signature file_signature read_state write_state open_run run_stage
    verify_stage completed_sample mark_complete files_token archive_path);

my $json = JSON::PP->new->canonical(1)->utf8(1);
my $schema = 1;

sub signature {
    return sha256_hex($json->encode([@_]));
}

sub file_signature {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "$path: $!\n";
    my @before = stat($fh);
    die "Stat $path: $!\n" unless @before;
    my $hash = Digest::SHA->new(256)->addfile($fh)->hexdigest;
    my @after = stat($fh);
    die "File changed during checksum: $path\n" unless @after
        && $before[7] == $after[7] && $before[9] == $after[9] && $before[10] == $after[10];
    my $size = $after[7];
    close $fh or die "Read $path: $!\n";
    return {size => $size, sha256 => $hash};
}

sub read_state {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "$path: $!\n";
    local $/;
    my $text = <$fh>;
    close $fh or die "Read $path: $!\n";
    return $json->decode($text);
}

sub write_state {
    my ($path, $state) = @_;
    make_path(dirname($path));
    my ($fh, $tmp) = tempfile('.state-XXXXXX', DIR => dirname($path), UNLINK => 0);
    binmode $fh, ':raw';
    print {$fh} $json->encode($state), "\n" or die "Write $tmp: $!\n";
    close $fh or die "Write $tmp: $!\n";
    rename $tmp, $path or die "Publish state $path: $!\n";
}

sub open_run {
    my ($out, $resume, $config, $ids) = @_;
    my $exists = -e $out || -l $out;
    if ($exists) {
        die "Output directory already exists: $out (use --resume to continue a CCNE run)\n"
            unless $resume && -d $out && !-l $out;
        die "No CCNE checkpoint metadata in $out; use a new output directory\n"
            unless -d "$out/_ccne" && -f "$out/_ccne/run.json";
    } else {
        make_path(dirname($out));
        mkdir $out or die "Cannot create new output directory $out: $!\n";
        mkdir "$out/_ccne" or die "Create CCNE state directory: $!\n";
    }
    open my $lock, '>>', "$out/_ccne/run.lock" or die "Open run lock: $!\n";
    flock $lock, LOCK_EX | LOCK_NB or die "A CCNE process is already using $out\n";
    my $config_id = signature($schema, $config, $ids);
    my $state = "$out/_ccne/run.json";
    if ($exists) {
        my $saved = read_state($state);
        die "Incompatible checkpoint schema in $out\n" unless ($saved->{schema} // 0) == $schema;
        die "Analysis options, tools, databases or sample IDs differ from the saved run. Use a new output directory.\n"
            unless ($saved->{config_id} // '') eq $config_id;
    } else {
        write_state($state, {schema => $schema, config_id => $config_id, config => $config, sample_ids => $ids});
    }
    return ($lock, $config_id);
}

sub check_relative {
    my ($path) = @_;
    die "Invalid checkpoint output path: $path\n"
        if !length($path) || File::Spec->file_name_is_absolute($path)
            || $path =~ /(?:^|\/)\.\.(?:\/|$)/;
}

sub files_token {
    my ($root, $paths) = @_;
    my %files;
    for my $path (@$paths) {
        check_relative($path);
        return undef unless -f "$root/$path" && -r _;
        $files{$path} = file_signature("$root/$path");
    }
    return signature(\%files);
}

sub archive_path {
    my ($path, $archive, $label) = @_;
    return unless -e $path || -l $path;
    make_path($archive);
    my $dir = tempdir("$label-XXXXXX", DIR => $archive);
    rename $path, "$dir/".basename($path) or die "Preserve previous output $path: $!\n";
    return $dir;
}

sub verify_stage {
    my ($root, $name, $input_id) = @_;
    return undef unless $name =~ /^[A-Za-z0-9_-]+$/;
    my $path = "$root/.ccne-checkpoints/$name.json";
    return undef unless -f $path;
    my $state = eval { read_state($path) };
    return undef unless $state && ($state->{schema} // 0) == $schema
        && ($state->{stage} // '') eq $name
        && (!defined($input_id) || ($state->{input_id} // '') eq $input_id)
        && ref($state->{outputs}) eq 'ARRAY' && ref($state->{checks}) eq 'ARRAY';
    for my $output (@{$state->{outputs}}) {
        return undef unless eval { check_relative($output); 1 };
        return undef unless -e "$root/$output";
    }
    my $digest = eval { files_token($root, $state->{checks}) };
    return undef unless defined($digest) && ($state->{files_id} // '') eq $digest;
    return signature($state->{input_id}, $digest);
}

sub run_stage {
    my (%args) = @_;
    my ($root, $name, $input_id) = @args{qw(root name input_id)};
    die "Invalid checkpoint stage" unless $name =~ /^[A-Za-z0-9_-]+$/;
    my $previous = verify_stage($root, $name, $input_id);
    if (defined $previous) {
        print STDERR "[$args{sample}] Reuse $name\n";
        return $previous;
    }
    print STDERR "[$args{sample}] Run $name\n";
    my $checkpoints = "$root/.ccne-checkpoints";
    make_path("$checkpoints/attempts");
    my $attempt = tempdir("$name-XXXXXX", DIR => "$checkpoints/attempts");
    my $success = eval { $args{action}->($attempt); 1 };
    my $error = $@;
    die "Stage $name failed (attempt: $attempt): $error" unless $success;
    my @outputs = @{$args{outputs}};
    my @optional = @{$args{optional_outputs} // []};
    for my $path (@outputs, @optional, @{$args{checks}}) {
        check_relative($path);
    }
    for my $path (@outputs) {
        die "Stage $name did not produce $path (attempt: $attempt)\n" unless -e "$attempt/$path";
    }
    my $digest = files_token($attempt, $args{checks});
    die "Stage $name has missing required files (attempt: $attempt)\n" unless defined $digest;

    # Each attempt uses a unique path. Preserve replaced files and publish
    # the marker last, so interrupted or failed attempts are never reusable.
    my $retired;
    for my $path (@outputs, @optional) {
        my $target = "$root/$path";
        next unless -e $target || -l $target;
        unless (defined $retired) {
            make_path("$checkpoints/retired");
            $retired = tempdir("$name-XXXXXX", DIR => "$checkpoints/retired");
        }
        make_path(dirname("$retired/$path"));
        rename $target, "$retired/$path" or die "Preserve $target: $!\n";
    }
    push @outputs, grep { -e "$attempt/$_" } @optional;
    for my $path (@outputs) {
        make_path(dirname("$root/$path"));
        rename "$attempt/$path", "$root/$path" or die "Publish $path: $!\n";
    }
    write_state("$checkpoints/$name.json", {schema => $schema, stage => $name,
        input_id => $input_id, outputs => \@outputs, checks => $args{checks}, files_id => $digest});
    return signature($input_id, $digest);
}

sub completed_sample {
    my ($root, $input_id, $config_id) = @_;
    my $path = "$root/.ccne-checkpoints/completion.json";
    return undef unless -f $path;
    my $state = eval { read_state($path) };
    return undef unless $state && ($state->{schema} // 0) == $schema
        && ($state->{input_id} // '') eq $input_id && ($state->{config_id} // '') eq $config_id
        && ref($state->{stages}) eq 'HASH' && keys(%{$state->{stages}});
    for my $name (keys %{$state->{stages}}) {
        my $actual = verify_stage($root, $name);
        return undef unless defined($actual) && $actual eq $state->{stages}{$name};
    }
    return $state;
}

sub mark_complete {
    my ($root, $input_id, $config_id, $stages, $elapsed) = @_;
    my $state = {schema => $schema, input_id => $input_id, config_id => $config_id,
        stages => $stages, elapsed_seconds => $elapsed};
    write_state("$root/.ccne-checkpoints/completion.json", $state);
    return $state;
}

1;
