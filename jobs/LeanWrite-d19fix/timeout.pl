#!/usr/bin/perl
# perl timeout.pl SECONDS COMMAND [ARGS...]
# Runs COMMAND in its own process group. After SECONDS the whole group is stopped
# (TERM, then KILL) and the exit status is 142.
use strict;
use warnings;
my $secs = shift @ARGV;
my $pid = fork();
die "fork: $!\n" unless defined $pid;
if ($pid == 0) { setpgrp(0, 0); exec @ARGV or die "exec: $!\n"; }
my $stopped = 0;
$SIG{ALRM} = sub { $stopped = 1; kill 'TERM', -$pid; sleep 3; kill 'KILL', -$pid; };
alarm $secs;
my $r;
do { $r = waitpid($pid, 0); } while ($r == -1 && $!{EINTR});
my $status = $?;
alarm 0;
if ($stopped) { print STDERR "time limit of $secs s reached\n"; exit 142; }
exit($status >> 8) if ($status & 127) == 0;
exit(128 + ($status & 127));
