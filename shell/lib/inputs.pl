#!/usr/bin/env perl
# inputs.pl <eventN>:<kind>…
# Says which kind of input was used last, for lib/touch.sh: a line
# "input <kind> <eventN>" when it changes. One process waits on every device
# (events, not polling); after an event a device rests half a second, so a
# moving mouse wakes this twice a second at most. What was typed or moved is
# thrown away unread.
use strict;
use warnings;
use Fcntl qw(O_RDONLY O_NONBLOCK);
use Time::HiRes qw(time);

$| = 1;
my $rest = 0.5;
my %dev;    # fd number => { fh, line, until }
for (@ARGV) {
    my ($event, $kind) = split /:/;
    sysopen(my $fh, "/dev/input/$event", O_RDONLY | O_NONBLOCK) or next;
    $dev{ fileno $fh } = { fh => $fh, line => "input $kind $event\n", until => 0 };
}

my $last = "";
while (%dev) {
    my ($bits, $wait, $now) = ("", undef, time);
    for my $n (keys %dev) {
        my $left = $dev{$n}{until} - $now;
        if ($left > 0) {
            $wait = $left if !defined $wait || $left < $wait;
        } else {
            # What came while it rested does not count
            if ($dev{$n}{until}) {
                $dev{$n}{until} = 0;
                1 while sysread $dev{$n}{fh}, my $old, 4096;
            }
            vec($bits, $n, 1) = 1;
        }
    }
    next if select($bits, undef, undef, $wait) <= 0;
    for my $n (keys %dev) {
        next unless vec($bits, $n, 1);
        if (!sysread $dev{$n}{fh}, my $event, 4096) {
            delete $dev{$n} unless $!{EAGAIN} || $!{EINTR};    # unplugged
            next;
        }
        $dev{$n}{until} = time + $rest;
        next if $dev{$n}{line} eq $last;
        $last = $dev{$n}{line};
        print $last or exit;
    }
}
