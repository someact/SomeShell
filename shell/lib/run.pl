#!/usr/bin/env perl
# run.pl [--no-huge-pages] <command> [arguments…]
# Runs a command with the kernel's huge memory pages as usual, or without them.
# hypr/scripts/shell.sh starts the shell without; children inherit that, so
# the shell starts apps through here (core/Run.qml).
use strict;
use warnings;
no warnings 'exec';
use POSIX ();

my $off = @ARGV && $ARGV[0] eq "--no-huge-pages" ? 1 : 0;
shift @ARGV if $off;
die "run.pl: no command\n" unless @ARGV;

# prctl(PR_SET_THP_DISABLE); Perl has no name for it. Another machine: skipped
my %prctl = (x86_64 => 157, aarch64 => 167);
my $call = $prctl{ (POSIX::uname())[4] };
syscall($call, 41, $off, 0, 0, 0) if defined $call;

exec { $ARGV[0] } @ARGV or die "run.pl: $ARGV[0]: $!\n";
